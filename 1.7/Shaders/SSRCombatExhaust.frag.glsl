#version 450
#include "SSRCombatExhaust.glsl"
#define saturate(x) clamp(x,0.,1.)
#define rcp(x) (1.0/(x))
layout(location=0) in vec2 uv;
layout(location=1) in vec2 data;
layout(location=2) in float height;
layout(location=0) out vec4 result;
float Hash(vec2 p)
{
    return fract(sin(dot(p, vec2(127.1,311.7))) * 43758.5453);
}

//连续噪声提供滚动云团与柔和的火焰边缘。
float Noise(vec2 p)
{
    vec2 cell = floor(p), t = fract(p);
    t = t * t * (3 - 2 * t);
    return mix(mix(Hash(cell), Hash(cell + vec2(1,0)), t.x),
        mix(Hash(cell + vec2(0,1)), Hash(cell + 1), t.x), t.y);
}

//三层噪声同时保留大块翻卷和细碎边缘。
float Cloud(vec2 p)
{
    return Noise(p) * 0.57 + Noise(p * 2.07 + 17.3) * 0.29
        + Noise(p * 4.19 - 8.1) * 0.14;
}

//从窄喷口扩张为白热焰芯，尾端破碎收尖，外围保留低透明度暖色光晕。
vec4 Flame(vec2 uv, float age, float seed)
{
    float t = 1 - uv.y;
    vec2 flow = vec2((uv.x - 0.5) * 4, t * 9 - _Clock * 12);
    float noise = Cloud(flow + seed * 0.13);
    float bend = (Noise(vec2(t * 5 - _Clock * 7, seed)) - 0.5) * 0.16 * t;
    float x = abs(uv.x * 2 - 1 + bend);
    float envelope = (0.22 + 0.48 * sin(pow(t, 0.7) * 3.14159))
        * (0.84 + 0.26 * noise);
    float radial = x / max(envelope, 0.04);
    float endFade = 1 - smoothstep(0.74, 1, t + (noise - 0.5) * 0.12);
    float body = 1 - smoothstep(0.35, 1, radial);
    float core = (1 - smoothstep(0.1, 0.56, radial)) * (1 - smoothstep(0.7, 1, t));
    float halo = exp(-radial * radial * 2.3) * 0.14;
    float alpha = saturate(body * (0.82 + noise * 0.18) + halo) * endFade;
    vec3 color = mix(vec3(1,0.31,0.035), vec3(1,0.78,0.26), body);
    color = mix(color, vec3(1,0.985,0.88), core);
    if (_Trail > 0.5) alpha *= 1 - smoothstep(0.4, 1, age);
    alpha *= _Opacity;
    return vec4(color * _FlameBrightness * alpha, alpha);
}

//不规则云团边界配合内部明暗，年轻烟气略暖，离开喷口后逐渐冷却。
vec4 Smoke(vec2 uv, float age, float seed)
{
    vec2 p = uv * 2 - 1;
    float angle = seed * 2.39996;
    p = vec2(p.x * cos(angle) - p.y * sin(angle), p.x * sin(angle) + p.y * cos(angle));
    vec2 flow = p * 2.6 + vec2(seed * 0.17, seed * 0.31) + age * vec2(0.35,-0.28);
    float cloud = Cloud(flow);
    float edge = 0.77 + (Noise(flow * 0.85) - 0.5) * 0.3;
    float radius = length(p);
    float silhouette = 1 - smoothstep(edge - 0.27, edge + 0.13, radius);
    float shade = saturate(0.53 + cloud * 0.48 - p.y * 0.1);
    float fade = smoothstep(0, 0.045, age) * (1 - smoothstep(0.42, 1, age));
    float alpha = silhouette * (0.56 + cloud * 0.44) * fade * _Color.a * _Opacity;
    vec3 color = mix(_Color.rgb * 0.53, _Color.rgb * 1.17, shade);
    color = mix(color, vec3(0.95,0.68,0.32), exp(-age * 22) * 0.42);
    return vec4(color * alpha, alpha);
}


void main() { if (height<0.) discard; result = _Flame>.5 ? Flame(uv,data.x,data.y) : Smoke(uv,data.x,data.y); }
