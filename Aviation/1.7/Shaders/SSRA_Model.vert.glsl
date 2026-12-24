#version 450
#include "SSRCombatModel.glsl"
layout(location=0) in vec3 position; // @vertex Position required
layout(location=1) in vec3 normal; // @vertex Normal required
layout(location=3) in vec4 uv; // @vertex TexCoord0 optional @default = vec4(0.0, 0.0, 0.0, 0.0)
layout(set=0,binding=0) uniform VertexUniforms { mat4 ViewProj; } scene;
layout(push_constant) uniform Push { mat4 modelMatrix; } push;
layout(location=0) out vec3 viewPosition;
layout(location=1) out vec3 viewNormal;
layout(location=2) out vec2 surfaceUv;
layout(location=3) flat out vec4 gGroup;
layout(location=4) flat out vec4 gRotor;
layout(location=5) flat out vec4 gPivot;
layout(location=6) flat out vec4 gFlags;

#ifdef INSTANCED

//与 MapModelBatch 的写入顺序一致，偏移单位为 vec4。
const int HEADER_ROWS = 4;
const int PART_ROWS = 7;
const int NORMAL_OFFSET = 3;
const int MOTION_OFFSET = PART_ROWS - 1;

//使用单位四元数同时旋转位置和法线，保持刚体长度和转轴不变。
vec3 rotateRigid(vec4 q, vec3 v)
{
    vec3 tangent = cross(q.xyz, v) + q.w * v;
    return v + 2.0 * cross(q.xyz, tangent);
}

//每帧两个浮点像素，保存转轴位置及同半球四元数。
void sampleRigid(inout vec3 p, inout vec3 n, vec4 pivotFrame, int row, int last)
{
    float time = pivotFrame.w - 1.0;
    int currentFrame = int(time);
    int frame = min(currentFrame, last - 1);
    float t = time - float(frame);

    //SetPixelData 上传时会垂直翻转像素。图集扩容后仍按当前纹理高度换算逻辑行号。
    int nativeRow = textureSize(_RigidFrames, 0).y - 1 - row;
    ivec2 base = ivec2(frame * 2, nativeRow);
    ivec2 nextFrame = base + ivec2(2, 0);
    ivec2 rotationOffset = ivec2(1, 0);
    vec3 startPivot = texelFetch(_RigidFrames, base, 0).xyz;
    vec3 endPivot = texelFetch(_RigidFrames, nextFrame, 0).xyz;
    vec4 startRotation = texelFetch(_RigidFrames, base + rotationOffset, 0);
    vec4 endRotation = texelFetch(_RigidFrames, nextFrame + rotationOffset, 0);

    vec3 pivot = mix(startPivot, endPivot, t);
    vec4 rotation = mix(startRotation, endRotation, t);
    vec4 q = normalize(rotation);
    p = pivot + rotateRigid(q, p - pivotFrame.xyz);
    n = rotateRigid(q, n);
}

#endif

//两次绘制共用相同的部件姿态与投影。
void main()
{
    vec3 p = position, n = normal;
    surfaceUv = uv.xy * m._MainTex_ST.zw + m._MainTex_ST.xy;
#ifdef INSTANCED
    //每批的部件数固定，实例头依次保存轮廓、转轴、转心或弹体深度、地图投影。
    int head = gl_InstanceIndex * (HEADER_ROWS + PART_ROWS * int(m._Flags.z));
    //弹体按原始子网格合批，只有一份变换，原始 UV 的第三分量与骨骼无关。
    bool projectile = m._Flags.w > .5;
    int part = head + HEADER_ROWS + (projectile ? 0 : PART_ROWS * int(uv.z + .5));
    //末行 w 为负表示隐藏，零表示静止，正数表示帧号加一。
    vec4 motion = rows[part + MOTION_OFFSET];
    if (motion.w < 0.)
    {
        gl_Position = vec4(2., 2., 2., 1.);
        return;
    }

    int normalRow = part + NORMAL_OFFSET;
    vec4 nx = rows[normalRow], ny = rows[normalRow+1], nz = rows[normalRow+2];
    if (motion.w > 0.)
    {
        int row = int(nx.w);
        int last = int(ny.w);
        sampleRigid(p, n, motion, row, last);
    }

    vec4 local = vec4(p, 1.);
    gGroup = rows[head];
    gRotor = rows[head+1];
    gPivot = rows[head+2];
    bool airframe = !projectile && gPivot.w < 0.;
    float partFlag = airframe ? 0. : nz.w;
    gFlags = vec4(partFlag, m._Flags.y, m._Flags.x, 0.);

    vec4 map = rows[head+3];
    vec4 world;
    vec4 x = rows[part], y = rows[part+1], z = rows[part+2];
    if (airframe)
    {
        //与逐件绘制使用相同的乘法顺序。三轴平移和投影高度行来自未使用的动画分量。
        vec4 lastRow = vec4(0., 0., 0., 1.);
        mat4 physicalRows = mat4(x, y, z, lastRow);
        mat4 physical = transpose(physicalRows);
        mat3 normalRows = mat3(nx.xyz, ny.xyz, nz.xyz);
        viewPosition = (physical * local).xyz;
        viewNormal = transpose(normalRows) * n;
        gRotor.xyz = vec3(x.z, y.z, z.z);

        vec4 mapX = vec4(x.xyz, motion.x);
        vec4 heightRow = vec4(nx.w, ny.w, nz.w, motion.y);
        vec4 mapZ = vec4(y.xyz, motion.z);
        mat4 projectedRows = mat4(mapX, heightRow, mapZ, lastRow);
        mat4 projected = transpose(projectedRows);
        world = projected * local;
    }
    else
    {
        viewPosition.x = dot(x, local);
        viewPosition.y = dot(y, local);
        viewPosition.z = dot(z, local);
        viewNormal.x = dot(nx.xyz, n);
        viewNormal.y = dot(ny.xyz, n);
        viewNormal.z = dot(nz.xyz, n);
        vec3 mapped = vec3(viewPosition.x + map.x, viewPosition.z * map.w + map.y, viewPosition.y + map.z);
        world = vec4(mapped, 1.);
    }

    if (projectile && gPivot.z > 0.)
    {
        //离开建筑的弹体使用统一高度映射，尚未离开的弹体保持建筑深度段。
        vec2 up = vec2(.5, .8660254);
        float height = dot(viewPosition.yz, up);
        world.y = gPivot.w + gPivot.z * height / (1. + abs(height));
    }
    float signedScale = airframe ? gPivot.w : 0.;
#else
    gGroup = m._Group;
    gRotor = m._Rotor;
    gPivot = m._RotorPivot;
    gFlags = vec4(m._Flags.xy, 0., 0.);
    vec4 local = vec4(p, 1.);
    viewPosition = (m._ObjectToView * local).xyz;
    viewNormal = mat3(m._NormalToView) * n;
    vec4 world = push.modelMatrix * local;
    if (m._Flags.z > 0.)
    {
        //独立飞行物用同一地面高度尺度，交叉时较高的表面遮住较低的表面。
        vec2 up = vec2(.5, .8660254);
        float height = dot(viewPosition.yz, up);
        world.y = m._Flags.w + m._Flags.z * height / (1. + abs(height));
    }
    float signedScale = m._Flags.z;
#endif
    gl_Position = scene.ViewProj * world;
    //反向 Z：背向内衬退少量模型高度，远裁面很大时至少退两个浮点级。
    if (signedScale < 0.)
    {
        float normalLength = length(viewNormal);
        float facing = -viewNormal.z / max(normalLength, 1e-6);
        float inset = max(1.1920929e-7, scene.ViewProj[1].z * -signedScale * .0015);
        gl_Position.z -= smoothstep(0., .12, facing) * inset;
    }
}
