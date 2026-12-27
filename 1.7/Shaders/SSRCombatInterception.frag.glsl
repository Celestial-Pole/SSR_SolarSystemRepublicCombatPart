#version 450
#include "SSRCombatTracer.glsl"
layout(set=2,binding=1) uniform sampler2D _MainTex;
layout(set=2,binding=2) uniform sampler2D _GrabSSRCombatRailScene;
layout(location=0) in vec4 vUv;
layout(location=1) in vec4 vData;
layout(location=0) out vec4 result;

//沿地面向外扩散的薄尘和短促反光。
vec4 Dust(vec2 p, float t, float seed)
{
    float angle = atan(p.y, p.x);
    float r = length(p) + .026*sin(7.*angle + seed*13.) + .015*sin(13.*angle + t*3.);
    float front = .14 + .56*(1.-exp(-5.*t));
    float distance = (r-front)/(.10+.17*t);
    float cloud = exp(-distance*distance) * smoothstep(0., .11, t) * (1.-smoothstep(.13,.85,t));
    float alpha = cloud * (.32+.07*sin(19.*angle+seed*21.)) * (1.-smoothstep(.8,1.,r));
    float light = exp(-5.*dot(p,p)) * (.52*exp(-31.*t) + .23*exp(-5.*t));
    return vec4(vec3(.83,.69,.53)*alpha + vec3(1.,.62,.23)*light, alpha) * vUv.z;
}

//图集已预乘，但引擎会向透明像素扩散邻色。逐帧约束颜色后再插值，保留薄烟的亮度。
vec4 Frame(float index, vec2 uv, float lod)
{
    vec2 tile = vec2(mod(index,8.),floor(index/8.));
    vec2 coord = (tile + clamp(uv,.04,.96)) / 8.;
    vec4 texel = textureLod(_MainTex,coord*_MainTex_ST.zw + _MainTex_ST.xy,lod);
    return vec4(min(texel.rgb,texel.aaa),texel.a);
}

//拦截轴为局部横轴，火团翻卷和冲击前沿共用同一爆点。
vec4 Intercept(vec2 uv, float age)
{
    float frame = 63.*pow(age,2./3.);
    float index = floor(frame);
    //每帧 256 像素，最远只采到 16 像素的层级，避免缩远后混入相邻帧。
    float lod = clamp(log2(256.*max(length(dFdx(uv)),length(dFdy(uv)))),0.,4.);
    vec4 fire = mix(Frame(index,uv,lod),Frame(min(index+1.,63.),uv,lod),fract(frame));
    vec2 p = uv*2.-1.;
    float t = age*2.3;
    if (t > .55) return fire;

    float r = length(p);
    vec2 outward = vec2(dFdx(r),dFdy(r));
    float section = (r-.06-2.7*t)/(.04+.10*t);
    float wave = exp(-section*section)*smoothstep(.0,.025,t)*(1.-smoothstep(.07,.32,t));
    vec4 air = vec4(0.);
    if (wave > .003)
    {
        vec2 pixel = 1./vec2(textureSize(_GrabSSRCombatRailScene,0));
        vec2 screen = gl_FragCoord.xy*pixel;
        vec2 offset = outward/max(length(outward),.00001)*pixel*section*wave*13.;
        vec3 scene = textureLod(_GrabSSRCombatRailScene,clamp(screen+offset,pixel,1.-pixel),0.).rgb;
        air = vec4(scene+.035,1.)*wave;
    }

    float x = (p.x+.6*p.y*p.y)*14.;
    float arc = exp(-x*x-18.*p.y*p.y)*exp(-30.*t);
    float light = exp(-r*r*7.) * (.56*exp(-21.*t)+.16*exp(-7.*t));
    vec4 color = fire + air*(1.-fire.a);
    color.rgb += vec3(1.,.83,.56)*arc*2.35 + vec3(1.,.48,.12)*light;
    return color;
}

//火星沿飞行方向拉长，熄灭前由亮黄转为橘红。
vec4 Spark(vec2 p, float age)
{
    float heat = max(0.,1.-dot(p,p)) * (1.-age) * vUv.z;
    return vec4(mix(vec3(1.,.32,.05),vec3(1.,.95,.64),1.-age)*heat*2.,0.);
}

//尾焰贴住实际喷口，从白热焰芯过渡到橙色尖端。
vec4 Exhaust(vec2 uv)
{
    float t = uv.y;
    float x = (uv.x*2.-1.) / (.16+.84*t);
    float glow = exp(-3.*x*x)*smoothstep(0.,.65,t);
    float core = exp(-17.*x*x)*smoothstep(.26,.92,t);
    vec3 light = vec3(1.,.33,.055)*glow+vec3(1.,.90,.60)*core*1.65;
    return vec4(light*vUv.z,0.);
}

//烟迹两端按实际宽度羽化，使连续转弯处平滑衔接。
vec4 Wake(vec2 p)
{
    float y = max(0.,abs(p.y)*(1.+vUv.w)-vUv.w);
    float d = p.x*p.x + y*y;
    float alpha = (1.-smoothstep(.02,1.,d))*vUv.z;
    vec3 tint = mix(vec3(1.,.84,.63),vec3(.73,.76,.78),smoothstep(0.,.22,vData.y));
    return vec4(tint*alpha,alpha);
}

void main()
{
    vec2 p = vUv.xy*2.-1.;
    if (vData.x < 1.5)
    {
        result = vData.x < .5 ? Dust(p,vData.y,vData.z) : Intercept(vUv.yx,vData.y);
        result *= 1.-smoothstep(.88,1.,max(abs(p.x),abs(p.y)));
    }
    else if (vData.x < 2.5) result = Spark(p,vData.y);
    else if (vData.x < 3.5) result = Exhaust(vUv.xy);
    else result = Wake(p);
}
