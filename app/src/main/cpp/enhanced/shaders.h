// OpenGL ES 3.0 shaders of the Enhanced mode.
//
// Translated from superdream's Metal shaders (https://github.com/achimala/superdream) and changed:
// one light, no arenas, procedural paint instead of cached tables, and a wind map made on the CPU.
//   Meadow.metal, NatureSurface.metal, MeadowNoise.h   MIT, Copyright 2026 Anshu Chimala
//   Field.metal, Grove.metal, GroveLook.h, MapWater.metal, Wind.h
//                      PolyForm Noncommercial 1.0.0, Copyright 2026 Anshu Chimala and the
//                      superdream enhancement contributors
// See NOTICE.md.
#pragma once

namespace e3d {

inline const char* kFieldVS = R"GLSL(#version 300 es
precision highp float;
precision highp int;
precision highp sampler2D;
precision highp sampler2DShadow;
precision highp sampler2DArray;
layout(std140) uniform Frame {
    mat4 uClip, uSun;      // view, and the sun's view for shadows
    vec4 uPlayer;          // x z, time, aspect
    vec4 uEye;
    vec4 uContacts[4];     // x z, 1/radius^2, strength. The last one is whoever the player talks to
    vec4 uAir;             // where this map lies in the plane of the wind, time, clouds
    vec4 uWindow;          // 1/size of the wind map
    vec4 uTracks[8];       // grass that was walked through: x z, strength, radius
};
uniform sampler2DShadow uShadow;
uniform sampler2D uWind;
#define saturate(x) clamp(x, 0.0, 1.0)
// The built-in leaves falling ramps undefined.
float ramp01(float a, float b, float x) { float t = clamp((x-a)/(b-a), 0.0, 1.0); return t*t*(3.0-2.0*t); }
#define smoothstep(a, b, x) ramp01(a, b, x)
const vec2 windWay = vec2(0.885, -0.465);
struct Lean { vec2 low, late, crown; float trod; };
Lean windAt(vec2 w) {
    vec4 a = textureLod(uWind, (w+uAir.xy)*uWindow.x, 0.0)*uWindow.y;
    return Lean(a.xy, a.xy*0.9, a.zw, 0.0);
}
float windLattice(ivec2 c, int k) {
    uint h = uint(c.x)*73856093u ^ uint(c.y)*19349663u ^ uint(k)*83492791u;
    h ^= h>>15u; h *= 0x2c1b3c6du; h ^= h>>12u; h *= 0x297a2d39u; h ^= h>>15u;
    return float(h>>8u)/16777216.0;
}
float windNoise(vec2 p, int k) {
    vec2 c = floor(p), u = p-c; u = u*u*(3.0-2.0*u); ivec2 i = ivec2(c);
    return mix(mix(windLattice(i,k),windLattice(i+ivec2(1,0),k),u.x),mix(windLattice(i+ivec2(0,1),k),windLattice(i+ivec2(1,1),k),u.x),u.y);
}
float windCloud(vec2 w) {
    if (uAir.w <= 0.0) return 1.0;
    vec2 q = w+uAir.xy-windWay*uAir.z*0.55;
    return 1.0-uAir.w*smoothstep(0.42,0.70,0.68*windNoise(q*0.115,61)+0.32*windNoise(q*0.29,62));
}
// Positions are in 1/768 of a tile, texture coordinates in 1/1024, colours square-root encoded.
layout(location=0) in vec3 aPos;
layout(location=1) in vec2 aUv;
layout(location=2) in vec4 aNormal;   // w: how far the vertex moves with the wind
layout(location=3) in vec4 aColor;    // w: leaves, foam, or how trodden sand is
layout(location=4) in float aBase;
layout(location=5) in vec3 bPos;
layout(location=6) in vec4 bNormal;
uniform vec4 uPose;     // x z, yaw, blend to the second pose
uniform vec4 uMotion;   // height, scale, idle, -
uniform ivec4 uKind;    // material, textured, person, casting a shadow
out vec3 vWorld;
centroid out vec3 vNormal;
centroid out vec3 vColor;
out vec2 vUv;
out float vTree;
void main() {
    vec3 p = aPos/768.0, n = aNormal.xyz-128.0;
    vec2 uv = aUv/1024.0;
    if (uKind.z > 0) {
        p = mix(p, bPos/768.0, uPose.w);
        n = mix(n, bNormal.xyz-128.0, uPose.w);
        if (uMotion.z > 0.0) {   // someone who stands looks around now and then
            float clock = uPlayer.z+float(uKind.z)*3.71;
            float idle = smoothstep(0.23,1.29,p.y)*uMotion.z;
            float glance = idle*0.21*sin(clock*1.57)*smoothstep(0.2,0.92,sin(clock*0.63));
            mat2 turn = mat2(cos(glance),-sin(glance),sin(glance),cos(glance));
            p.xz = turn*p.xz; n.xz = turn*n.xz;
            p.x += idle*0.029*sin(clock*1.26); p.y += idle*0.016*sin(clock*2.45);
        }
    }
    p *= uMotion.y;
    float c = cos(uPose.z), s = sin(uPose.z);
    mat2 turn = mat2(c,-s,s,c);
    p.xz = turn*p.xz+uPose.xy; n.xz = turn*n.xz;
    p.y += uMotion.x+(uKind.z > 0 ? 0.012 : 0.0);
    if (uKind.z == 0 && uKind.w == 0 && uKind.x == 6 && aNormal.w > 0.0 && all(lessThan(abs(p.xz-uPlayer.xy),vec2(11.0)))) {
        vec2 push = vec2(0.0); float pressure = 0.0;
        for (int i = 0; i < 8; i++) {
            vec4 t = uTracks[i]; vec2 v = p.xz-t.xy; float r = length(v);
            if (r >= t.w) continue;
            float strength = t.z*(1.0-smoothstep(0.046,t.w,r));
            push += v*(max(0.0,strength-pressure)/max(0.065,r)); pressure = max(pressure,strength);
        }
        float flex = aNormal.w/255.0, base = aBase/768.0+uMotion.x;
        p.xz += clamp(push,vec2(-1.0),vec2(1.0))*min(0.32,(p.y-base)*0.88)*flex;
        p.y = base+(p.y-base)*(1.0-0.68*saturate(pressure)*flex);
    }
    if (uKind.x == 45) {
        float phase = aNormal.w*0.024639942, t = uPlayer.z;
        float a = sin(1.15*t+phase)-sin(phase), b = sin(2.7*t+2.3*phase)-sin(2.3*phase);
        p += uv.x*vec3(a+0.32*b,-0.22*a,0.55*a-0.28*b);
    }
    vWorld = p;
    vNormal = normalize(n+vec3(0.0,0.0001,0.0));
    vec3 pigment = aColor.rgb/160.0;
    vColor = pigment*pigment;
    vUv = uv;
    vTree = aColor.w;
    gl_Position = (uKind.w > 0 ? uSun : uClip)*vec4(p,1.0);
}
)GLSL";

inline const char* kFieldFS = R"GLSL(#version 300 es
precision highp float;
precision highp int;
precision highp sampler2D;
precision highp sampler2DShadow;
precision highp sampler2DArray;
layout(std140) uniform Frame {
    mat4 uClip, uSun;      // view, and the sun's view for shadows
    vec4 uPlayer;          // x z, time, aspect
    vec4 uEye;
    vec4 uContacts[4];     // x z, 1/radius^2, strength. The last one is whoever the player talks to
    vec4 uAir;             // where this map lies in the plane of the wind, time, clouds
    vec4 uWindow;          // 1/size of the wind map
    vec4 uTracks[8];       // grass that was walked through: x z, strength, radius
};
uniform sampler2DShadow uShadow;
uniform sampler2D uWind;
#define saturate(x) clamp(x, 0.0, 1.0)
// The built-in leaves falling ramps undefined.
float ramp01(float a, float b, float x) { float t = clamp((x-a)/(b-a), 0.0, 1.0); return t*t*(3.0-2.0*t); }
#define smoothstep(a, b, x) ramp01(a, b, x)
const vec2 windWay = vec2(0.885, -0.465);
struct Lean { vec2 low, late, crown; float trod; };
Lean windAt(vec2 w) {
    vec4 a = textureLod(uWind, (w+uAir.xy)*uWindow.x, 0.0)*uWindow.y;
    return Lean(a.xy, a.xy*0.9, a.zw, 0.0);
}
float windLattice(ivec2 c, int k) {
    uint h = uint(c.x)*73856093u ^ uint(c.y)*19349663u ^ uint(k)*83492791u;
    h ^= h>>15u; h *= 0x2c1b3c6du; h ^= h>>12u; h *= 0x297a2d39u; h ^= h>>15u;
    return float(h>>8u)/16777216.0;
}
float windNoise(vec2 p, int k) {
    vec2 c = floor(p), u = p-c; u = u*u*(3.0-2.0*u); ivec2 i = ivec2(c);
    return mix(mix(windLattice(i,k),windLattice(i+ivec2(1,0),k),u.x),mix(windLattice(i+ivec2(0,1),k),windLattice(i+ivec2(1,1),k),u.x),u.y);
}
float windCloud(vec2 w) {
    if (uAir.w <= 0.0) return 1.0;
    vec2 q = w+uAir.xy-windWay*uAir.z*0.55;
    return 1.0-uAir.w*smoothstep(0.42,0.70,0.68*windNoise(q*0.115,61)+0.32*windNoise(q*0.29,62));
}
in vec3 vWorld;
centroid in vec3 vNormal;
centroid in vec3 vColor;
in vec2 vUv;
in float vTree;
layout(location=0) out vec4 oColor;
uniform sampler2D uPaint, uBake;
uniform ivec4 uKind;
uniform vec4 uPlace;   // town: x z of its first tile, 1, northern edge
uniform int uLook;     // 1 a planted map, 2 leaves of the town, 3 its mossy rocks
#define LOOK_GRASS vec3(0.0240,0.0880,0.0220),vec3(0.0580,0.1720,0.0280),vec3(0.1450,0.3050,0.0360),vec3(0.2900,0.4600,0.0480),vec3(0.4600,0.5950,0.0680),vec3(0.7000,0.7450,0.1400)
#define LOOK_TALL vec3(0.0060,0.0520,0.0420),vec3(0.0110,0.1050,0.0700),vec3(0.0200,0.1950,0.1120),vec3(0.0420,0.3050,0.1550),vec3(0.1250,0.4500,0.2000),vec3(0.3700,0.6700,0.2400)
#define LOOK_BARK vec3(0.0350,0.0240,0.0360),vec3(0.3600,0.2150,0.1300)
#define LOOK_COOL vec3(0.9200,1.0000,1.0500)
#define LOOK_WARM vec3(1.0500,1.0000,0.9000)
#define LOOK_BROAD0 0.2400
#define LOOK_BROAD1 0.0800
#define LOOK_BROAD2 0.1000
#define LOOK_BROAD3 0.2800
#define LOOK_BAND0 0.0300
#define LOOK_BAND1 0.1500
#define LOOK_ACCENT 0.6500
#define LOOK_PALE 0.3000
#define LOOK_CLOUD 0.4600
#define LOOK_FLECK 0.7500
#define LOOK_LEAF vec3(0.0072,0.0452,0.0156),vec3(0.0256,0.0992,0.0248),vec3(0.0729,0.1810,0.0343),vec3(0.1641,0.2807,0.0449),vec3(0.3148,0.4057,0.0675),vec3(0.5439,0.5555,0.1188)
#define LOOK_LEAVES vec3(0.0045,0.0511,0.0149),vec3(0.0104,0.0999,0.0224),vec3(0.0338,0.1685,0.0332),vec3(0.0872,0.2468,0.0384),vec3(0.2144,0.3629,0.0443),vec3(0.4956,0.5216,0.0826),  vec3(0.1634,0.0296,0.0890),vec3(0.3908,0.0597,0.1744),vec3(0.6915,0.1292,0.2796),vec3(0.9005,0.2642,0.3752),vec3(1.0272,0.4663,0.4544),vec3(1.0446,0.7044,0.5145),  vec3(0.0152,0.0361,0.0112),vec3(0.0347,0.0698,0.0151),vec3(0.0729,0.1172,0.0213),vec3(0.1360,0.1804,0.0310),vec3(0.2446,0.2707,0.0497),vec3(0.4507,0.4062,0.0980),  vec3(0.0038,0.0436,0.0203),vec3(0.0039,0.0888,0.0317),vec3(0.0155,0.1471,0.0419),vec3(0.0500,0.2223,0.0484),vec3(0.1477,0.3203,0.0537),vec3(0.3776,0.4540,0.0748),  vec3(0.0471,0.0345,0.0065),vec3(0.1010,0.0683,0.0070),vec3(0.1796,0.1205,0.0092),vec3(0.2784,0.1974,0.0152),vec3(0.4089,0.3165,0.0351),vec3(0.5740,0.4944,0.0995)
#define LOOK_BUSH vec3(0.0072,0.0452,0.0156),vec3(0.0256,0.0992,0.0248),vec3(0.0729,0.1810,0.0343),vec3(0.1641,0.2807,0.0449),vec3(0.3148,0.4057,0.0675),vec3(0.5439,0.5555,0.1188)
float softNoise(vec2 xy) {
    vec2 uv = floor(xy);
    vec4 x = uv.x + vec4(0.0,1.0,0.0,1.0);
    vec4 y = uv.y + vec4(0.0,0.0,1.0,1.0);
    vec4 salt = fract(x * 0.03773 + y * 0.1171);
    salt = fract((salt * 17.334 + 2.121) * salt * (salt + 17.61));
    vec2 f = fract(xy);
    f = f * f * (3.0 - 2.0 * f);
    vec2 row = mix(salt.xz, salt.yw, f.x);
    return mix(row.x, row.y, f.y);
}
float sunlight(vec3 p, vec3 n) {
    vec3 q = (uSun*vec4(p+n*0.022+vec3(0.0,0.012,0.0),1.0)).xyz*0.5+0.5;
    vec2 st = q.xy;
    if (any(lessThan(st,vec2(0.0))) || any(greaterThan(st,vec2(1.0)))) return 1.0;
    vec2 o = vec2(0.00074,0.00031);
    float s = texture(uShadow,vec3(st,q.z-0.0005))
            + texture(uShadow,vec3(st+o,q.z-0.0005))
            + texture(uShadow,vec3(st-o,q.z-0.0005))
            + texture(uShadow,vec3(st+vec2(-o.y,o.x),q.z-0.0005))
            + texture(uShadow,vec3(st-vec2(-o.y,o.x),q.z-0.0005));
    vec2 edge = min(st,1.0-st);
    return mix(1.0,0.2*s,smoothstep(0.0,0.05,min(edge.x,edge.y)));
}
float standing(vec2 p) {
    float o = 0.0;
    for (int i = 0; i < 4; ++i) {
        vec2 d = p-uContacts[i].xy;
        o = max(o,uContacts[i].w*exp(-dot(d,d)*uContacts[i].z));
    }
    return o;
}
vec3 skyGradient(vec3 ray) {
    float h = max(ray.y,0.0);
    vec3 c = mix(vec3(0.40,0.74,0.95),vec3(0.13,0.47,0.93),smoothstep(0.0,0.20,h));
    c = mix(c,vec3(0.055,0.27,0.80),smoothstep(0.14,0.80,h));
    float side = 0.5+0.5*ray.x;
    return c+vec3(0.30,0.16,0.03)*exp2(-26.0*h)*(0.35+0.65*side);
}
vec3 airLight(vec3 c, vec3 ray, float range, float extra) {
    
    float k = max(1.0-exp2(-0.0045*max(range-28.0,0.0)),0.42*extra);
    vec3 haze = vec3(0.17,0.47,0.86)+vec3(0.05,0.03,0.0)*(0.5+0.5*ray.x);
    return mix(c,haze,k);
}
float crest(float f) {
    return smoothstep(0.16,0.42,f)*(1.0-smoothstep(0.42,0.98,f));
}
vec3 ground(vec3 c, vec3 p, vec3 n, vec3 light, float fade, float sun,
              vec4 gi, float skyLight, int kind) {
    if(uEye.w==1.0){
      float speckle=sin(p.x*2.84+p.z)*cos(p.z*3.9)+0.37*sin(p.z*9.0+p.x*7.8);
      c*=0.93+0.07*speckle;
      light.x*=0.78+0.22*smoothstep(-1.0,0.6,speckle);
    }
    vec2 delta=p.xz-uPlayer.xy;
    delta-=vec2(-1.62,-0.43)*clamp(dot(delta,vec2(-1.62,-0.43))/2.8093,0.0,1.6);
    float foot=uEye.w>0.0 ? 0.0 : 1.0-smoothstep(0.009,0.056,dot(delta,delta));
    float visibility=mix(light.x,min(light.x,sun),mix(0.42,0.93,fade))*(1.0-0.79*foot);
    float sunlight=0.83*smoothstep(0.381,0.606,visibility)+0.17*visibility;
    
    vec3 cool=c*(vec3(0.30,0.41,0.50)+vec3(0.12,0.045,0.01)*light.x)+c*c*vec3(0.05,0.04,0.02);
    vec3 gold=c*vec3(1.113,1.031,0.778)+vec3(0.04,0.03,0.012);
    if(kind==10){
        sunlight=sun;
        cool=c*vec3(0.19,0.45,0.69)*skyLight+vec3(0.005,0.017,0.039)+gi.g*c*vec3(0.12,0.12,0.03);
        gold=c*vec3(1.39,1.14,0.69)*(0.78+0.31*saturate(n.y)) + cool*0.27;
    }
    c=mix(cool*(0.675+0.36*light.y),gold,sunlight);
    float occlusion=standing(p.xz);
    c*=1.0-occlusion*vec3(1.0,0.92,0.73);
    return c;
}
vec3 litSurface(vec3 c, vec3 p, vec3 n, float sun, vec4 gi, float skyLight, vec3 unshaded, int kind, bool person) {
    float l=dot(n,normalize(vec3(1.62,1.0,0.43)));
    float lit=smoothstep(0.04,0.16,l*sun);
    float top=smoothstep(0.56,0.99,l);
    float rim=smoothstep(0.64,0.81,1.0-abs(dot(n,normalize(uEye.xyz-p))));
    vec3 fill=c*vec3(0.50,0.55,0.68)+vec3(0.006,0.008,0.016);
    float skin=person ? saturate((c.r-c.b*1.15)*2.2)*saturate(c.g*5.0-0.6) : 0.0;
    fill=mix(fill,c*vec3(0.78,0.60,0.54)+vec3(0.010,0.008,0.012),skin);
    vec3 bright=c*mix(vec3(1.17,0.95,0.75),vec3(1.56,1.28,0.98),top);
    vec3 shaded=mix(fill,bright,lit);
    if(kind==2||kind==5)shaded=mix(shaded,c,0.39);
    else shaded+=rim*lit*vec3(0.25,0.145,0.074);
    c=shaded;
    return c;
}
vec3 leafPaint(vec3 raw,vec3 lit,vec3 n,float sun,bool leaf){
    const vec3 k[6]=vec3[6](LOOK_LEAF);
    float green=leaf ? smoothstep(0.80,1.05,raw.g/max(raw.r,0.004)) : smoothstep(1.04,1.30,raw.g/max(max(raw.r,raw.b),0.004));
    float t=-0.05+1.0*sqrt(saturate(dot(raw,vec3(0.25,0.65,0.10))))+sun*(0.10+0.20*smoothstep(-0.1,1.0,dot(n,vec3(0.83,0.512,0.22))))-(leaf ? 0.0 : 0.14);
    float q=clamp(t,0.0,0.84)*5.0; int i=int(q);
    return mix(lit,mix(k[i],k[i+1],q-float(i)),leaf ? green : green*0.6);
}
bool near3(vec3 c,vec3 k){ return all(lessThan(abs(c-k),vec3(0.006))); }
bool looseRock(vec3 c){ return near3(c,vec3(0.186,0.232,0.197))||near3(c,vec3(0.256,0.276,0.214))||near3(c,vec3(0.170,0.226,0.181)); }
vec3 rockShade(vec3 c,vec3 p,vec3 n,float sun){
    vec2 u=vec2(p.x+p.y*0.45,p.z-p.y*0.62)*vec2(2.9,3.7), at=floor(u); vec3 own=vec3(0.0); float best=9.0, next=9.0;
    for(int y=-1;y<2;++y)for(int x=-1;x<2;++x){
        vec2 e=at+vec2(float(x),float(y)); vec3 h=fract(sin(vec3(dot(e,vec2(12.7,31.1)),dot(e,vec2(26.9,18.3)),dot(e,vec2(41.3,7.7))))*4375.5);
        float r=distance(e+0.15+0.7*h.xy,u); if(r<best){next=best;best=r;own=h;}else next=min(next,r); }
    vec3 m=normalize(n+1.35*(own-0.5)); float lit=smoothstep(0.04,0.16,dot(n,vec3(0.83,0.512,0.22))*sun), w=fwidth(p.x)*2.0+0.002;
    float sky=saturate(0.14+0.74*dot(m,vec3(-0.38,0.86,0.34)));
    vec3 form=mix(vec3(0.30,0.37,0.33),vec3(1.22,1.20,1.08),sky)*(1.0+0.30*(own.z-0.5))*(1.0-0.13*smoothstep(0.04+w,0.04-w,next-best));
    form*=mix(vec3(1.0),vec3(0.80,1.06,0.55),0.75*smoothstep(0.45,0.75,own.y)*smoothstep(0.25,0.80,n.y));      
    return c*mix(form,vec3(1.0+0.16*(own.x-0.5)),lit);
}
vec3 rockPaint(vec3 p,vec3 n,float sun){
    vec2 q=vec2(p.x+p.y*0.45,p.z-p.y*0.62); vec3 own[2]; float gap=0.0;
    for(int k=0;k<2;++k){                                    
        vec2 u=q*(k > 0 ? vec2(9.0,15.0) : vec2(2.7,3.3)), c=floor(u); float best=9.0, next=9.0;
        for(int y=-1;y<2;++y)for(int x=-1;x<2;++x){
            vec2 e=c+vec2(float(x),float(y)); vec3 h=fract(sin(vec3(dot(e,vec2(12.7,31.1)),dot(e,vec2(26.9,18.3)),dot(e,vec2(41.3,7.7))))*4375.5);
            float r=distance(e+0.15+0.7*h.xy,u); if(r<best){next=best;best=r;own[k]=h;}else next=min(next,r); }
        if(k==0)gap=next-best; }
    vec3 m=normalize(n+0.62*(own[0]-0.5)); float lit=saturate(dot(m,vec3(0.83,0.512,0.22)))*sun, moss=n.y+0.30*(own[1].x-0.5)+0.22*(own[0].z-0.5), w=fwidth(p.x)*1.5+0.002;
    vec3 stone=mix(vec3(0.105,0.10,0.135),vec3(0.56,0.48,0.38),saturate(0.14+0.80*lit+0.12*m.y+0.06*(own[0].x-0.5)));
    stone*=1.0-0.30*smoothstep(0.035+w,0.035-w,gap);       
    const vec3 k[6]=vec3[6](LOOK_GRASS);
    float t=clamp(0.10+0.12*n.y+0.38*saturate(dot(n,vec3(0.83,0.512,0.22)))*sun+0.26*(own[1].y-0.5),0.0,0.99)*5.0; int i=int(t);
    return mix(stone*(1.0-0.4*smoothstep(0.50,0.62,moss)),mix(k[i],k[i+1],t-float(i)),step(0.62,moss));
}vec3 farAir(vec3 c, vec3 p) {
    float away = distance(p.xz, uPlayer.xy);
    return mix(c, vec3(0.40,0.66,0.95), 0.20*smoothstep(24.0,46.0,away)+0.32*smoothstep(52.0,120.0,away));
}
vec3 grade(vec3 c) { return min(c,0.68)+0.32*(1.0-exp(-max(c-0.68,0.0)/0.32)); }
// The sun's shadow on ordinary surfaces, softened by a small tent.
float softSun(vec3 p, bool person) {
    vec3 lift = person ? normalize(vec3(1.62,1.0,0.43))*0.5 : vec3(0.0,0.017,0.0);
    vec3 q = (uSun*vec4(p+lift,1.0)).xyz*0.5+0.5;
    if (any(lessThan(q.xy,vec2(0.0))) || any(greaterThan(q.xy,vec2(1.0)))) return 1.0;
    float z = q.z-0.0007, e = 0.0007;
    float s = 2.0*texture(uShadow,vec3(q.xy,z));
    s += texture(uShadow,vec3(q.xy+vec2(e,0.0),z))+texture(uShadow,vec3(q.xy-vec2(e,0.0),z))
       + texture(uShadow,vec3(q.xy+vec2(0.0,e),z))+texture(uShadow,vec3(q.xy-vec2(0.0,e),z));
    return s/6.0;
}
float rimNoise(vec2 p) {
    vec2 i = floor(p), f = p-i; f = f*f*(3.0-2.0*f);
    vec4 h = fract(sin(vec4(0.0,1.0,57.0,58.0)+i.x+57.0*i.y)*43758.55);
    return mix(mix(h.x,h.y,f.x),mix(h.z,h.w,f.x),f.y);
}
// Crowns open around the player, so that nobody is lost behind a tree.
bool canopyGap(vec3 p) {
    vec2 q = p.xz+p.y*vec2(0.7,0.4);
    float radius = 1.02+0.62*rimNoise(q*4.3)+0.24*rimNoise(q*13.0+5.0);
    float reach = (uEye.z-uPlayer.y)/(uEye.y-1.0);
    return length(vec2(p.x-uPlayer.x,p.z-uPlayer.y-(p.y-1.0)*reach)) < radius;
}
void main() {
    int kind = uKind.x;
    bool person = uKind.z > 0 && kind == 8, town = uPlace.z > 0.0;
    vec3 p = vWorld, n = normalize(vNormal);
    if (town && uKind.z == 0 && p.z < uPlace.y-0.5) discard;
    vec4 paint = uKind.y > 0 ? texture(uPaint, vUv) : vec4(1.0);
    if (kind == 2) {
        if (paint.a < 0.45) discard;
        paint.rgb = min(paint.rgb/max(paint.a,0.2),1.0);
    }
    if (uKind.z == 0 && (kind == 2 || kind == 5) && !town) {
        if (p.y > 0.5 && canopyGap(p)) discard;
        if (distance(uEye.xyz,p) < 3.4) discard;
    }
    vec3 c = vColor*paint.rgb, raw = c;
    float sun = softSun(p,person)*windCloud(p.xz);
    vec3 light = vec3(0.86,0.91,0.0);
    float fade = 1.0;
    if (town && uKind.z == 0) {
        vec2 at = (p.xz-uPlace.xy+0.5)/20.0;
        fade = smoothstep(0.0,0.19,length(max(abs(at-0.5)-0.5,0.0)));
        light = mix(texture(uBake,at).rgb,vec3(0.87,0.81,0.01),fade);
    }
    if (kind == 1 || kind == 6 || kind == 7 || kind == 10) {
        if (town) {
            float bank = 1.0-smoothstep(-0.32,2.6,p.z-uPlace.y);
            light = mix(light,vec3(0.91,0.91,0.0),bank); fade = mix(fade,1.0,bank);
        } else {
            c *= 1.0+0.032*sin(p.x*9.0+p.z*5.0)*cos(p.z*13.0-p.x*4.0);
            light = vec3(0.91,0.91,0.0);
        }
        c = ground(c,p,n,light,fade,sun,vec4(1.0,0.0,1.0,0.0),1.36,kind);
    } else if (kind == 12) {
        vec3 view = normalize(uEye.xyz-p), lamp = normalize(vec3(9.0,19.0,-10.0));
        float shine = pow(saturate(dot(n,normalize(view+lamp))),54.0), edge = pow(1.0-saturate(dot(n,view)),3.0);
        c = c*(0.435+1.1*sun*smoothstep(-0.3,0.45,dot(n,lamp)))+shine*sun*1.6;
        c += vec3(0.19,0.31,0.45)*edge*1.36+vec3(0.28,0.43,0.58)*edge;
    } else {
        if (kind == 3) {
            float grain = dot(paint.rgb,vec3(0.32,0.55,0.13));
            if (vUv.x < 0.5 && vUv.y > 0.5) c = (vColor.b > 1.4 ? vec3(0.068,0.28,0.38) : vec3(0.77,0.135,0.071))*(0.693+0.29*vColor.g)*(0.68+0.66*grain);
            else if (vUv.y > 0.5) c = mix(vec3(0.113,0.049,0.058),vec3(0.41,0.161,0.084),smoothstep(0.033,0.43,vColor.g))*(0.738+1.4*grain);
            else if (vUv.x < 0.5) c = vec3(1.0,0.873,0.64)*vColor*(0.71+0.42*grain);
            else c = mix(vec3(0.44,0.316,0.284),paint.rgb,0.55)*vColor;
        }
        if (kind == 4) {
            vec2 tile = fract(vUv*2.0);
            if (vUv.x < 0.5) {
                vec2 q = (vec2(vUv.x*2.0,vUv.y)-vec2(0.5,0.704))*vec2(1.0,1.85);
                float diamond = abs(q.x)+abs(q.y);
                c = mix(mix(vec3(0.033,0.136,0.157),vec3(0.112,0.383,0.352),vUv.y),c,0.34);
                if (diamond < 0.293) c = vec3(0.58,0.33,0.114);
                if (diamond < 0.242) c = vec3(1.0,0.85,0.45);
            } else if (vUv.y > 0.5) {
                vec2 edge = min(tile,1.0-tile);
                vec3 glass = mix(vec3(0.44,0.78,0.84),vec3(0.061,0.175,0.242),tile.y);
                if (min(edge.x,edge.y) < 0.08) glass = vec3(0.275,0.131,0.071);
                else if (abs(tile.x-0.5) < 0.023 || abs(tile.y-0.58) < 0.019) glass = vec3(0.87,0.675,0.436);
                c = mix(glass,c,0.25);
            }
        }
        if (kind == 5) c = vColor*0.72;
        c = litSurface(c,p,n,sun,vec4(1.0,0.0,1.0,0.0),1.36,raw,kind,person);
    }
    c = grade(farAir(c,p));
    if (uKind.z == 0) {
        if (uLook == 2) c = leafPaint(raw,c,n,sun,kind == 2 || kind == 5);
        if (uLook == 3 || (uLook == 2 && kind == 5 && raw.b > 0.25*raw.r)) c = rockPaint(p,n,sun);
        if (uLook == 1 && kind == 0 && looseRock(vColor)) c = rockShade(c,p,n,sun);
    }
    oColor = vec4(c,1.0);
}
)GLSL";

inline const char* kCastFS = R"GLSL(#version 300 es
precision mediump float;
in highp vec2 vUv;
uniform mediump sampler2D uPaint;
uniform highp ivec4 uKind;
void main() { if (uKind.x == 2 && texture(uPaint, vUv).a < 0.45) discard; }
)GLSL";

inline const char* kWaterFS = R"GLSL(#version 300 es
precision highp float;
precision highp int;
precision highp sampler2D;
precision highp sampler2DShadow;
precision highp sampler2DArray;
layout(std140) uniform Frame {
    mat4 uClip, uSun;      // view, and the sun's view for shadows
    vec4 uPlayer;          // x z, time, aspect
    vec4 uEye;
    vec4 uContacts[4];     // x z, 1/radius^2, strength. The last one is whoever the player talks to
    vec4 uAir;             // where this map lies in the plane of the wind, time, clouds
    vec4 uWindow;          // 1/size of the wind map
    vec4 uTracks[8];       // grass that was walked through: x z, strength, radius
};
uniform sampler2DShadow uShadow;
uniform sampler2D uWind;
#define saturate(x) clamp(x, 0.0, 1.0)
// The built-in leaves falling ramps undefined.
float ramp01(float a, float b, float x) { float t = clamp((x-a)/(b-a), 0.0, 1.0); return t*t*(3.0-2.0*t); }
#define smoothstep(a, b, x) ramp01(a, b, x)
const vec2 windWay = vec2(0.885, -0.465);
struct Lean { vec2 low, late, crown; float trod; };
Lean windAt(vec2 w) {
    vec4 a = textureLod(uWind, (w+uAir.xy)*uWindow.x, 0.0)*uWindow.y;
    return Lean(a.xy, a.xy*0.9, a.zw, 0.0);
}
float windLattice(ivec2 c, int k) {
    uint h = uint(c.x)*73856093u ^ uint(c.y)*19349663u ^ uint(k)*83492791u;
    h ^= h>>15u; h *= 0x2c1b3c6du; h ^= h>>12u; h *= 0x297a2d39u; h ^= h>>15u;
    return float(h>>8u)/16777216.0;
}
float windNoise(vec2 p, int k) {
    vec2 c = floor(p), u = p-c; u = u*u*(3.0-2.0*u); ivec2 i = ivec2(c);
    return mix(mix(windLattice(i,k),windLattice(i+ivec2(1,0),k),u.x),mix(windLattice(i+ivec2(0,1),k),windLattice(i+ivec2(1,1),k),u.x),u.y);
}
float windCloud(vec2 w) {
    if (uAir.w <= 0.0) return 1.0;
    vec2 q = w+uAir.xy-windWay*uAir.z*0.55;
    return 1.0-uAir.w*smoothstep(0.42,0.70,0.68*windNoise(q*0.115,61)+0.32*windNoise(q*0.29,62));
}
in vec3 vWorld;
centroid in vec3 vNormal;
centroid in vec3 vColor;
in vec2 vUv;
in float vTree;
layout(location=0) out vec4 oColor;
uniform sampler2D uSea;
uniform ivec4 uKind;
uniform vec2 uHome;
const vec3 natureKey = vec3(0.38630,0.81552,-0.42922);
float bump(float x) { return exp2(-1.4427*x*x); }
struct Swell { float f, height, breaking, strength; };
struct SeaPoint { vec2 q, seaward, chop, slope; float s; Swell w; vec4 a, b, fine; float broad, near; };
float softNoise(vec2 xy) {
    vec2 uv = floor(xy);
    vec4 x = uv.x + vec4(0.0,1.0,0.0,1.0);
    vec4 y = uv.y + vec4(0.0,0.0,1.0,1.0);
    vec4 salt = fract(x * 0.03773 + y * 0.1171);
    salt = fract((salt * 17.334 + 2.121) * salt * (salt + 17.61));
    vec2 f = fract(xy);
    f = f * f * (3.0 - 2.0 * f);
    vec2 row = mix(salt.xz, salt.yw, f.x);
    return mix(row.x, row.y, f.y);
}
float sunlight(vec3 p, vec3 n) {
    vec3 q = (uSun*vec4(p+n*0.022+vec3(0.0,0.012,0.0),1.0)).xyz*0.5+0.5;
    vec2 st = q.xy;
    if (any(lessThan(st,vec2(0.0))) || any(greaterThan(st,vec2(1.0)))) return 1.0;
    vec2 o = vec2(0.00074,0.00031);
    float s = texture(uShadow,vec3(st,q.z-0.0005))
            + texture(uShadow,vec3(st+o,q.z-0.0005))
            + texture(uShadow,vec3(st-o,q.z-0.0005))
            + texture(uShadow,vec3(st+vec2(-o.y,o.x),q.z-0.0005))
            + texture(uShadow,vec3(st-vec2(-o.y,o.x),q.z-0.0005));
    vec2 edge = min(st,1.0-st);
    return mix(1.0,0.2*s,smoothstep(0.0,0.05,min(edge.x,edge.y)));
}
float standing(vec2 p) {
    float o = 0.0;
    for (int i = 0; i < 4; ++i) {
        vec2 d = p-uContacts[i].xy;
        o = max(o,uContacts[i].w*exp(-dot(d,d)*uContacts[i].z));
    }
    return o;
}
vec3 skyGradient(vec3 ray) {
    float h = max(ray.y,0.0);
    vec3 c = mix(vec3(0.40,0.74,0.95),vec3(0.13,0.47,0.93),smoothstep(0.0,0.20,h));
    c = mix(c,vec3(0.055,0.27,0.80),smoothstep(0.14,0.80,h));
    float side = 0.5+0.5*ray.x;
    return c+vec3(0.30,0.16,0.03)*exp2(-26.0*h)*(0.35+0.65*side);
}
vec3 airLight(vec3 c, vec3 ray, float range, float extra) {
    
    float k = max(1.0-exp2(-0.0045*max(range-28.0,0.0)),0.42*extra);
    vec3 haze = vec3(0.17,0.47,0.86)+vec3(0.05,0.03,0.0)*(0.5+0.5*ray.x);
    return mix(c,haze,k);
}
float crest(float f) {
    return smoothstep(0.16,0.42,f)*(1.0-smoothstep(0.42,0.98,f));
}
Swell swellAt(vec2 q, float s, float t) {
    float bend = softNoise(q*0.29)+0.42*softNoise(q*0.81+3.7);
    float phase = s/2.7+0.58*bend+t*0.19;
    float n = floor(phase);
    Swell w;
    w.f = phase-n;
    w.strength = softNoise(vec2(q.x*0.33-q.y*0.07+n*7.31,n*3.17));
    float strong = smoothstep(0.22,0.74,w.strength);
    w.height = crest(w.f)*smoothstep(10.0,3.4,s)*smoothstep(-0.15,1.2,s)*(0.28+0.72*strong);
    w.breaking = smoothstep(0.30,0.62,w.strength)*smoothstep(5.2,2.4,s)*smoothstep(-0.1,0.5,s);
    return w;
}
vec2 scatter(vec2 cell) {
    uvec2 u = uvec2(ivec2(cell)+65536)*1664525u+1013904223u;
    u.x += u.y*1664525u; u.y += u.x*1664525u;
    u ^= u>>16u;
    u.x += u.y*1664525u; u.y += u.x*1664525u;
    u ^= u>>16u;
    return vec2(u&0xffffffu)/16777216.0;
}
vec3 scatter(vec3 cell) {
    uvec3 u = uvec3(ivec3(cell)+65536)*1664525u+1013904223u;
    u.x += u.y*u.z; u.y += u.z*u.x; u.z += u.x*u.y;
    u ^= u>>16u;
    u.x += u.y*u.z; u.y += u.z*u.x; u.z += u.x*u.y;
    return vec3(u&0xffffffu)/16777216.0;
}
float causticNet(vec2 p, float t) {
    p += 0.16*vec2(sin(p.y*2.1+t*0.8),sin(p.x*2.6-t*0.7));
    vec2 cell = floor(p), f = p-cell;
    float a = 9.0, b = 9.0;
    for (int y = -1; y <= 1; ++y) for (int x = -1; x <= 1; ++x) {
        vec2 o = vec2(x,y), h = scatter(cell+o);
        vec2 d = o+0.5+0.40*sin(t+6.2832*h)-f;
        float e = dot(d,d);
        if (e < a) { b = a; a = e; } else b = min(b,e);
    }
    float wall = sqrt(b)-sqrt(a);
    return exp2(-13.0*wall)+0.42*exp2(-3.6*wall);
}
vec4 pebbles(vec2 p, float scale, float crowd, float sun, float soft, inout float shade) {
    vec2 q = p*scale, cell = floor(q), f = q-cell;
    vec2 h = scatter(cell), k = scatter(cell+71.0);
    if (h.x > crowd) return vec4(0.0);
    float r = mix(0.10,0.25,k.x*k.x);
    vec2 d = f-mix(vec2(0.32),vec2(0.68),scatter(cell+19.0));
    float turn = 6.2832*h.y;
    vec2 e = vec2(d.x*cos(turn)+d.y*sin(turn),(d.y*cos(turn)-d.x*sin(turn))*(1.25+0.5*k.y));
    float rough = r*(1.0+0.13*sin(3.0*atan(e.y,e.x)+9.0*k.x));
    float l = length(e), edge = max(soft*scale,0.012);
    vec2 thrown = d+vec2(0.67,-0.74)*r*0.55;
    shade *= 1.0-0.50*sun*(1.0-smoothstep(r*0.55,r*1.25,length(thrown)));
    float cover = 1.0-smoothstep(rough-edge,rough+edge,l);
    vec2 away = d/max(length(d),1e-4)*min(l/rough,1.0);
    vec3 n = normalize(vec3(away.x,1.1-0.85*saturate(l/rough),away.y));
    vec3 c = mix(mix(vec3(0.30,0.25,0.27),vec3(0.62,0.50,0.40),k.x),vec3(0.90,0.84,0.72),step(0.72,k.y));
    float light = 0.42+0.85*sun*saturate(dot(n,natureKey));
    return vec4(c*mix(vec3(0.62,0.74,1.0),vec3(1.08,1.0,0.86),sun)*light,cover);
}
float rippleHeight(vec2 p, float s, float pitch) {
    float drift = 0.62*softNoise(p*vec2(0.42,0.62))+0.34*softNoise(p*vec2(1.3,1.9)+5.0)+0.13*softNoise(p*vec2(4.1,5.3)+2.0);
    float w = fract(s*pitch+2.4*drift);
    return smoothstep(0.0,0.34,w)*(1.0-smoothstep(0.34,1.0,w));
}
float ripplePatch(vec2 p) {
    return smoothstep(0.40,0.74,softNoise(p*vec2(0.50,0.72)+2.6))*smoothstep(0.20,0.76,softNoise(p*vec2(2.3,3.4)+9.0));
}
vec3 rippleRelief(vec2 p, float s, vec2 seaward, float pitch, float rise) {
    const float e = 0.012;
    float h = rippleHeight(p,s,pitch);
    vec2 g = vec2(rippleHeight(p+vec2(e,0.0),s+seaward.x*e,pitch),rippleHeight(p+vec2(0.0,e),s+seaward.y*e,pitch))-h;
    vec2 to = vec2(0.67,-0.74)*0.25/pitch;
    float high = rippleHeight(p+to,s+dot(to,seaward),pitch);
    return vec3(g*rise/e,1.0-0.21*smoothstep(0.10,0.75,high-h));
}
SeaPoint seaSkin(vec2 q, vec3 V, float range, float depth, float s, vec2 seaward, float t) {
    SeaPoint k;
    vec2 lean = V.xz/max(V.y,0.12), q0 = q;
    float s0 = s;
    k.w = swellAt(q,s,t);
    if (s < 11.0) {
        for (int i = 0; i < 2; ++i) {
            vec2 shift = lean*(k.w.height*0.13);
            q = q0+shift;
            s = s0+dot(shift,seaward);
            k.w = swellAt(q,s,t);
        }
    }
    k.s = s;
    k.q = q = q0;
    k.seaward = seaward;
    k.near = 1.0-smoothstep(16.0,46.0,range);
    k.a = vec4(texture(uSea,q*0.155+t*vec2(0.0060,0.0105)));
    k.b = vec4(texture(uSea,q.yx*0.37+t*vec2(0.0150,-0.0090)));
    k.fine = vec4(texture(uSea,q*0.93+t*vec2(-0.021,0.027)));
    float calm = mix(0.30,1.0,smoothstep(0.02,0.55,depth))*mix(0.10,1.0,exp2(-0.0022*max(range-12.0,0.0)*max(range-12.0,0.0)));
    k.chop = ((k.a.rg-0.5)*1.2+(k.b.gr-0.5)*0.95+(k.fine.rg-0.5)*0.55*k.near)*calm;
    float face = (crest(k.w.f+0.03)-crest(k.w.f-0.03))*16.0;
    k.slope = -seaward*face*k.w.height*0.55+k.chop*0.62;
    k.broad = softNoise(q*vec2(0.13,0.21)+5.1);
    return k;
}
float laceFoam(vec2 q, float cover, float t, float soft, inout float body) {
    float lace = 0.58*float(texture(uSea,q*0.30+t*vec2(0.004,0.010)).b)
               + 0.42*float(texture(uSea,q.yx*0.86-t*vec2(0.006,0.002)).b);
    float k = 1.04-cover;
    body = saturate((lace+0.10-k)*3.0);
    return smoothstep(k,k+0.10+soft,lace+0.10)*smoothstep(0.04,0.22,cover);
}
vec3 seaSurface(SeaPoint k, vec3 V, float range, float depth, vec3 under,
                         float lap, float sun, float t) {
    Swell w = k.w;
    vec2 q = k.q;
    vec3 N = normalize(vec3(-k.slope.x,1.0,-k.slope.y));
    float far = smoothstep(20.0,60.0,range);
    float d = max(depth+w.height*0.10,0.0);
    float path = d*(1.0+0.50/max(V.y,0.34));
    vec3 clear = exp(-vec3(1.38,0.200,0.150)*path);
    float veil = 1.0-exp(-0.50*path);
    float dab = d*(1.0+0.55*(k.broad-0.5)+0.16*(k.a.a-0.5)*(1.0-far));
    vec3 water = mix(vec3(0.030,0.70,0.66),vec3(0.004,0.44,0.66),smoothstep(0.35,1.5,dab));
    water = mix(water,vec3(0.003,0.190,0.50),smoothstep(1.3,3.4,dab));
    float lit = clamp(1.0+1.15*dot(N.xz,normalize(vec2(0.6,0.35))),0.55,1.7);
    float shade = mix(0.66,1.0,sun);
    vec3 c = under*clear*(1.0-0.86*veil)+water*veil*shade*lit;
    float glow = w.height*smoothstep(0.26,0.42,w.f)*(1.0-smoothstep(0.42,0.62,w.f));
    c += vec3(0.02,0.40,0.32)*glow*shade*0.8*smoothstep(0.1,0.4,d);
    c *= 1.0-0.22*smoothstep(0.10,0.27,w.f)*(1.0-smoothstep(0.27,0.36,w.f))*smoothstep(0.05,0.5,w.breaking+w.height);
    vec3 M = normalize(vec3(-k.chop.x*0.6,1.0,-k.chop.y*0.6));
    float fresnel = (0.02+0.62*pow(1.0-saturate(dot(M,V)),5.0))*(1.0-0.8*saturate(w.height*1.6));
    vec3 R = reflect(-V,M);
    R.y = abs(R.y);
    c = mix(c,skyGradient(R)*vec3(0.62,0.90,1.05),fresnel);
    vec3 H = normalize(V+normalize(vec3(0.30,0.62,-0.72)));
    vec2 want = H.xz/H.y, miss = want-N.xz/N.y+(k.fine.gr-0.5)*1.5;
    vec2 path2 = want+k.chop*0.5;
    float road = exp2(-2.6*dot(path2,path2))*smoothstep(0.5,3.0,k.s);
    float facet = float(texture(uSea,q*1.27-t*vec2(0.045,0.018)).b)*float(texture(uSea,q.yx*0.71+t*vec2(0.022,0.037)).b);
    float glint = smoothstep(0.79,0.84,facet)*exp2(-2.8*dot(miss,miss))*road*sun;
    c += vec3(2.6,2.45,2.1)*glint*mix(0.5,1.0,k.near);
    float ragged = 0.16*(k.b.a-0.5)+0.10*(k.broad-0.5);
    float lip = smoothstep(0.26,0.36,w.f+ragged)*(1.0-smoothstep(0.39,0.54,w.f+ragged));
    float wake = smoothstep(0.36,0.42,w.f)*(1.0-smoothstep(0.44,0.94,w.f));
    float cover = w.breaking*(0.74*lip+0.40*wake*(1.0-lip));
    cover = max(cover,0.34*w.breaking*smoothstep(2.0,0.6,k.s)*smoothstep(0.0,0.2,w.f)*(1.0-smoothstep(0.7,1.0,w.f)));
    cover = max(cover,lap*(0.50+0.22*sin(1.2*t+6.0*k.broad)));
    float body, soft = saturate(range*0.0016);
    float foam = laceFoam(q+0.5*k.chop,cover,t,soft,body);
    vec3 white = mix(vec3(0.70,0.92,0.97),vec3(1.16,1.16,1.10),saturate(body+0.3*(lit-1.0)));
    return mix(c,white*mix(vec3(0.46,0.68,0.88),vec3(1.0),sun),foam*0.95);
}
float footing(float drop, float s, inout vec3 c) {
    c = mix(c,vec3(0.98,0.82,0.50),smoothstep(0.06,0.42,drop));
    return min(drop*(1.4+6.0*drop),min(3.9,0.115*s+0.021*s*s));
}
vec3 groundLight(vec3 c, vec3 n, float sun, float contact) {
    float slant = clamp(1.0+2.1*(n.x*natureKey.x+n.z*natureKey.z)/(max(n.y,0.3)*natureKey.y),0.42,1.42);
    vec3 cool = c*vec3(0.41,0.455,0.51)+c*c*vec3(0.05,0.04,0.02);
    vec3 gold = c*vec3(1.12,1.03,0.82)+vec3(0.030,0.023,0.012);
    c = mix(cool*mix(1.0,slant,0.35),gold*slant,sun);
    return c*(1.0-contact*vec3(1.0,0.93,0.76));
}
vec3 dampSand(vec3 c, vec2 p, float s) {
    float damp = smoothstep(-2.7,-1.0,s+0.34*(softNoise(p*0.8)-0.5));
    return c*mix(vec3(1.0),vec3(0.80,0.765,0.75),damp);
}
float mapRun(vec2 p, float t, inout float fresh) {
    float lobe = softNoise(p*0.42+2.7)+0.35*softNoise(p*1.25+9.2);
    float beat = t*0.16+0.55*lobe+0.30, n = floor(beat), f = beat-n;
    float power = 0.30+0.70*softNoise(p*0.26+n*5.3);
    float rise = smoothstep(0.0,0.30,f)*(1.0-smoothstep(0.34,1.0,f));
    fresh = smoothstep(0.0,0.16,f)*(1.0-smoothstep(0.28,0.62,f));
    return 0.02+0.17*power*rise+0.05*(softNoise(p*2.1)-0.5);
}
vec3 mapWater(bool pond, vec3 p, vec3 n, vec3 pigment, vec2 uv,
                float lap, vec3 wake, vec3 eye, float t, vec2 home,
                float cloud) {
  vec3 to = eye - p;
  float range = length(to);
  vec3 V = to / range;
  float s = uv.x, depth = uv.y;
  vec2 ground = p.xz + home;
  vec2 seaward = n.xz / max(n.y, 0.2), flow = pond ? seaward : vec2(0.0);
  if (pond)
    seaward = vec2(0.0);
  float open = saturate(length(seaward));
  float fresh = 0.0;
  
  bool near = s < 1.6;
  float reach = pond   ? 0.3
                : near ? mapRun(ground, t, fresh) * (0.35 + 0.65 * open)
                       : 0.1;
  float inside = s + reach, cover = smoothstep(0.0, 0.05, inside);
  float foot = range * 0.00075 / max(V.y, 0.15);
  float film = max(depth, 0.045 * saturate(inside * 1.4));
  float lift = 0.66 * (1.0 - exp(-film / 0.95));
  vec2 at = ground - V.xz / max(V.y, 0.3) * lift * cover;
  float swing = dot(at - ground, seaward);
  SeaPoint k;
  if (cover > 0.0) {
    vec2 drift = vec2(0.0);
    if (dot(flow, flow) > 0.001)
      drift = -flow * (fract(t * 0.23 + softNoise(ground * 0.31)) - 0.5) * 2.2;
    k = seaSkin(ground + drift, V, range, film, s, seaward, t);
    if (pond) {
      k.w.height = 0.0;
      k.w.breaking = 0.0;
      if (dot(flow, flow) > 0.001) {
        
        float f = fract(t * 0.23 + softNoise(ground * 0.31)),
              turn = abs(2.0 * f - 1.0);
        vec2 other = ground - flow * (fract(f + 0.5) - 0.5) * 2.2;
        vec2 a2 = vec2(texture(uSea, other * 0.155).rg) - 0.5,
               b2 = vec2(texture(uSea, other.yx * 0.37).gr) - 0.5;
        k.chop = mix(k.chop,
                     (a2 * 1.2 + b2 * 0.95) *
                         mix(0.30, 1.0, smoothstep(0.02, 0.55, film)),
                     turn) *
                 1.25;
        k.q = ground;
      }
      k.slope = k.chop * 0.46;
      k.s = 0.7; 
    } else {
      float calm = open * smoothstep(5.6, 3.0, s);
      k.w.height *= calm;
      k.slope = mix(k.chop * 0.62, k.slope, calm);
      k.w.breaking *= 0.78 * open * open;
      float off =
          smoothstep(4.0, 9.0, s) * (1.0 - smoothstep(38.0, 70.0, range));
      if (off > 0.0) {
        const vec2 one = vec2(0.83, 0.56), two = vec2(-0.42, 0.91);
        float a = cos(dot(ground, one) * 1.05 + t * 0.80 + 2.6 * k.broad),
              b = cos(dot(ground, two) * 1.72 + t * 1.05 - 1.9 * k.broad);
        vec2 roll = (one * a * 0.11 + two * b * 0.075) * off;
        k.slope += roll;
        k.chop += roll * 1.3;
      }
    }
    k.slope += wake.xy;
    k.chop += wake.xy;
    vec2 bend = -k.slope * min(film, 0.8) * 0.42;
    at += bend;
    swing += dot(bend, seaward);
  }
  float sun = sunlight(p, vec3(0.0, 1.0, 0.0)) * cloud;
  float contact = standing(p.xz);
  vec3 c = vec3(0.0);
  if (depth < 2.9 || cover < 1.0) {
    float here = min(s + swing, s + 0.4);
    float wetBed = smoothstep(-0.4, 0.8, here),
          fine = 1.0 - smoothstep(0.05, 0.13, foot);
    vec3 relief = vec3(0.0, 0.0, 1.0);
    
    float still = 1.0 - saturate(lap * 1.15);
    float strength =
        fine * open *
        (here < -0.4
             ? still * smoothstep(-0.8, -1.9, here) *
                   smoothstep(0.40, 0.72,
                              softNoise(at * vec2(0.23, 0.31) + 2.6)) *
                   (0.35 + 0.65 * softNoise(at * 1.3 + 9.0)) * 0.62
             : (0.25 + 0.6 * ripplePatch(at * 0.8 + 3.0)) *
                   smoothstep(0.15, 0.8, here));
    if (pond)
      strength = 0.0;
    if (strength > 0.02) {
      relief =
          rippleRelief(at, here, seaward, mix(7.6, 4.6, step(-0.4, here)),
                       mix(0.0100, 0.012, wetBed) * strength);
      relief.z = mix(1.0, relief.z, strength);
    }
    if (!pond && here < -0.8) {
      vec2 q = at * vec2(0.62, 0.95);
      float h = softNoise(q);
      relief.xy += vec2(softNoise(q + vec2(0.12, 0.0)) - h,
                          softNoise(q + vec2(0.0, 0.12)) - h) *
                   open * smoothstep(-0.8, -2.0, here) * 1.1;
    }
    vec3 m = normalize(vec3(-relief.x, 1.0, -relief.y));
    float tone = 0.6 * softNoise(at * vec2(0.36, 0.52) + 4.0) +
                 0.4 * softNoise(at * vec2(1.05, 1.5));
    float grain = softNoise(at * 83.0) - 0.5;
    vec3 sand =
        pigment * (1.0 + 0.16 * (tone - 0.5) +
                   0.045 * grain * (1.0 - smoothstep(9.0, 20.0, range)));
    float wet =
        smoothstep(-0.80, -0.40, s + 0.20 * (softNoise(ground * 1.7) - 0.5)) *
        (1.0 - smoothstep(0.1, 0.9, here));
    if (!pond)
      sand *= 1.0 +
              0.20 *
                  (smoothstep(0.30, 0.72, softNoise(at * 0.19 + 21.0)) - 0.5) *
                  smoothstep(-0.6, -1.8, here);
    vec3 washed =
        pond ? mix(vec3(0.40, 0.31, 0.16), vec3(0.52, 0.44, 0.24), tone)
             : vec3(0.86, 0.77, 0.56) * (1.0 + 0.14 * (tone - 0.5));
    sand = mix(pond ? sand : dampSand(sand, at, here - 0.1), washed,
               smoothstep(-0.1, pond ? 0.2 : 0.9, here));
    if (!pond)
      sand *= mix(vec3(1.0), vec3(0.72, 0.64, 0.57), wet);
    float weed =
        here > 0.3
            ? smoothstep(0.50, 0.66,
                         0.62 * softNoise(at * (pond ? 1.1 : 0.50) + 21.0) +
                             0.38 * softNoise(at * 3.9 + 4.0)) *
                  smoothstep(0.25, 1.2, here)
            : 0.0;
    sand = mix(sand,
               (pond ? vec3(0.11, 0.20, 0.05) : vec3(0.15, 0.27, 0.15)) *
                   (0.75 + 0.7 * softNoise(at * 9.0)),
               weed * (pond ? 0.85 : 0.70));
    float grit = 1.0, drift = softNoise(at * vec2(0.55, 1.1) + 13.0) * 0.7 +
                              softNoise(at * 2.3) * 0.3;
    float crowd =
        smoothstep(0.46, 0.76, drift) * smoothstep(-0.6, 0.5, here) * 0.5 +
        0.05 * smoothstep(-0.8, 0.0, here);
    if (pond)
      crowd = 0.14 + 0.42 * smoothstep(0.35, 0.7, drift);
    crowd *= fine;
    vec4 big = vec4(0.0), little = vec4(0.0);
    if (crowd > 0.012)
      big = pebbles(at, pond ? 2.9 : 5.2, crowd * 0.7, sun, foot, grit),
      little = pebbles(at + 3.7, pond ? 6.5 : 11.0, crowd, sun, foot, grit);
    c = groundLight(sand * grit, m, sun, contact) *
        mix(1.0, relief.z, 0.35 + 0.65 * sun);
    float shiny = mix(0.72, 1.0, smoothstep(0.2, 0.5, here));
    c = mix(c, little.rgb * shiny, little.a);
    c = mix(c, big.rgb * shiny, big.a);
    if (!pond && cover < 1.0) {
      float shine =
          wet * smoothstep(-0.34, 0.0, inside) * (0.45 + 0.55 * fresh);
      vec3 R = reflect(-V, normalize(m + vec3(0.05 * (tone - 0.5), 0.0, 0.0)));
      float f = 0.04 + 0.66 * pow(1.0 - saturate(V.y), 2.6);
      c = mix(c,
              skyGradient(R) * mix(vec3(0.45, 0.62, 0.80), vec3(1.0), sun),
              saturate(shine * f + 0.30 * wet * f));
    }
    c *= mix(1.0, 1.0 - smoothstep(1.7, 2.9, depth), cover);
  }
  if (cover > 0.0) {
    float gather = depth > 2.9
                       ? 0.0
                       : smoothstep(0.02, 0.20, film) * exp2(-0.9 * film) *
                             sun * (1.0 - smoothstep(0.06, 0.2, foot)) *
                             (pond ? 0.30 : 1.0);
    vec3 under = c;
    if (gather > 0.02) {
      vec2 floorAt = at + 0.10 * k.chop;
      float net = causticNet(floorAt * 2.7, t * 0.9 + 0.7),
            wide = softNoise(floorAt * 0.9 + t * 0.10);
      under *=
          1.0 + gather * (1.05 * net * smoothstep(0.22, 0.80, wide) - 0.07);
    }
    
    if (!pond)
      film = mix(film, 3.15 + 0.9 * (k.broad - 0.5),
                 smoothstep(1.9, 2.9, film) * smoothstep(4.0, 8.0, s));
    vec3 sea = seaSurface(
        k, V, range, film, under,
        max(s > -0.4 ? lap * mix(0.52, 1.0, sun) : 0.0, wake.z), sun, t);
    sea *= mix(vec3(1.0), vec3(0.30, 0.42, 0.62),
               smoothstep(4.0, 6.6, depth));
    if (pond) {
      
      sea *= mix(vec3(1.0, 0.93, 0.80), vec3(0.80, 0.84, 0.92),
                 smoothstep(0.15, 1.9, film));
      sea *= mix(0.66, 1.0, smoothstep(0.0, 0.30, s));
      float race = length(flow) * lap;
      if (race > 0.01) {
        float body, foam = laceFoam(ground - flow * t * 0.05, 0.5 * race, t,
                                    0.04, body);
        sea = mix(sea, vec3(0.92, 1.0, 1.0) * mix(0.6, 1.0, sun), foam * 0.8);
      }
    } else if (near) {
      
      float along = softNoise(ground * 1.1 + t * 0.05),
            width = mix(0.016, 0.060, along * along);
      float gap = smoothstep(0.22, 0.46,
                             0.7 * along + 0.3 * softNoise(ground * 3.7) +
                                 0.25 * fresh);
      float edge = bump((inside - 0.03 - 0.5 * width) / width) *
                   (0.60 + 0.28 * fresh) * gap;
      float trail = smoothstep(0.03, 0.12, inside) *
                    exp2(-2.8 * max(inside, 0.0)) * (0.40 + 0.34 * fresh) *
                    smoothstep(1.1, 0.0, s);
      float old =
          0.50 *
          bump((s - 0.42 - 0.30 * (softNoise(ground * 0.9 - t * 0.06) - 0.5)) /
               0.09) *
          smoothstep(0.45, 0.70, softNoise(ground * 1.4 + 23.0 + t * 0.04));
      float froth = max(max(edge, trail), old) * (0.45 + 0.55 * open) *
                    mix(0.75, 1.0, sun),
            body = 0.0;
      float foam =
          froth > 0.04 ? laceFoam(ground, froth, t, 0.07, body) : 0.0;
      vec3 white =
          mix(vec3(0.76, 0.90, 0.93), vec3(1.12, 1.11, 1.05), body);
      sea = mix(sea, white * mix(vec3(0.52, 0.64, 0.74), vec3(1.0), sun),
                foam * 0.88);
      c *= 1.0 - 0.10 * smoothstep(-0.06, 0.012, inside);
    }
    c = mix(c, sea, cover);
  }
  return c;
}vec3 farAir(vec3 c, vec3 p) {
    float away = distance(p.xz, uPlayer.xy);
    return mix(c, vec3(0.40,0.66,0.95), 0.20*smoothstep(24.0,46.0,away)+0.32*smoothstep(52.0,120.0,away));
}
vec3 grade(vec3 c) { return min(c,0.68)+0.32*(1.0-exp(-max(c-0.68,0.0)/0.32)); }
// The sun's shadow on ordinary surfaces, softened by a small tent.
float softSun(vec3 p, bool person) {
    vec3 lift = person ? normalize(vec3(1.62,1.0,0.43))*0.5 : vec3(0.0,0.017,0.0);
    vec3 q = (uSun*vec4(p+lift,1.0)).xyz*0.5+0.5;
    if (any(lessThan(q.xy,vec2(0.0))) || any(greaterThan(q.xy,vec2(1.0)))) return 1.0;
    float z = q.z-0.0007, e = 0.0007;
    float s = 2.0*texture(uShadow,vec3(q.xy,z));
    s += texture(uShadow,vec3(q.xy+vec2(e,0.0),z))+texture(uShadow,vec3(q.xy-vec2(e,0.0),z))
       + texture(uShadow,vec3(q.xy+vec2(0.0,e),z))+texture(uShadow,vec3(q.xy-vec2(0.0,e),z));
    return s/6.0;
}
// Two faint rings round whoever wades.
vec3 wake(vec2 p) {
    vec2 d = p-uPlayer.xy; float r = length(d);
    if (r > 3.0) return vec3(0.0);
    float ring = cos(26.0*r-2.6*uPlayer.z)*exp2(-30.0*(r-0.24)*(r-0.24));
    return vec3(d/max(r,0.05)*0.30*ring,0.34*exp2(-160.0*(r-0.20)*(r-0.20)));
}
void main() {
    vec3 c = mapWater(uKind.x == 49, vWorld, normalize(vNormal), vColor, vUv, vTree/255.0, wake(vWorld.xz), uEye.xyz, uPlayer.z, uHome, windCloud(vWorld.xz));
    oColor = vec4(farAir(grade(c),vWorld),1.0);
}
)GLSL";

inline const char* kNatureFS = R"GLSL(#version 300 es
precision highp float;
precision highp int;
precision highp sampler2D;
precision highp sampler2DShadow;
precision highp sampler2DArray;
layout(std140) uniform Frame {
    mat4 uClip, uSun;      // view, and the sun's view for shadows
    vec4 uPlayer;          // x z, time, aspect
    vec4 uEye;
    vec4 uContacts[4];     // x z, 1/radius^2, strength. The last one is whoever the player talks to
    vec4 uAir;             // where this map lies in the plane of the wind, time, clouds
    vec4 uWindow;          // 1/size of the wind map
    vec4 uTracks[8];       // grass that was walked through: x z, strength, radius
};
uniform sampler2DShadow uShadow;
uniform sampler2D uWind;
#define saturate(x) clamp(x, 0.0, 1.0)
// The built-in leaves falling ramps undefined.
float ramp01(float a, float b, float x) { float t = clamp((x-a)/(b-a), 0.0, 1.0); return t*t*(3.0-2.0*t); }
#define smoothstep(a, b, x) ramp01(a, b, x)
const vec2 windWay = vec2(0.885, -0.465);
struct Lean { vec2 low, late, crown; float trod; };
Lean windAt(vec2 w) {
    vec4 a = textureLod(uWind, (w+uAir.xy)*uWindow.x, 0.0)*uWindow.y;
    return Lean(a.xy, a.xy*0.9, a.zw, 0.0);
}
float windLattice(ivec2 c, int k) {
    uint h = uint(c.x)*73856093u ^ uint(c.y)*19349663u ^ uint(k)*83492791u;
    h ^= h>>15u; h *= 0x2c1b3c6du; h ^= h>>12u; h *= 0x297a2d39u; h ^= h>>15u;
    return float(h>>8u)/16777216.0;
}
float windNoise(vec2 p, int k) {
    vec2 c = floor(p), u = p-c; u = u*u*(3.0-2.0*u); ivec2 i = ivec2(c);
    return mix(mix(windLattice(i,k),windLattice(i+ivec2(1,0),k),u.x),mix(windLattice(i+ivec2(0,1),k),windLattice(i+ivec2(1,1),k),u.x),u.y);
}
float windCloud(vec2 w) {
    if (uAir.w <= 0.0) return 1.0;
    vec2 q = w+uAir.xy-windWay*uAir.z*0.55;
    return 1.0-uAir.w*smoothstep(0.42,0.70,0.68*windNoise(q*0.115,61)+0.32*windNoise(q*0.29,62));
}
in vec3 vWorld;
centroid in vec3 vNormal;
centroid in vec3 vColor;
in vec2 vUv;
in float vTree;
layout(location=0) out vec4 oColor;
uniform sampler2D uSea;
uniform ivec4 uKind;
const vec3 natureKey = vec3(0.38630,0.81552,-0.42922);
float bump(float x) { return exp2(-1.4427*x*x); }
struct Swell { float f, height, breaking, strength; };
struct SeaPoint { vec2 q, seaward, chop, slope; float s; Swell w; vec4 a, b, fine; float broad, near; };
float softNoise(vec2 xy) {
    vec2 uv = floor(xy);
    vec4 x = uv.x + vec4(0.0,1.0,0.0,1.0);
    vec4 y = uv.y + vec4(0.0,0.0,1.0,1.0);
    vec4 salt = fract(x * 0.03773 + y * 0.1171);
    salt = fract((salt * 17.334 + 2.121) * salt * (salt + 17.61));
    vec2 f = fract(xy);
    f = f * f * (3.0 - 2.0 * f);
    vec2 row = mix(salt.xz, salt.yw, f.x);
    return mix(row.x, row.y, f.y);
}
float sunlight(vec3 p, vec3 n) {
    vec3 q = (uSun*vec4(p+n*0.022+vec3(0.0,0.012,0.0),1.0)).xyz*0.5+0.5;
    vec2 st = q.xy;
    if (any(lessThan(st,vec2(0.0))) || any(greaterThan(st,vec2(1.0)))) return 1.0;
    vec2 o = vec2(0.00074,0.00031);
    float s = texture(uShadow,vec3(st,q.z-0.0005))
            + texture(uShadow,vec3(st+o,q.z-0.0005))
            + texture(uShadow,vec3(st-o,q.z-0.0005))
            + texture(uShadow,vec3(st+vec2(-o.y,o.x),q.z-0.0005))
            + texture(uShadow,vec3(st-vec2(-o.y,o.x),q.z-0.0005));
    vec2 edge = min(st,1.0-st);
    return mix(1.0,0.2*s,smoothstep(0.0,0.05,min(edge.x,edge.y)));
}
float standing(vec2 p) {
    float o = 0.0;
    for (int i = 0; i < 4; ++i) {
        vec2 d = p-uContacts[i].xy;
        o = max(o,uContacts[i].w*exp(-dot(d,d)*uContacts[i].z));
    }
    return o;
}
vec3 skyGradient(vec3 ray) {
    float h = max(ray.y,0.0);
    vec3 c = mix(vec3(0.40,0.74,0.95),vec3(0.13,0.47,0.93),smoothstep(0.0,0.20,h));
    c = mix(c,vec3(0.055,0.27,0.80),smoothstep(0.14,0.80,h));
    float side = 0.5+0.5*ray.x;
    return c+vec3(0.30,0.16,0.03)*exp2(-26.0*h)*(0.35+0.65*side);
}
vec3 airLight(vec3 c, vec3 ray, float range, float extra) {
    
    float k = max(1.0-exp2(-0.0045*max(range-28.0,0.0)),0.42*extra);
    vec3 haze = vec3(0.17,0.47,0.86)+vec3(0.05,0.03,0.0)*(0.5+0.5*ray.x);
    return mix(c,haze,k);
}
float crest(float f) {
    return smoothstep(0.16,0.42,f)*(1.0-smoothstep(0.42,0.98,f));
}
Swell swellAt(vec2 q, float s, float t) {
    float bend = softNoise(q*0.29)+0.42*softNoise(q*0.81+3.7);
    float phase = s/2.7+0.58*bend+t*0.19;
    float n = floor(phase);
    Swell w;
    w.f = phase-n;
    w.strength = softNoise(vec2(q.x*0.33-q.y*0.07+n*7.31,n*3.17));
    float strong = smoothstep(0.22,0.74,w.strength);
    w.height = crest(w.f)*smoothstep(10.0,3.4,s)*smoothstep(-0.15,1.2,s)*(0.28+0.72*strong);
    w.breaking = smoothstep(0.30,0.62,w.strength)*smoothstep(5.2,2.4,s)*smoothstep(-0.1,0.5,s);
    return w;
}
vec2 scatter(vec2 cell) {
    uvec2 u = uvec2(ivec2(cell)+65536)*1664525u+1013904223u;
    u.x += u.y*1664525u; u.y += u.x*1664525u;
    u ^= u>>16u;
    u.x += u.y*1664525u; u.y += u.x*1664525u;
    u ^= u>>16u;
    return vec2(u&0xffffffu)/16777216.0;
}
vec3 scatter(vec3 cell) {
    uvec3 u = uvec3(ivec3(cell)+65536)*1664525u+1013904223u;
    u.x += u.y*u.z; u.y += u.z*u.x; u.z += u.x*u.y;
    u ^= u>>16u;
    u.x += u.y*u.z; u.y += u.z*u.x; u.z += u.x*u.y;
    return vec3(u&0xffffffu)/16777216.0;
}
float causticNet(vec2 p, float t) {
    p += 0.16*vec2(sin(p.y*2.1+t*0.8),sin(p.x*2.6-t*0.7));
    vec2 cell = floor(p), f = p-cell;
    float a = 9.0, b = 9.0;
    for (int y = -1; y <= 1; ++y) for (int x = -1; x <= 1; ++x) {
        vec2 o = vec2(x,y), h = scatter(cell+o);
        vec2 d = o+0.5+0.40*sin(t+6.2832*h)-f;
        float e = dot(d,d);
        if (e < a) { b = a; a = e; } else b = min(b,e);
    }
    float wall = sqrt(b)-sqrt(a);
    return exp2(-13.0*wall)+0.42*exp2(-3.6*wall);
}
vec4 pebbles(vec2 p, float scale, float crowd, float sun, float soft, inout float shade) {
    vec2 q = p*scale, cell = floor(q), f = q-cell;
    vec2 h = scatter(cell), k = scatter(cell+71.0);
    if (h.x > crowd) return vec4(0.0);
    float r = mix(0.10,0.25,k.x*k.x);
    vec2 d = f-mix(vec2(0.32),vec2(0.68),scatter(cell+19.0));
    float turn = 6.2832*h.y;
    vec2 e = vec2(d.x*cos(turn)+d.y*sin(turn),(d.y*cos(turn)-d.x*sin(turn))*(1.25+0.5*k.y));
    float rough = r*(1.0+0.13*sin(3.0*atan(e.y,e.x)+9.0*k.x));
    float l = length(e), edge = max(soft*scale,0.012);
    vec2 thrown = d+vec2(0.67,-0.74)*r*0.55;
    shade *= 1.0-0.50*sun*(1.0-smoothstep(r*0.55,r*1.25,length(thrown)));
    float cover = 1.0-smoothstep(rough-edge,rough+edge,l);
    vec2 away = d/max(length(d),1e-4)*min(l/rough,1.0);
    vec3 n = normalize(vec3(away.x,1.1-0.85*saturate(l/rough),away.y));
    vec3 c = mix(mix(vec3(0.30,0.25,0.27),vec3(0.62,0.50,0.40),k.x),vec3(0.90,0.84,0.72),step(0.72,k.y));
    float light = 0.42+0.85*sun*saturate(dot(n,natureKey));
    return vec4(c*mix(vec3(0.62,0.74,1.0),vec3(1.08,1.0,0.86),sun)*light,cover);
}
float rippleHeight(vec2 p, float s, float pitch) {
    float drift = 0.62*softNoise(p*vec2(0.42,0.62))+0.34*softNoise(p*vec2(1.3,1.9)+5.0)+0.13*softNoise(p*vec2(4.1,5.3)+2.0);
    float w = fract(s*pitch+2.4*drift);
    return smoothstep(0.0,0.34,w)*(1.0-smoothstep(0.34,1.0,w));
}
float ripplePatch(vec2 p) {
    return smoothstep(0.40,0.74,softNoise(p*vec2(0.50,0.72)+2.6))*smoothstep(0.20,0.76,softNoise(p*vec2(2.3,3.4)+9.0));
}
vec3 rippleRelief(vec2 p, float s, vec2 seaward, float pitch, float rise) {
    const float e = 0.012;
    float h = rippleHeight(p,s,pitch);
    vec2 g = vec2(rippleHeight(p+vec2(e,0.0),s+seaward.x*e,pitch),rippleHeight(p+vec2(0.0,e),s+seaward.y*e,pitch))-h;
    vec2 to = vec2(0.67,-0.74)*0.25/pitch;
    float high = rippleHeight(p+to,s+dot(to,seaward),pitch);
    return vec3(g*rise/e,1.0-0.21*smoothstep(0.10,0.75,high-h));
}
SeaPoint seaSkin(vec2 q, vec3 V, float range, float depth, float s, vec2 seaward, float t) {
    SeaPoint k;
    vec2 lean = V.xz/max(V.y,0.12), q0 = q;
    float s0 = s;
    k.w = swellAt(q,s,t);
    if (s < 11.0) {
        for (int i = 0; i < 2; ++i) {
            vec2 shift = lean*(k.w.height*0.13);
            q = q0+shift;
            s = s0+dot(shift,seaward);
            k.w = swellAt(q,s,t);
        }
    }
    k.s = s;
    k.q = q = q0;
    k.seaward = seaward;
    k.near = 1.0-smoothstep(16.0,46.0,range);
    k.a = vec4(texture(uSea,q*0.155+t*vec2(0.0060,0.0105)));
    k.b = vec4(texture(uSea,q.yx*0.37+t*vec2(0.0150,-0.0090)));
    k.fine = vec4(texture(uSea,q*0.93+t*vec2(-0.021,0.027)));
    float calm = mix(0.30,1.0,smoothstep(0.02,0.55,depth))*mix(0.10,1.0,exp2(-0.0022*max(range-12.0,0.0)*max(range-12.0,0.0)));
    k.chop = ((k.a.rg-0.5)*1.2+(k.b.gr-0.5)*0.95+(k.fine.rg-0.5)*0.55*k.near)*calm;
    float face = (crest(k.w.f+0.03)-crest(k.w.f-0.03))*16.0;
    k.slope = -seaward*face*k.w.height*0.55+k.chop*0.62;
    k.broad = softNoise(q*vec2(0.13,0.21)+5.1);
    return k;
}
float laceFoam(vec2 q, float cover, float t, float soft, inout float body) {
    float lace = 0.58*float(texture(uSea,q*0.30+t*vec2(0.004,0.010)).b)
               + 0.42*float(texture(uSea,q.yx*0.86-t*vec2(0.006,0.002)).b);
    float k = 1.04-cover;
    body = saturate((lace+0.10-k)*3.0);
    return smoothstep(k,k+0.10+soft,lace+0.10)*smoothstep(0.04,0.22,cover);
}
vec3 seaSurface(SeaPoint k, vec3 V, float range, float depth, vec3 under,
                         float lap, float sun, float t) {
    Swell w = k.w;
    vec2 q = k.q;
    vec3 N = normalize(vec3(-k.slope.x,1.0,-k.slope.y));
    float far = smoothstep(20.0,60.0,range);
    float d = max(depth+w.height*0.10,0.0);
    float path = d*(1.0+0.50/max(V.y,0.34));
    vec3 clear = exp(-vec3(1.38,0.200,0.150)*path);
    float veil = 1.0-exp(-0.50*path);
    float dab = d*(1.0+0.55*(k.broad-0.5)+0.16*(k.a.a-0.5)*(1.0-far));
    vec3 water = mix(vec3(0.030,0.70,0.66),vec3(0.004,0.44,0.66),smoothstep(0.35,1.5,dab));
    water = mix(water,vec3(0.003,0.190,0.50),smoothstep(1.3,3.4,dab));
    float lit = clamp(1.0+1.15*dot(N.xz,normalize(vec2(0.6,0.35))),0.55,1.7);
    float shade = mix(0.66,1.0,sun);
    vec3 c = under*clear*(1.0-0.86*veil)+water*veil*shade*lit;
    float glow = w.height*smoothstep(0.26,0.42,w.f)*(1.0-smoothstep(0.42,0.62,w.f));
    c += vec3(0.02,0.40,0.32)*glow*shade*0.8*smoothstep(0.1,0.4,d);
    c *= 1.0-0.22*smoothstep(0.10,0.27,w.f)*(1.0-smoothstep(0.27,0.36,w.f))*smoothstep(0.05,0.5,w.breaking+w.height);
    vec3 M = normalize(vec3(-k.chop.x*0.6,1.0,-k.chop.y*0.6));
    float fresnel = (0.02+0.62*pow(1.0-saturate(dot(M,V)),5.0))*(1.0-0.8*saturate(w.height*1.6));
    vec3 R = reflect(-V,M);
    R.y = abs(R.y);
    c = mix(c,skyGradient(R)*vec3(0.62,0.90,1.05),fresnel);
    vec3 H = normalize(V+normalize(vec3(0.30,0.62,-0.72)));
    vec2 want = H.xz/H.y, miss = want-N.xz/N.y+(k.fine.gr-0.5)*1.5;
    vec2 path2 = want+k.chop*0.5;
    float road = exp2(-2.6*dot(path2,path2))*smoothstep(0.5,3.0,k.s);
    float facet = float(texture(uSea,q*1.27-t*vec2(0.045,0.018)).b)*float(texture(uSea,q.yx*0.71+t*vec2(0.022,0.037)).b);
    float glint = smoothstep(0.79,0.84,facet)*exp2(-2.8*dot(miss,miss))*road*sun;
    c += vec3(2.6,2.45,2.1)*glint*mix(0.5,1.0,k.near);
    float ragged = 0.16*(k.b.a-0.5)+0.10*(k.broad-0.5);
    float lip = smoothstep(0.26,0.36,w.f+ragged)*(1.0-smoothstep(0.39,0.54,w.f+ragged));
    float wake = smoothstep(0.36,0.42,w.f)*(1.0-smoothstep(0.44,0.94,w.f));
    float cover = w.breaking*(0.74*lip+0.40*wake*(1.0-lip));
    cover = max(cover,0.34*w.breaking*smoothstep(2.0,0.6,k.s)*smoothstep(0.0,0.2,w.f)*(1.0-smoothstep(0.7,1.0,w.f)));
    cover = max(cover,lap*(0.50+0.22*sin(1.2*t+6.0*k.broad)));
    float body, soft = saturate(range*0.0016);
    float foam = laceFoam(q+0.5*k.chop,cover,t,soft,body);
    vec3 white = mix(vec3(0.70,0.92,0.97),vec3(1.16,1.16,1.10),saturate(body+0.3*(lit-1.0)));
    return mix(c,white*mix(vec3(0.46,0.68,0.88),vec3(1.0),sun),foam*0.95);
}
float footing(float drop, float s, inout vec3 c) {
    c = mix(c,vec3(0.98,0.82,0.50),smoothstep(0.06,0.42,drop));
    return min(drop*(1.4+6.0*drop),min(3.9,0.115*s+0.021*s*s));
}
vec3 groundLight(vec3 c, vec3 n, float sun, float contact) {
    float slant = clamp(1.0+2.1*(n.x*natureKey.x+n.z*natureKey.z)/(max(n.y,0.3)*natureKey.y),0.42,1.42);
    vec3 cool = c*vec3(0.41,0.455,0.51)+c*c*vec3(0.05,0.04,0.02);
    vec3 gold = c*vec3(1.12,1.03,0.82)+vec3(0.030,0.023,0.012);
    c = mix(cool*mix(1.0,slant,0.35),gold*slant,sun);
    return c*(1.0-contact*vec3(1.0,0.93,0.76));
}
vec3 dampSand(vec3 c, vec2 p, float s) {
    float damp = smoothstep(-2.7,-1.0,s+0.34*(softNoise(p*0.8)-0.5));
    return c*mix(vec3(1.0),vec3(0.80,0.765,0.75),damp);
}
vec3 hewn(vec3 p, inout vec3 n, float scale, float foot) {
    vec3 base = n, tint = vec3(1.0);
    float total = 0.0;
    for (int level = 0; level < 2; ++level) {
        float size = scale*(level > 0 ? 2.3 : 0.72), keep = 1.0-smoothstep(0.10,0.30,foot*size);
        if (keep <= 0.0) break;
        vec3 q = p*size*vec3(1.0,1.35,1.0);
        q += 0.22*vec3(softNoise(q.yz*1.3),softNoise(q.zx*1.3+4.0),softNoise(q.xy*1.3+8.0));
        vec3 cell = floor(q-0.5), id = vec3(0.0), next = vec3(0.0);
        float a = 9.0, b = 9.0;
        for (int i = 0; i < 8; ++i) {
            vec3 o = cell+vec3(float(i&1),float((i>>1)&1),float(i>>2)), d = o+0.18+0.64*scatter(o)-q;
            float e = dot(d,d);
            if (e < a) { b = a; next = id; a = e; id = o; } else if (e < b) { b = e; next = o; }
        }
        float seam = sqrt(b)-sqrt(a), wide = max(0.030,1.6*foot*size);
        vec3 own = scatter(id+31.0), h = mix(scatter(next+31.0),own,0.5+0.5*saturate(seam/max(0.05,2.4*foot*size)));
        vec3 tilt = h*2.0-1.0;
        tilt -= base*dot(tilt,base);
        n += tilt*(level > 0 ? 0.20 : 0.52)*keep;
        float line = 1.0-smoothstep(0.2*wide,wide,seam);
        float split = step(0.72,own.z);
        tint *= 1.0+keep*((level > 0 ? 0.04 : 0.20)*(h.y-0.5)*2.0+line*(split > 0.0 ? -0.26 : 0.13*saturate(0.4+base.y))*(level > 0 ? 0.25 : 1.0));
        total += keep;
    }
    float lift = (p.y+0.16*p.x+0.05*p.z+0.05*softNoise(p.xz*3.0))*scale*3.4, bed = fract(lift);
    float fade = (1.0-smoothstep(0.08,0.30,foot*scale*3.4))*(1.0-smoothstep(0.55,0.9,abs(base.y)));
    float hard = scatter(vec2(floor(lift),3.0)).x;
    n.y += fade*(0.34*(1.0-smoothstep(0.0,0.16,bed))-0.24*smoothstep(0.82,0.96,bed));
    tint *= 1.0+fade*(0.20*(hard-0.5)-0.34*smoothstep(0.86,0.95,bed)*(1.0-smoothstep(0.97,1.0,bed)));
    n = normalize(n);
    return mix(tint,tint*vec3(1.03,1.0,0.95),hard);
}
vec3 farAir(vec3 c, vec3 p) {
    float away = distance(p.xz, uPlayer.xy);
    return mix(c, vec3(0.40,0.66,0.95), 0.20*smoothstep(24.0,46.0,away)+0.32*smoothstep(52.0,120.0,away));
}
vec3 grade(vec3 c) { return min(c,0.68)+0.32*(1.0-exp(-max(c-0.68,0.0)/0.32)); }
// The sun's shadow on ordinary surfaces, softened by a small tent.
float softSun(vec3 p, bool person) {
    vec3 lift = person ? normalize(vec3(1.62,1.0,0.43))*0.5 : vec3(0.0,0.017,0.0);
    vec3 q = (uSun*vec4(p+lift,1.0)).xyz*0.5+0.5;
    if (any(lessThan(q.xy,vec2(0.0))) || any(greaterThan(q.xy,vec2(1.0)))) return 1.0;
    float z = q.z-0.0007, e = 0.0007;
    float s = 2.0*texture(uShadow,vec3(q.xy,z));
    s += texture(uShadow,vec3(q.xy+vec2(e,0.0),z))+texture(uShadow,vec3(q.xy-vec2(e,0.0),z))
       + texture(uShadow,vec3(q.xy+vec2(0.0,e),z))+texture(uShadow,vec3(q.xy-vec2(0.0,e),z));
    return s/6.0;
}
void main() {
    vec3 p = vWorld, n = normalize(vNormal), pigment = vColor, to = uEye.xyz-p;
    float range = length(to), extra = vTree/255.0, t = uPlayer.z;
    vec3 V = to/range;
    float sun = sunlight(p,n);
    if (uKind.x == 45) {
        vec3 N = dot(n,V) < 0.0 ? -n : n;
        float direct = saturate(0.42+0.58*dot(N,natureKey)), through = saturate(dot(-N,natureKey))*0.55;
        vec3 cool = pigment*vec3(0.20,0.46,0.58)*(0.72+0.28*n.y)+vec3(0.002,0.014,0.024);
        vec3 gold = pigment*(vec3(1.46,1.17,0.44)*direct+vec3(0.95,1.02,0.20)*through);
        float gloss = pow(saturate(dot(N,normalize(V+natureKey))),18.0)*vUv.y;
        oColor = vec4(grade(airLight((cool+gold*sun+vec3(0.30,0.32,0.22)*gloss*sun)*mix(0.42,1.0,extra),-V,range,0.0)),1.0);
        return;
    }
    float contact = standing(p.xz), foot = range*0.00075;
    vec3 c = pigment;
    if (uKind.x == 44) {
        c *= hewn(p,n,3.4,foot);
        c *= 1.0+0.10*(softNoise(p.xz*61.0+p.y*47.0)-0.5)*(1.0-smoothstep(5.0,11.0,range));
    } else if (vUv.y > 0.0) {
        float lift = vUv.x*8.5+0.24*sin(vUv.y*12.5664+vUv.x*3.0)+0.5*softNoise(vec2(vUv.x*2.3,vUv.y*7.0));
        float ring = fract(lift), deep = 0.55+0.75*softNoise(vec2(floor(lift)*3.7,vUv.y*5.0));
        float seen = 1.0-smoothstep(0.12,0.45,foot*8.5);
        c *= 1.0-seen*deep*0.42*smoothstep(0.70,0.86,ring)*(1.0-smoothstep(0.93,1.0,ring))+seen*0.08*smoothstep(0.0,0.1,ring)*(1.0-smoothstep(0.1,0.4,ring));
        c *= 1.0+0.20*(softNoise(vec2(vUv.y*46.0,vUv.x*2.1))-0.5);
    }
    float direct = saturate(0.10+1.02*dot(n,natureKey));
    vec3 sky = vec3(0.34,0.47,0.76)*(0.62+0.38*n.y), bounce = vec3(0.30,0.20,0.10)*saturate(0.5-0.6*n.y);
    c = c*((sky+bounce)*mix(0.35,1.0,extra)+vec3(1.42,1.18,0.84)*direct*sun);
    c *= 1.0-0.6*contact;
    const float level = -0.105;
    if (p.y < level && uKind.x == 44 && vUv.y > 0.0) {
        float drop = level-p.y, deep = footing(drop,vUv.x,c);
        SeaPoint k = seaSkin(p.xz+V.xz/max(V.y,0.12)*drop,V,range,deep,vUv.x,vec2(0.0,-1.0),t);
        c *= 1.0+1.3*causticNet(p.xz*1.75+p.y,t*0.9+0.7)*exp2(-1.2*drop)*sun*smoothstep(0.02,0.2,drop);
        c = mix(c*0.7,seaSurface(k,V,range,deep,c,0.8*bump(drop/0.05),sun,t),smoothstep(0.0,0.015,drop));
    }
    oColor = vec4(grade(airLight(c,-V,range,0.0)),1.0);
}
)GLSL";

inline const char* kSoilFS = R"GLSL(#version 300 es
precision highp float;
precision highp int;
precision highp sampler2D;
precision highp sampler2DShadow;
precision highp sampler2DArray;
layout(std140) uniform Frame {
    mat4 uClip, uSun;      // view, and the sun's view for shadows
    vec4 uPlayer;          // x z, time, aspect
    vec4 uEye;
    vec4 uContacts[4];     // x z, 1/radius^2, strength. The last one is whoever the player talks to
    vec4 uAir;             // where this map lies in the plane of the wind, time, clouds
    vec4 uWindow;          // 1/size of the wind map
    vec4 uTracks[8];       // grass that was walked through: x z, strength, radius
};
uniform sampler2DShadow uShadow;
uniform sampler2D uWind;
#define saturate(x) clamp(x, 0.0, 1.0)
// The built-in leaves falling ramps undefined.
float ramp01(float a, float b, float x) { float t = clamp((x-a)/(b-a), 0.0, 1.0); return t*t*(3.0-2.0*t); }
#define smoothstep(a, b, x) ramp01(a, b, x)
const vec2 windWay = vec2(0.885, -0.465);
struct Lean { vec2 low, late, crown; float trod; };
Lean windAt(vec2 w) {
    vec4 a = textureLod(uWind, (w+uAir.xy)*uWindow.x, 0.0)*uWindow.y;
    return Lean(a.xy, a.xy*0.9, a.zw, 0.0);
}
float windLattice(ivec2 c, int k) {
    uint h = uint(c.x)*73856093u ^ uint(c.y)*19349663u ^ uint(k)*83492791u;
    h ^= h>>15u; h *= 0x2c1b3c6du; h ^= h>>12u; h *= 0x297a2d39u; h ^= h>>15u;
    return float(h>>8u)/16777216.0;
}
float windNoise(vec2 p, int k) {
    vec2 c = floor(p), u = p-c; u = u*u*(3.0-2.0*u); ivec2 i = ivec2(c);
    return mix(mix(windLattice(i,k),windLattice(i+ivec2(1,0),k),u.x),mix(windLattice(i+ivec2(0,1),k),windLattice(i+ivec2(1,1),k),u.x),u.y);
}
float windCloud(vec2 w) {
    if (uAir.w <= 0.0) return 1.0;
    vec2 q = w+uAir.xy-windWay*uAir.z*0.55;
    return 1.0-uAir.w*smoothstep(0.42,0.70,0.68*windNoise(q*0.115,61)+0.32*windNoise(q*0.29,62));
}
in vec3 vWorld;
centroid in vec3 vNormal;
centroid in vec3 vColor;
in vec2 vUv;
in float vTree;
layout(location=0) out vec4 oColor;
uniform sampler2DArray uField;
uniform vec4 uSeat, uRect;
float value(vec2 p);
vec4 corners(vec2 i) {
  return fract(sin(vec4(dot(i, vec2(12.7, 31.1)),
                          dot(i + vec2(1.0, 0.0), vec2(12.7, 31.1)),
                          dot(i + vec2(0.0, 1.0), vec2(12.7, 31.1)),
                          dot(i + 1.0, vec2(12.7, 31.1)))) *
               4375.5);
}
vec3 stroke(vec2 k) {
  return fract(
      sin(vec3(dot(k, vec2(12.7, 31.1)), dot(k, vec2(26.9, 18.3)),
                 dot(k, vec2(41.3, 7.7)))) *
      4375.5);
}
vec3 stones(vec2 c, bool gravel) {
  if (gravel)
    return vec3(value(c * 5.3 + 1.5), value(c * 2.9 + 6.5),
                  value(c * 4.1 + 8.5));
  return vec3(value(c * 7.3 + 0.5), value(c * 3.1 + 9.5),
                value(c * 5.7 + 2.5));
}
float value(vec2 p) {
    vec2 i = floor(p), u = p-i; u = u*u*(3.0-2.0*u); vec4 h = corners(i);
    return mix(mix(h.x,h.y,u.x),mix(h.z,h.w,u.x),u.y);
}
const vec3 key = vec3(0.8300,0.5124,0.2203);
#define LOOK_GRASS vec3(0.0240,0.0880,0.0220),vec3(0.0580,0.1720,0.0280),vec3(0.1450,0.3050,0.0360),vec3(0.2900,0.4600,0.0480),vec3(0.4600,0.5950,0.0680),vec3(0.7000,0.7450,0.1400)
#define LOOK_TALL vec3(0.0060,0.0520,0.0420),vec3(0.0110,0.1050,0.0700),vec3(0.0200,0.1950,0.1120),vec3(0.0420,0.3050,0.1550),vec3(0.1250,0.4500,0.2000),vec3(0.3700,0.6700,0.2400)
#define LOOK_BARK vec3(0.0350,0.0240,0.0360),vec3(0.3600,0.2150,0.1300)
#define LOOK_COOL vec3(0.9200,1.0000,1.0500)
#define LOOK_WARM vec3(1.0500,1.0000,0.9000)
#define LOOK_BROAD0 0.2400
#define LOOK_BROAD1 0.0800
#define LOOK_BROAD2 0.1000
#define LOOK_BROAD3 0.2800
#define LOOK_BAND0 0.0300
#define LOOK_BAND1 0.1500
#define LOOK_ACCENT 0.6500
#define LOOK_PALE 0.3000
#define LOOK_CLOUD 0.4600
#define LOOK_FLECK 0.7500
#define LOOK_LEAF vec3(0.0072,0.0452,0.0156),vec3(0.0256,0.0992,0.0248),vec3(0.0729,0.1810,0.0343),vec3(0.1641,0.2807,0.0449),vec3(0.3148,0.4057,0.0675),vec3(0.5439,0.5555,0.1188)
#define LOOK_LEAVES vec3(0.0045,0.0511,0.0149),vec3(0.0104,0.0999,0.0224),vec3(0.0338,0.1685,0.0332),vec3(0.0872,0.2468,0.0384),vec3(0.2144,0.3629,0.0443),vec3(0.4956,0.5216,0.0826),  vec3(0.1634,0.0296,0.0890),vec3(0.3908,0.0597,0.1744),vec3(0.6915,0.1292,0.2796),vec3(0.9005,0.2642,0.3752),vec3(1.0272,0.4663,0.4544),vec3(1.0446,0.7044,0.5145),  vec3(0.0152,0.0361,0.0112),vec3(0.0347,0.0698,0.0151),vec3(0.0729,0.1172,0.0213),vec3(0.1360,0.1804,0.0310),vec3(0.2446,0.2707,0.0497),vec3(0.4507,0.4062,0.0980),  vec3(0.0038,0.0436,0.0203),vec3(0.0039,0.0888,0.0317),vec3(0.0155,0.1471,0.0419),vec3(0.0500,0.2223,0.0484),vec3(0.1477,0.3203,0.0537),vec3(0.3776,0.4540,0.0748),  vec3(0.0471,0.0345,0.0065),vec3(0.1010,0.0683,0.0070),vec3(0.1796,0.1205,0.0092),vec3(0.2784,0.1974,0.0152),vec3(0.4089,0.3165,0.0351),vec3(0.5740,0.4944,0.0995)
#define LOOK_BUSH vec3(0.0072,0.0452,0.0156),vec3(0.0256,0.0992,0.0248),vec3(0.0729,0.1810,0.0343),vec3(0.1641,0.2807,0.0449),vec3(0.3148,0.4057,0.0675),vec3(0.5439,0.5555,0.1188)
vec3 ramp(float t, vec3 a, vec3 b, vec3 c, vec3 d, vec3 e, vec3 g) {
    float x = saturate(t)*5.0; vec3 o = mix(a,b,saturate(x)); o = mix(o,c,saturate(x-1.0)); o = mix(o,d,saturate(x-2.0));
    o = mix(o,e,saturate(x-3.0)); return mix(o,g,saturate(x-4.0));
}
vec3 grassTone(float t) { return ramp(t,LOOK_GRASS); }
vec3 tallTone(float t) { return ramp(t,LOOK_TALL); }
const vec3 leaves[30] = vec3[30](LOOK_LEAVES);
const vec3 bushes[6] = vec3[6](LOOK_BUSH);
vec3 leafTone(float t, int kind) { float x = clamp(t,0.0,0.999)*5.0; int i = int(x); return kind > 4 ? mix(bushes[i],bushes[i+1],x-float(i)) : mix(leaves[kind*6+i],leaves[kind*6+i+1],x-float(i)); }
vec3 shaded(vec3 c, float s, float under, float foot) { float k = max(under*(1.0-s)*0.85,foot*mix(1.0,0.80,s)); return c*mix(vec3(1.0),vec3(0.42,0.56,0.70),k); }
vec3 roadTone(float t) {
    return ramp(t,vec3(0.1200,0.0820,0.0650),vec3(0.2050,0.1280,0.0660),vec3(0.3550,0.2120,0.0840),vec3(0.5900,0.3280,0.0920),vec3(0.8100,0.4250,0.1040),vec3(0.8900,0.5600,0.1900)); }
float sunAt(vec3 p, float wide, float bias) {
    vec3 q = (uSun*vec4(p,1.0)).xyz*0.5+0.5; vec2 st = q.xy; float z = q.z-bias;
    vec2 o = vec2(0.00062,0.00030)*wide, r = vec2(-o.y,o.x);
    return 0.2*(texture(uShadow,vec3(st,z))+texture(uShadow,vec3(st+o,z))+texture(uShadow,vec3(st-o,z))
               +texture(uShadow,vec3(st+r,z))+texture(uShadow,vec3(st-r,z)));
}
vec3 climate(vec3 c, float k) { return c*mix(LOOK_COOL,LOOK_WARM,smoothstep(0.25,0.75,k)); }
float broad(float L, float s) { return LOOK_BROAD0+LOOK_BROAD1*L+s*(LOOK_BROAD2+LOOK_BROAD3*L); }
float flecks(vec2 w, vec2 lean, float t) {
  vec2 q = w * 3.6 + lean * 2.6 +
             0.25 * vec2(value(w * 0.6 + t * 0.35),
                           value(w * 0.6 - t * 0.31));
  return smoothstep(0.56, 0.80,
                    0.62 * value(q) +
                        0.38 * value(q * 1.9 + 4.0)) *
         smoothstep(0.30, 0.62, value(w * 0.8 + 20.0));
}
struct Spot { vec3 world; float road, cover, tall, dry, under; };
vec3 farAir(vec3 c, vec3 p) {
    float away = distance(p.xz, uPlayer.xy);
    return mix(c, vec3(0.40,0.66,0.95), 0.20*smoothstep(24.0,46.0,away)+0.32*smoothstep(52.0,120.0,away));
}
vec3 grade(vec3 c) { return min(c,0.68)+0.32*(1.0-exp(-max(c-0.68,0.0)/0.32)); }
void main() {
  if (uSeat.w > 0.0 && vWorld.z < uSeat.y - 0.5) discard;
  vec2 uv = (vWorld.xz - uSeat.xy - uRect.xy) / uRect.zw;
  vec4 q4 = texture(uField, vec3(uv,0.0)), q5 = texture(uField, vec3(uv,1.0));
  float foot = texture(uField, vec3(uv,2.0)).x; 
  Spot g = Spot(vWorld, q4.x * 2.0 - 1.0, q5.x, q4.z, q4.w, q4.y);
  vec3 n = normalize(vNormal);
  vec2 w = g.world.xz;
  float fleck = g.under > 0.0 ? g.under * flecks(w, windAt(w).crown, uAir.z)
                              : 0.0;
  float shade = windCloud(w);
  
  float d = g.road, grass;
  if (d > 0.24)
    grass = 1.0;
  else if (d < -0.45)
    grass = 0.0;
  else {
    d = g.road + 0.16 * (value(w * 2.6) - 0.5) +
        0.10 *
            (value(w * vec2(9.0, 6.0) + 7.0) -
             0.5);
    grass = smoothstep(-0.03, 0.05,
                       d + 0.10 * (value(w * vec2(17.0, 12.0)) - 0.5));
  }
  
  float s = 0.0;
  if (grass < 1.0 || g.under > 0.0 || foot > 0.0 || n.y < 0.80) {
    vec3 lift = g.world + n * 0.02;
    s = max((sunAt(lift, 4.0, 0.0006) +
             sunAt(lift + vec3(0.05, 0.0, 0.04), 9.0, 0.0009) +
             sunAt(lift - vec3(0.05, 0.0, 0.04), 9.0, 0.0009)) /
                3.0,
            LOOK_FLECK * fleck) *
        shade;
  }
  float slope = mix(0.97, saturate(dot(n, key) * 1.9), 0.40);
  
  float edge = fwidth(w.x) * 2.6, fe = fwidth(w.x) * 2.3;
  vec3 green = vec3(0.0), earth = vec3(0.0);
  if (grass > 0.0) {
    float s2 = max(sunAt(vec3(g.world.x, g.world.y + 0.55, g.world.z), 3.0, 0.0012),
                   LOOK_FLECK * fleck) *
               shade,
          L = g.dry;
    vec2 crosswind = vec2(w.x * 0.86 - w.y * 0.51, w.x * 0.51 + w.y * 0.86);
    float t = broad(L, s2) - 0.10 - 0.10 * LOOK_ACCENT +
              0.05 * (value(vec2(crosswind.x * 4.0, crosswind.y * 17.0)) -
                      0.5);
    green = climate(mix(grassTone(t), tallTone(t), g.tall), g.cover);
  }
  if (grass < 1.0) {
    float worn = smoothstep(
        -0.16, -0.62,
        g.road + 0.22 * (value(w * vec2(0.9, 1.2) + 3.0) -
                         0.5)); 
    float r = 0.37 + 0.47 * s * slope + 0.07 * worn +
              0.09 * (value(w * vec2(0.8, 1.3) + 3.0) - 0.5) +
              0.05 * (value(w * vec2(2.6, 4.1) + 17.0) - 0.5) *
                  (1.0 - 0.5 * worn);
    vec2 a1 = vec2(w.x * 0.93 + w.y * 0.36, w.y * 0.93 - w.x * 0.36);
    float sweep =
        value(a1 * vec2(1.1, 3.4) + 31.0) +
        0.20 *
            (value(w * vec2(8.0, 4.0)) - 0.5);
    r += 0.045 * smoothstep(0.56, 0.66, sweep) -
         0.045 * smoothstep(0.36, 0.27, sweep);
    r -= 0.07 * smoothstep(-0.17, -0.02, d); 
    vec2 gc = floor(w * 7.0), gi = fract(w * 7.0) - 0.5;
    vec3 gravel = stones(gc, true);
    float ga = gravel.x, gb = gravel.y;
    gi -= 0.3 * vec2(ga - 0.5, gb - 0.5);
    float grain = step(0.78 - 0.16 * (1.0 - worn), gravel.z) * step(d, -0.05) *
                  smoothstep(0.02, -0.04,
                             length(gi * vec2(1.0, 1.4)) - 0.06 - 0.12 * gb);
    r += grain * (0.10 * (gi.x - gi.y) * 6.0 * s - 0.05 * (1.0 - ga));
    vec2 cell = floor(w * 2.6), in2 = fract(w * 2.6) - 0.5;
    vec3 cobble = stones(cell, false);
    float a = cobble.x, e = cobble.y;
    in2 -= 0.25 * vec2(a - 0.5, e - 0.5);
    float stone = length(in2 * vec2(1.0, 1.35 + 0.5 * e)) - 0.07 - 0.12 * a;
    float has = step(0.70, cobble.z) * step(d, -0.16);
    float body = has * smoothstep(edge, -edge, stone),
          under = has * smoothstep(0.07, -0.02,
                                   length((in2 + vec2(0.05, 0.02)) *
                                          vec2(1.0, 1.35 + 0.5 * e)) -
                                       0.07 - 0.12 * a);
    
    float inside = smoothstep(-0.10, -0.30, d),
          patchy = value(w * vec2(1.5, 2.1) + 53.0) +
                   0.16 * (value(w * vec2(6.0, 8.0) + 5.0) -
                           0.5);
    r += inside * (0.050 * smoothstep(0.55, 0.62, patchy) -
                   0.050 * smoothstep(0.40, 0.34, patchy));
    vec2 fw = w * vec2(1.9, 2.7);
    fw.x += 0.5 * mod(abs(floor(fw.y)), 2.0);
    vec2 fc = floor(fw);
        vec3 fh = stroke(fc);
    vec2 fi = fract(fw) - 0.5 - 0.20 * (fh.xy - 0.5);
    float laid = inside * step(0.30, fh.y) *
                 smoothstep(0.44, 0.50,
                            value(w * vec2(0.55, 0.75) + 71.0) +
                                0.12 * (fh.z - 0.5));
    float level = 0.0;
    if (laid > 0.0) {
      float fr = 0.20 + 0.17 * fh.z, turn = 6.28 * fh.x,
            ang = atan(fi.y, fi.x);
      float slab = length(fi) - fr * (1.0 + 0.13 * sin(3.0 * ang + turn) +
                                      0.07 * sin(5.0 * ang - turn));
      r -= laid * 0.085 * smoothstep(0.055, 0.0, abs(slab - 0.012)) *
           saturate(
               0.45 +
               1.6 * (fi.x + fi.y)); 
      level = laid * smoothstep(fe, -fe, slab);
      r += level * (0.070 + 0.070 * (fh.x - 0.5) + 0.05 * (fi.x - fi.y) * s);
    }
    earth = mix(roadTone(r - 0.10 * under) *
                    mix(vec3(1.0), vec3(0.96, 0.99, 1.10), level),
                roadTone(r + 0.05 + 0.10 * (in2.x - in2.y) * s) *
                    vec3(0.93, 0.97, 1.06),
                body);
    earth *= q5.yzw * (255.0 / 128.0);
  }
  vec3 c = shaded(mix(earth, green, grass), s, g.under, foot);
  
  float bare = smoothstep(0.80, 0.62, n.y),
        lit = saturate(dot(n, key) * 1.3) * s;
  if (bare > 0.0) {
    vec3 bankTone = roadTone(
        0.22 + 0.42 * lit +
        0.10 * (value(vec2(w.x * 3.1 + w.y * 2.0, g.world.y * 9.0)) -
                0.5) +
        0.10 * n.y);
    c = mix(c, bankTone, bare);
  }
  float hide = 0.0;
  for (int i = 0; i < 4; ++i) {
    vec2 e = w - uContacts[i].xy;
    hide = max(hide, uContacts[i].w * exp(-dot(e, e) * uContacts[i].z));
  }
  c *= 1.0 - 0.75 * hide * vec3(1.0, 0.93, 0.80);
  oColor = vec4(c, 1.0);
}
)GLSL";

inline const char* kTuftVS = R"GLSL(#version 300 es
precision highp float;
precision highp int;
precision highp sampler2D;
precision highp sampler2DShadow;
precision highp sampler2DArray;
layout(std140) uniform Frame {
    mat4 uClip, uSun;      // view, and the sun's view for shadows
    vec4 uPlayer;          // x z, time, aspect
    vec4 uEye;
    vec4 uContacts[4];     // x z, 1/radius^2, strength. The last one is whoever the player talks to
    vec4 uAir;             // where this map lies in the plane of the wind, time, clouds
    vec4 uWindow;          // 1/size of the wind map
    vec4 uTracks[8];       // grass that was walked through: x z, strength, radius
};
uniform sampler2DShadow uShadow;
uniform sampler2D uWind;
#define saturate(x) clamp(x, 0.0, 1.0)
// The built-in leaves falling ramps undefined.
float ramp01(float a, float b, float x) { float t = clamp((x-a)/(b-a), 0.0, 1.0); return t*t*(3.0-2.0*t); }
#define smoothstep(a, b, x) ramp01(a, b, x)
const vec2 windWay = vec2(0.885, -0.465);
struct Lean { vec2 low, late, crown; float trod; };
Lean windAt(vec2 w) {
    vec4 a = textureLod(uWind, (w+uAir.xy)*uWindow.x, 0.0)*uWindow.y;
    return Lean(a.xy, a.xy*0.9, a.zw, 0.0);
}
float windLattice(ivec2 c, int k) {
    uint h = uint(c.x)*73856093u ^ uint(c.y)*19349663u ^ uint(k)*83492791u;
    h ^= h>>15u; h *= 0x2c1b3c6du; h ^= h>>12u; h *= 0x297a2d39u; h ^= h>>15u;
    return float(h>>8u)/16777216.0;
}
float windNoise(vec2 p, int k) {
    vec2 c = floor(p), u = p-c; u = u*u*(3.0-2.0*u); ivec2 i = ivec2(c);
    return mix(mix(windLattice(i,k),windLattice(i+ivec2(1,0),k),u.x),mix(windLattice(i+ivec2(0,1),k),windLattice(i+ivec2(1,1),k),u.x),u.y);
}
float windCloud(vec2 w) {
    if (uAir.w <= 0.0) return 1.0;
    vec2 q = w+uAir.xy-windWay*uAir.z*0.55;
    return 1.0-uAir.w*smoothstep(0.42,0.70,0.68*windNoise(q*0.115,61)+0.32*windNoise(q*0.29,62));
}
layout(location=0) in vec4 aA;   // root x z, place along the blade, side
layout(location=1) in vec4 aB;   // height, width, outward, phase
layout(location=2) in vec4 aC;
layout(location=3) in vec4 iAt;
layout(location=4) in vec4 iForm;
layout(location=5) in vec4 iTone;
layout(location=6) in vec4 iMore;
layout(location=7) in vec4 iHang;
uniform vec4 uSeat, uRect, uMore;
out vec3 oColor;
float value(vec2 p);
vec4 corners(vec2 i) {
  return fract(sin(vec4(dot(i, vec2(12.7, 31.1)),
                          dot(i + vec2(1.0, 0.0), vec2(12.7, 31.1)),
                          dot(i + vec2(0.0, 1.0), vec2(12.7, 31.1)),
                          dot(i + 1.0, vec2(12.7, 31.1)))) *
               4375.5);
}
vec3 stroke(vec2 k) {
  return fract(
      sin(vec3(dot(k, vec2(12.7, 31.1)), dot(k, vec2(26.9, 18.3)),
                 dot(k, vec2(41.3, 7.7)))) *
      4375.5);
}
vec3 stones(vec2 c, bool gravel) {
  if (gravel)
    return vec3(value(c * 5.3 + 1.5), value(c * 2.9 + 6.5),
                  value(c * 4.1 + 8.5));
  return vec3(value(c * 7.3 + 0.5), value(c * 3.1 + 9.5),
                value(c * 5.7 + 2.5));
}
float value(vec2 p) {
    vec2 i = floor(p), u = p-i; u = u*u*(3.0-2.0*u); vec4 h = corners(i);
    return mix(mix(h.x,h.y,u.x),mix(h.z,h.w,u.x),u.y);
}
const vec3 key = vec3(0.8300,0.5124,0.2203);
#define LOOK_GRASS vec3(0.0240,0.0880,0.0220),vec3(0.0580,0.1720,0.0280),vec3(0.1450,0.3050,0.0360),vec3(0.2900,0.4600,0.0480),vec3(0.4600,0.5950,0.0680),vec3(0.7000,0.7450,0.1400)
#define LOOK_TALL vec3(0.0060,0.0520,0.0420),vec3(0.0110,0.1050,0.0700),vec3(0.0200,0.1950,0.1120),vec3(0.0420,0.3050,0.1550),vec3(0.1250,0.4500,0.2000),vec3(0.3700,0.6700,0.2400)
#define LOOK_BARK vec3(0.0350,0.0240,0.0360),vec3(0.3600,0.2150,0.1300)
#define LOOK_COOL vec3(0.9200,1.0000,1.0500)
#define LOOK_WARM vec3(1.0500,1.0000,0.9000)
#define LOOK_BROAD0 0.2400
#define LOOK_BROAD1 0.0800
#define LOOK_BROAD2 0.1000
#define LOOK_BROAD3 0.2800
#define LOOK_BAND0 0.0300
#define LOOK_BAND1 0.1500
#define LOOK_ACCENT 0.6500
#define LOOK_PALE 0.3000
#define LOOK_CLOUD 0.4600
#define LOOK_FLECK 0.7500
#define LOOK_LEAF vec3(0.0072,0.0452,0.0156),vec3(0.0256,0.0992,0.0248),vec3(0.0729,0.1810,0.0343),vec3(0.1641,0.2807,0.0449),vec3(0.3148,0.4057,0.0675),vec3(0.5439,0.5555,0.1188)
#define LOOK_LEAVES vec3(0.0045,0.0511,0.0149),vec3(0.0104,0.0999,0.0224),vec3(0.0338,0.1685,0.0332),vec3(0.0872,0.2468,0.0384),vec3(0.2144,0.3629,0.0443),vec3(0.4956,0.5216,0.0826),  vec3(0.1634,0.0296,0.0890),vec3(0.3908,0.0597,0.1744),vec3(0.6915,0.1292,0.2796),vec3(0.9005,0.2642,0.3752),vec3(1.0272,0.4663,0.4544),vec3(1.0446,0.7044,0.5145),  vec3(0.0152,0.0361,0.0112),vec3(0.0347,0.0698,0.0151),vec3(0.0729,0.1172,0.0213),vec3(0.1360,0.1804,0.0310),vec3(0.2446,0.2707,0.0497),vec3(0.4507,0.4062,0.0980),  vec3(0.0038,0.0436,0.0203),vec3(0.0039,0.0888,0.0317),vec3(0.0155,0.1471,0.0419),vec3(0.0500,0.2223,0.0484),vec3(0.1477,0.3203,0.0537),vec3(0.3776,0.4540,0.0748),  vec3(0.0471,0.0345,0.0065),vec3(0.1010,0.0683,0.0070),vec3(0.1796,0.1205,0.0092),vec3(0.2784,0.1974,0.0152),vec3(0.4089,0.3165,0.0351),vec3(0.5740,0.4944,0.0995)
#define LOOK_BUSH vec3(0.0072,0.0452,0.0156),vec3(0.0256,0.0992,0.0248),vec3(0.0729,0.1810,0.0343),vec3(0.1641,0.2807,0.0449),vec3(0.3148,0.4057,0.0675),vec3(0.5439,0.5555,0.1188)
vec3 ramp(float t, vec3 a, vec3 b, vec3 c, vec3 d, vec3 e, vec3 g) {
    float x = saturate(t)*5.0; vec3 o = mix(a,b,saturate(x)); o = mix(o,c,saturate(x-1.0)); o = mix(o,d,saturate(x-2.0));
    o = mix(o,e,saturate(x-3.0)); return mix(o,g,saturate(x-4.0));
}
vec3 grassTone(float t) { return ramp(t,LOOK_GRASS); }
vec3 tallTone(float t) { return ramp(t,LOOK_TALL); }
const vec3 leaves[30] = vec3[30](LOOK_LEAVES);
const vec3 bushes[6] = vec3[6](LOOK_BUSH);
vec3 leafTone(float t, int kind) { float x = clamp(t,0.0,0.999)*5.0; int i = int(x); return kind > 4 ? mix(bushes[i],bushes[i+1],x-float(i)) : mix(leaves[kind*6+i],leaves[kind*6+i+1],x-float(i)); }
vec3 shaded(vec3 c, float s, float under, float foot) { float k = max(under*(1.0-s)*0.85,foot*mix(1.0,0.80,s)); return c*mix(vec3(1.0),vec3(0.42,0.56,0.70),k); }
vec3 roadTone(float t) {
    return ramp(t,vec3(0.1200,0.0820,0.0650),vec3(0.2050,0.1280,0.0660),vec3(0.3550,0.2120,0.0840),vec3(0.5900,0.3280,0.0920),vec3(0.8100,0.4250,0.1040),vec3(0.8900,0.5600,0.1900)); }
float sunAt(vec3 p, float wide, float bias) {
    vec3 q = (uSun*vec4(p,1.0)).xyz*0.5+0.5; vec2 st = q.xy; float z = q.z-bias;
    vec2 o = vec2(0.00062,0.00030)*wide, r = vec2(-o.y,o.x);
    return 0.2*(texture(uShadow,vec3(st,z))+texture(uShadow,vec3(st+o,z))+texture(uShadow,vec3(st-o,z))
               +texture(uShadow,vec3(st+r,z))+texture(uShadow,vec3(st-r,z)));
}
vec3 climate(vec3 c, float k) { return c*mix(LOOK_COOL,LOOK_WARM,smoothstep(0.25,0.75,k)); }
float broad(float L, float s) { return LOOK_BROAD0+LOOK_BROAD1*L+s*(LOOK_BROAD2+LOOK_BROAD3*L); }
float flecks(vec2 w, vec2 lean, float t) {
  vec2 q = w * 3.6 + lean * 2.6 +
             0.25 * vec2(value(w * 0.6 + t * 0.35),
                           value(w * 0.6 - t * 0.31));
  return smoothstep(0.56, 0.80,
                    0.62 * value(q) +
                        0.38 * value(q * 1.9 + 4.0)) *
         smoothstep(0.30, 0.62, value(w * 0.8 + 20.0));
}
struct Blade { vec4 a, b, c; };
struct Tuft { vec4 at, form, tone, more; };
Tuft grown(out vec2 hang) {
    vec4 form = iForm/255.0; Tuft g;
    g.at = vec4(iAt.x/256.0+uRect.x+uSeat.x,iAt.y/512.0-64.0,iAt.z/256.0+uRect.y+uSeat.y,iAt.w/16384.0);
    g.form = vec4(form.x*0.6,form.y*6.2832,form.z,form.w*0.6);
    g.tone = vec4((iTone.x-128.0)/127.0,iTone.y/255.0,iTone.z/255.0,(iTone.w-128.0)/127.0);
    g.more = vec4((iMore.xy-128.0)/63.0,iMore.zw/255.0); hang = (iHang.xy-128.0)/42.0; return g;
}
vec3 tuftPoint(Blade b, Tuft g, vec2 hang, Lean w, inout vec3 dome, inout float rel) {
    float t = b.a.z, H = g.at.w*b.b.x, R = g.form.x;
    float cy = cos(g.form.y), sy = sin(g.form.y);
    vec2 root = vec2(b.a.x*cy-b.a.y*sy,b.a.x*sy+b.a.y*cy), away = vec2(b.c.x*cy-b.c.y*sy,b.c.x*sy+b.c.y*cy);
    float reach = smoothstep(0.12,0.62,g.at.w), give = mix(0.55,1.25,reach), blow = length(w.low), id = b.b.w*37.0+g.tone.w*91.0;
    vec2 lean = vec2(0.80,-0.42)*g.form.w*0.80+mix(w.low,w.late,reach)*give*(0.78+0.44*fract(id*3.7));
    lean += (1.0-0.85*0.0)*t*(0.05+0.34*blow)*vec2(value(vec2(id,uAir.z*3.1))-0.5,value(vec2(id+40.0,uAir.z*2.7))-0.5);
    vec2 go = away*b.b.z+lean;
    float bend = t*t;
    vec3 p = vec3(g.at.x+root.x*R+go.x*H*bend,g.at.y+H*(t-0.22*bend*dot(go,go)),g.at.z+root.y*R+go.y*H*bend);
    p.xz += hang*H*(0.55*t+0.10*bend); p.y -= length(hang)*H*(0.95*bend-0.10*t);
    vec2 v = p.xz-uPlayer.xy; float r = length(v), near = 1.0-smoothstep(0.16,0.62,r);
    float up = p.y-g.at.y;
    p.xz += v/max(r,0.08)*near*min(0.34,up*0.95);
    float down = 0.62*near;
    if (distance(g.at.xz,uPlayer.xy) < 5.5) {
        vec2 push = vec2(0.0); float most = 0.0;
        for (int i = 0; i < 8; ++i) { vec4 k = uTracks[i]; vec2 u = g.at.xz+root*R-k.xy; float q = length(u), a = k.z*(1.0-smoothstep(0.10,max(0.11,k.w),q));
            push += u/max(q,0.09)*max(0.0,a-most); most = max(most,a); }
        p.xz += push*min(0.32,up*0.95)*(1.0-near); down = max(down,0.68*most);
    }
    p.y = g.at.y+up*(1.0-down);
    dome = normalize(vec3(root.x*1.3+away.x*0.30,0.55,root.y*1.3+away.y*0.30)); rel = saturate(t*b.b.x);
    return p;
}
float keep(float q, float detail) { return detail*mix(mix(1.0,0.55,smoothstep(13.0,24.0,q)),0.24,smoothstep(24.0,38.0,q)); }
void main() {
    Blade b = Blade(aA, aB, aC); vec2 hang; Tuft g = grown(hang); vec3 dome; float rel;
    float low = g.at.w < 0.105 ? 0.62 : 1.0, full = keep(distance(uEye.xyz,g.at.xyz),uMore.z)*low, stay = full > 0.995 ? 1.0 : saturate((full-b.c.w)*7.0);
    
    if (stay == 0.0) { gl_Position = vec4(2.0,2.0,2.0,1.0); oColor = vec3(0.0); return; }
    b.b.x *= mix(0.3,1.0,stay); b.b.y *= stay*pow(full/low,-0.5);
    Lean lean = windAt(g.at.xz);
    vec3 p = tuftPoint(b,g,hang,lean,dome,rel);
    Blade c = b; c.a.z = min(1.0,b.a.z+0.12); if (b.a.z > 0.88) c.a.z = b.a.z-0.12;
    vec3 e; float r2; vec3 q = tuftPoint(c,g,hang,lean,e,r2), along = normalize(b.a.z > 0.88 ? p-q : q-p);
    vec3 side = normalize(cross(along,normalize(uEye.xyz-p)));
    float T = b.a.z, w = b.b.y*g.form.x*mix(0.70,1.0,smoothstep(0.0,0.35,T))*mix(0.36,1.0,smoothstep(0.10,0.42,g.at.w))*(1.0-smoothstep(0.45,1.0,T));
    vec3 at = p+side*b.a.w*w;
    gl_Position = uClip*vec4(at,1.0);
        float A = LOOK_ACCENT, tall = g.form.z;
    float over = sunAt(vec3(p.x,g.at.y+g.at.w*1.25+0.16,p.z),3.0,0.0012), own = sunAt(p+key*(0.05+0.14*rel),2.4,0.0012);
    over = max(over,0.8*(g.more.w > 0.0 ? g.more.w*flecks(g.at.xz,lean.crown,uAir.z) : 0.0));
    float s = over*mix(1.0,own,0.55*A)*windCloud(g.at.xz), L = saturate(g.tone.z+dot(g.more.xy,clamp(p.xz-g.at.xz,-0.4,0.4)));
    float face = smoothstep(-0.20,0.85,dot(dome,key)), up = smoothstep(0.0,0.75,rel), body = smoothstep(0.05,0.32,g.at.w);
    float t = broad(L,s);
    t += A*((0.40*(up-0.62))*mix(0.45,1.0,body)+0.26*(face-0.5)*s+0.26*g.tone.x+0.12*g.tone.w);                      
    t += A*0.42*s*smoothstep(0.60,1.05,rel)*smoothstep(0.35,1.0,T)*smoothstep(0.30,0.80,L)*body+b.c.z*(0.6+2.0*A);   
    t += 0.06*(up-0.5); t = mix(t,0.46+0.80*(t-0.52),tall);
    t -= 0.12*saturate(lean.trod);
    float turned = smoothstep(0.26,0.80,dot(mix(lean.low,lean.late,smoothstep(0.12,0.62,g.at.w)),windWay))*(1.0-saturate(lean.trod*2.0))*mix(0.45,1.0,body);
    t += turned*(LOOK_BAND0+LOOK_BAND1*up*smoothstep(0.2,0.9,T))*(0.40+0.60*s);
    vec3 col = climate(mix(grassTone(t),tallTone(t),tall),g.tone.y*(1.0-0.7*tall));
    col = mix(col,vec3(dot(col,vec3(0.25,0.65,0.10)))*vec3(1.05,1.12,0.46),LOOK_PALE*turned*up);
    oColor = shaded(col,over,g.more.w,g.more.z);
}
)GLSL";

inline const char* kFlatFS = R"GLSL(#version 300 es
precision highp float;
precision highp int;
precision highp sampler2D;
precision highp sampler2DShadow;
precision highp sampler2DArray;
layout(std140) uniform Frame {
    mat4 uClip, uSun;      // view, and the sun's view for shadows
    vec4 uPlayer;          // x z, time, aspect
    vec4 uEye;
    vec4 uContacts[4];     // x z, 1/radius^2, strength. The last one is whoever the player talks to
    vec4 uAir;             // where this map lies in the plane of the wind, time, clouds
    vec4 uWindow;          // 1/size of the wind map
    vec4 uTracks[8];       // grass that was walked through: x z, strength, radius
};
uniform sampler2DShadow uShadow;
uniform sampler2D uWind;
#define saturate(x) clamp(x, 0.0, 1.0)
// The built-in leaves falling ramps undefined.
float ramp01(float a, float b, float x) { float t = clamp((x-a)/(b-a), 0.0, 1.0); return t*t*(3.0-2.0*t); }
#define smoothstep(a, b, x) ramp01(a, b, x)
const vec2 windWay = vec2(0.885, -0.465);
struct Lean { vec2 low, late, crown; float trod; };
Lean windAt(vec2 w) {
    vec4 a = textureLod(uWind, (w+uAir.xy)*uWindow.x, 0.0)*uWindow.y;
    return Lean(a.xy, a.xy*0.9, a.zw, 0.0);
}
float windLattice(ivec2 c, int k) {
    uint h = uint(c.x)*73856093u ^ uint(c.y)*19349663u ^ uint(k)*83492791u;
    h ^= h>>15u; h *= 0x2c1b3c6du; h ^= h>>12u; h *= 0x297a2d39u; h ^= h>>15u;
    return float(h>>8u)/16777216.0;
}
float windNoise(vec2 p, int k) {
    vec2 c = floor(p), u = p-c; u = u*u*(3.0-2.0*u); ivec2 i = ivec2(c);
    return mix(mix(windLattice(i,k),windLattice(i+ivec2(1,0),k),u.x),mix(windLattice(i+ivec2(0,1),k),windLattice(i+ivec2(1,1),k),u.x),u.y);
}
float windCloud(vec2 w) {
    if (uAir.w <= 0.0) return 1.0;
    vec2 q = w+uAir.xy-windWay*uAir.z*0.55;
    return 1.0-uAir.w*smoothstep(0.42,0.70,0.68*windNoise(q*0.115,61)+0.32*windNoise(q*0.29,62));
}
in vec3 oColor;
layout(location=0) out vec4 oOut;
vec3 farAir(vec3 c, vec3 p) {
    float away = distance(p.xz, uPlayer.xy);
    return mix(c, vec3(0.40,0.66,0.95), 0.20*smoothstep(24.0,46.0,away)+0.32*smoothstep(52.0,120.0,away));
}
vec3 grade(vec3 c) { return min(c,0.68)+0.32*(1.0-exp(-max(c-0.68,0.0)/0.32)); }
void main() { oOut = vec4(oColor, 1.0); }
)GLSL";

inline const char* kLeafVS = R"GLSL(#version 300 es
precision highp float;
precision highp int;
precision highp sampler2D;
precision highp sampler2DShadow;
precision highp sampler2DArray;
layout(std140) uniform Frame {
    mat4 uClip, uSun;      // view, and the sun's view for shadows
    vec4 uPlayer;          // x z, time, aspect
    vec4 uEye;
    vec4 uContacts[4];     // x z, 1/radius^2, strength. The last one is whoever the player talks to
    vec4 uAir;             // where this map lies in the plane of the wind, time, clouds
    vec4 uWindow;          // 1/size of the wind map
    vec4 uTracks[8];       // grass that was walked through: x z, strength, radius
};
uniform sampler2DShadow uShadow;
uniform sampler2D uWind;
#define saturate(x) clamp(x, 0.0, 1.0)
// The built-in leaves falling ramps undefined.
float ramp01(float a, float b, float x) { float t = clamp((x-a)/(b-a), 0.0, 1.0); return t*t*(3.0-2.0*t); }
#define smoothstep(a, b, x) ramp01(a, b, x)
const vec2 windWay = vec2(0.885, -0.465);
struct Lean { vec2 low, late, crown; float trod; };
Lean windAt(vec2 w) {
    vec4 a = textureLod(uWind, (w+uAir.xy)*uWindow.x, 0.0)*uWindow.y;
    return Lean(a.xy, a.xy*0.9, a.zw, 0.0);
}
float windLattice(ivec2 c, int k) {
    uint h = uint(c.x)*73856093u ^ uint(c.y)*19349663u ^ uint(k)*83492791u;
    h ^= h>>15u; h *= 0x2c1b3c6du; h ^= h>>12u; h *= 0x297a2d39u; h ^= h>>15u;
    return float(h>>8u)/16777216.0;
}
float windNoise(vec2 p, int k) {
    vec2 c = floor(p), u = p-c; u = u*u*(3.0-2.0*u); ivec2 i = ivec2(c);
    return mix(mix(windLattice(i,k),windLattice(i+ivec2(1,0),k),u.x),mix(windLattice(i+ivec2(0,1),k),windLattice(i+ivec2(1,1),k),u.x),u.y);
}
float windCloud(vec2 w) {
    if (uAir.w <= 0.0) return 1.0;
    vec2 q = w+uAir.xy-windWay*uAir.z*0.55;
    return 1.0-uAir.w*smoothstep(0.42,0.70,0.68*windNoise(q*0.115,61)+0.32*windNoise(q*0.29,62));
}
layout(location=0) in vec3 aPoint;    // centre of the leaf
layout(location=1) in vec3 aOffset;
layout(location=2) in vec3 aNormal;
layout(location=3) in vec4 aInfo;     // occlusion, part and cluster, thinness, tone
layout(location=4) in float iTree;
uniform vec4 uSeat, uMore;            // uMore: first leaf corner, leaves, detail, fixed share
uniform vec4 uHearts[7];
uniform sampler2D uTrees;             // nine texels a tree
uniform int uOpens, uCasting;
struct Leafy { vec3 p; vec3 n; float ao, tone, t, wind, give; bool core; };
out vec3 vRest, vNorm;
out vec4 vShape;   // occlusion, kind, thinness, sun
out vec3 vOwn;     // tone, the tree's own shade, opening
flat out int vPalette;
float value(vec2 p);
vec4 corners(vec2 i) {
  return fract(sin(vec4(dot(i, vec2(12.7, 31.1)),
                          dot(i + vec2(1.0, 0.0), vec2(12.7, 31.1)),
                          dot(i + vec2(0.0, 1.0), vec2(12.7, 31.1)),
                          dot(i + 1.0, vec2(12.7, 31.1)))) *
               4375.5);
}
vec3 stroke(vec2 k) {
  return fract(
      sin(vec3(dot(k, vec2(12.7, 31.1)), dot(k, vec2(26.9, 18.3)),
                 dot(k, vec2(41.3, 7.7)))) *
      4375.5);
}
vec3 stones(vec2 c, bool gravel) {
  if (gravel)
    return vec3(value(c * 5.3 + 1.5), value(c * 2.9 + 6.5),
                  value(c * 4.1 + 8.5));
  return vec3(value(c * 7.3 + 0.5), value(c * 3.1 + 9.5),
                value(c * 5.7 + 2.5));
}
float value(vec2 p) {
    vec2 i = floor(p), u = p-i; u = u*u*(3.0-2.0*u); vec4 h = corners(i);
    return mix(mix(h.x,h.y,u.x),mix(h.z,h.w,u.x),u.y);
}
const vec3 key = vec3(0.8300,0.5124,0.2203);
#define LOOK_GRASS vec3(0.0240,0.0880,0.0220),vec3(0.0580,0.1720,0.0280),vec3(0.1450,0.3050,0.0360),vec3(0.2900,0.4600,0.0480),vec3(0.4600,0.5950,0.0680),vec3(0.7000,0.7450,0.1400)
#define LOOK_TALL vec3(0.0060,0.0520,0.0420),vec3(0.0110,0.1050,0.0700),vec3(0.0200,0.1950,0.1120),vec3(0.0420,0.3050,0.1550),vec3(0.1250,0.4500,0.2000),vec3(0.3700,0.6700,0.2400)
#define LOOK_BARK vec3(0.0350,0.0240,0.0360),vec3(0.3600,0.2150,0.1300)
#define LOOK_COOL vec3(0.9200,1.0000,1.0500)
#define LOOK_WARM vec3(1.0500,1.0000,0.9000)
#define LOOK_BROAD0 0.2400
#define LOOK_BROAD1 0.0800
#define LOOK_BROAD2 0.1000
#define LOOK_BROAD3 0.2800
#define LOOK_BAND0 0.0300
#define LOOK_BAND1 0.1500
#define LOOK_ACCENT 0.6500
#define LOOK_PALE 0.3000
#define LOOK_CLOUD 0.4600
#define LOOK_FLECK 0.7500
#define LOOK_LEAF vec3(0.0072,0.0452,0.0156),vec3(0.0256,0.0992,0.0248),vec3(0.0729,0.1810,0.0343),vec3(0.1641,0.2807,0.0449),vec3(0.3148,0.4057,0.0675),vec3(0.5439,0.5555,0.1188)
#define LOOK_LEAVES vec3(0.0045,0.0511,0.0149),vec3(0.0104,0.0999,0.0224),vec3(0.0338,0.1685,0.0332),vec3(0.0872,0.2468,0.0384),vec3(0.2144,0.3629,0.0443),vec3(0.4956,0.5216,0.0826),  vec3(0.1634,0.0296,0.0890),vec3(0.3908,0.0597,0.1744),vec3(0.6915,0.1292,0.2796),vec3(0.9005,0.2642,0.3752),vec3(1.0272,0.4663,0.4544),vec3(1.0446,0.7044,0.5145),  vec3(0.0152,0.0361,0.0112),vec3(0.0347,0.0698,0.0151),vec3(0.0729,0.1172,0.0213),vec3(0.1360,0.1804,0.0310),vec3(0.2446,0.2707,0.0497),vec3(0.4507,0.4062,0.0980),  vec3(0.0038,0.0436,0.0203),vec3(0.0039,0.0888,0.0317),vec3(0.0155,0.1471,0.0419),vec3(0.0500,0.2223,0.0484),vec3(0.1477,0.3203,0.0537),vec3(0.3776,0.4540,0.0748),  vec3(0.0471,0.0345,0.0065),vec3(0.1010,0.0683,0.0070),vec3(0.1796,0.1205,0.0092),vec3(0.2784,0.1974,0.0152),vec3(0.4089,0.3165,0.0351),vec3(0.5740,0.4944,0.0995)
#define LOOK_BUSH vec3(0.0072,0.0452,0.0156),vec3(0.0256,0.0992,0.0248),vec3(0.0729,0.1810,0.0343),vec3(0.1641,0.2807,0.0449),vec3(0.3148,0.4057,0.0675),vec3(0.5439,0.5555,0.1188)
vec3 ramp(float t, vec3 a, vec3 b, vec3 c, vec3 d, vec3 e, vec3 g) {
    float x = saturate(t)*5.0; vec3 o = mix(a,b,saturate(x)); o = mix(o,c,saturate(x-1.0)); o = mix(o,d,saturate(x-2.0));
    o = mix(o,e,saturate(x-3.0)); return mix(o,g,saturate(x-4.0));
}
vec3 grassTone(float t) { return ramp(t,LOOK_GRASS); }
vec3 tallTone(float t) { return ramp(t,LOOK_TALL); }
const vec3 leaves[30] = vec3[30](LOOK_LEAVES);
const vec3 bushes[6] = vec3[6](LOOK_BUSH);
vec3 leafTone(float t, int kind) { float x = clamp(t,0.0,0.999)*5.0; int i = int(x); return kind > 4 ? mix(bushes[i],bushes[i+1],x-float(i)) : mix(leaves[kind*6+i],leaves[kind*6+i+1],x-float(i)); }
vec3 shaded(vec3 c, float s, float under, float foot) { float k = max(under*(1.0-s)*0.85,foot*mix(1.0,0.80,s)); return c*mix(vec3(1.0),vec3(0.42,0.56,0.70),k); }
vec3 roadTone(float t) {
    return ramp(t,vec3(0.1200,0.0820,0.0650),vec3(0.2050,0.1280,0.0660),vec3(0.3550,0.2120,0.0840),vec3(0.5900,0.3280,0.0920),vec3(0.8100,0.4250,0.1040),vec3(0.8900,0.5600,0.1900)); }
float sunAt(vec3 p, float wide, float bias) {
    vec3 q = (uSun*vec4(p,1.0)).xyz*0.5+0.5; vec2 st = q.xy; float z = q.z-bias;
    vec2 o = vec2(0.00062,0.00030)*wide, r = vec2(-o.y,o.x);
    return 0.2*(texture(uShadow,vec3(st,z))+texture(uShadow,vec3(st+o,z))+texture(uShadow,vec3(st-o,z))
               +texture(uShadow,vec3(st+r,z))+texture(uShadow,vec3(st-r,z)));
}
vec3 climate(vec3 c, float k) { return c*mix(LOOK_COOL,LOOK_WARM,smoothstep(0.25,0.75,k)); }
float broad(float L, float s) { return LOOK_BROAD0+LOOK_BROAD1*L+s*(LOOK_BROAD2+LOOK_BROAD3*L); }
float flecks(vec2 w, vec2 lean, float t) {
  vec2 q = w * 3.6 + lean * 2.6 +
             0.25 * vec2(value(w * 0.6 + t * 0.35),
                           value(w * 0.6 - t * 0.31));
  return smoothstep(0.56, 0.80,
                    0.62 * value(q) +
                        0.38 * value(q * 1.9 + 4.0)) *
         smoothstep(0.30, 0.62, value(w * 0.8 + 20.0));
}
float rimNoise(vec2 p) {
    vec2 i=floor(p), f=p-i; f=f*f*(3.0-2.0*f);
    vec4 h=fract(sin(vec4(0.0,1.0,57.0,58.0)+i.x+57.0*i.y)*43758.55);
    return mix(mix(h.x,h.y,f.x),mix(h.z,h.w,f.x),f.y);
}
float crownKeep(float q, float detail) { return clamp(detail*mix(mix(mix(1.0,0.62,smoothstep(8.0,15.0,q)),0.20,smoothstep(16.0,27.0,q)),0.07,smoothstep(27.0,42.0,q)),0.03,1.0); }
float crownOpen(vec3 c) {
    if (uEye.w >= 1.0) return 0.0;
    float open = 1.0-smoothstep(5.0,10.5,distance(uEye.xyz,c)), other = saturate(1.5*uContacts[3].w)*(1.0-smoothstep(2.4,3.2,distance(uContacts[3].xy,uPlayer.xy)));
    for (int i = 0; i < 2; ++i) { vec2 who = i > 0 ? uContacts[3].xy : uPlayer.xy; float reach = (uEye.z-who.y)/(uEye.y-1.0);
        open = max(open,(i > 0 ? other : 1.0)*(1.0-smoothstep(1.05,2.7,length(vec2(c.x-who.x,c.z-who.y-(c.y-1.0)*reach))))); }
    return open*smoothstep(0.3,0.8,c.y);
}
float crownLuck(vec3 c) { vec2 q = vec2(c.x,c.z-c.y*0.62)*2.6; return 0.16+0.74*smoothstep(0.15,0.85,value(q)); }
vec3 sway(Leafy l) {
    vec3 p = l.p; Lean w = windAt(p.xz); vec2 a = w.low, c = w.crown; float up = smoothstep(0.45,1.7,p.y), h = smoothstep(0.1,4.2,p.y), T = uAir.z;
    bool wood = l.t < -0.5; float still = 1.0-0.85*0.0;
    vec2 lean = wood ? c*0.46*h*h : mix(a*0.16*smoothstep(0.05,0.8,p.y),c*0.46*h,up); float g = length(mix(a,c,0.5*up));
    lean *= 0.70+0.60*value(p.xz*0.75+p.y*0.6); lean += still*(wood ? 0.3 : 1.0)*(0.015+0.07*g)*h*(vec2(value(p.xz*0.5+T*0.45),value(p.xz*0.5+9.0-T*0.41))-0.5);
    lean *= l.give; vec3 q = p+vec3(lean.x,-0.30*length(lean)*h,lean.y);
    if (l.t > -0.5 && l.wind > 0.9) { float id = fract(sin(dot(vec3(l.n),vec3(127.1,311.7,74.7)))*4375.5)*97.0;
        q += still*l.t*(0.012+0.11*g*g+0.025*g)*(vec3(value(vec2(id,T*4.3)),value(vec2(id+31.0,T*4.9)),value(vec2(id+63.0,T*3.9)))-0.5)*1.6; }
    return q;
}
vec4 tree(int id, int k) { return texelFetch(uTrees, ivec2((id%256)*9+k, id/256), 0); }
Leafy planted(vec4 at, vec2 more, int id, out float open) {
    int part = int(aInfo.y+0.5), row = part&7, m = min(part>>3,6);
    vec4 a = tree(id,1+m); float size = at.w; vec3 c = aPoint/6000.0, o = aOffset/360.0;
    Leafy l; l.n = aNormal/127.0; l.ao = aInfo.x/255.0; l.give = more.y; l.core = row == 1; l.tone = (aInfo.w-128.0)/400.0;
    l.wind = 1.0+(row > 0 ? aInfo.z/255.0 : 0.0);
    l.t = row == 0 ? -1.0 : row < 3 ? 0.0 : row == 3 ? 0.34 : row == 4 ? 0.72 : 1.0;
    vec3 centre = at.xyz+c*size; open = 0.0;
    if (row == 0) centre += a.xyz*(aInfo.z/255.0);
    else { vec3 heart = at.xyz+uHearts[m].xyz*size; centre = heart+a.xyz+(centre-heart)*a.w; o *= mix(0.7,1.0,a.w)*step(0.01,a.w); }
    if (row > 1) {
        float rank = (float((gl_VertexID-int(uMore.x))/7)+0.5)/uMore.y, q = distance(uEye.xyz,vec3(at.x,1.0,at.z));
        float full = uCasting > 0 ? uMore.w : crownKeep(q,uMore.z);
        float stay = full > 0.995 ? 1.0 : saturate((full-rank)*9.0/max(full,0.12));
        if (uOpens > 0 && uCasting == 0) { open = crownOpen(centre); stay *= smoothstep(-0.02,0.12,crownLuck(centre)-open); }
        o *= stay*clamp(pow(full,-0.5),1.0,uCasting > 0 ? 3.2 : 3.4)*0.92;
    }
    l.p = centre+o*size; return l;
}
void main() {
    int id = int(iTree+0.5); vec4 at = tree(id,0); at.xz += uSeat.xy; vec2 more = tree(id,8).xy;
    float open; Leafy l = planted(at,more,id,open); vec3 p = sway(l), n = normalize(l.n);
    gl_Position = (uCasting > 0 ? uSun : uClip)*vec4(p,1.0);
    vRest = l.p; vNorm = n;
    float s = uCasting > 0 ? 0.0 : sunAt(p+n*0.12+key*0.10,4.0,0.0014)*windCloud(p.xz);
    vShape = vec4(l.ao, l.core ? -0.25 : l.t, l.t < -0.5 ? 0.0 : saturate(l.wind-1.0), s);
    vOwn = vec3(l.tone, fract(sin(dot(floor(at.xz-uSeat.xy+0.5),vec2(12.99,78.23)))*437.5), uOpens > 0 ? crownOpen(l.p) : 0.0);
    vPalette = int(more.x+0.5);
}
)GLSL";

inline const char* kLeafFS = R"GLSL(#version 300 es
precision highp float;
precision highp int;
precision highp sampler2D;
precision highp sampler2DShadow;
precision highp sampler2DArray;
layout(std140) uniform Frame {
    mat4 uClip, uSun;      // view, and the sun's view for shadows
    vec4 uPlayer;          // x z, time, aspect
    vec4 uEye;
    vec4 uContacts[4];     // x z, 1/radius^2, strength. The last one is whoever the player talks to
    vec4 uAir;             // where this map lies in the plane of the wind, time, clouds
    vec4 uWindow;          // 1/size of the wind map
    vec4 uTracks[8];       // grass that was walked through: x z, strength, radius
};
uniform sampler2DShadow uShadow;
uniform sampler2D uWind;
#define saturate(x) clamp(x, 0.0, 1.0)
// The built-in leaves falling ramps undefined.
float ramp01(float a, float b, float x) { float t = clamp((x-a)/(b-a), 0.0, 1.0); return t*t*(3.0-2.0*t); }
#define smoothstep(a, b, x) ramp01(a, b, x)
const vec2 windWay = vec2(0.885, -0.465);
struct Lean { vec2 low, late, crown; float trod; };
Lean windAt(vec2 w) {
    vec4 a = textureLod(uWind, (w+uAir.xy)*uWindow.x, 0.0)*uWindow.y;
    return Lean(a.xy, a.xy*0.9, a.zw, 0.0);
}
float windLattice(ivec2 c, int k) {
    uint h = uint(c.x)*73856093u ^ uint(c.y)*19349663u ^ uint(k)*83492791u;
    h ^= h>>15u; h *= 0x2c1b3c6du; h ^= h>>12u; h *= 0x297a2d39u; h ^= h>>15u;
    return float(h>>8u)/16777216.0;
}
float windNoise(vec2 p, int k) {
    vec2 c = floor(p), u = p-c; u = u*u*(3.0-2.0*u); ivec2 i = ivec2(c);
    return mix(mix(windLattice(i,k),windLattice(i+ivec2(1,0),k),u.x),mix(windLattice(i+ivec2(0,1),k),windLattice(i+ivec2(1,1),k),u.x),u.y);
}
float windCloud(vec2 w) {
    if (uAir.w <= 0.0) return 1.0;
    vec2 q = w+uAir.xy-windWay*uAir.z*0.55;
    return 1.0-uAir.w*smoothstep(0.42,0.70,0.68*windNoise(q*0.115,61)+0.32*windNoise(q*0.29,62));
}
in vec3 vRest, vNorm;
in vec4 vShape;
in vec3 vOwn;
flat in int vPalette;
uniform int uOpens;
layout(location=0) out vec4 oColor;
float value(vec2 p);
vec4 corners(vec2 i) {
  return fract(sin(vec4(dot(i, vec2(12.7, 31.1)),
                          dot(i + vec2(1.0, 0.0), vec2(12.7, 31.1)),
                          dot(i + vec2(0.0, 1.0), vec2(12.7, 31.1)),
                          dot(i + 1.0, vec2(12.7, 31.1)))) *
               4375.5);
}
vec3 stroke(vec2 k) {
  return fract(
      sin(vec3(dot(k, vec2(12.7, 31.1)), dot(k, vec2(26.9, 18.3)),
                 dot(k, vec2(41.3, 7.7)))) *
      4375.5);
}
vec3 stones(vec2 c, bool gravel) {
  if (gravel)
    return vec3(value(c * 5.3 + 1.5), value(c * 2.9 + 6.5),
                  value(c * 4.1 + 8.5));
  return vec3(value(c * 7.3 + 0.5), value(c * 3.1 + 9.5),
                value(c * 5.7 + 2.5));
}
float value(vec2 p) {
    vec2 i = floor(p), u = p-i; u = u*u*(3.0-2.0*u); vec4 h = corners(i);
    return mix(mix(h.x,h.y,u.x),mix(h.z,h.w,u.x),u.y);
}
const vec3 key = vec3(0.8300,0.5124,0.2203);
#define LOOK_GRASS vec3(0.0240,0.0880,0.0220),vec3(0.0580,0.1720,0.0280),vec3(0.1450,0.3050,0.0360),vec3(0.2900,0.4600,0.0480),vec3(0.4600,0.5950,0.0680),vec3(0.7000,0.7450,0.1400)
#define LOOK_TALL vec3(0.0060,0.0520,0.0420),vec3(0.0110,0.1050,0.0700),vec3(0.0200,0.1950,0.1120),vec3(0.0420,0.3050,0.1550),vec3(0.1250,0.4500,0.2000),vec3(0.3700,0.6700,0.2400)
#define LOOK_BARK vec3(0.0350,0.0240,0.0360),vec3(0.3600,0.2150,0.1300)
#define LOOK_COOL vec3(0.9200,1.0000,1.0500)
#define LOOK_WARM vec3(1.0500,1.0000,0.9000)
#define LOOK_BROAD0 0.2400
#define LOOK_BROAD1 0.0800
#define LOOK_BROAD2 0.1000
#define LOOK_BROAD3 0.2800
#define LOOK_BAND0 0.0300
#define LOOK_BAND1 0.1500
#define LOOK_ACCENT 0.6500
#define LOOK_PALE 0.3000
#define LOOK_CLOUD 0.4600
#define LOOK_FLECK 0.7500
#define LOOK_LEAF vec3(0.0072,0.0452,0.0156),vec3(0.0256,0.0992,0.0248),vec3(0.0729,0.1810,0.0343),vec3(0.1641,0.2807,0.0449),vec3(0.3148,0.4057,0.0675),vec3(0.5439,0.5555,0.1188)
#define LOOK_LEAVES vec3(0.0045,0.0511,0.0149),vec3(0.0104,0.0999,0.0224),vec3(0.0338,0.1685,0.0332),vec3(0.0872,0.2468,0.0384),vec3(0.2144,0.3629,0.0443),vec3(0.4956,0.5216,0.0826),  vec3(0.1634,0.0296,0.0890),vec3(0.3908,0.0597,0.1744),vec3(0.6915,0.1292,0.2796),vec3(0.9005,0.2642,0.3752),vec3(1.0272,0.4663,0.4544),vec3(1.0446,0.7044,0.5145),  vec3(0.0152,0.0361,0.0112),vec3(0.0347,0.0698,0.0151),vec3(0.0729,0.1172,0.0213),vec3(0.1360,0.1804,0.0310),vec3(0.2446,0.2707,0.0497),vec3(0.4507,0.4062,0.0980),  vec3(0.0038,0.0436,0.0203),vec3(0.0039,0.0888,0.0317),vec3(0.0155,0.1471,0.0419),vec3(0.0500,0.2223,0.0484),vec3(0.1477,0.3203,0.0537),vec3(0.3776,0.4540,0.0748),  vec3(0.0471,0.0345,0.0065),vec3(0.1010,0.0683,0.0070),vec3(0.1796,0.1205,0.0092),vec3(0.2784,0.1974,0.0152),vec3(0.4089,0.3165,0.0351),vec3(0.5740,0.4944,0.0995)
#define LOOK_BUSH vec3(0.0072,0.0452,0.0156),vec3(0.0256,0.0992,0.0248),vec3(0.0729,0.1810,0.0343),vec3(0.1641,0.2807,0.0449),vec3(0.3148,0.4057,0.0675),vec3(0.5439,0.5555,0.1188)
vec3 ramp(float t, vec3 a, vec3 b, vec3 c, vec3 d, vec3 e, vec3 g) {
    float x = saturate(t)*5.0; vec3 o = mix(a,b,saturate(x)); o = mix(o,c,saturate(x-1.0)); o = mix(o,d,saturate(x-2.0));
    o = mix(o,e,saturate(x-3.0)); return mix(o,g,saturate(x-4.0));
}
vec3 grassTone(float t) { return ramp(t,LOOK_GRASS); }
vec3 tallTone(float t) { return ramp(t,LOOK_TALL); }
const vec3 leaves[30] = vec3[30](LOOK_LEAVES);
const vec3 bushes[6] = vec3[6](LOOK_BUSH);
vec3 leafTone(float t, int kind) { float x = clamp(t,0.0,0.999)*5.0; int i = int(x); return kind > 4 ? mix(bushes[i],bushes[i+1],x-float(i)) : mix(leaves[kind*6+i],leaves[kind*6+i+1],x-float(i)); }
vec3 shaded(vec3 c, float s, float under, float foot) { float k = max(under*(1.0-s)*0.85,foot*mix(1.0,0.80,s)); return c*mix(vec3(1.0),vec3(0.42,0.56,0.70),k); }
vec3 roadTone(float t) {
    return ramp(t,vec3(0.1200,0.0820,0.0650),vec3(0.2050,0.1280,0.0660),vec3(0.3550,0.2120,0.0840),vec3(0.5900,0.3280,0.0920),vec3(0.8100,0.4250,0.1040),vec3(0.8900,0.5600,0.1900)); }
float sunAt(vec3 p, float wide, float bias) {
    vec3 q = (uSun*vec4(p,1.0)).xyz*0.5+0.5; vec2 st = q.xy; float z = q.z-bias;
    vec2 o = vec2(0.00062,0.00030)*wide, r = vec2(-o.y,o.x);
    return 0.2*(texture(uShadow,vec3(st,z))+texture(uShadow,vec3(st+o,z))+texture(uShadow,vec3(st-o,z))
               +texture(uShadow,vec3(st+r,z))+texture(uShadow,vec3(st-r,z)));
}
vec3 climate(vec3 c, float k) { return c*mix(LOOK_COOL,LOOK_WARM,smoothstep(0.25,0.75,k)); }
float broad(float L, float s) { return LOOK_BROAD0+LOOK_BROAD1*L+s*(LOOK_BROAD2+LOOK_BROAD3*L); }
float flecks(vec2 w, vec2 lean, float t) {
  vec2 q = w * 3.6 + lean * 2.6 +
             0.25 * vec2(value(w * 0.6 + t * 0.35),
                           value(w * 0.6 - t * 0.31));
  return smoothstep(0.56, 0.80,
                    0.62 * value(q) +
                        0.38 * value(q * 1.9 + 4.0)) *
         smoothstep(0.30, 0.62, value(w * 0.8 + 20.0));
}
float rimNoise(vec2 p) {
    vec2 i=floor(p), f=p-i; f=f*f*(3.0-2.0*f);
    vec4 h=fract(sin(vec4(0.0,1.0,57.0,58.0)+i.x+57.0*i.y)*43758.55);
    return mix(mix(h.x,h.y,f.x),mix(h.z,h.w,f.x),f.y);
}
float crownLuck(vec3 c) { vec2 q = vec2(c.x,c.z-c.y*0.62)*2.6; return 0.16+0.74*smoothstep(0.15,0.85,value(q)); }
vec2 dab(vec2 p) {
  vec2 q = vec2(p.x * 0.80 - p.y * 0.60, (p.x * 0.60 + p.y * 0.80) * 1.7),
         c = floor(q);
  float best = 9.0, next = 9.0, own = 0.0;
  for (int y = -1; y < 2; ++y)
    for (int x = -1; x < 2; ++x) {
      vec2 k = c + vec2(float(x), float(y));
            vec3 h = stroke(k);
      vec2 u = k + 0.15 + 0.7 * h.xy - q;
      float d = abs(u.x) * 1.15 + dot(u, u) * 0.8;
      if (d < best) {
        next = best;
        best = d;
        own = h.z;
      } else
        next = min(next, d);
    }
  return vec2(own, next - best);
}
vec3 farAir(vec3 c, vec3 p) {
    float away = distance(p.xz, uPlayer.xy);
    return mix(c, vec3(0.40,0.66,0.95), 0.20*smoothstep(24.0,46.0,away)+0.32*smoothstep(52.0,120.0,away));
}
vec3 grade(vec3 c) { return min(c,0.68)+0.32*(1.0-exp(-max(c-0.68,0.0)/0.32)); }
void main() {
    float ao = vShape.x, kind = vShape.y, thin = vShape.z, sun = vShape.w, open = vOwn.z;
    if (uOpens > 0) {
        if (kind > -0.5 && kind < -0.2 && open > 0.05+0.20*crownLuck(vRest)+0.10*(rimNoise((vRest.xz+vRest.y*vec2(0.7,0.4))*7.0)-0.5)) discard;
        if (kind < -0.5 && open > 0.18+0.22*rimNoise(vRest.xz*3.0+vRest.y) && vRest.y > 1.35+0.3*vOwn.y) discard;
    }
    vec3 n = normalize(vNorm);
    float face = smoothstep(-0.10,1.06,dot(n,key))*1.12, lit = face*mix(0.10,1.0,smoothstep(0.2,0.8,sun));
    if (kind < -0.5) { oColor = vec4(mix(LOOK_BARK,saturate(0.12+0.85*lit)*ao),1.0); return; }
    float A = LOOK_ACCENT, t = 0.10+0.24*ao*(0.60+0.40*n.y)+0.50*lit*mix(0.30,1.0,ao);
    t += (0.40+0.9*A)*vOwn.x+A*0.13*(kind-0.45)*mix(0.5,1.0,sun)*step(0.001,kind);
    t += thin*(0.03+0.10*sun)*ao*smoothstep(-0.5,0.4,dot(n,key));
    if (kind < -0.2) t += 0.26*(dab(vec2(vRest.x,vRest.y*0.70-vRest.z*0.72)*6.2).x-0.42)*(0.45+0.55*ao);
    oColor = vec4(leafTone(min(t+0.08*(vOwn.y-0.55),0.96),vPalette),1.0);
}
)GLSL";

inline const char* kDepthFS = R"GLSL(#version 300 es
precision mediump float;
void main() {}
)GLSL";

inline const char* kSpriteVS = R"GLSL(#version 300 es
precision highp float;
precision highp int;
precision highp sampler2D;
precision highp sampler2DShadow;
precision highp sampler2DArray;
layout(std140) uniform Frame {
    mat4 uClip, uSun;      // view, and the sun's view for shadows
    vec4 uPlayer;          // x z, time, aspect
    vec4 uEye;
    vec4 uContacts[4];     // x z, 1/radius^2, strength. The last one is whoever the player talks to
    vec4 uAir;             // where this map lies in the plane of the wind, time, clouds
    vec4 uWindow;          // 1/size of the wind map
    vec4 uTracks[8];       // grass that was walked through: x z, strength, radius
};
uniform sampler2DShadow uShadow;
uniform sampler2D uWind;
#define saturate(x) clamp(x, 0.0, 1.0)
// The built-in leaves falling ramps undefined.
float ramp01(float a, float b, float x) { float t = clamp((x-a)/(b-a), 0.0, 1.0); return t*t*(3.0-2.0*t); }
#define smoothstep(a, b, x) ramp01(a, b, x)
const vec2 windWay = vec2(0.885, -0.465);
struct Lean { vec2 low, late, crown; float trod; };
Lean windAt(vec2 w) {
    vec4 a = textureLod(uWind, (w+uAir.xy)*uWindow.x, 0.0)*uWindow.y;
    return Lean(a.xy, a.xy*0.9, a.zw, 0.0);
}
float windLattice(ivec2 c, int k) {
    uint h = uint(c.x)*73856093u ^ uint(c.y)*19349663u ^ uint(k)*83492791u;
    h ^= h>>15u; h *= 0x2c1b3c6du; h ^= h>>12u; h *= 0x297a2d39u; h ^= h>>15u;
    return float(h>>8u)/16777216.0;
}
float windNoise(vec2 p, int k) {
    vec2 c = floor(p), u = p-c; u = u*u*(3.0-2.0*u); ivec2 i = ivec2(c);
    return mix(mix(windLattice(i,k),windLattice(i+ivec2(1,0),k),u.x),mix(windLattice(i+ivec2(0,1),k),windLattice(i+ivec2(1,1),k),u.x),u.y);
}
float windCloud(vec2 w) {
    if (uAir.w <= 0.0) return 1.0;
    vec2 q = w+uAir.xy-windWay*uAir.z*0.55;
    return 1.0-uAir.w*smoothstep(0.42,0.70,0.68*windNoise(q*0.115,61)+0.32*windNoise(q*0.29,62));
}
layout(location=0) in vec2 aPos;
uniform vec4 uPose, uMotion;   // x z, width, height; height of the ground
out vec2 vUv;
void main() {
    vec3 p = vec3(uPose.x+aPos.x*0.5*uPose.z, uMotion.x+0.02+(aPos.y*0.5+0.5)*uPose.w*0.9, uPose.y+0.30-(aPos.y*0.5+0.5)*uPose.w*0.35);
    vUv = vec2(aPos.x*0.5+0.5, 0.5-aPos.y*0.5);
    gl_Position = uClip*vec4(p,1.0);
}
)GLSL";

inline const char* kSpriteFS = R"GLSL(#version 300 es
precision mediump float;
in highp vec2 vUv;
uniform sampler2D uPaint;
layout(location=0) out vec4 oColor;
void main() { vec4 c = texture(uPaint, vUv); if (c.a < 0.5) discard; oColor = vec4(c.rgb,1.0); }
)GLSL";

// Encounter grass and ledges, drawn so that they stand out from the land.
inline const char* kMarkVS = R"GLSL(#version 300 es
precision highp float;
precision highp int;
precision highp sampler2D;
layout(std140) uniform Frame {
    mat4 uClip, uSun;      // view, and the sun's view for shadows
    vec4 uPlayer;          // x z, time, aspect
    vec4 uEye;
    vec4 uContacts[4];     // x z, 1/radius^2, strength. The last one is whoever the player talks to
    vec4 uAir;             // where this map lies in the plane of the wind, time, clouds
    vec4 uWindow;          // 1/size of the wind map
    vec4 uTracks[8];       // grass that was walked through: x z, strength, radius
};
uniform sampler2D uWind;
uniform vec2 uSeat;
layout(location=0) in vec4 aA;   // position, and how far up a blade (0 for stone)
layout(location=1) in vec4 aB;   // normal, height of its foot
layout(location=2) in vec4 aC;   // colour, its root relative to the tile
out vec3 vWorld;
out vec3 vNormal;
out vec3 vColor;
out float vUp;
void main() {
    vec3 p = aA.xyz;
    p.xz += uSeat;
    if (aA.w > 0.0) {
        float up = p.y-aB.w;
        vec2 wind = textureLod(uWind, (p.xz+uAir.xy)*uWindow.x, 0.0).xy*uWindow.y;
        p.xz += wind*aA.w*aA.w*0.55;
        // It parts around the player and stays trodden for a while.
        vec2 v = p.xz-uPlayer.xy; float r = length(v), near = 1.0-smoothstep(0.18, 0.66, r);
        p.xz += v/max(r, 0.08)*near*min(0.34, up*0.9);
        float down = 0.55*near;
        for (int i = 0; i < 8; ++i) {
            vec2 u = p.xz-uTracks[i].xy;
            down = max(down, 0.42*uTracks[i].z*(1.0-smoothstep(0.1, max(0.11, uTracks[i].w), length(u))));
        }
        p.y = aB.w+up*(1.0-down);
    }
    vWorld = p; vNormal = aB.xyz; vColor = aC.rgb; vUp = aA.w;
    gl_Position = uClip*vec4(p, 1.0);
}
)GLSL";

inline const char* kMarkFS = R"GLSL(#version 300 es
precision highp float;
precision highp int;
precision highp sampler2DShadow;
layout(std140) uniform Frame {
    mat4 uClip, uSun;      // view, and the sun's view for shadows
    vec4 uPlayer;          // x z, time, aspect
    vec4 uEye;
    vec4 uContacts[4];     // x z, 1/radius^2, strength. The last one is whoever the player talks to
    vec4 uAir;             // where this map lies in the plane of the wind, time, clouds
    vec4 uWindow;          // 1/size of the wind map
    vec4 uTracks[8];       // grass that was walked through: x z, strength, radius
};
uniform sampler2DShadow uShadow;
in vec3 vWorld;
in vec3 vNormal;
in vec3 vColor;
in float vUp;
layout(location=0) out vec4 oColor;
void main() {
    vec3 n = normalize(vNormal), sun = normalize(vec3(0.83, 0.512, 0.22));
    vec3 q = (uSun*vec4(vWorld+sun*0.10, 1.0)).xyz*0.5+0.5;
    vec2 e = vec2(0.0007, 0.0);
    float lit = 0.25*(texture(uShadow, vec3(q.xy+e.xy, q.z-0.0008))+texture(uShadow, vec3(q.xy-e.xy, q.z-0.0008))
                     +texture(uShadow, vec3(q.xy+e.yx, q.z-0.0008))+texture(uShadow, vec3(q.xy-e.yx, q.z-0.0008)));
    float face = vUp > 0.0 ? 0.55+0.45*vUp : smoothstep(-0.15, 0.75, dot(n, sun));
    lit *= face;
    vec3 c = vColor*mix(vec3(0.46, 0.56, 0.72)*(0.75+0.25*n.y), vec3(1.22, 1.08, 0.84), lit);
    c = min(c, 0.68)+0.32*(1.0-exp(-max(c-0.68, 0.0)/0.32));
    oColor = vec4(c, 1.0);
}
)GLSL";

inline const char* kPostVS = R"GLSL(#version 300 es
layout(location=0) in vec2 aPos;
out highp vec2 vUv;
void main() { vUv = aPos*0.5+0.5; gl_Position = vec4(aPos,0.0,1.0); }
)GLSL";

inline const char* kPostFS = R"GLSL(#version 300 es
precision highp float;
in vec2 vUv;
uniform sampler2D uImage;
uniform vec4 uTint;   // fades of the game, and its fade to white
layout(location=0) out vec4 oColor;
void main() {
    vec3 q = texture(uImage, vUv).rgb;
    vec3 c = mix(1.055*pow(max(q,vec3(1e-5)),vec3(1.0/2.4))-0.055, q*12.92, step(q, vec3(0.0031308)));
    oColor = vec4(mix(c*uTint.rgb, vec3(1.0), uTint.a), 1.0);
}
)GLSL";

inline const char* kWindowFS = R"GLSL(#version 300 es
precision highp float;
in vec2 vUv;
uniform sampler2D uGame, uMask;
uniform int uSwap;
layout(location=0) out vec4 oColor;
void main() {
    vec2 at = vec2(vUv.x, 1.0-vUv.y), size = vec2(240.0,160.0);
    if (texture(uMask, at).r < 0.5) discard;
    vec2 t = at*size, e = floor(t+0.5);   // crisp pixels, softened only at their edges
    t = e+clamp((t-e)/max(fwidth(t),vec2(1e-5)),-0.5,0.5);
    vec3 c = texture(uGame, t/size).rgb;
    oColor = vec4(uSwap > 0 ? c.bgr : c, 1.0);
}
)GLSL";

}  // namespace e3d
