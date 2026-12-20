#version 450
#include "SSRCombatModel.glsl"
layout(location=0) in vec3 viewPosition;
layout(location=1) in vec3 viewNormal;
layout(location=2) in vec2 surfaceUv;
layout(location=3) flat in vec4 gGroup;
layout(location=4) flat in vec4 gRotor;
layout(location=5) flat in vec4 gPivot;
layout(location=6) flat in vec4 gFlags;
layout(location=0) out vec4 result;


//观察空间深度以 16 位对数保存，黑色透明背景保留零值。
void main()
{
    vec3 n = normalize(viewNormal);
    if (dot(viewPosition,n) > 0.) n = -n;
    float key = clamp(log2(1. + abs(viewPosition.z)) * 5461.,1.,65535.);
    float high = floor(key / 256.);
    result = vec4(n.xy * .5 + .5, high / 255., round(key - high * 256.) / 255.);
}
