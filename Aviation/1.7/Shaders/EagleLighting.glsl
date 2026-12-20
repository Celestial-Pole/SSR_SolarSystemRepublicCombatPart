//同一幅灰阶涂装分别保留漆面、机尾金属、烟熏玻璃的反射。法线不参与描线。
vec3 ShadeArmor(vec3 paint, vec3 normal, vec3 light, vec3 up)
{
    float h = dot(normal, light) * .5 + .5;
    h *= h;
    float middle = smoothstep(.04, .42, h);
    float sunlight = smoothstep(.54, .96, h);
    vec3 ramp = mix(vec3(.55, .60, .68), vec3(1., 1., 1.), middle);
    ramp += sunlight * vec3(.125, .107, .084);
    float sky = .5 + .5 * dot(normal, up);
    vec3 ambient = mix(vec3(.49, .57, .69), vec3(1.04, 1.02, .99), sky);
    return paint * mix(ramp, ambient, .26);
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
    float grazing = 1. - cosine;
    float fresnel = grazing * grazing * grazing;
    vec3 halfVector = normalize(light * .74 + view);
    float axial = GetAxialLight(normal, halfVector, axis);
    float strip = smoothstep(.943, .984, axial) * .33 + smoothstep(.992, .9998, axial) * .67;
    float facing = smoothstep(.22, .75, cosine);
    vec3 smoked = vec3(.064, .087, .122);
    smoked += vec3(.087, .108, .123) * smoothstep(.43, .98, axial);
    return smoked + vec3(.205, .295, .358) * fresnel + vec3(.30, .35, .42) * strip * facing;
}

vec3 ShadeTitanium(vec3 base, vec3 normal, vec3 view, vec3 light, vec3 axis)
{
    vec3 halfVector = normalize(light * .65 + view);
    float axial = GetAxialLight(normal, halfVector, axis);
    float gloss = pow(axial, 4.) * (1. - .65 * abs(dot(normal, axis)));
    float sheen = .58 * smoothstep(.10, .70, gloss) + .42 * smoothstep(.76, .99, gloss);
    float edge = smoothstep(.55, .83, 1. - clamp(dot(normal, view), 0., 1.));
    vec3 steel = base * vec3(.85, .89, .95) + vec3(.065, .087, .105) * edge;
    return steel + (base * .28 + vec3(.105, .124, .147)) * sheen;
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
