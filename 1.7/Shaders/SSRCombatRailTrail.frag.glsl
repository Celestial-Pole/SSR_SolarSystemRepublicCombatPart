#version 450
#include "SSRCombatRail.glsl"
#define saturate(x) clamp(x,0.,1.)
#define rcp(x) (1.0/(x))
layout(location=0) in vec2 uv;
layout(location=1) in vec2 data;
layout(location=2) in vec4 centerClip;
layout(location=0) out vec4 result;
struct Varyings { vec2 uv; float kind; float phase; };
float Noise(vec2 p)
{
    vec2 c = floor(p), t = fract(p);
    t = t*t*(3-2*t);
    vec4 n = fract(sin(vec4(dot(c,vec2(127.1,311.7)), dot(c+vec2(1,0),vec2(127.1,311.7)),
        dot(c+vec2(0,1),vec2(127.1,311.7)),dot(c+1,vec2(127.1,311.7))))*43758.5453);
    return mix(mix(n.x,n.y,t.x),mix(n.z,n.w,t.x),t.y);
}

//叠加大块翻卷与细小絮状纹理，噪声随游戏时间缓慢流动。
float Cloud(vec2 p)
{
    return Noise(p)*.57 + Noise(p*2.03+13.7)*.29 + Noise(p*4.17-7.3)*.14;
}

//每团烟具有球形明暗和絮状边缘，相互遮叠后组成厚实的三维烟环。
vec4 SmokePuff(vec2 uv, float phase)
{
    float age = saturate(_MuzzleAge/_RingLife);
    vec2 p = uv*2-1;
    float sine = sin(phase), cosine = cos(phase);
    vec2 q = vec2(p.x*cosine-p.y*sine,p.x*sine+p.y*cosine);
    vec2 flow = vec2(_MuzzleAge*.6,-_MuzzleAge*.45);
    float cloud = Cloud(q*2.8+phase+flow);
    float detail = Cloud(q*6.4-phase-flow);
    float radius = length(p)+(.5-cloud)*.22;
    float sphere = sqrt(saturate(1-radius*radius));
    float edge = 1-smoothstep(.68,1,radius);
    float breakup = mix(1,smoothstep(.2,.65,cloud),smoothstep(.35,1,age));
    float density = sphere*(.5+detail*.9)*breakup;
    float fade = 1-smoothstep(.12,1,age);
    float alpha = (1-exp(-density*2.8))*edge*fade*.73;
    vec3 normal = normalize(vec3(p,max(.08,sphere)));
    float shade = saturate(.16+dot(normal,vec3(-.35,.65,.675))*.65+detail*.25);
    vec3 color = mix(vec3(.46,.50,.56),vec3(.99,.995,1),shade);
    color += vec3(.02,.10,.22)*exp(-_MuzzleAge*14)*sphere;
    return vec4(color,saturate(alpha));
}

//白热亮芯与饱和蓝光直接叠加，夜间仍明亮，光晕不会遮暗炮口。
vec4 MuzzleFlash(vec2 uv, float kind)
{
    vec2 p = uv*2-1;
    float pulse = 1-smoothstep(.045,_FlashLife,_MuzzleAge);
    float edge = 1-smoothstep(.82,1,length(p));
    vec3 emission;
    if (kind > 2.5)
    {
        float width = mix(.52,.12,saturate((p.y+.35)/1.35));
        float beam = exp(-p.x*p.x/(width*width)*3.5);
        beam *= smoothstep(-.65,-.3,p.y)*(1-smoothstep(.15,1,p.y));
        float core = exp(-p.x*p.x*100-(p.y+.15)*(p.y+.15)*24);
        emission = vec3(.08,.85,2.6)*beam + vec3(2.4,2.7,3.1)*core;
    }
    else
    {
        float r2 = dot(p,p);
        float halo = exp(-r2*4.6);
        float core = exp(-r2*42);
        float rays = exp(-p.x*p.x*140-p.y*p.y*7)
            + exp(-p.y*p.y*140-p.x*p.x*7);
        emission = vec3(.04,.42,1.8)*halo + vec3(.1,.55,1.2)*rays*.55
            + vec3(2.4,2.7,3.2)*core;
    }
    //预乘混合下零透明度只累加发光，不依赖场景光照。
    return vec4(emission*pulse*edge,0);
}

//整条尾迹共用消散进度，横向云团持续翻卷，随后整体扩散破散。
vec4 SmokeTrail(vec2 uv)
{
    float x = uv.x*2-1;
    float along = uv.y/_SmokeScale;
    vec2 p = vec2(along,x*1.8);
    vec2 flow = vec2(-_Clock*.26,_Clock*.19);
    float cloud = Cloud(p*.72+_Seed+flow);
    float detail = Cloud(p*vec2(1.1,1.5)-_Seed-flow*.7);
    float roll = (Noise(vec2(along*.58+_Seed,_Clock*.48))-.5)*.3;
    float envelope = mix(.48,.9,cloud);
    //按实际弹道长度收窄两端；缩远时仍给末端留出像素过渡。
    float cap = TrailEndCoverage(uv.y, max(_SmokeScale, 2.*fwidth(uv.y)));
    float capX = x * inversesqrt(max(cap, 1e-6));
    float radial = (capX+roll)/envelope;
    float density = exp(-radial*radial*2)*(1-smoothstep(.72,1,abs(capX)))*cap;
    density *= .28+.72*smoothstep(.13,.77,detail);
    float breakup = smoothstep(_Dissolve*.95-.14,_Dissolve*.95+.15,cloud*.55+detail*.45);
    float alpha = density*mix(1,breakup,smoothstep(.15,1.,_Dissolve))*pow(1-_Dissolve,1.1);
    float shade = saturate(.32+detail*.68-x*.1);
    vec3 color = mix(vec3(.74,.77,.8),vec3(.99,.995,1),shade);
    return vec4(color,saturate(alpha));
}

//烟雾使用预乘透明，蓝光通过同一混合状态叠加到炮口。
vec4 shade(Varyings v)
{
    float alpha;
    vec3 color = vec3(1);
    if (v.kind > 1.5)
    {
        return MuzzleFlash(v.uv,v.kind);
    }
    else if (v.kind > .5)
    {
        vec4 smoke = SmokePuff(v.uv,v.phase);
        color = smoke.rgb;
        alpha = smoke.a;
    }
    else
    {
        vec4 smoke = SmokeTrail(v.uv);
        color = smoke.rgb;
        alpha = smoke.a;
    }
    alpha = saturate(alpha);
    return vec4(color*alpha,alpha);
}

void main() { result=shade(Varyings(uv,data.x,data.y)); }
