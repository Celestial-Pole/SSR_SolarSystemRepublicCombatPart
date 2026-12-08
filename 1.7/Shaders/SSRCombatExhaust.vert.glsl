#version 450
#include "SSRCombatExhaust.glsl"
layout(location=0) in vec3 position; // @vertex Position required
layout(location=3) in vec4 uv0; // @vertex TexCoord0 required
layout(location=4) in vec4 uv1; // @vertex TexCoord1 optional @default = vec4(0.0, 0.0, 0.0, 0.0)
layout(set=0,binding=0) uniform VertexUniforms { mat4 ViewProj; } scene;
layout(push_constant) uniform Push { mat4 modelMatrix; } push;
layout(location=0) out vec2 uv;
layout(location=1) out vec2 data;
layout(location=2) out float height;
void main()
{
    vec4 point=vec4(position,1);
    gl_Position=scene.ViewProj*push.modelMatrix*point;
    uv=uv0.xy;
    data=_VertexData>.5 ? uv1.xy : vec2(_Age,_Seed);
    height=dot(_GroundRow,point);
}
