

using namespace metal;
namespace geometry {
struct Vertex {
    packed_short3 position;
    packed_short2 uv;
    uchar nx,ny,nz,wind;
    uchar r,g,b,tree;
    ushort base;
};
static_assert(sizeof(Vertex)==20,"Mesh format mismatch");
struct Skin { uchar4 indices, weights; };
struct Draw {
    float4 pose;
    uint4 flags;
    float4 motion;
    float4 action;
    float4 expression;
};
static_assert(sizeof(Skin)==8 && sizeof(Draw)==80,"Draw format mismatch");
static inline float3 position(Vertex a) { return float3(short3(a.position))*(1.f/768); }
static inline float3 normal(Vertex a) { return float3(a.nx,a.ny,a.nz)-128; }
static inline half3 color(Vertex a) {
    half3 pigment=half3(a.r,a.g,a.b)/160.h;
    return pigment*pigment;
}
static inline float2 uv(Vertex a,constant Draw &d) {
    float2 coord=float2(short2(a.uv))/1024+d.expression.xy;
    if(d.action.w>0)coord+=d.action.xy;
    return coord;
}
static inline void blend(thread float3 &p,thread float3 &n,Vertex b,float amount) {
    p=mix(p,position(b),amount);
    n=mix(n,normal(b),amount);
}
static inline void deform(thread float3 &p,thread float3 &n,Skin bind,constant float4x4 *palette) {
    float4 w=float4(bind.weights);
    w/=dot(w,float4(1));
    float4x4 m=palette[bind.indices.x]*w.x+palette[bind.indices.y]*w.y
        +palette[bind.indices.z]*w.z+palette[bind.indices.w]*w.w;
    p=(m*float4(p,1)).xyz;
    n=(m*float4(n,0)).xyz;
}
static inline void place(thread float3 &p,thread float3 &n,constant Draw &d) {
    p*=d.motion.y;
    float co=cos(d.motion.z),si=sin(d.motion.z);
    p.yz=float2x2(co,si,-si,co)*p.yz;
    n.yz=float2x2(co,si,-si,co)*n.yz;
    p.y+=d.motion.x;
    float c=cos(d.pose.z),s=sin(d.pose.z);
    float2x2 rotation=float2x2(c,-s,s,c);
    p.xz=rotation*p.xz+d.pose.xy;
    p.y+=.012;
    n.xz=rotation*n.xz;
}
}
void natureVertex(thread float3 &p, uint kind, float2 uv, float wind, float time, bool casting);
float3 natureSurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra,
                     float3 eye, float time, constant float4x4 &sun, constant float4 *contacts,
                     texture2d<half> tile, depth2d<float> depth);
namespace meadow {
using geometry::Vertex;
using geometry::Draw;
struct Frame {
    float4x4 clip;
    float4x4 sun;
    float4 player;
    float4 eye;
    float4 contacts[4];
    float4 source, impulse, tint;
    float4 tracks[8], fronts[3], direction;
};
static_assert(sizeof(Frame)==464,"Meadow frame layout mismatch");
void bendGrass(thread float3 &p, Vertex a, constant Frame &f, bool raised);
void gust(thread float3 &p, constant Frame &f, bool active);
void kick(thread float3 &p, constant Frame &f);
static inline float rimNoise(float2 p) {
    float2 i=floor(p), f=p-i; f=f*f*(3.f-2.f*f);
    float4 h=fract(sin(float4(0,1,57,58)+i.x+57.f*i.y)*43758.55f);
    return mix(mix(h.x,h.y,f.x),mix(h.z,h.w,f.x),f.y);
}
static inline bool canopyGap(float3 p,float3 eye,float2 player,float4 other) {
    float2 q=p.xz+p.y*float2(.7f,.4f);
    float radius=1.02f+.62f*rimNoise(q*4.3f)+.24f*rimNoise(q*13.f+5.f);
    float open=saturate(1.5f*other.w)*(1.f-smoothstep(2.4f,3.2f,distance(other.xy,player)));
    for (int i=0;i<2;++i) {
        float2 who=i?other.xy:player;
        float reach=(eye.z-who.y)/(eye.y-1.f);
        if (length(float2(p.x-who.x,p.z-who.y-(p.y-1.f)*reach))<radius*(i?open:1.f)) return true;
    }
    return false;
}
static inline uint cutout(float a) {
    float covered=saturate((a-.45f)/max(fwidth(a),.004f)+.5f);
    const uint masks[5]={0u,1u,9u,11u,15u};
    return masks[uint(covered*4.f+.5f)];
}
float sunlight(depth2d<float> depth, float3 p, bool person, constant Frame &f);
float3 impactLight(float3 base, float3 p, float3 n, constant Frame &f);
static inline float3 farAir(float3 c, float3 p, constant Frame &f) {
    float2 from=f.eye.w>=1 ? f.eye.xz : f.player.xy;
    float away=distance(p.xz,from);
    float wash=.20f*smoothstep(24.f,46.f,away)+.32f*smoothstep(52.f,120.f,away);
    return mix(c,float3(.40f,.66f,.95f),wash);
}
static inline float3 grade(float3 c) {
    return min(c,.68f)+.32*(1-exp(-max(c-.68,0.f)/.32));
}
void brush(thread float3 &c, thread float3 &light, thread float &fade, float3 p);
float3 ground(float3 c, float3 p, float3 n, float3 light, float fade, float sun,
              float4 gi, float skyLight, uint kind, constant Frame &f);
float3 actor(float3 c, float3 p, float3 n, float sun, float4 gi, float skyLight,
             constant Frame &f, constant Draw &d);
float3 litSurface(float3 c, float3 p, float3 n, float sun, float4 gi, float skyLight,
                  constant Frame &f, half3 unshaded, uint kind, bool person);
float3 pressureWave(float3 c, float3 p, constant Frame &f);
}
struct InkVertex { float3 position; float4 color; float4 brush; };
struct InkOut { float4 position [[position]]; half4 color; float4 brush; };
static_assert(sizeof(InkVertex)==48,"Ink vertex format mismatch");
namespace meadow {
half4 inkPaint(InkOut in);
}


using namespace metal;
static inline float softNoise(float2 xy) {
    float2 uv = floor(xy);
    float4 x = uv.x + float4(0,1,0,1);
    float4 y = uv.y + float4(0,0,1,1);
    float4 salt = fract(x * 0.03773f + y * 0.1171f);
    salt = fract((salt * 17.334f + 2.121f) * salt * (salt + 17.61f));
    float2 f = fract(xy);
    f = f * f * (3 - 2 * f);
    float2 row = mix(salt.xz, salt.yw, f.x);
    return mix(row.x, row.y, f.y);
}
static inline float stoneGrain(float2 xy) {
    float2 w = fwidth(xy);
    return mix(softNoise(xy), .5f, smoothstep(.3f, .9f, max(w.x, w.y)));
}
namespace outdoors {
constant float seaLevel = -.105f;
constant float3 key = float3(.38630f, .81552f, -.42922f);
constexpr sampler tiling(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4));
static inline float bump(float x) { return exp2(-1.4427f*x*x); }
struct Swell { float f, height, breaking, set; };
struct SeaPoint { float2 q, seaward, chop, slope; float s; Swell w; float4 a, b, fine; float broad, near; };
float sunlight(float3 p, float3 n, constant float4x4 &sun, depth2d<float> depth);
float standing(float2 p, constant float4 *contacts);
float3 skyGradient(float3 ray);
float3 airLight(float3 c, float3 ray, float range, float extra);
float2 scatter(float2 cell);
float3 scatter(float3 cell);
float causticNet(float2 p, float t);
float4 stones(float2 p, float scale, float crowd, float sun, float soft, thread float &shade);
SeaPoint seaSkin(float2 q, float3 V, float range, float depth, float s, float2 seaward, float t, texture2d<half> tile);
float3 seaSurface(SeaPoint k, float3 V, float range, float depth, float3 under,
                         float lap, float sun, float t, texture2d<half> tile);
float3 groundLight(float3 c, float3 n, float sun, float contact);
float ripplePatch(float2 p);
float3 rippleRelief(float2 p, float s, float2 seaward, float pitch, float rise);
float laceFoam(float2 q, float cover, float t, float soft, texture2d<half> tile, thread float &body);
float3 dampSand(float3 c, float2 p, float s);
}

namespace meadow {
void bendGrass(thread float3 &p, Vertex a, constant Frame &f, bool raised) {
    float2 push=0;
    float pressure=0;
    int nTracks=min(8,int(-f.direction.w));
    for(int i=0;i<nTracks;i++){
        float4 t=f.tracks[i];
        float2 v=p.xz-t.xy;
        float r2=dot(v,v);
        if(r2>=t.w*t.w)continue;
        float dist=sqrt(r2);
        float strength=t.z*(1-smoothstep(.046f,t.w,dist));
        float weight=max(0.f,strength-pressure);
        push+=v*(weight/max(.065f,dist));
        pressure=max(pressure,strength);
    }
    float4 pulse=f.fronts[0];
    if(pulse.w>0){
        float2 v=p.xz-pulse.xy;
        float r=length(v);
        float strip=pulse.w*(1-smoothstep(.01f,.36f,abs(r-pulse.z)));
        push+=v/max(.06f,r)*strip;
        pressure=max(pressure,strip);
    }
    float flex=raised ? float(a.wind)/255 : smoothstep(.004f,.13f,p.y);
    float base=raised ? float(a.base)*(1.f/768) : 0.f;
    p.xz+=clamp(push,float2(-1),float2(1))*min(.32f,(p.y-base)*.88f)*flex;
    p.y=base+(p.y-base)*(1-.68*saturate(pressure)*flex);
}
void gust(thread float3 &p, constant Frame &f, bool active) {
    float2 push=float2(0);
    float flatten=0;
    if(active){
        for(int i=0;i<8;i++){
            float4 track=f.tracks[i];
            float2 diff=p.xz-track.xy;
            float r=length(diff);
            float force=track.z*(1-smoothstep(.04f,max(.05f,track.w),r));
            push+=diff/max(.02f,r)*max(0.f,force-flatten);
            flatten=max(force,flatten);
        }
        if(f.direction.w>0){
            for(int i=0;i<3;i++){
                float2 diff=p.xz-f.fronts[i].xz;
                float x=dot(diff,f.direction.xz);
                float2 side=diff-x*f.direction.xz;
                float phase=x+.32*dot(side,side);
                float gust=f.fronts[i].w*exp2(-10*phase*phase-dot(side,side));
                push+=gust*(1.85*f.direction.xz+side);
                flatten=max(flatten,.78f*gust);
            }
        }
    }
    p.xz+=p.y*push;
    p.y*=1-.84*flatten;
}
void kick(thread float3 &p, constant Frame &f) {
    float2 outwards=p.xz-f.source.xz;
    float r=length(outwards);
    float t=f.source.w-1-7*r;
    float kick=smoothstep(0.f,3.f,t)*exp2(-max(t,0.f)*.18);
    float bend=kick*(1-smoothstep(.38f,1.67f,r))*f.impulse.w;
    p.xz+=outwards/max(.06f,r)*p.y*bend*1.34;
    p.y*=1-.58*bend;
}
static inline float softSun(depth2d<float> depth,float2 st,float z,constant float4x4 &light) {
    constexpr sampler cmp(coord::normalized,filter::linear,compare_func::less_equal,address::clamp_to_edge);
    float texel=1.f/depth.get_width();
    float2 span=.5f*float2(length(float3(light[0].x,light[1].x,light[2].x)),
                           length(float3(light[0].y,light[1].y,light[2].y)));
    float2 o=clamp(span*.017f,texel,2.f*texel);
    float s=4.f*depth.sample_compare(cmp,st,z);
    s+=2.f*(depth.sample_compare(cmp,st+float2(o.x,0),z)+depth.sample_compare(cmp,st-float2(o.x,0),z)
           +depth.sample_compare(cmp,st+float2(0,o.y),z)+depth.sample_compare(cmp,st-float2(0,o.y),z));
    s+=depth.sample_compare(cmp,st+o,z)+depth.sample_compare(cmp,st-o,z)
      +depth.sample_compare(cmp,st+float2(o.x,-o.y),z)+depth.sample_compare(cmp,st+float2(-o.x,o.y),z);
    return s*(1.f/16.f);
}
float sunlight(depth2d<float> depth, float3 p, bool person, constant Frame &f) {
    float3 lift=person && f.eye.w<=1 ? normalize(float3(1.62,1,.43))*.5 : float3(0,.017,0);
    float3 sc=(f.sun*float4(p+lift,1)).xyz;
    float2 st=sc.xy*float2(.5,-.5)+.5;
    float sun=softSun(depth,st,sc.z-.00048,f.sun);
    if(any(st<0)||any(st>1))sun=1;
    return sun;
}
float3 impactLight(float3 base, float3 p, float3 n, constant Frame &f) {
    float age=f.source.w-1;
    float3 delta=f.source.xyz-p;
    float3 ray=normalize(f.eye.xyz-p);
    float along=dot(delta,ray);
    float3 lateral=delta-ray*along;
    float d2=dot(lateral,lateral);
    float radius2=dot(delta,delta);
    float3 amber=f.tint.rgb;
    float flash=.86*exp2(-age*.39f)*min(f.impulse.w,1.25f);
    float light=0.21+0.79*saturate(dot(n,delta*rsqrt(.0001f+radius2)));
    float3 bounce=amber*(.21+base)*light*flash*(1.64/(.29+radius2*4.7));
    float3 color=base+bounce;
    float u=saturate(age/13);
    float radius=(.165+.68*u*(2-u))*f.impulse.w;
    float r=sqrt(d2+.000001);
    float shell=r-radius;
    float fade=(1-u)*(1-u)*smoothstep(-.15f,.03f,along);
    float facing=dot(lateral/r,f.impulse.xyz);
    float arc=smoothstep(.13f,.91f,abs(facing));
    float rim=exp2(-abs(shell)*84)*.83+exp2(-abs(shell+.033)*21)*.21;
    color+=float3(1,.87,.49)*fade*rim*arc;
    float glow=flash*smoothstep(-.36f,-.025f,along);
    color+=glow*(amber*(.49*exp2(-d2*12)+2.21*exp2(-d2*58))
                +float3(2.6,2.1,1.34)*exp2(-d2*112));
    return color;
}
void brush(thread float3 &c, thread float3 &light, thread float &fade, float3 p) {
    float brush=sin(p.x*9+p.z*5)*cos(p.z*13-p.x*4);
    c*=1+.032*brush;
    light=float3(.91,.91,0);
    fade=1;
}
float3 ground(float3 c, float3 p, float3 n, float3 light, float fade, float sun,
              float4 gi, float skyLight, uint kind, constant Frame &f) {
    if(f.eye.w==1){
      float speckle=sin(p.x*2.84+p.z)*cos(p.z*3.9)+.37*sin(p.z*9.0+p.x*7.8);
      c*=.93+.07*speckle;
      light.x*=.78+.22*smoothstep(-1.f,.6f,speckle);
    }
    float2 delta=p.xz-f.player.xy;
    delta-=float2(-1.62,-.43)*clamp(dot(delta,float2(-1.62,-.43))/2.8093f,0.f,1.6f);
    float foot=f.eye.w>0 ? 0 : 1-smoothstep(.009f,.056f,dot(delta,delta));
    float visibility=mix(light.x,min(light.x,sun),mix(.42f,.93f,fade))*(1-.79*foot);
    float sunlight=.83*smoothstep(.381f,.606f,visibility)+.17*visibility;
    float3 cool=c*(float3(.30,.41,.50)+float3(.12,.045,.01)*light.x)+c*c*float3(.05,.04,.02);
    float3 gold=c*float3(1.113,1.031,.778)+float3(.04,.03,.012);
    if(kind==10){
        sunlight=sun;
        cool=c*float3(.19,.45,.69)*skyLight+float3(.005,.017,.039)+gi.g*c*float3(.12,.12,.03);
        gold=c*float3(1.39,1.14,.69)*(.78+.31*saturate(n.y)) + cool*.27;
    }
    c=mix(cool*(.675+.36*light.y),gold,sunlight);
    float occlusion=outdoors::standing(p.xz,f.contacts);
    c*=1-occlusion*float3(1,.92,.73);
    return c;
}
float3 actor(float3 c, float3 p, float3 n, float sun, float4 gi, float skyLight,
             constant Frame &f, constant Draw &d) {
    float3 V=normalize(f.eye.xyz-p);
    float3 L=normalize(f.eye.w>1 ? float3(9,19,-10):float3(1.62,1,.43));
    float NdotL=dot(n,L);
    float wrap=smoothstep(-.52f,.78f,NdotL);
    float sky=n.y*.5+.5;
    float3 ambient=mix(float3(.22,.24,.23),float3(.50,.65,.94)*skyLight,sky);
    ambient+=gi.g*float3(.39,.46,.13)*(1-sky);
    float direct=sun*(.12+.88*wrap);
    float3 key=float3(1.38,1.10,.68)*direct;
    float3 diffuse=c*(ambient+key);
    if(d.action.w>0)diffuse*=.81+.22*smoothstep(-.15f,.29f,NdotL);
    float edge=pow(saturate(1-dot(n,V)),3.f);
    float rim=edge*smoothstep(-.31f,.74f,NdotL)*(.46+.54*sun);
    float sheen=pow(saturate(dot(n,normalize(V+L))),22.f)*sun;
    float localY=max(0.f,(p.y-d.motion.x)/max(.001f,d.motion.y));
    float low=1-smoothstep(.01f,.38f,localY);
    c=diffuse*(1-.34*low)+float3(.035,.058,.017)*low
        +float3(.44,.33,.15)*rim+float3(.09,.074,.049)*sheen;
    return c;
}
float3 litSurface(float3 c, float3 p, float3 n, float sun, float4 gi, float skyLight,
                  constant Frame &f, half3 unshaded, uint kind, bool person) {
    float l=dot(n,f.eye.w>1?normalize(float3(9,19,-10)):normalize(float3(1.62,1,.43)));
    float lit=smoothstep(.04f,.16f,l*sun);
    float top=smoothstep(.56f,.99f,l);
    float rim=smoothstep(.64f,.81f,1-abs(dot(n,normalize(f.eye.xyz-p))));
    float3 fill=c*float3(.50,.55,.68)+float3(.006,.008,.016);
    float skin=person ? saturate((c.r-c.b*1.15f)*2.2f)*saturate(c.g*5-.6f) : 0;
    fill=mix(fill,c*float3(.78,.60,.54)+float3(.010,.008,.012),skin);
    float3 bright=c*mix(float3(1.17,.95,.75),float3(1.56,1.28,.98),top);
    float3 shaded=mix(fill,bright,lit);
    if(kind==2||kind==5)shaded=mix(shaded,c,.39f);
    else shaded+=rim*lit*float3(.25,.145,.074);
    c=shaded;
    if(f.eye.w>1) {
        float3 ambient=float3(.37,.46,.66)*skyLight*(.73+.27*n.y);
        ambient+=float3(.24,.32,.09)*gi.g*(.5-.5*n.y);
        float3 key=float3(1.56,1.24,.83)*sun*smoothstep(-.35f,.75f,l);
        c=float3(unshaded)*(ambient+key)+float3(.013,.017,.027);
        c+=float3(.29,.21,.11)*rim*sun*saturate(l+.41);
    }
    return c;
}
float3 pressureWave(float3 c, float3 p, constant Frame &f) {
    for(int i=0;i<3;i++){
        float3 delta=p-f.fronts[i].xyz;
        float axial=dot(delta,f.direction.xyz);
        float lateral=max(0.f,dot(delta,delta)-axial*axial);
        float band=axial+.32*lateral;
        float energy=f.fronts[i].w*exp2(-16*band*band-1.7*lateral);
        c+=energy*(f.tint.w>0 ? f.tint.rgb:float3(.12,.42,.64));
    }
    return c;
}
half4 inkPaint(InkOut in) {
    if(in.brush.z<.5) return half4(in.color.rgb*in.color.a,in.color.a);
    float u=in.brush.x,v=in.brush.y;
    float3 hue=float3(in.color.rgb);
    float power=in.color.a;
    float3 emission;
    if(in.brush.z==12.f) {
        float2 p=in.brush.xy;
        float r=dot(p,p);
        float shell=1.f-smoothstep(.72f,1.f,r);
        float edge=smoothstep(.27f,.83f,r);
        float2 glint=p-float2(-.36f,.43f);
        float shine=exp2(-36.f*dot(glint,glint));
        float arc=smoothstep(.22f,.62f,-p.y)*edge;
        float alpha=power*shell*saturate(.047f+.56f*edge+shine+.28f*arc);
        return half4(half3(mix(hue,float3(1),shine)*alpha),half(alpha));
    }
    if(in.brush.z==11.f) {
        float2 p=in.brush.xy;
        float age=in.brush.w;
        float rolling=stoneGrain(1.7f*p+age)+.38f*stoneGrain(4.7f*p-age);
        float density=1.f-smoothstep(.04f,1.f,dot(p,p)+.43f*(rolling-.68f));
        density*=power;
        float rim=.91f+.16f*rolling+.14f*p.y;
        return half4(half3(hue*(rim*density)),half(density));
    }
    if(in.brush.z<1.5) {
        float d=v-.23;
        float edge=exp2(-d*d*88);
        float bed=exp2(-v*v*4);
        float end=smoothstep(0.f,.28f,u)*(1-smoothstep(.88f,1.f,u));
        emission=(float3(.91,1,.94)*edge*.86+hue*bed*.48)*end;
    } else {
        float2 dist=float2((u-.79)*5,v);
        float core=exp2(-dot(dist,dist)*6);
        float streak=exp2(-v*v*24)*smoothstep(.0f,.71f,u)*(1-smoothstep(.77f,1.f,u));
        float halo=exp2(-dot(dist,dist)*1.35);
        emission=float3(1,1,.83)*core+hue*(streak*1.62+halo*.82);
    }
    return half4(half3(emission*power),0);
}
}
using geometry::Vertex;
using geometry::Skin;
using geometry::Draw;
struct Varyings {
    float4 clip [[position]];
    float3 world;
    half3 n [[centroid_perspective]];
    half3 color [[centroid_perspective]];
    float2 uv;
    half tree;
};
vertex Varyings meadowVertex(const device Vertex* frameA [[buffer(0)]],
                           const device Vertex* frameB [[buffer(1)]],
                           constant meadow::Frame &f [[buffer(2)]],constant Draw &d [[buffer(3)]],
                           const device Skin *skin [[buffer(4)]],
                           constant float4x4 *palette [[buffer(5)]],
                           uint id [[vertex_id]]) {
    Vertex a=frameA[id];
    uint kind=d.flags.x;
    float3 p=geometry::position(a);
    float3 n=geometry::normal(a);
    if(d.flags.z){
        geometry::blend(p,n,frameB[id],d.pose.w);
        if(d.action.w>0)geometry::deform(p,n,skin[id],palette);
        geometry::place(p,n,d);
    } else if(kind>=41 && kind<48){
        natureVertex(p,kind,float2(short2(a.uv))/1024.f,float(a.wind),f.player.z,d.flags.w!=0);
    } else if(!d.flags.w){
        if(kind==6 && a.wind && f.direction.w<0 && all(abs(p.xz-f.player.xy)<float2(11)))
            meadow::bendGrass(p,a,f,d.action.z==1);
        if(kind==10 && p.y>.001)meadow::gust(p,f,true);
        if((kind==10 || kind==1) && f.source.w>0 && p.y>.001)meadow::kick(p,f);
    }
    Varyings o;
    o.world=p;
    o.clip=(d.flags.w?f.sun:f.clip)*float4(p,1);
    if (d.flags.x == 41) o.clip.z = o.clip.w*.99999f;
    o.n=half3(normalize(n+float3(0,.0001,0)));
    o.color=geometry::color(a);
    o.uv=geometry::uv(a,d);
    o.tree=a.tree;
    return o;
}
fragment void meadowShadow() {}
fragment half4 meadowNormals(Varyings in [[stage_in]]) {
    return half4(normalize(in.n)*.5h+.5h,1.h);
}
constexpr sampler surfaced(filter::linear,mip_filter::linear,address::clamp_to_edge,max_anisotropy(8));
fragment half4 meadowShade(Varyings in [[stage_in]],constant meadow::Frame &f [[buffer(2)]],
                           constant Draw &d [[buffer(3)]],texture2d<half> paint [[texture(0)]],
                           depth2d<float> depth [[texture(2)]]) {
    uint kind=d.flags.x;
    float3 p=in.world, n=normalize(float3(in.n));
    bool actor=kind==8;
    float3 c;
    if(kind>=41 && kind<48){
        c=natureSurface(kind,p,n,float3(in.color),in.uv,float(in.tree),f.eye.xyz,f.player.z,
                        f.sun,f.contacts,paint,depth);
    } else {
        half3 pigment=in.color;
        if(d.flags.y) pigment*=paint.sample(surfaced,in.uv).rgb;
        c=float3(pigment);
        float sun=meadow::sunlight(depth,p,false,f);
        const float4 gi=float4(1,0,1,0);
        const float skyLight=1.36f;
        if(kind==1 || kind==6 || kind==7 || kind==10){
            float3 light;
            float fade;
            meadow::brush(c,light,fade,p);
            c=meadow::ground(c,p,n,light,fade,sun,gi,skyLight,kind,f);
        } else if(actor){
            c=meadow::actor(c,p,n,sun,gi,skyLight,f,d);
        } else {
            c=meadow::litSurface(c,p,n,sun,gi,skyLight,f,pigment,kind,false);
        }
        if(f.direction.w>0 && (kind==10 || actor))c=meadow::pressureWave(c,p,f);
    }
    if(f.source.w>0 && f.source.w<15)c=meadow::impactLight(c,p,n,f);
    if(kind<41)c=meadow::farAir(c,p,f);
    return half4(half3(meadow::grade(c)),actor?1.h:0.h);
}
vertex InkOut inkVertex(const device InkVertex *vertices [[buffer(0)]],
                        constant meadow::Frame &f [[buffer(2)]],uint id [[vertex_id]]) {
    InkVertex v=vertices[id];
    return {f.clip*float4(v.position,1),half4(v.color),v.brush};
}
