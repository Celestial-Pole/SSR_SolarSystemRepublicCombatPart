#version 450
#include "SSRCombatMask.glsl"
layout(location=0) in vec2 mapPoint;
layout(location=1) flat in vec3 identityLod;
layout(location=0) out vec4 result;
layout(set=2,binding=0,std140) uniform MaterialUniforms { float _Width; } m;
layout(std430, set=2, binding=2) readonly buffer _OutlineData { vec4 rows[]; };
layout(set=2,binding=1) uniform sampler2D _GrabSSRCombatGeometry;

//只插值编号匹配后的覆盖率，避免两个相邻编号在缩放时混成第三座塔。
float getCoverage(ivec2 p)
{
    uvec4 hit = maskAt(_GrabSSRCombatGeometry, p);
    return groupOf(hit) == uint(identityLod.x) ? 1. : 0.;
}

float sampleCoverage(vec2 p)
{
    vec2 origin = floor(p);
    ivec2 i = ivec2(origin);
    vec2 f = fract(p);
    ivec2 right = ivec2(1, 0);
    ivec2 down = ivec2(0, 1);

    float topLeft = getCoverage(i);
    float topRight = getCoverage(i + right);
    float bottomLeft = getCoverage(i + down);
    float bottomRight = getCoverage(i + right + down);
    float top = mix(topLeft, topRight, f.x);
    float bottom = mix(bottomLeft, bottomRight, f.x);
    return mix(top, bottom, f.y);
}

void main()
{
    vec2 dx = dFdx(mapPoint);
    vec2 dy = dFdy(mapPoint);
    vec2 pixelSize;
    pixelSize.x = length(dx);
    pixelSize.y = length(dy);
    vec2 minimumSize = vec2(1e-6);
    vec2 width = m._Width / max(pixelSize, minimumSize);
    if (identityLod.z > 0.)
    {
        vec2 limit = vec2(identityLod.z);
        width = min(width, limit);
    }

    vec2 p = gl_FragCoord.xy - .5;
    ivec2 pixel = ivec2(gl_FragCoord.xy);
    if (getCoverage(pixel) > .5) discard;

    int directions = 4;
    if (identityLod.y < 2.) directions = 8;
    else if (identityLod.y < 3.) directions = 6;

    float edge = 0.;
    for (int i = 0; i < directions; i++)
    {
        float angle = float(i) * 6.28318531 / float(directions);
        vec2 direction;
        direction.x = cos(angle);
        direction.y = sin(angle);
        float coverage = sampleCoverage(p + direction * width);
        edge = max(edge, coverage);
    }

    if (edge < .001) discard;
    result = vec4(0, 0, 0, edge);
}
