layout(set=2,binding=0,std140) uniform MaterialUniforms
{
    vec4 _ShockCenter;
    float _MuzzleAge;
    float _ShockLife;
    float _Seed;
    float _Dissolve;
    float _Clock;
    float _SmokeScale;
    float _TrailLength;
    float _SecondsPerTile;
    float _AirLife;
    float _RingLife;
    float _FlashLife;
    float _RailPass;
    float _RailRise;
};

//把烟带两端收成椭圆，短弹道的中段仍保留完整宽度。
float TrailEndCoverage(float along, float capLength)
{
    float endDistance = min(along, _TrailLength - along);
    float lengthAtEnd = min(capLength, _TrailLength * .4);
    float t = clamp(endDistance / max(lengthAtEnd, .0001), 0., 1.);
    return t * (2. - t);
}
