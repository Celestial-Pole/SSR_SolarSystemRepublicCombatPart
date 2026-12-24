//同一幅灰阶涂装分别保留漆面、机尾金属、烟熏玻璃的反射。法线不参与描线。
vec3 CleanPaint(vec3 fine, vec3 coarse)
{
    const vec3 weights = vec3(.2126, .7152, .0722);
    float detail = abs(dot(fine - coarse, weights));
    float keep = .22 + .78 * smoothstep(.020, .081, detail);
    vec3 paint = mix(coarse, fine, keep);

    float value = dot(paint, weights);
    float warmth = min(paint.r, paint.g) - paint.b;
    float spread = max(paint.r, paint.g) - paint.b;
    float dust = smoothstep(.005, .048, warmth) * (1. - smoothstep(.12, .26, spread));
    vec3 neutral = vec3(value, value, value);
    paint = mix(paint, neutral, .85 * dust);

    float mid = smoothstep(.065, .375, value) * (1. - smoothstep(.55, .96, value));
    vec3 lift = vec3(.140, .151, .165);
    float blue = smoothstep(.018, .095, paint.b - paint.r);
    float target = .516 - .065 * blue;
    float quiet = 1. - smoothstep(.019, .079, detail);
    float clean = (target - value) * .46 * quiet;
    return paint + mid * (lift + clean);
}

vec3 ShadeArmor(vec3 paint, vec3 normal, vec3 light, vec3 up)
{
    float key = dot(normal, light);
    float day = smoothstep(.30, .35, key);
    float sky = clamp(.5 + .5 * dot(normal, up), 0., 1.);
    vec3 cool = vec3(.497, .561, .664) + .076 * sky;
    vec3 warm = vec3(1.042, 1.035, 1.022);
    vec3 ramp = mix(cool, warm, day);
    float crest = smoothstep(.814, .858, key);
    return paint * (ramp + crest * vec3(.111, .103, .096));
}

float GetAxialLight(vec3 normal, vec3 light, vec3 axis)
{
    vec3 transverse = light - axis * dot(light, axis);
    vec3 radial = normal - axis * dot(normal, axis);
    float scale = max(.0001, dot(radial, radial) * dot(transverse, transverse));
    return clamp(dot(radial, transverse) / sqrt(scale), 0., 1.);
}

vec3 ShadeCanopy(vec3 normal, vec3 view, vec3 light, vec3 axis)
{
    float cosine = clamp(dot(normal, view), 0., 1.);
    vec3 halfVector = normalize(light * .74 + view);
    float axial = GetAxialLight(normal, halfVector, axis);
    float sky = smoothstep(.66, .72, axial);
    float edge = 1. - smoothstep(.14, .32, cosine);
    float strip = .27 * smoothstep(.951, .962, axial) + .73 * smoothstep(.989, .995, axial);
    float facing = smoothstep(.1, .36, cosine);
    vec3 smoked = mix(vec3(.05, .08, .125), vec3(.139, .225, .309), sky);
    return smoked + edge * vec3(.16, .22, .26) + strip * facing * vec3(.59, .655, .691);
}

vec3 ShadeTitanium(vec3 base, vec3 normal, vec3 view, vec3 light, vec3 axis)
{
    vec3 halfVector = normalize(light * .65 + view);
    float axial = GetAxialLight(normal, halfVector, axis);
    float band = .42 * smoothstep(.77, .81, axial) + .58 * smoothstep(.967, .984, axial);
    float sheen = band * (1. - .78 * abs(dot(normal, axis)));
    float edge = 1. - smoothstep(.12, .24, dot(normal, view));
    vec3 steel = base * vec3(.76, .79, .85) + vec3(.059, .076, .09) * edge;
    return steel + (base * .19 + vec3(.106, .133, .16)) * sheen;
}

float GetBreakInk(float gap, float pixel)
{
    float close = 1. - smoothstep(.017, .053, pixel);
    float deep = smoothstep(.064, .135, gap);
    float fold = smoothstep(.011, .036, gap);
    float fade = 1. - smoothstep(.052, .12, pixel);
    return max(.90 * deep, .71 * close * fold) * fade;
}

vec3 ShadeEagle(vec3 pigment, float coating, vec3 normal, vec3 view, vec3 light, vec3 up, vec3 axis)
{
    vec3 paint = ShadeArmor(pigment, normal, light, up);
    if (coating > 207.0 / 255.0)
    {
        paint = ShadeCanopy(normal, view, light, axis);
    }
    else if (coating > .12)
    {
        float metal = smoothstep(.12, .36, coating);
        vec3 alloy = ShadeTitanium(paint, normal, view, light, axis);
        paint = mix(paint, alloy, metal);
    }
    return paint;
}
