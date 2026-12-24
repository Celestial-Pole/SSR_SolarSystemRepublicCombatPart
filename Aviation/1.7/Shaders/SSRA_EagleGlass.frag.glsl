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

#include "EagleLighting.glsl"

void main()
{
    vec3 sun = gRotor.w > .5 ? gRotor.xyz : normalize(vec3(-.85, .2980676, 1.0552989));
    vec3 n = normalize(viewNormal);
    vec3 view = normalize(-viewPosition);
    if (dot(n, view) < 0.) n = -n;
    vec3 axis = normalize(m._ObjectToView[2].xyz);
    vec3 color = ShadeCanopy(n, view, sun, axis);
    float opacity = .97 - .12 * smoothstep(.56,.93,dot(n,view));
    result = vec4(color,opacity);
}
