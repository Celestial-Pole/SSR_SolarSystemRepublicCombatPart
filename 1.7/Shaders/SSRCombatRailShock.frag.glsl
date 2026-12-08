#version 450
#include "SSRCombatRail.glsl"
#define saturate(x) clamp(x,0.,1.)
#define rcp(x) (1.0/(x))
layout(location=0) in vec2 uv;
layout(location=1) in vec2 data;
layout(location=2) in vec4 centerClip;
layout(location=0) out vec4 result;
layout(set=2,binding=1) uniform sampler2D _GrabSSRCombatRailScene;
struct Varyings { vec2 uv; float kind; };
float Noise(vec2 p)
{
    vec2 cell = floor(p), blend = fract(p);
    blend = blend*blend*(3-2*blend);
    vec4 n = fract(sin(vec4(dot(cell,vec2(127.1,311.7)),dot(cell+vec2(1,0),vec2(127.1,311.7)),
        dot(cell+vec2(0,1),vec2(127.1,311.7)),dot(cell+1,vec2(127.1,311.7))))*43758.5453);
    return mix(mix(n.x,n.y,blend.x),mix(n.z,n.w,blend.x),blend.y);
}

//炮弹经过后向两侧撑开一次，短暂的余热沿原位消散。
vec4 TrailAir(Varyings v)
{
    float x = v.uv.x*2-1;
    float along = v.uv.y/_SmokeScale;
    vec2 screen = gl_FragCoord.xy/vec2(textureSize(_GrabSSRCombatRailScene,0));
    //通过屏幕导数计算轨迹横向，任意朝向、缩放和俯仰下都沿正确方向折射。
    vec2 gradient = vec2(dFdx(x),dFdy(x));
    vec2 normalUV = dFdx(screen)*gradient.x+dFdy(screen)*gradient.y;
    vec2 normalPixels = normalUV*vec2(textureSize(_GrabSSRCombatRailScene,0));
    vec2 across = normalPixels*inversesqrt(max(dot(normalPixels,normalPixels),1e-12));
    vec2 tangent = vec2(-across.y,across.x);
    float halfWidth = rcp(max(length(gradient),.0001));
    //以气浪在屏幕上的半宽确定收束长度，宽气浪转向弹尾时也有圆滑的末端。
    float alongPerPixel = length(vec2(dFdx(v.uv.y),dFdy(v.uv.y)));
    float ends = TrailEndCoverage(v.uv.y, max(_SmokeScale, halfWidth*alongPerPixel));
    float age = max(0,_Clock-v.uv.y*_SecondsPerTile);
    float cloud = Noise(vec2(x*2.3+_Seed,along*.85));
    float fine = Noise(vec2(x*4.8-_Seed,along*2.2));
    float grain = Noise(vec2(x*12.7+_Seed*1.7,along*5.8));
    float opening = 1-exp(-age*45);
    //撑开后短暂停留，再单向回落，让高速射击的瞬间也能看清。
    float kick = opening*exp(-max(0,age-.14)*3.8);
    float heat = opening*exp(-age*2.5)*.1;
    float edge = abs(x)*inversesqrt(max(ends,1e-6));
    float front = .18+.3*(1-exp(-age*10));
    //大尺度起伏、中尺度絮状边界和细碎蚀边共同决定轮廓与羽化宽度。
    float boundary = (cloud-.5)*.22+(fine-.5)*.1;
    float halfBand = .105+cloud*.04;
    float feather = .07+fine*.1;
    float contour = abs(edge-front-boundary)-halfBand+(grain-.5)*.055;
    float envelope = 1-smoothstep(-feather,feather,contour);
    float fade = (1-smoothstep(_AirLife*.5,_AirLife,age))*saturate(1-_Dissolve);
    float alpha = envelope*ends*fade*opening*.9;
    if ((alpha-.001) < 0.) discard;
    //两侧位移始终朝外，脉冲结束后只单向松弛，不反复折返。
    float stretch = sign(x)*(kick*(.8+cloud*.25)+heat*(.5+cloud));
    float shear = (fine-.5)*heat*.35;
    //折射位移随可见宽度缩放，并限制远近缩放时的强度。
    float strength = clamp(halfWidth*.22,8.,26.)*fade*ends;
    vec2 pixel = rcp(vec2(textureSize(_GrabSSRCombatRailScene,0)));
    vec2 offset = (-across*stretch+tangent*shear)*strength*pixel;
    vec2 border = pixel*.5;
    vec2 refracted = clamp(screen+offset,border,1-border);
    //只在噪声羽化区域柔化背景，模糊方向和半径随空间噪声变化。
    float softness = 4*envelope*(1-envelope)*(.65+grain*1.25);
    vec2 blur = (across*(.5+grain)+tangent*(fine-.5)*.7)*softness*pixel;
    vec3 background = texture(_GrabSSRCombatRailScene,refracted).rgb*.5;
    background += texture(_GrabSSRCombatRailScene,clamp(refracted+blur,border,1-border)).rgb*.25;
    background += texture(_GrabSSRCombatRailScene,clamp(refracted-blur,border,1-border)).rgb*.25;
    return vec4(background*alpha,alpha);
}

//压缩和稀疏区沿冲击前沿向两侧折射，让地面产生短促的空气震荡。
vec4 shade(Varyings v)
{
    if (v.kind > .5) return TrailAir(v);
    float age = saturate(_MuzzleAge/_ShockLife);
    float fade = (1-smoothstep(.12,1,age))*smoothstep(0,.025,_MuzzleAge);
    vec2 p = v.uv*2-1;
    float radius = length(p);
    float angle = atan(p.y,p.x);
    float rim = .76+.014*sin(angle*9+_Seed+age*4)+.009*sin(angle*15-_Seed);
    float section = (radius-rim)/(.09+age*.04);
    float band = exp(-section*section*1.4);
    float alpha = band*fade*.9;
    if ((alpha-.001) < 0.) discard;
    vec2 screen = gl_FragCoord.xy/vec2(textureSize(_GrabSSRCombatRailScene,0));
    vec2 center = (centerClip.xy/centerClip.w*.5+.5);
    vec2 pixels = (screen-center)*vec2(textureSize(_GrabSSRCombatRailScene,0));
    float dist = length(pixels);
    vec2 direction = pixels/max(dist,1.);
    float strength = min(dist/max(radius,.05)*.11,30.);
    float pulse = -section*exp(-section*section*.9)*1.6*fade;
    vec2 pixel = rcp(vec2(textureSize(_GrabSSRCombatRailScene,0)));
    vec2 offset = direction*pixel*strength*pulse;
    vec2 border = pixel*.5;
    vec3 background = texture(_GrabSSRCombatRailScene,clamp(screen+offset,border,1-border)).rgb;
    return vec4((background+vec3(.025,.035,.05))*alpha,alpha);
}

void main() { result=shade(Varyings(uv,data.x)); }
