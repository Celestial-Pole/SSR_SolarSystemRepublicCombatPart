#version 450
layout(set=2,binding=0,std140) uniform MaterialUniforms { vec4 _ViewCrop; } m;
layout(set=2,binding=1) uniform sampler2D _MainTex;
layout(location=0) out vec4 result;

vec4 readPoint(ivec2 p)
{
    ivec2 extent = textureSize(_MainTex, 0);
    return texelFetch(_MainTex, clamp(p,ivec2(0),extent-ivec2(1)),0);
}
float distanceToEye(vec4 data)
{
    return exp2(dot(data.ba, vec2(65280.,255.)) / 5461.) - 1.;
}
const vec2 directions[8] = vec2[8](
    vec2(1.,0.), vec2(-1.,0.), vec2(0.,1.), vec2(0.,-1.),
    vec2(.707,.707), vec2(-.707,.707), vec2(.707,-.707), vec2(-.707,-.707));

void main()
{
    ivec2 p = ivec2(gl_FragCoord.xy);
    vec4 encoded = readPoint(p);
    //球面视角只剩十几像素，用深度覆盖率勾一圈外缘，不把细节挤成黑斑。
    if (m._ViewCrop.z > 0.)
    {
        if (encoded.b + encoded.a > 0.) discard;
        float exterior = 0.;
        for (int i = 0; i < 8; i++)
        {
            ivec2 shift = ivec2(roundEven(directions[i]));
            vec4 tap = readPoint(p + shift);
            if (tap.a + tap.b > 0.) exterior = max(exterior,i < 4 ? 1. : .54);
        }
        if (exterior == 0.) discard;
        result = vec4(0.,0.,0.,exterior);
        return;
    }
    float depth = distanceToEye(encoded);
    vec2 size = vec2(textureSize(_MainTex,0));
    float focal = size.y * .973;
    if (depth < .01)
    {
        float edge = 0.;
        for (int k = 0; k < 8; k++)
        {
            vec2 axis = directions[k];
            for (int j = 1; j <= 4; j++)
            {
                ivec2 delta = ivec2(roundEven(axis * float(j)));
                float other = distanceToEye(readPoint(p + delta));
                if (other < .01) continue;
                float otherDensity = focal / other;
                float farFade = smoothstep(5.5, 16., otherDensity);
                float width = clamp(.046 * otherDensity, .68 * farFade, 3.45);
                float hit = clamp(width - length(vec2(delta)) + 1., 0., 1.) * farFade;
                edge = max(edge,hit);
                break;
            }
            if (edge > .999) break;
        }
        if (edge < .001) discard;
        result = vec4(0.,0.,0.,edge);
        return;
    }

    vec2 ray = (gl_FragCoord.xy - .5 * size) * vec2(1.,-1.) / focal;
    vec2 n = encoded.rg * 2. - 1.;
    //解开 FlightDepth 的八面体折叠，保留切平面朝向。
    vec3 normal = vec3(n, 1. - abs(n.x) - abs(n.y));
    vec2 side = step(0., n) * 2. - 1.;
    normal.xy -= side * max(0., -normal.z);
    normal = normalize(normal);

    float separation = 0.;
    float occlusion = 0.;
    float span = clamp(.032 * focal / depth, 1., 2.35);
    //只求同一像素的切平面高度，不取相邻法线之差。
    for (int k = 0; k < 8; k++)
    {
        ivec2 stepPx = ivec2(roundEven(directions[k]*span));
        float neighbor = distanceToEye(readPoint(p + stepPx));
        if (neighbor > .01 && neighbor < depth)
        {
            float deltaZ = depth - neighbor;
            vec2 offset = vec2(stepPx) * vec2(1.,-1.) / focal;
            vec3 delta = vec3(offset * neighbor - ray * deltaZ, deltaZ);
            float projected = dot(normal, delta) / max(.32,normal.z);
            float gap = min(deltaZ, projected);
            separation = max(separation,gap);
        }
        float radius = .26;
        float scale = k < 4 ? .49 : .80;
        ivec2 offsetPx = ivec2(roundEven(directions[k] * clamp(scale * radius * focal / depth,1.,26.)));
        float other = distanceToEye(readPoint(p + offsetPx));
        if (other < .01) continue;
        vec2 offset = vec2(offsetPx) * vec2(1.,-1.) / focal;
        vec3 delta = vec3(offset * other - ray * (depth - other), depth - other);
        float length3 = length(delta);
        float lift = (dot(normal,delta)-.0039)/max(.0001,length3);
        occlusion += smoothstep(.06,.5,lift) * (1.-smoothstep(radius*.2,radius,length3));
    }
    float density = focal / depth;
    float close = smoothstep(22., 58., density);
    float fade = smoothstep(12., 32., density);
    float deep = .86 * smoothstep(.077, .155, separation);
    float fold = .60 * smoothstep(.020, .055, separation);
    float pulse = max(deep, close * fold) * fade;
    float alpha = max(pulse, min(.39, occlusion * .125) * fade);
    result = vec4(.021,.026,.033,alpha);
}
