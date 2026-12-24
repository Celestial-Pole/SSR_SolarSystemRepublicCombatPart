#version 450
layout(set=2,binding=1) uniform sampler2D _MainTex;
layout(set=2,binding=2) uniform sampler2D _GrabSSRCombatGeometry;
layout(set=2,binding=5) uniform sampler2D _FinishTex;
#include "SSRCombatModel.glsl"
#include "SSRCombatMask.glsl"
layout(location=0) in vec3 viewPosition;
layout(location=1) in vec3 viewNormal;
layout(location=2) in vec2 surfaceUv;
layout(location=3) flat in vec4 gGroup;
layout(location=4) flat in vec4 gRotor;
layout(location=5) flat in vec4 gPivot;
layout(location=6) flat in vec4 gFlags;
layout(location=0) out vec4 result;

float contactLight(vec3 normal)
{
    vec2 dx = dFdx(viewPosition.xy);
    vec2 dy = dFdy(viewPosition.xy);
    vec2 cell = max(vec2(length(dx), length(dy)), vec2(1e-6));
    float radius = gGroup.w;
    if (radius < min(cell.x, cell.y) * .5) return 1.;

    //地图才有轮廓组。深度来自同组的几何通道，不让地板和别的飞行器染黑蒙皮。
    float shade = 0.;
    int count = gFlags.z > 1. ? 6 : 16;
    for (int i = 0; i < count; i++)
    {
        float angle = float(i) * 2.39996323;
        vec2 direction = vec2(cos(angle), sin(angle));
        float span = radius * sqrt((float(i) + .5) / float(count));
        ivec2 offset = ivec2(round(direction * span / cell));
        uvec4 hit = maskAt(_GrabSSRCombatGeometry, ivec2(gl_FragCoord.xy) + offset);
        if (groupOf(hit) != uint(gGroup.x)) continue;

        float z = gGroup.y + float(hit.b + (hit.a << 8)) * gGroup.z / 65535.;
        vec3 delta = vec3(dx * float(offset.x) + dy * float(offset.y), z - viewPosition.z);
        float distanceToHull = length(delta);
        if (distanceToHull < .01 * radius || distanceToHull >= radius) continue;

        float rise = (dot(normal, delta) - radius * .015) / distanceToHull;
        shade += smoothstep(.06, .5, rise) * (1. - smoothstep(radius * .2, radius, distanceToHull));
    }
    return 1. - min(.51, 1.34 * shade / float(count));
}

#include "EagleLighting.glsl"

float getSeparation(vec3 normal)
{
    vec2 dx = dFdx(viewPosition.xy);
    vec2 dy = dFdy(viewPosition.xy);
    float pixel = max(length(dx), length(dy));
    float offset = clamp(.022 / max(pixel, .00001), 1., 3.);
    if (gFlags.z >= 2.) return 0.;
    if (gFlags.z >= 1.) offset = 1.;
    offset = 1.5 * offset - .5;
    const vec2 taps[8] = vec2[8](
        vec2(1., 0.), vec2(-1., 0.), vec2(0., 1.), vec2(0., -1.),
        vec2(.707, .707), vec2(-.707, .707), vec2(.707, -.707), vec2(-.707, -.707));
    float line = 0.;
    for (int i = 0; i < 8; i++)
    {
        ivec2 pick = ivec2(roundEven(offset * taps[i]));
        uvec4 hit = maskAt(_GrabSSRCombatGeometry, ivec2(gl_FragCoord.xy) + pick);
        if (groupOf(hit) != uint(gGroup.x)) continue;

        float z = gGroup.y + float(hit.b + (hit.a << 8)) * gGroup.z / 65535.;
        vec3 delta = vec3(dx * float(pick.x) + dy * float(pick.y), z - viewPosition.z);
        //只给真正被遮挡的后景压线，斜面自身的深度梯度不算遮挡。
        float height = min(delta.z, dot(normal, delta) / max(.32, normal.z));
        line = max(line, height);
    }
    return GetBreakInk(line, pixel);
}
void main()
{
    if (gFlags.y > .5 && dot(viewPosition.yz, vec2(.64278761, .76604444)) < 0.) discard;
    bool mapView = gGroup.x > .5;
    vec3 view = mapView ? vec3(0., 0., 1.) : normalize(-viewPosition);
    vec3 sun = normalize(vec3(-.85, .2980676, 1.0552989));
    vec3 up = vec3(0., .64278761, .76604444);
    if (!mapView && gRotor.w > .5)
    {
        sun = gRotor.xyz;
        up = gPivot.xyz;
    }
    float coating = texture(_FinishTex, surfaceUv).a;
    vec3 fine = texture(_MainTex, surfaceUv).rgb;
    vec3 coarse = texture(_MainTex, surfaceUv, 1.52).rgb;
    vec3 base = CleanPaint(fine, coarse) * m._Color.rgb;
    vec3 normal = normalize(viewNormal);
    if (dot(normal, view) < 0.) normal = -normal;
#ifdef INSTANCED
    vec3 axis = normalize(mapView && gPivot.w < 0. ? gRotor.xyz : m._ObjectToView[2].xyz);
#else
    vec3 axis = normalize(m._ObjectToView[2].xyz);
#endif
    vec3 lit = ShadeEagle(base, coating, normal, view, sun, up, axis);
    if (mapView)
    {
        float stroke = getSeparation(normal);
        lit = mix(lit, vec3(.047,.053,.062), stroke);
        lit *= contactLight(normal);
    }
    if (!mapView)
    {
        float viewDist = length(viewPosition);
        float farDark = smoothstep(130., 360., viewDist);
        lit = mix(lit, vec3(.075, .085, .105), farDark * .82);
    }
    if (gGroup.x < 0.)
    {
        vec3 offset = gGroup.yzw - viewPosition;
        float shine = max(.11, dot(normal, normalize(offset + vec3(.0001))));
        float falloff = 1. / (1. + dot(offset,offset) * .28);
        lit += vec3(1., .59, .23) * (-gGroup.x * falloff * shine * 1.34);
    }
    result = vec4(lit, 1.);
}
