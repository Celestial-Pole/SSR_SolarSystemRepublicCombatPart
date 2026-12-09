#version 450
#include "SSRCombatTracer.glsl"
layout(location=0) in vec3 position; // @vertex Position required
layout(location=3) in vec4 uv0; // @vertex TexCoord0 required
layout(location=4) in vec4 uv1; // @vertex TexCoord1 optional @default = vec4(0.0, 0.0, 0.0, 0.0)
layout(set=0,binding=0) uniform VertexUniforms { mat4 ViewProj; } scene;
layout(push_constant) uniform Push { mat4 modelMatrix; } push;
layout(location=0) out vec4 vUv;
layout(location=1) out vec4 vData;
void main()
{
    gl_Position = scene.ViewProj * push.modelMatrix * vec4(position, 1.0);
    vUv = uv0;
    vData = uv1;
}
