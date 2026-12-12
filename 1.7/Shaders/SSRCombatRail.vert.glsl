#version 450
#include "SSRCombatRail.glsl"
layout(location=0) in vec3 position; // @vertex Position required
layout(location=3) in vec4 uv0; // @vertex TexCoord0 required
layout(location=4) in vec4 uv1; // @vertex TexCoord1 optional @default = vec4(0.0, 0.0, 0.0, 0.0)
layout(set=0,binding=0) uniform VertexUniforms { mat4 ViewProj; } scene;
layout(push_constant) uniform Push { mat4 modelMatrix; } push;
layout(location=0) out vec2 uv;
layout(location=1) out vec2 data;
layout(location=2) out vec4 centerClip;
//烟带与折射共用单位网格，顶点只沿横向偏移，烟带两端固定在原始投影线上。
void main()
{
    uv=uv0.xy;
    data=uv1.xy;
    vec3 local=position;
    float rise=0.;
    if (_RailPass>.5)
    {
        float along=uv.y*_TrailLength;
        uv.y=along;
        float width=.9*(1.+clamp(_Clock*.6,0.,1.)*.15+_Dissolve*.4);
        if (_RailPass>1.5)
        {
            local.z=position.z*width*25./35.;
            data.x=1.;
        }
        else
        {
            float fade=smoothstep(0.,_SmokeScale,min(along,_TrailLength-along));
            float wave=sin(along*.8+_Seed+_Clock*.45+_Dissolve*2.3)
                +.35*sin(along*2.1-_Seed-_Clock*.3-_Dissolve*3.);
            float amplitude=clamp(_Clock*.7,0.,1.)*.1+_Dissolve*.45;
            local.z=(position.z*width+wave*amplitude*fade)/35.;
            rise=fade*_Dissolve*_RailRise;
        }
    }
    vec4 point=push.modelMatrix*vec4(local,1.);
    point.z+=rise;
    gl_Position=scene.ViewProj*point;
    centerClip=scene.ViewProj*vec4(_ShockCenter.xyz,1);
}
