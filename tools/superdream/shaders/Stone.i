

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

constant float3 sunWay = float3(.38630f, .81552f, -.42922f);
constant float3 sunTint = float3(1.30f, 1.09f, .79f);
constant float3 skyTint = float3(.36f, .47f, .74f);
constant float3 courtTint = float3(.62f, .43f, .25f);
constant float3 floorGold = float3(1.14f, 1.03f, .81f);
constant float3 floorCool = float3(.485f, .435f, .405f);
constant float2 middle = float2(10.f, 15.f);
constant float4x4 openSky = float4x4(float4(0),float4(0),float4(0),float4(9.f,9.f,0,1));
static inline float2 dice2(float2 cell) {
    uint2 u = uint2(int2(cell)+65536)*1664525u+1013904223u;
    u.x += u.y*1664525u; u.y += u.x*1664525u;
    u ^= u>>16;
    u.x += u.y*1664525u; u.y += u.x*1664525u;
    u ^= u>>16;
    return float2(u&0xffffffu)/16777216.f;
}
static inline float3 dice3(float3 cell) {
    uint3 u = uint3(int3(cell)+65536)*1664525u+1013904223u;
    u.x += u.y*u.z; u.y += u.z*u.x; u.z += u.x*u.y;
    u ^= u>>16;
    u.x += u.y*u.z; u.y += u.z*u.x; u.z += u.x*u.y;
    return float3(u&0xffffffu)/16777216.f;
}
static inline float mottle(float2 xy) {
    float2 cell = floor(xy), f = xy-cell;
    float4 x = cell.x+float4(0,1,0,1), y = cell.y+float4(0,0,1,1);
    float4 h = fract(x*.03773f+y*.1171f);
    h = fract((h*17.334f+2.121f)*h*(h+17.61f));
    f = f*f*(3.f-2.f*f);
    float2 row = mix(h.xz,h.yw,f.x);
    return mix(row.x,row.y,f.y);
}
static inline float3 airColour(float3 ray) {
    float h = max(ray.y,0.f);
    float3 c = mix(float3(.40f,.74f,.95f),float3(.13f,.47f,.93f),smoothstep(0.f,.20f,h));
    return mix(c,float3(.055f,.27f,.80f),smoothstep(.14f,.80f,h));
}

static inline float castLight(float3 p, float3 n, float2 from, constant float4x4 &sun, depth2d<float> depth) {
    constexpr sampler cmp(coord::normalized, filter::linear, compare_func::less_equal, address::clamp_to_edge);
    
    float3 q = (sun*float4(p+n*.022f+float3(0,.012f,0),1)).xyz;
    float2 st = q.xy*float2(.5f,-.5f)+.5f;
    if (any(st < 0.f) || any(st > 1.f)) return 1.f;
    float2 f = p.xz-middle;
    float r = length(f), away = length(from), wide = mix(1.f,2.7f,smoothstep(2.5f,3.7f,r));
    const float2 ring[8] = {float2(.92f,.38f),float2(.38f,-.92f),float2(-.92f,-.38f),float2(-.38f,.92f),
                            float2(.36f,.36f),float2(.36f,-.36f),float2(-.36f,-.36f),float2(-.36f,.36f)};
    float s = 0.f;
    for (int i = 0; i < 8; ++i) s += depth.sample_compare(cmp,st+ring[i]*.0008f*wide,q.z-.0005f);
    float2 edge = min(st,1.f-st);
    return mix(1.f,.125f*s,smoothstep(0.f,.05f,min(edge.x,edge.y)));
}
static inline float strata(float3 p, float foot) {
  if (foot >= .04f)
    return 0.f;
  float y = p.y + .045f * mottle(p.xz * 2.1f) + .012f * mottle(p.xz * 11.f),
        x = p.x + p.z;
  float broad = mottle(float2(y * 21.f, x * .9f)) - .5f,
        thin = foot >= .012f ? 0.f : mottle(float2(y * 74.f, x * 2.3f)) - .5f;
  float grit =
      foot >= .006f ? 0.f : mottle(float2(x * 150.f, p.y * 170.f)) - .5f;
  return .07f * broad * (1.f - smoothstep(.014f, .04f, foot)) +
         .12f * thin * (1.f - smoothstep(.004f, .012f, foot)) +
         .10f * grit * (1.f - smoothstep(.002f, .006f, foot));
}
static inline float cushions(float2 q, thread float2 &lean) {
    float2 cell = floor(q-.5f); float best = 9.f; lean = float2(0.f);
    for (int i = 0; i < 4; ++i) {
        float2 o = cell+float2(i&1,i>>1), d = q-o-.2f-.6f*dice2(o);
        float e = dot(d,d)*(1.f+.8f*dice2(o+19.f).x);
        if (e < best) { best = e; lean = d; }
    }
    return saturate(1.f-best*2.1f);
}
static float leafage(float3 p, float3 n, float foot, thread float3 &m) {
  if (foot >= .34f) {
    m = normalize(m);
    return .80f;
  }
    float3 cell = floor(p-.5f);
    float top = -9.f, tone = .34f; float3 tilt = 0.f;
    for (int i = 0; i < 8; ++i) {
        float3 o = cell+float3(i&1,(i>>1)&1,i>>2), h = dice3(o), k = dice3(o+57.f), d = p-(o+.15f+.7f*h);
        float3 a = k*2.f-1.f; a.y -= .55f; a = normalize(a-n*dot(a,n)+1e-4f);
        float u = dot(d,a)/.78f, v = dot(d,cross(n,a))/.36f, out = -dot(d,n)+.35f*k.z;
        float wide = saturate((1.f-u)*(1.f+u))*(1.f-.30f*u);
        if (out > top && abs(v) < wide) {
            top = out;
            float rib = 1.f-smoothstep(.03f,.10f+foot*2.f,abs(v));
            tone = .62f+.42f*k.x+.20f*u+.13f*sign(v)-.16f*rib;
            tilt = (h*2.f-1.f)*.55f+cross(n,a)*sign(v)*.22f;
        }
    }
    float keep = 1.f-smoothstep(.10f,.34f,foot);
    m = normalize(m+tilt*keep);
    return mix(.80f,tone,keep);
}
static inline float inset(float2 q, float corner) {
    float2 d = corner-q;
    return corner-length(max(d,0.f))-min(max(d.x,d.y),0.f);
}
static inline float3 limestone(float2 p, float2 id, float foot) {
    float2 h = dice2(id), q = p+h*37.f;
    float turn = 6.2832f*h.x, c = cos(turn), s = sin(turn);
    float2 b = float2(q.x*c+q.y*s,q.y*c-q.x*s);
    float cloud = mottle(b*float2(1.3f,2.6f))*.62f+mottle(b*float2(3.7f,8.1f))*.38f;
    float vein = 1.f-smoothstep(0.f,.05f+foot*4.f,abs(cloud-.52f+.05f*mottle(b*17.f)));
    float fine = 1.f-smoothstep(.004f,.014f,foot);
    float grain =
        fine <= 0.f ? 0.f : (mottle(b * float2(46.f, 71.f)) - .5f) * fine;
    float3 k = 1.f+.15f*(cloud-.5f)*float3(.8f,1.f,1.25f)+.055f*vein*float3(1.f,.95f,.8f)+.045f*grain;
    if (foot >= .012f)
      return k;
    float2 g = b*19.f, cell = floor(g), r = dice2(cell+7.f);
    float2 d = g-cell-.3f-.4f*dice2(cell+31.f);
    d.y *= 1.7f;
    float hole = step(r.x,.13f)*(1.f-smoothstep(.05f+.10f*r.y,.11f+.13f*r.y,length(d)))*(1.f-smoothstep(.004f,.012f,foot));
    return k*(1.f-.26f*hole);
}
static float3 lawnColour(float2 q, float foot, thread float3 &m) {
    float3 c = mix(float3(.150f,.330f,.040f),float3(.36f,.54f,.070f),smoothstep(.15f,.85f,.7f*mottle(q*.9f)+.3f*mottle(q*3.7f)));
    return c*(.45f+.62f*leafage(float3(q.x,.3f,q.y)*float3(24.f,1.f,24.f),float3(0,1,0),foot*24.f,m));
}
struct Paving { float3 c, n; float polish, joint; };
static Paving paving(float2 q, float foot) {
    const float3 honey = float3(.80f,.575f,.345f), rose = float3(.73f,.455f,.30f), pale = float3(.90f,.725f,.50f);
    const float3 teal = float3(.045f,.285f,.265f), brass = float3(.78f,.47f,.13f), clay = float3(.50f,.115f,.075f), navy = float3(.022f,.07f,.115f);
    const float2 lane = float2(.8f,-.6f);
    Paving o;
    float r = length(q);
    float2 out = q/max(r,1e-4f), side = float2(-out.y,out.x);
    float a = atan2(dot(q,float2(.6f,.8f)),dot(q,lane))/6.2831853f;
    float aa = max(.5f * foot, .0007f), in = 0.f;
    float seen = 1.f-smoothstep(.012f,.04f,foot);
    float2 tilt;
    if (r <= .50f) {
      float e = aa;
      float split = smoothstep(-e, e, dot(q, float2(.6f, .8f)));
      float swirl =
          mottle(q * float2(6.f, 17.f)) * .6f + mottle(q * 23.f) * .4f;
      float3 c = mix(clay * (1.05f + .3f * swirl), pale * (.94f + .16f * swirl),
                     split);
      c = mix(c, teal * (.8f + .4f * swirl),
              max(smoothstep(.375f - e, .375f + e, r),
                  1.f - smoothstep(.135f - e, .135f + e, r)));
      c = mix(c, pale, 1.f - smoothstep(.085f - e, .085f + e, r));
      float line =
          min(min(abs(r - .375f), abs(r - .487f)),
              min(abs(r - .135f),
                  r < .37f && r > .14f ? abs(dot(q, float2(.6f, .8f))) : 1.f));
      c = mix(c, brass, 1.f - smoothstep(.010f, .010f + e, line));
      o.c = c;
      o.polish = 1.f;
      o.joint = 0.f;
      tilt = float2(0.f);
    } else if (r > 2.84f && r < 3.62f) {
      float e = aa * 1.2f;
      float t = (r - 2.84f) / .78f;
      float3 c = pale * .92f * limestone(q, float2(3.f, 8.f), foot);
      float bits = fract(a * 96.f),
            nick = min(bits, 1.f - bits) * 6.2832f * r / 96.f;
      float2 tone = dice2(float2(floor(a * 96.f), 5.f));
      float swirl = mottle(q * float2(9.f, 13.f) + tone * 9.f) * .6f +
                    mottle(q * 31.f) * .4f;
      float3 green = teal * (.72f + .50f * tone.x) * (.80f + .42f * swirl);
      float tesserae = smoothstep(2.915f - e, 2.915f + e, r) *
                       (1.f - smoothstep(3.125f - e, 3.125f + e, r));
      c = mix(
          c, mix(green, brass * .55f, 1.f - smoothstep(.004f, .004f + e, nick)),
          tesserae);
      float red = smoothstep(3.205f - e, 3.205f + e, r) *
                  (1.f - smoothstep(3.515f - e, 3.515f + e, r));
      float3 jasper = clay * (.86f + .34f * swirl);
      float beat = fract(a * 24.f) - .5f;
      float2 z = float2(abs(beat) * 6.2832f * r / 24.f, abs(r - 3.36f));
      float big = z.x * .55f + z.y;
      jasper = mix(jasper, brass, 1.f - smoothstep(.118f - e, .118f + e, big));
      jasper =
          mix(jasper, navy * 1.4f, 1.f - smoothstep(.092f - e, .092f + e, big));
      jasper = mix(jasper, pale, 1.f - smoothstep(.040f - e, .040f + e, big));
      float2 y = float2((.5f - abs(beat)) * 6.2832f * r / 24.f, abs(r - 3.36f));
      jasper =
          mix(jasper, brass, 1.f - smoothstep(.034f - e, .034f + e, y.x + y.y));
      c = mix(c, jasper, red);
      float line =
          1.f - smoothstep(.011f, .011f + e,
                           min(min(abs(r - 2.868f), abs(r - 3.165f)),
                               min(abs(r - 2.915f) + .006f, abs(r - 3.565f))));
      c = mix(c, brass, line);
      o.c = c;
      o.polish = 1.f;
      o.joint = max(1.f - smoothstep(.005f - aa, .005f + aa,
                                     min(r - 2.84f, 3.62f - r)),
                    0.f) *
                .7f;
      tilt = (dice2(float2(floor(a * 96.f), 2.f)) - .5f) * .016f * tesserae;
      
    } else {
      float inner, outer, count, wear = 0.f;
      if (r < 1.24f) {
        inner = .50f;
        outer = 1.24f;
        count = 8.f;
      } else if (r < 2.02f) {
        inner = 1.24f;
        outer = 2.02f;
        count = 13.f;
      } else if (r < 2.84f) {
        inner = 2.02f;
        outer = 2.84f;
        count = 19.f;
      } else if (r < 3.62f) {
        inner = 2.84f;
        outer = 3.62f;
        count = 48.f;
      } else if (r < 4.42f) {
        inner = 3.62f;
        outer = 4.42f;
        count = 27.f;
        wear = .6f;
      } else if (r < 5.22f) {
        inner = 4.42f;
        outer = 5.22f;
        count = 32.f;
        wear = 1.f;
      } else if (r < 6.10f) {
        inner = 5.22f;
        outer = 6.10f;
        count = 37.f;
        wear = 1.f;
      } else {
        inner = 6.10f;
        outer = 7.05f;
        count = 43.f;
        wear = 1.f;
      }
      float2 wob = float2(mottle(q * 3.1f), mottle(q * 3.1f + 9.f)) - .5f;
      float turn = fract(a + inner * .381f) * count, slab = floor(turn),
            f = turn - slab;
      float mid = .5f * (inner + outer), wide = 6.2831853f * r / count;
      float2 near = float2((.5f - abs(f - .5f)) * wide,
                           .5f * (outer - inner) - abs(r - mid)) +
                    wob * mix(.006f, .040f, wear);
      float2 id = float2(slab + count * 3.f, floor(inner * 20.f));
      float2 h = dice2(id), h2 = dice2(id + 53.f);
      float gap = mix(.007f, .011f, wear),
            corner = mix(.035f, .085f, wear) * (.6f + .8f * h2.x);
      in = inset(near, corner);
      if (wear > 0.f && seen > 0.f) {
        float flake = smoothstep(.60f, .655f, mottle(q * 8.7f + h * 9.f)) *
                      (.4f + mottle(q * 31.f));
        in -= wear * seen * (.020f * flake + .007f * (mottle(q * 43.f) - .5f));
      }
      o.joint = 1.f - smoothstep(gap - aa, gap + aa, in);
      o.c = mix(mix(honey, rose, .85f * h.x * h.x), pale,
                .60f * step(.62f, h.y) * h2.y) *
            (.88f + .18f * h2.x);
      o.c *= limestone(q, id, foot);
      o.polish = .62f * (1.f - .6f * wear);
      float roll = 1.f - smoothstep(gap, gap + mix(.022f, .024f, wear), in);
      float2 fall = near.x < near.y ? side * (f < .5f ? -1.f : 1.f)
                                    : out * (r < mid ? -1.f : 1.f);
      tilt = (h - .5f) * .020f + fall * roll * .36f * seen;
      if (wear > 0.f && foot < .010f) {
        float dress =
            .5f * sin((q.x * cos(6.28f * h.y) + q.y * sin(6.28f * h.y)) * 88.f +
                      3.f * mottle(q * 7.f));
        o.c *= 1.f + .030f * dress * wear *
                         (1.f - smoothstep(.003f, .010f, foot)) *
                         smoothstep(.35f, .6f, mottle(q * 2.3f + 4.f));
      }
      o.c *= 1.f + .13f * roll * (1.f - o.joint) * seen;
      if (foot < .010f) {
        float2 fleck = q * 61.f;
        float2 at = floor(fleck), kind = dice2(at + 3.f);
        float dot0 =
            step(kind.x, .10f) *
            (1.f -
             smoothstep(.10f + .16f * kind.y, .20f + .20f * kind.y,
                        length(fleck - at - .3f - .4f * dice2(at + 11.f))));
        o.c *= 1.f + (.35f + .65f * wear) *
                         ((.12f * (mottle(q * 170.f) - .5f) +
                           .07f * (mottle(q * 88.f + 5.f) - .5f) +
                           .05f * (mottle(q * 49.f + 3.f) - .5f)) *
                              (1.f - smoothstep(.003f, .008f, foot)) -
                          .20f * dot0 * (1.f - smoothstep(.004f, .010f, foot)));
      }
      if (h2.y > .91f && (r < 2.84f || r > 3.62f) && r > 1.24f) {
        float2 d =
            float2((f - .5f) * wide, r - mid) - float2(.10f, .06f) * (h - .5f);
        float size = .115f + .05f * h.x, l = length(d) / size,
              w = fract(atan2(d.y, d.x) / 6.2831853f + h.y);
        float whorl = log(max(l, .02f)) * 1.75f - w, edge = fract(whorl),
              soft = max(.05f, foot * 30.f);
        float body = 1.f - smoothstep(-.3f * soft, .5f * soft, whorl);
        edge = whorl > -.02f ? .98f : edge;
        float groove =
            smoothstep(0.f, .20f, edge) * (1.f - smoothstep(.80f, 1.f, edge));
        float rib = .5f + .5f * sin((w * 20.f + 1.2f * edge) * 6.2831853f);
        float show = body * (1.f - smoothstep(.010f, .028f, foot));
        o.c *= mix(float3(1.f),
                   mix(float3(.62f, .52f, .45f),
                       mix(float3(.90f, .84f, .78f),
                           float3(1.12f, 1.10f, 1.05f), rib * groove),
                       groove),
                   show * .8f);
      }
      float along = abs(dot(q, lane)), across = abs(dot(q, float2(.6f, .8f)));
      if (r > .50f && r < 2.84f) {
        float line =
            (1.f - smoothstep(.006f, .006f + aa, abs(across - .052f))) *
            step(along, 2.55f);
        float2 tip = float2(abs(along - 2.62f) * .62f, across);
        float mark = 1.f - smoothstep(.088f, .088f + aa, tip.x + tip.y),
              heart = 1.f - smoothstep(.058f, .058f + aa, tip.x + tip.y);
        o.c = mix(o.c, brass, max(line, mark));
        o.c = mix(o.c, teal * 1.1f, heart);
        o.joint *= 1.f - max(line, mark);
        o.polish = mix(o.polish, 1.f, max(line, mark));
      }
    }
    float3 deep = float3(.20f, .115f, .075f);
    o.c = mix(o.c, o.c * deep * 1.9f,
              o.joint * (.85f - .35f * smoothstep(.01f, .05f, foot)));
    bool dry = r <= 3.63f || in > .049f + aa;
    if (dry && r + .381f < min(6.34f, 6.42f - 2.f * aa)) {
      o.polish *= 1.f - o.joint;
      o.n = normalize(float3(tilt.x, 1.f, tilt.y));
      return o;
    }
    float damp = smoothstep(3.7f,5.6f,r+1.5f*(mottle(q*.62f+3.f)-.5f));
    float creep = damp*(.004f+.030f*smoothstep(.48f,.80f,mottle(q*1.25f+8.f)));
    float2 lean, fine; float cush = cushions(q*38.f+1.6f*mottle(q*6.f),lean), leaf = cushions(q*92.f+7.f,fine);
    cush = mix(cush,.55f,smoothstep(.010f,.024f,foot)); leaf = mix(leaf,.55f,smoothstep(.003f,.008f,foot));
    float moss = damp > .02f && r > 3.63f ? 1.f-smoothstep(-aa,aa,in-creep-.020f*(cush-.45f)-.007f*(leaf-.5f)) : 0.f;
    float tuft = saturate(.44f*cush+.42f*leaf+.06f)*(.75f+.5f*mottle(q*9.f));
    o.c = mix(o.c,mix(float3(.070f,.150f,.030f),float3(.300f,.430f,.075f),tuft),moss);
    float rim = r+.55f*(mottle(q*1.7f)-.5f)+.16f*(mottle(q*9.f)-.5f)+.05f*(mottle(q*46.f)-.5f);
    float lawn = smoothstep(6.42f-aa*2.f,6.42f+aa*2.f,rim);
    o.c *= 1.f-.35f*smoothstep(6.34f,6.42f,rim)*(1.f-lawn);
    float3 blades = float3(0,1,0);
    if (lawn > 0.f) o.c = mix(o.c,lawnColour(q,foot,blades),lawn);
    moss = max(moss,lawn);
    o.polish *= (1.f-moss)*(1.f-o.joint);
    tilt = tilt*(1.f-moss)+(moss-lawn)*(lean*.8f+fine*.5f)*seen+lawn*blades.xz*.6f;
    o.n = normalize(float3(tilt.x,1.f,tilt.y));
    return o;
}
static float3 quarried(float3 p, thread float3 &n, float scale, float foot, float rough) {
    float3 base = n, tint = 1.f;
    for (int level = 0; level < 2; ++level) {
        float size = scale*(level ? 2.3f : .72f), keep = 1.f-smoothstep(.10f,.30f,foot*size);
        if (keep <= 0.f) break;
        float3 q = p*size*float3(1.f,1.35f,1.f);
        q += .22f*float3(mottle(q.yz*1.3f),mottle(q.zx*1.3f+4.f),mottle(q.xy*1.3f+8.f));
        float3 cell = floor(q-.5f), id = 0.f, next = 0.f;
        float a = 9.f, b = 9.f;
        for (int i = 0; i < 8; ++i) {
            float3 o = cell+float3(i&1,(i>>1)&1,i>>2), d = o+.18f+.64f*dice3(o)-q;
            float e = dot(d,d);
            if (e < a) { b = a; next = id; a = e; id = o; } else if (e < b) { b = e; next = o; }
        }
        float seam = sqrt(b)-sqrt(a), wide = max(.030f,1.6f*foot*size);
        float3 own = dice3(id+31.f), h = mix(dice3(next+31.f),own,.5f+.5f*saturate(seam/max(.05f,2.4f*foot*size)));
        float3 tilt = h*2.f-1.f;
        tilt -= base*dot(tilt,base);
        n += tilt*(level ? .20f : .52f)*keep*rough;
        float line = 1.f-smoothstep(.2f*wide,wide,seam);
        tint *= 1.f+keep*((level ? .04f : .18f)*(h.y-.5f)*2.f+line*(own.z > .72f ? -.24f : .12f*saturate(.4f+base.y))*(level ? .25f : 1.f));
    }
    if (rough > 1.f) { n = normalize(n); return tint; }
    float lift = (p.y+.10f*p.x+.05f*p.z+.05f*mottle(p.xz*3.f))*scale*2.4f, bed = fract(lift);
    float fade = (1.f-smoothstep(.08f,.30f,foot*scale*2.4f))*(1.f-smoothstep(.55f,.9f,abs(base.y)));
    float hard = dice2(float2(floor(lift),3.f)).x;
    n.y += fade*(.30f*(1.f-smoothstep(0.f,.16f,bed))-.22f*smoothstep(.82f,.96f,bed));
    tint *= 1.f+fade*(.18f*(hard-.5f)-.30f*smoothstep(.86f,.95f,bed)*(1.f-smoothstep(.97f,1.f,bed)));
    n = normalize(n);
    return mix(tint,tint*float3(1.04f,1.f,.94f),hard);
}
static inline float courtContact(float3 p, constant float4 *contacts) {
  float contact = 0.f;
  for (int i = 0; i < 4; ++i) {
    float2 d = p.xz - contacts[i].xy;
    contact = max(contact, contacts[i].w * exp(-dot(d, d) * contacts[i].z));
  }
  return contact;
}
float3 stoneFloor(float3 p, float3 n, float extra, float3 eye,
                  constant float4x4 &sunView, constant float4 *contacts,
                  depth2d<float> depth) {
  float2 q = p.xz - middle, from = eye.xz - middle;
  float3 to = eye - p;
  float range = length(to);
  float3 V = to / range;
  float open = extra / 255.f;
  float sun = castLight(p, n, from, sunView, depth);
  float contact = courtContact(p, contacts);
  float foot = range * .00075f / max(V.y, .15f);
  Paving k = paving(q, foot);
  float slant = clamp(1.f + 2.1f * (k.n.x * sunWay.x + k.n.z * sunWay.z) /
                                (max(k.n.y, .3f) * sunWay.y),
                      .42f, 1.42f);
  float3 cool = k.c * floorCool * mix(1.f, slant, .35f);
  float3 gold = (k.c * floorGold + float3(.024f, .017f, .008f)) * slant;
  float3 c = mix(cool, gold, sun);
  float3 R = reflect(-V, normalize(k.n * float3(1.f, 1.f, 1.f)));
  float fresnel = .035f + .55f * pow(1.f - saturate(dot(k.n, V)), 4.f);
  c = mix(c, airColour(R) * mix(.62f, 1.f, sun), k.polish * fresnel * .42f);
  c *= 1.f - contact * float3(1.f, .93f, .76f);
  return c * mix(float3(.42f, .40f, .44f), float3(1.f), open);
}
constant bool rawBank [[function_constant(5)]];
float3 stoneSurface(uint sourceKind, float3 p, float3 n, float3 pigment,
                    float2 uv, float extra, float3 eye, float t,
                    constant float4x4 &sunView, constant float4 *contacts,
                    texture2d<half> tile, depth2d<float> depth) {
  float2 q = p.xz - middle, from = eye.xz - middle;
  float away = length(from);
  const bool bank = false;
  uint kind = bank ? 62 : sourceKind;
  int mode = bank ? 3 : int(floor(uv.y / 8.f + .001f));
  if (kind == 62 && mode <= -4)
    return stoneFloor(p, n, extra, eye, sunView, contacts, depth);
  bool whole =
      kind == 62 && uv.x > 4.f && (mode == -3 || mode == -1 || mode == 3);
  float across = whole ? uv.x - 8.f : uv.x;
  float out2 = dot(q, q), ahead = dot(q, from);
  if (away > 3.f && out2 > (whole ? 12.f : 24.f) &&
      ahead > .30f * away * sqrt(out2)) {
    if (kind == 62 && (mode != 3 || (across < 1.5f && out2 < 43.f)))
      discard_fragment();
    float t0 = eye.y / max(eye.y - p.y, .05f);
    if (p.y > .62f ||
        (p.y > .13f && dot(from + (q - from) * t0, from) < 3.1f * away))
      discard_fragment();
  }
  if (kind == 63) {
    if (away > 3.f && out2 > 24.f && ahead > .22f * away * sqrt(out2))
      return natureSurface(45, p, n, pigment, uv, extra, eye, t, openSky,
                           contacts, tile, depth);
    return natureSurface(45, p, n, pigment, uv, extra, eye, t, sunView,
                         contacts, tile, depth);
  }
  if (mode == 3 && across > 1.5f && across < 2.5f &&
      p.y < .012f + .050f * mottle(q * 8.f) + .035f * mottle(q * 29.f))
    discard_fragment();
  float3 to = eye - p;
  float range = length(to);
  float3 V = to / range;
  float open = extra / 255.f;
  float v = uv.y - 8.f * float(mode);
  float sun = castLight(p, n, from, sunView, depth);
  float contact = courtContact(p, contacts);
  float foot = range * .00075f;
  float3 c = pigment, m = n;
  float gloss = .05f, tight = 18.f;
  float3 T = normalize(float3(n.z, 0.f, -n.x) + float3(1e-4f, 0, 0));
  if (mode == -1) {
    float3 I = refract(-V, n, .66f);
    float3 a = p + I * .055f, b = p + I * .17f;
    float veil = mottle(a.xy * 13.f + a.z * float2(7.f, 5.f)),
          deep = mottle(b.xy * float2(8.f, 4.f) + b.z * float2(9.f, 3.f) + 5.f);
    float crack = 1.f - smoothstep(.0f, .07f,
                                   abs(mottle(b.yz * 11.f + b.x * 6.f) - .52f));
    float clear = smoothstep(.0f, 1.f, v);
    float through = pow(saturate(dot(-V, sunWay) * .5f + .62f), 2.f);
    float3 body = pigment * (.20f + .62f * deep * deep + .42f * veil * clear);
    body += pigment * float3(.75f, 1.f, .95f) * crack * .38f;
    body += pigment * (1.05f - .75f * clear) * .52f;
    c = body * (.62f + .38f * open) * mix(.80f, 1.12f, sun) +
        pigment * through * .40f * clear;
    float direct = saturate(dot(n, sunWay));
    c += pigment * sunTint * direct * sun * .42f;
    float3 R = reflect(-V, n);
    float fresnel = .05f + .72f * pow(1.f - saturate(dot(n, V)), 4.f);
    float3 world = mix(float3(.46f, .33f, .20f), airColour(R),
                       smoothstep(-.15f, .25f, R.y));
    c = mix(c, world, fresnel);
    c += sunTint * pow(saturate(dot(n, normalize(V + sunWay))), 90.f) * 1.4f *
         sun;
    float rim = smoothstep(.86f - foot * 9.f, .97f, abs(across));
    return c + mix(pigment, float3(.8f, 1.f, .98f), .55f) * rim * .26f;
  }
  if (mode == -3 && v < 4.f) {
    float glow = .72f + .28f * sin(v * 3.1416f);
    return pigment * (1.10f + .95f * glow) + float3(.12f, .07f, .015f);
  }
  if (mode == -3) {
    float spin =
        6.f * mottle(p.xy * 2.1f + p.z) + 2.f * mottle(p.xy * 5.3f + p.z * 3.f);
    float rad =
        across +
        .16f * (mottle(p.xy * 3.1f + p.z * 2.f) - .5f) * (1.f - across) * 2.f +
        .022f * (mottle(p.xy * 14.f + p.z * 9.f) - .5f);
    float band = rad * rad * 17.f, id = floor(band), f = band - id;
    float soft = max(.10f, foot * 70.f);
    float2 h = dice2(float2(id, 9.f)), g = dice2(float2(id - 1.f, 9.f));
    float3 one = mix(mix(pigment * .70f, pigment * 1.7f + .10f, h.x),
                     float3(.66f, .76f, .70f), step(.80f, h.y));
    float3 two = mix(mix(pigment * .70f, pigment * 1.7f + .10f, g.x),
                     float3(.66f, .76f, .70f), step(.80f, g.y));
    c = mix(two, one, smoothstep(0.f, soft, f));
    c *= .90f + .20f * mottle(float2(band * 3.f, spin * .6f));
    c = mix(c, float3(.62f, .37f, .19f), smoothstep(.875f, .895f, rad));
    c = mix(c, float3(.30f, .17f, .11f), smoothstep(.945f, .965f, rad));
    gloss = .42f;
    tight = 60.f;
  } else if (mode == 0) {
    const float course = .365f;
    float row = floor(v / course), h = v - row * course;
    float slide = uv.x / .86f + .5f * fract(row * .5f) * 2.f * .5f +
                  .23f * dice2(float2(row, 4.f)).x,
          col = floor(slide), f = slide - col;
    float2 near =
        float2((.5f - abs(f - .5f)) * .86f,
               .5f * course - abs(h - .5f * course)) +
        .010f * (float2(mottle(uv * 7.f), mottle(uv * 7.f + 5.f)) - .5f);
    float2 id = float2(col, row + 40.f), k = dice2(id);
    float flake =
        smoothstep(.62f, .68f, mottle(uv * float2(7.f, 9.f) + k * 11.f)) *
        (.5f + mottle(uv * 33.f));
    float in = inset(near, .035f) -
               .009f * flake * (1.f - smoothstep(.010f, .03f, foot)),
          aa = max(foot, .001f);
    float joint = 1.f - smoothstep(.006f - aa, .006f + aa, in),
          roll = (1.f - smoothstep(.006f, .045f, in)) *
                 (1.f - smoothstep(.010f, .03f, foot));
    c *= limestone(float2(uv.x, v), id, foot) * (.88f + .24f * k.x) *
         mix(float3(1.06f, .97f, .92f), float3(.97f, 1.02f, 1.05f), k.y);
    float lean = mix(-.6f, .6f, k.y);
    float pick =
        mottle(float2((uv.x + v * lean) * 9.f, (v - uv.x * lean) * 38.f) +
               k * 20.f) -
        .5f;
    float keen = 1.f - smoothstep(.004f, .013f, foot);
    c *= 1.f + .08f * pick * keen + strata(p + float3(0, k.x, 0), foot);
    c *= 1.f - .55f * joint;
    c *= 1.f + .13f * roll * (1.f - joint);
    float2 fall = near.x < near.y ? float2(f < .5f ? -1.f : 1.f, 0.f)
                                  : float2(0.f, h < .5f * course ? -1.f : 1.f);
    m = normalize(
        n +
        T * (fall.x * roll * .5f + (k.x - .5f) * .10f + pick * .16f * keen) +
        float3(0, fall.y * roll * .5f + (k.y - .5f) * .12f + pick * .22f * keen,
               0));
  } else if (mode == 1) {
    if (pigment.g > pigment.r * 1.6f) {
      c = pigment *
          (.72f + .62f * mottle(uv * float2(2.3f, 3.1f) + p.xy * 2.7f) +
           .16f * (mottle(p.xy * 23.f) - .5f));
      m = normalize(n + .10f * float3(mottle(p.xy * 6.f) - .5f,
                                      mottle(p.xy * 6.f + 9.f) - .5f, 0));
      gloss = .5f;
      tight = 44.f;
    } else {
      c *= limestone(float2(uv.x, p.y * 1.4f), float2(floor(uv.x * .7f), 17.f),
                     foot);
      float vein = mottle(float2(p.x * 3.f + p.y * 2.f, p.z * 3.f - p.y * 4.f));
      c *= (.94f + .12f * vein) * (1.f + strata(p, foot));
      m = normalize(n +
                    float3(0, .3f * strata(p + float3(0, .006f, 0), foot), 0));
      gloss = .10f;
    }
  } else if (mode == 2) {
    float grit = mottle(p.xz * 31.f + p.y * 23.f) - .5f,
          cloud = mottle(p.xz * 4.3f + p.y * 3.f) - .5f;
    c *= 1.f + .10f * grit * (1.f - smoothstep(.006f, .018f, foot)) +
         .24f * cloud;
    float lichen = smoothstep(.70f, .78f,
                              mottle(p.xz * 2.7f + 11.f) * .7f +
                                  mottle(p.xz * 13.f) * .3f);
    c = mix(c, float3(.56f, .55f, .30f), .38f * lichen);
    gloss = .16f;
    tight = 26.f;
  } else if (mode == -2) {
    float brush = mottle(float2(uv.x * 50.f, v * 6.f + p.y * 40.f)) - .5f;
    float2 dent = float2(mottle(uv * 15.f + p.xy * 9.f),
                         mottle(uv * 15.f + p.zy * 9.f + 7.f)) -
                  .5f;
    float flat = 1.f - smoothstep(.05f, .5f, abs(n.y));
    n = normalize(
        n +
        T * (dent.x * .022f + brush * .03f +
             flat * .30f * dot(p - float3(10.f, 2.14f, 15.f), T)) +
        float3(0,
               dent.y * .022f + flat * .42f * (p.y - 2.14f) * step(1.3f, p.y),
               0));
    float3 R = reflect(-V, n);
    float3 world =
        mix(float3(.60f, .40f, .22f),
            mix(airColour(R), float3(1.05f, .93f, .72f), .72f) * 1.05f + .10f,
            smoothstep(-.45f, .40f, R.y));
    float direct = saturate(dot(n, sunWay));
    c = pigment * (world * 1.05f + .22f + sunTint * direct * sun * .75f);
    float gleam =
        dot(p.xy - float2(10.f, 2.14f), float2(.56f, .83f)) + .9f * V.x - .10f;
    c += pigment * sunTint * flat * step(1.3f, p.y) *
         (.55f * exp(-gleam * gleam * 70.f) +
          .35f * exp(-(gleam + .27f) * (gleam + .27f) * 900.f));
    c += pigment * sunTint *
         pow(saturate(dot(n, normalize(V + sunWay))), 38.f) * 2.2f * sun;
    return c * mix(.45f, 1.f, open);
  } else {
    float lush = pigment.g - pigment.r * 1.04f,
          green = across > 1.5f ? 1.f : smoothstep(.02f, .10f, lush);
    if (across < 1.5f && out2 > 110.f && p.y > .5f)
      green = smoothstep(.040f, .062f,
                         lush + .10f * (mottle(p.xz * 7.f + p.y * 5.f) - .5f) +
                             .06f * (mottle(p.xz * 23.f - p.y * 17.f) - .5f));
    if (green < .98f) {
      float3 rockN = n, cut = quarried(p, rockN, dot(q, q) > 81.f ? 1.8f : 3.2f,
                                       foot, dot(q, q) > 81.f ? .42f : 1.f);
      c = mix(pigment * cut, pigment, green);
      m = normalize(mix(rockN, n, green));
    }
    if (across > 2.5f) {
      float3 leaf = m;
      float tone = leafage(p * (p.y > 1.8f ? 6.2f : 9.5f), n,
                           foot * (p.y > 1.8f ? 6.2f : 9.5f), leaf);
      float mass = mottle(q * 1.1f + p.y * .8f);
      c *= tone * (.80f + .42f * mass) *
           mix(1.f, .66f, smoothstep(.72f, .96f, n.y));
      m = leaf;
    } else if (green > .02f) {
      float leaves =
          .5f * mottle(q * 7.f + p.y * 5.f) +
          .3f * mottle(q * 17.f - p.y * 9.f) +
          (foot >= .02f ? 0.f
                        : .2f * mottle(q * 41.f) *
                              (1.f - smoothstep(.006f, .02f, foot))) +
          .1f * smoothstep(.006f, .02f, foot);
      float even = smoothstep(.80f, .97f, n.y);
      if (!whole && across < 2.5f && out2 < 150.f && p.y < .6f && n.y > .6f) {
        float3 leaf = float3(0, 1, 0);
        c = mix(c, lawnColour(q, foot, leaf) * float3(.58f, .54f, .42f),
                green);
      }
      if (p.y > .5f)
        c *= mix(1.f, .60f, green);
      c *= mix(1.f,
               mix(.62f + .80f * leaves,
                   .88f + .26f * mottle(q * .9f) + .10f * mottle(q * 3.1f),
                   even),
               green);
    }
  }
  float direct = saturate(.06f + 1.02f * dot(m, sunWay));
  float3 sky = skyTint * (.60f + .40f * m.y);
  float inward = saturate(-dot(m.xz, q) / max(length(q), .1f) * .75f + .25f);
  float3 bounce = courtTint * (inward * exp2(-.16f * max(p.y, 0.f)) +
                               .45f * saturate(-m.y) +
                               .30f * smoothstep(6.4f, 6.5f, length(q)));
  if (mode == 3)
    sky *= 1.f + .75f * smoothstep(.02f, .10f, pigment.g - pigment.r * 1.04f);
  c *= (sky + bounce) * mix(.30f, 1.f, open) + sunTint * direct * sun;
  float3 H = normalize(V + sunWay);
  c += sunTint * gloss * pow(saturate(dot(m, H)), tight) * sun *
       (mode == -3 ? 1.5f : .8f);
  if (gloss > .3f)
    c = mix(c, airColour(reflect(-V, m)),
            .04f + .45f * pow(1.f - saturate(dot(m, V)), 4.f));
  c *= 1.f - .6f * contact;
  return mix(c, float3(.20f, .48f, .84f), .30f * smoothstep(17.f, 44.f, range));
}
