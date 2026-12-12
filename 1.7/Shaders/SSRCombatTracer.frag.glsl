#version 450
#include "SSRCombatTracer.glsl"
#define saturate(x) clamp(x, 0.0, 1.0)
layout(set=2,binding=1) uniform sampler2D _MainTex;
layout(location=0) in vec4 vUv;
layout(location=1) in vec4 vData;
layout(location=0) out vec4 result;

float Hash21(vec2 p)
{
    vec2 i = floor(p);
    return fract(sin(dot(i, vec2(127.1, 311.7))) * 43758.5453123);
}

float Noise(vec2 p)
{
    vec2 cell = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = Hash21(cell);
    float b = Hash21(cell + vec2(1.0, 0.0));
    float c = Hash21(cell + vec2(0.0, 1.0));
    float d = Hash21(cell + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float Cloud(vec2 p)
{
    return Noise(p) * 0.62 + Noise(p * 2.13 + vec2(11.3, 7.1)) * 0.38;
}

// 写实电磁冷金属色板：极克制的钢蓝与气动炽白，避免霓虹激光观感。
void RealisticEmPalette(float style, out vec3 edgeCol, out vec3 midCol, out vec3 coreCol)
{
    float s = saturate((style - 0.45) * 2.0);
    edgeCol = mix(vec3(0.32, 0.56, 0.82), vec3(0.46, 0.72, 0.88), s);
    midCol  = mix(vec3(0.70, 0.86, 0.98), vec3(0.78, 0.92, 0.99), s);
    coreCol = vec3(1.00, 0.99, 0.96);
}

vec2 AtlasSampleUv(vec2 cellUv, vec2 cellOffset)
{
    vec2 uv = cellOffset + clamp(cellUv, 0.004, 0.996) * 0.5;
    return uv * _MainTex_ST.zw + _MainTex_ST.xy;
}

// 0: 写实实弹弹头（图集左上格）
vec4 BallisticBullet(vec2 uv, float intensity, float seed)
{
    vec4 tex = texture(_MainTex, AtlasSampleUv(uv, vec2(0.0, 0.5)));
    if (tex.a < 0.01) return vec4(0.0);
    float flicker = 0.96 + 0.05 * sin(_Clock * 50.0 + seed * 19.0);
    float headMask = smoothstep(0.50, 0.72, uv.y);
    vec3 col = tex.rgb * intensity * mix(1.10 * flicker, 1.02, headMask);
    float alpha = saturate(tex.a * mix(0.82, 0.98, headMask));
    return vec4(col * tex.a, alpha);
}

// 1: 写实火药枪口焰（图集右上格）
vec4 BallisticMuzzle(vec2 uv, float intensity, float age, float seed)
{
    float life = saturate(age);
    float fade = 1.0 - smoothstep(0.14, 1.0, life);
    float ripple = (Noise(vec2(uv.y * 7.0 - _Clock * 28.0, seed * 7.3)) - 0.5) * 0.028 * uv.y;
    vec4 tex = texture(_MainTex, AtlasSampleUv(vec2(uv.x + ripple, uv.y), vec2(0.5, 0.5)));
    if (tex.a < 0.01) return vec4(0.0);
    // 高温白金瞬间降温到写实深橙红火焰
    vec3 coolTint = mix(vec3(1.12, 1.02, 0.90), vec3(0.95, 0.42, 0.12), smoothstep(0.22, 1.0, life));
    vec3 col = tex.rgb * coolTint * intensity * (1.16 - 0.42 * life);
    float a = tex.a * fade;
    return vec4(col * a, saturate(a * 0.72));
}

// 2: 写实电磁钨钢穿甲弹头（图集左下格）
vec4 EmBullet(vec2 uv, float intensity, float style, float seed)
{
    vec4 tex = texture(_MainTex, AtlasSampleUv(uv, vec2(0.0, 0.0)));
    if (tex.a < 0.01) return vec4(0.0);
    float s = saturate((style - 0.45) * 2.0);
    vec3 tint = mix(vec3(0.96, 1.00, 1.06), vec3(0.98, 1.04, 1.06), s);
    float headMask = smoothstep(0.35, 0.65, uv.y);
    vec3 col = tex.rgb * tint * intensity * mix(1.12, 1.04, headMask);
    float alpha = saturate(tex.a * mix(0.84, 0.98, headMask));
    return vec4(col * tex.a, alpha);
}

// 3: 写实电磁轨道炮口电弧与烧蚀火花（图集右下格）
vec4 EmMuzzle(vec2 uv, float intensity, float age, float seed, float style)
{
    float life = saturate(age);
    float fade = 1.0 - smoothstep(0.12, 1.0, life);
    float jitter = (Noise(vec2(uv.y * 9.0 - _Clock * 34.0, seed * 11.7)) - 0.5) * 0.025 * uv.y;
    vec4 tex = texture(_MainTex, AtlasSampleUv(vec2(uv.x + jitter, uv.y), vec2(0.5, 0.0)));
    if (tex.a < 0.01) return vec4(0.0);
    float s = saturate((style - 0.45) * 2.0);
    vec3 tint = mix(vec3(1.00, 1.00, 1.04), vec3(1.00, 1.04, 1.06), s);
    // 尾声从炽白略转向暗金火花感
    vec3 coolTint = mix(tint, vec3(0.95, 0.72, 0.46), smoothstep(0.45, 1.0, life) * 0.55);
    vec3 col = tex.rgb * coolTint * intensity * (1.18 - 0.42 * life);
    float a = tex.a * fade;
    return vec4(col * a, saturate(a * 0.68));
}

// 4: 写实火药曳光弹运动模糊细丝（紧致锐利、无霓虹粗光晕）
vec4 BallisticTracer(vec2 uv, float intensity, float lengthTiles, float seed)
{
    float along = uv.y;
    float x = abs(uv.x * 2.0 - 1.0);
    // 头段略宽、尾部细锐渐尖，呈现真实曳光药运动拖影
    float profile = mix(0.18, 0.92, pow(along, 0.68)) * (1.0 - smoothstep(0.90, 1.0, along) * 0.28);
    float r = x / max(profile, 0.04);
    float core = exp(-r * r * 18.0);
    float body = exp(-r * r * 5.2);
    float edge = exp(-r * r * 2.0) * 0.22;

    float lengthwise = smoothstep(0.0, 0.32, along) * (1.0 - smoothstep(0.94, 1.0, along) * 0.18);
    float grain = 0.92 + 0.10 * Noise(vec2(along * max(3.0, lengthTiles * 2.2), seed * 11.0));

    vec3 outerCol = vec3(0.96, 0.36, 0.08);
    vec3 midCol   = vec3(1.00, 0.74, 0.32);
    vec3 coreCol  = vec3(1.00, 0.97, 0.88);
    vec3 col = mix(outerCol, midCol, saturate(body * 1.2));
    col = mix(col, coreCol, saturate(core * 1.25));
    col *= intensity * grain;

    float alpha = saturate((core * 0.92 + body * 0.56 + edge) * lengthwise);
    return vec4(col * alpha, saturate(alpha * 0.78));
}

// 5: 写实电磁高速动能弹运动拉丝（银白气动热芯 + 极克制钢蓝细边，绝非激光柱）
vec4 EmTracer(vec2 uv, float intensity, float lengthTiles, float seed, float style)
{
    float along = uv.y;
    float x = abs(uv.x * 2.0 - 1.0);
    float profile = mix(0.14, 0.90, pow(along, 0.60)) * (1.0 - smoothstep(0.92, 1.0, along) * 0.24);
    float r = x / max(profile, 0.04);
    float core = exp(-r * r * 20.0);
    float body = exp(-r * r * 5.8);
    float sheath = exp(-r * r * 2.2) * 0.20;

    float lengthwise = smoothstep(0.0, 0.30, along) * (1.0 - smoothstep(0.95, 1.0, along) * 0.16);
    float shimmer = 0.93 + 0.09 * Noise(vec2(along * max(4.0, lengthTiles * 2.0), seed * 13.0));

    vec3 edgeCol, midCol, coreCol;
    RealisticEmPalette(style, edgeCol, midCol, coreCol);
    vec3 col = mix(edgeCol, midCol, saturate(body * 1.25));
    col = mix(col, coreCol, saturate(core * 1.3));
    col *= intensity * shimmer;

    float alpha = saturate((core * 0.92 + body * 0.52 + sheath) * lengthwise);
    return vec4(col * alpha, saturate(alpha * 0.74));
}

// 6: 写实高速金属跳弹火星（param > 0.5 为高速长跳弹流光）
vec4 SparkLine(vec2 uv, float intensity, float param, float age, float seed, float style)
{
    float life = saturate(age);
    bool isRicochet = param > 0.5;
    float x = abs(uv.x * 2.0 - 1.0);
    float y = uv.y;
    float width = mix(isRicochet ? 0.14 : 0.16, 0.88, pow(y, 0.50)) * (1.0 - smoothstep(0.86, 1.0, y));
    float radial = exp(-pow(x / max(width, 0.05), 2.0) * (isRicochet ? 4.2 : 5.0));
    float core = exp(-pow(x / max(width * 0.45, 0.03), 2.0) * 6.0);
    float lengthwise = smoothstep(0.0, 0.20, y) * (1.0 - smoothstep(0.88, 1.0, y));
    float twinkle = isRicochet ? (0.90 + 0.14 * sin(_Clock * 85.0 + seed * 41.0))
                               : (0.82 + 0.22 * sin(_Clock * 62.0 + seed * 37.0));
    float fade = isRicochet ? pow(1.0 - life, 1.45) : (1.0 - life) * (1.0 - life);

    vec3 hot = mix(vec3(1.00, 0.98, 0.88), vec3(1.00, 0.62, 0.16), smoothstep(0.0, 0.48, life));
    vec3 col = mix(hot, vec3(0.86, 0.22, 0.04), smoothstep(0.48, 1.0, life));
    col = mix(col, vec3(1.00, 0.99, 0.94), core * (1.0 - life * 0.7) * 0.55);
    if (style >= 0.25 && !isRicochet && seed > 0.68)
    {
        col = mix(vec3(0.84, 0.94, 1.00), col, smoothstep(0.0, 0.35, life));
    }

    float a = saturate((radial * 0.88 + core * 0.45) * lengthwise * fade * twinkle);
    return vec4(col * intensity * (isRicochet ? 1.55 : 1.38) * a, saturate(a * 0.68));
}

// 7: 写实灰白硝烟 / 压缩气雾 / 命中微尘 / 空爆烟云
vec4 SoftSmoke(vec2 uv, float intensity, float age, float seed, float style)
{
    float life = saturate(age);
    vec2 p = uv * 2.0 - 1.0;
    float ang = seed * 6.28318 + life * 0.38;
    float cs = cos(ang), sn = sin(ang);
    vec2 rp = vec2(p.x * cs - p.y * sn, p.x * sn + p.y * cs);
    float cloud = Cloud(rp * 2.5 + vec2(seed * 3.7, -life * 0.65));
    float rad = length(p) + (0.5 - cloud) * 0.30;
    float mask = 1.0 - smoothstep(0.42, 0.95, rad);
    float fade = smoothstep(0.0, 0.10, life) * (1.0 - smoothstep(0.28, 1.0, life));
    float shade = saturate(0.54 + cloud * 0.38 - p.y * 0.16);

    vec3 baseCol = style < 0.25
        ? mix(vec3(0.54, 0.52, 0.50), vec3(0.88, 0.86, 0.83), shade)
        : mix(vec3(0.58, 0.62, 0.66), vec3(0.90, 0.93, 0.96), shade);
    vec3 flashTint = style < 0.25 ? vec3(0.98, 0.66, 0.28) : vec3(0.84, 0.92, 1.00);
    baseCol = mix(baseCol, flashTint, exp(-life * 14.0) * 0.24);

    float a = saturate(mask * (0.52 + cloud * 0.48) * fade * intensity);
    return vec4(baseCol * a, a);
}

// 8: 写实撞击高反差爆闪 / 防空拦截空中爆裂火光
vec4 ImpactBurst(vec2 uv, float intensity, float param, float age, float seed, float style)
{
    float life = saturate(age);
    vec2 p = uv * 2.0 - 1.0;
    float r = length(p);
    float ang = atan(p.y, p.x);
    float jagged = Noise(vec2(ang * 3.8 + seed * 12.0, r * 3.4 - life * 4.5));
    float spike = Noise(vec2(ang * 9.0 - seed * 19.0, 1.7));

    // 高反差不规则撞击焰刺 + 瞬间白热爆心，提升命中瞬间的视觉打击力
    float shapeR = r / (0.62 + jagged * 0.44 + spike * 0.26);
    float core = exp(-shapeR * shapeR * mix(7.5, 19.0, life)) * (1.0 - smoothstep(0.12, 0.88, life));
    float flash = exp(-r * r * 22.0) * (1.0 - smoothstep(0.0, 0.52, life));
    float edgeCut = 1.0 - smoothstep(0.84, 1.0, r);

    bool isAirBurst = param > 0.5;
    vec3 col;
    if (isAirBurst)
    {
        vec3 outer = vec3(0.98, 0.34, 0.05);
        vec3 mid   = vec3(1.00, 0.74, 0.24);
        col = mix(outer, mid, saturate(core * 1.3));
        col = mix(col, vec3(1.00, 0.98, 0.90), saturate(flash * 1.5));
    }
    else if (style < 0.25)
    {
        col = mix(vec3(1.00, 0.52, 0.12), vec3(1.00, 0.98, 0.88), saturate(core * 1.2 + flash * 1.2));
    }
    else
    {
        vec3 edgeCol = vec3(0.94, 0.78, 0.54);
        vec3 warmCore = vec3(1.00, 0.98, 0.94);
        col = mix(edgeCol, warmCore, saturate(core * 1.05 + flash * 1.2));
    }

    float a = saturate((core * 1.05 + flash * 1.15) * edgeCut);
    return vec4(col * intensity * 1.38 * a, saturate(a * 0.82));
}

// 9: 写实非自发光半透明弹道空气拖尾（飞行中即清晰可见，弹后缓慢扩散飘散）
vec4 VaporTrail(vec2 uv, float intensity, float lengthTiles, float age, float seed, float style)
{
    float life = saturate(age);
    float along = uv.y;
    float freq = max(2.2, lengthTiles * 0.55);
    float drift = (Noise(vec2(along * freq * 0.55 + life * 0.45, seed * 7.3)) - 0.5) * (0.20 + life * 0.72);
    float x = abs(uv.x * 2.0 - 1.0 + drift);
    float width = mix(0.50, 0.96, life) * mix(0.68, 1.0, pow(along, 0.45));
    float r = x / max(width, 0.08);
    float body = 1.0 - smoothstep(0.14, 1.0, r);
    float cloud = Cloud(vec2(along * freq, uv.x * 2.2 + seed * 5.3 + life * 0.45));
    float breakup = mix(0.76 + cloud * 0.24, smoothstep(0.24, 0.76, cloud), smoothstep(0.25, 1.0, life));
    float ends = smoothstep(0.0, 0.16, along) * (1.0 - smoothstep(0.95, 1.0, along) * 0.35);
    float fade = pow(1.0 - life, 1.10);

    vec3 smokeCol = style < 0.25
        ? mix(vec3(0.76, 0.74, 0.71), vec3(0.93, 0.91, 0.88), cloud)
        : mix(vec3(0.74, 0.80, 0.86), vec3(0.92, 0.95, 0.98), cloud);
    float a = saturate(body * breakup * ends * fade * intensity);
    return vec4(smokeCol * a, a);
}

// 10: 写实命中溅射碎屑/碎土/金属渣块（暗色高对比实体块，显著增强物理冲击重量感）
vec4 ImpactDebris(vec2 uv, float intensity, float age, float seed, float style)
{
    float life = saturate(age);
    vec2 p = uv * 2.0 - 1.0;
    float ang = seed * 6.28318 + life * (seed > 0.5 ? 9.0 : -9.0);
    float cs = cos(ang), sn = sin(ang);
    vec2 rp = vec2(p.x * cs - p.y * sn, p.x * sn + p.y * cs);
    // 略拉长的不规则碎块剪影
    rp.x *= 1.45;
    float r = length(rp) + (Noise(rp * 3.0 + seed * 11.0) - 0.5) * 0.32;
    float mask = 1.0 - smoothstep(0.45, 0.78, r);
    float fade = 1.0 - smoothstep(0.55, 1.0, life);
    // 深铁灰/焦土色，极初生边缘带一点余温暗橙
    vec3 col = mix(vec3(0.14, 0.13, 0.12), vec3(0.32, 0.28, 0.25), saturate(0.5 - p.y * 0.5));
    col += vec3(0.65, 0.28, 0.06) * exp(-life * 8.0) * 0.45;
    float a = saturate(mask * fade * intensity);
    return vec4(col * a, a);
}

void main()
{
    int kind = int(floor(vData.x + 0.5));
    float age = vData.y;
    float seed = vData.z;
    float style = vData.w;
    float intensity = vUv.z;
    float param = vUv.w;

    vec4 outCol = vec4(0.0);
    if (kind == 0)      outCol = BallisticBullet(vUv.xy, intensity, seed);
    else if (kind == 1) outCol = BallisticMuzzle(vUv.xy, intensity, age, seed);
    else if (kind == 2) outCol = EmBullet(vUv.xy, intensity, style, seed);
    else if (kind == 3) outCol = EmMuzzle(vUv.xy, intensity, age, seed, style);
    else if (kind == 4) outCol = BallisticTracer(vUv.xy, intensity, param, seed);
    else if (kind == 5) outCol = EmTracer(vUv.xy, intensity, param, seed, style);
    else if (kind == 6) outCol = SparkLine(vUv.xy, intensity, param, age, seed, style);
    else if (kind == 7) outCol = SoftSmoke(vUv.xy, intensity, age, seed, style);
    else if (kind == 8) outCol = ImpactBurst(vUv.xy, intensity, param, age, seed, style);
    else if (kind == 9) outCol = VaporTrail(vUv.xy, intensity, param, age, seed, style);
    else                outCol = ImpactDebris(vUv.xy, intensity, age, seed, style);

    //弹头和曳光使用预乘透明度，余光消散时颜色和覆盖率同步降低。
    if (kind == 0 || kind == 2 || kind == 4 || kind == 5) outCol *= 1.0 - age;
    if (outCol.a <= 0.002 && max(outCol.r, max(outCol.g, outCol.b)) <= 0.002) discard;
    result = outCol;
}
