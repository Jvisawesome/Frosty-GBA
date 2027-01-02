

using namespace metal;
namespace marks {
struct Coat {
  float4 base, spot, normal, stripe, limits, start, pigment, box, stroke, print;
};
struct Inlay {
  float4 fill, rim, positive, negative;
};
struct Marquetry {
  float4 edge, rings, trim, pin;
};
struct Sheet {
  Coat coats[3];
  Inlay canopy, turbine;
  Marquetry balance;
  float4 vertices[8];
};
static_assert(sizeof(Sheet) == 50 * 16, "Marking layout mismatch");
}
using namespace metal;
static inline float3 rareFlake(float2 cell) {
  float3 q = fract(float3(cell.xyx) * float3(.1031f, .1030f, .0973f));
  q += dot(q, q.yxz + 33.33f);
  return fract((q.xxy + q.yzz) * q.zyx);
}
static inline float3 rareFilm(float path) {
  return .5f + .5f * cos(6.2831853f * (path + float3(0.f, .33f, .67f)));
}
static inline float rareAlong(float3 rest, float tall) {
  return .16f + (.50f * rest.y + .47f * rest.z) / max(.1f, tall);
}
constant float rareSweep =
    62.f / 60;
static inline float rareFront(float t) {
  return t < 0.f ? -9.f : -.06f + 1.12f * t / rareSweep;
}
static inline float rareCoil(float3 p) {
  const float4 path[6] = {
      float4(-2.30f, .78f, 0, 0), float4(-1.25f, .55f, 1.07f, 0),
      float4(.30f, .28f, 2.64f, 0), float4(1.15f, .55f, 3.53f, 0),
      float4(1.26f, 1.55f, 4.54f, 0), float4(2.45f, 1.68f, 5.74f, 0)};
  float sum = 0.f, all = 0.f;
  for (int i = 0; i < 5; ++i) {
    float2 a = path[i].xy, b = path[i + 1].xy, q = p.zy - a, d = b - a;
    float u = saturate(dot(q, d) / dot(d, d));
    float2 e = q - d * u;
    float w = exp(-9.f * dot(e, e)) + 1e-9f;
    sum += w * mix(path[i].z, path[i + 1].z, u);
    all += w;
  }
  return sum / all / 5.74f;
}
static inline float rareBehind(float along, float3 n, float clock) {
  return clock < 1.f ? 0.f
                     : smoothstep(-.012f, .012f,
                                  rareFront(clock - 1.f) - along + .035f * n.y);
}
static inline float3 rareRoom(float3 R, float3 L, float sun) {
  float3 sky = mix(float3(.62f, .86f, 1.10f), float3(.10f, .26f, .62f),
                   smoothstep(.05f, .85f, R.y));
  float3 low = mix(float3(.30f, .27f, .20f), float3(.035f, .05f, .07f),
                   smoothstep(0.f, -.75f, R.y));
  float3 room = mix(low, sky, smoothstep(-.05f, .06f, R.y));
  float rim = (R.y - .10f) / .10f;
  room += float3(1.25f, 1.12f, .92f) * exp2(-rim * rim);
  float key = saturate(dot(R, L)),
        fill = saturate(dot(R, normalize(float3(-.75f, .55f, .60f))));
  room += float3(1.f, .93f, .80f) *
          (2.6f * pow(key, 42.f) + .55f * pow(key, 7.f)) * (.35f + .65f * sun);
  room += float3(.70f, .86f, 1.f) * .85f * pow(fill, 16.f);
  return room;
}
static float3 rareSurface(float3 c, float3 p, float3 n, float2 uv, float3 eye,
                          float sun, float clock, float along) {
  float3 V = normalize(eye - p);
  float3 L = normalize(float3(1.62f, 1.f, .43f));
  float facing = saturate(dot(n, V)), graze = 1.f - facing;
  float t = clock - 1.f;
  float front = t < 0.f ? -9.f : rareFront(t);
  float h = along - .035f * n.y;
  float behind = rareBehind(along, n, clock);
  float since = max(0.f, front - h);
  float fade = smoothstep(.28f, .56f, since);
  float high = max(c.r, max(c.g, c.b)), low = min(c.r, min(c.g, c.b));
  float vivid = saturate((high - low) / max(.05f, high) * 1.5f);
  float3 tint = c / max(.10f, high);
  float3 R = reflect(-V, n);
  float3 room = rareRoom(R, L, sun);
  float fres = pow(graze, 5.f);
  float3 metal =
      mix(tint * tint, float3(1), fres * .8f) * room * (.30f + .85f * high) +
      c * .20f;
  float3 film = rareFilm(1.35f * facing + .55f * h + .18f * n.y);
  float3 pearl =
      c * (.62f + .20f * room) + (film - .35f) * .20f + room * fres * .5f;
  float coat = behind * mix(1.f, .60f, fade);
  c = mix(c, mix(pearl, metal, vivid), coat * mix(.80f, .90f, vivid));
  c += film * film * (.10f + .75f * graze * graze) * behind *
       mix(1.f, .42f, fade) * (.30f + .70f * high);
  float2 q = uv * 130.f;
  float width = max(length(dfdx(q)), length(dfdy(q)));
  float clear = 1.f - smoothstep(.30f, .75f, width);
  if (clear > 0.f && behind > 0.f) {
    float3 r = rareFlake(floor(q));
    float3 H = normalize(V + L);
    float spark = pow(saturate(dot(normalize(n + (r - .5f) * 1.1f), H)), 90.f);
    float2 d = fract(q) - .5f - (r.xy - .5f) * .4f;
    c += mix(float3(1), rareFilm(r.x + facing), .45f) * spark *
         (1.f - smoothstep(.14f, .36f, length(d))) * clear * step(.50f, r.z) *
         .9f * behind * fade;
  }
  if (t >= 0.f && t < rareSweep + .7f) {
    float band = behind * (1.f - smoothstep(.28f, .46f, since));
    float3 foil = rareFilm(since * 3.4f + .45f * facing + .25f * n.y);
    foil = foil * foil * (3.f - 2.f * foil);
    c = mix(c, foil * (.50f + .60f * facing + .35f * high) + .12f * room,
            .92f * band);
    float x = (h - front) / .012f, y = (h - front) / .05f;
    c += float3(1.f, .97f, .90f) * 1.5f * exp2(-x * x) +
         float3(1.f, .86f, .74f) * .14f * exp2(-y * y);
  }
  if (t > 6.f) {
    float y =
        (h - mix(-.3f, 1.4f, saturate(fract((t - 6.f) / 8.f) * 6.f))) / .05f;
    c += (rareFilm(h * 2.f + facing) * .45f + .25f) * exp2(-y * y) *
         (.45f + .55f * graze);
  }
  return c;
}
static float rareNet(float2 q, float time) {
  float a = sin(q.x + 1.5f * sin(q.y * 1.15f + time * .9f)) +
            sin(q.y * 1.2f + 1.5f * sin(q.x * .85f - time * .7f));
  float b = sin(q.x * 1.7f - q.y * .6f + 1.2f * sin(q.y * 1.4f - time * 1.1f)) +
            sin(q.y * 1.9f + 1.1f * sin(q.x * 1.3f + time * .8f));
  return pow(saturate(1.f - .55f * abs(a)), 7.f) +
         .7f * pow(saturate(1.f - .55f * abs(b)), 9.f);
}
static float rareSpoke(float a, float time) {
  float u = .5f + .5f * cos(a * 7.f + .9f * sin(a * 3.f) + time * .35f),
        v = .5f + .5f * cos(a * 11.f - 1.3f * sin(a * 2.f) - time * .27f);
  return pow(u, 16.f) + .8f * pow(v, 22.f);
}
static float3 rareCast(float3 c, float3 p, float3 n, float3 at, float glow,
                       float time, float3 eye) {
  float2 d = p.xz - at.xy;
  float r = length(d) / max(.5f, at.z);
  float near = exp2(-.42f * r * r) * glow * (.30f + .70f * saturate(n.y + .3f));
  near *= 1.f - smoothstep(1.0f, 2.05f, r);
  if (near < .004f)
    return c;
  float2 q = d * 2.1f + float2(p.y * 1.3f, -p.y * .9f);
  float3 net = float3(rareNet(q * .955f, time), rareNet(q, time),
                      rareNet(q * 1.05f, time));
  float a = atan2(d.y, d.x);
  float3 spoke = float3(rareSpoke(a - .050f, time), rareSpoke(a, time),
                        rareSpoke(a + .050f, time)) *
                 smoothstep(.25f, 1.0f, r);
  float3 hue = rareFilm(r * .55f - time * .13f);
  float3 light = net * (.25f + .95f * hue) * .40f * smoothstep(.05f, .6f, r) +
                 spoke * spoke * .36f + hue * hue * .08f;
  float2 way = normalize(eye.xz - at.xy);
  float along = dot(d, way), across = dot(d, float2(-way.y, way.x));
  float w = across + .10f * sin(along * 9.f - time * 2.6f) +
            .05f * sin(along * 21.f + time * 3.4f);
  float column = exp2(-2.6f * w * w) * smoothstep(-.2f, .5f, along) *
                 exp2(-.35f * max(0.f, along)) * saturate(n.y);
  light += rareFilm(.55f + w * .55f + along * .10f) * column *
           (.55f + .45f * sin(along * 15.f - time * 2.f + 3.f * across)) * .38f;
  light *= near;
  float3 tint = light / max(.25f, max(light.r, max(light.g, light.b)));
  c *= mix(float3(1), .45f + .55f * tint,
           saturate(1.1f * max(light.r, max(light.g, light.b))) *
               saturate(1.6f * min(c.r, min(c.g, c.b))));
  return c + light * (1.f - .55f * saturate(c));
}
static inline float3 rareHush(float3 c, float3 p, float3 at, float dark,
                              float flash) {
  float r = length(p.xz - at.xy);
  c *= mix(float3(1),
           mix(float3(.30f, .36f, .52f), float3(.07f, .10f, .20f),
               smoothstep(.8f, 6.f, r)),
           dark);
  return c * (1.f + 0.65f * flash * exp2(-.10f * r * r)) +
         float3(1.f, .93f, .86f) * .05f * flash * exp2(-.16f * r * r);
}
static inline float foamNoise(float2 p) {
  float2 i = floor(p), f = p - i;
  f = f * f * (3.f - 2.f * f);
  return mix(
      mix(rareFlake(i).x, rareFlake(i + float2(1, 0)).x, f.x),
      mix(rareFlake(i + float2(0, 1)).x, rareFlake(i + float2(1, 1)).x, f.x),
      f.y);
}
static float3 breachFoam(float3 c, float3 p, float4 body, float power,
                         float burst, float time) {
  float2 d = p.xz - body.xy;
  float back = clamp(dot(d, -body.zw), 0.f, .85f);
  float r = length(d + body.zw * back);
  if (r > 3.6f)
    return c;
  float2 q = p.xz * 2.6f, w = float2(foamNoise(q + time * .30f),
                                     foamNoise(q.yx + 7.3f - time * .26f));
  float n = foamNoise(q * 1.5f + w * 2.2f),
        fine = foamNoise(q * 4.6f + w * 3.f);
  float lace = 1.f - abs(2.f * n - 1.f);
  float edge = .62f + .26f * w.x + 1.05f * burst;
  float cover = smoothstep(edge + .60f, edge - .55f, r);
  float churn = smoothstep(1.04f - .66f * cover, 1.20f - .50f * cover,
                           .72f * lace + .42f * fine) *
                step(.001f, cover);
  float rings = 0.f;
  for (int i = 0; i < 3; ++i) {
    float u = fract(time * .33f + float(i) / 3.f);
    float x = (r + .10f * (w.y - .5f) - .55f - 2.2f * u) / (.028f + .06f * u);
    rings += exp2(-x * x) * (1.f - u) * (1.f - u);
  }
  c = mix(c, float3(.86f, .94f, .96f), saturate(churn * .90f) * power);
  return c + float3(.20f, .30f, .30f) * rings * power * (.4f + .6f * fine);
}
static float3 breachWater(float3 c, float3 p, float3 V, float4 body,
                          float4 tide, float level, float time) {
  float path = (level - p.y) / max(V.y, .15f);
  c *= mix(float3(1), float3(.42f, .90f, .88f), 1.f - exp(-3.2f * path));
  c = mix(c, float3(.10f, .50f, .52f), 1.f - exp(-1.25f * path));
  float3 top = p + V * path;
  c = mix(c, breachFoam(c, top, body, tide.y, tide.z, time),
          max(.10f, exp(-16.f * path)));
  return tide.w > 0.f ? rareCast(c, top, float3(0, 1, 0), float3(body.xy, 2.2f),
                                 tide.w * .4f, time, p + V)
                      : c;
}
__attribute__((noinline)) static float3
ballPaint(float3 source, float3 p, float yaw, float tilt, int kind,
          constant marks::Sheet *sheet) {
  if (kind < 1 || kind > 3)
    return source;
  if (!sheet || sheet->coats[kind - 1].base.w == 0.f) {
    return kind == 1 ? float3(.085f, .28f, .33f)
           : kind == 2 ? float3(.62f, .28f, .045f)
                       : float3(.225f, .12f, .4f);
  }
  constant marks::Coat &coat = sheet->coats[kind - 1];
  float3 face = float3(sin(yaw) * cos(tilt), -sin(tilt), cos(yaw) * cos(tilt)),
         side = float3(cos(yaw), 0, -sin(yaw));
  float3 q =
      normalize(float3(dot(p, side), dot(p, cross(face, side)), dot(p, face)));
  float x = abs(q.x);
  float3 c = coat.base.xyz;
  if (coat.normal.w > coat.spot.w) {
    float3 axis = coat.normal.xyz;
    axis.x = q.x < 0.f ? -axis.x : axis.x;
    c = mix(c, coat.spot.xyz,
            smoothstep(coat.spot.w, coat.normal.w, dot(q, normalize(axis))));
  }
  float4 limits = coat.limits;
  if (limits.x < limits.y) {
    float coverage =
        smoothstep(limits.x, limits.y, x) * smoothstep(limits.z, limits.w, x);
    if (coat.start.x < coat.start.y)
      coverage *= smoothstep(coat.start.x, coat.start.y, q.y);
    c = mix(c, coat.stripe.w > 0.f ? coat.stripe.xyz : source, coverage);
  }
  float aa = coat.pigment.w;
  if (aa > 0.f && q.z > 0.f) {
    float2 v = float2(x, q.y - coat.print.x);
    float2 box = abs(v - coat.box.xy) - coat.box.zw;
    float4 line = coat.stroke;
    float d = max(abs(v.y - (line.x + v.x * line.y)) * line.z - line.w,
                  v.x - coat.print.y);
    c = mix(c, coat.pigment.xyz,
            1.f - smoothstep(-aa, aa, min(max(box.x, box.y), d)));
  }
  return c;
}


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
struct Screen {float4 clip [[position]];float2 uv;};
struct Focus {
    float4x4 back;
    float4 axis;
    float4 range;
    float4 lens;
};
half4 composite(Screen in, texture2d<half> image, texture2d<half> crisp,
                texture2d<half> far, texture2d<half> near, depth2d<float> depth,
                constant float4 &field, constant float4 &wave, constant float4 *ripple,
                constant Focus &focus, float edgeScale);
using geometry::Vertex;
using geometry::Skin;
using geometry::Draw;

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

static inline float3 stoneLight(float3 c, float3 base, float3 p, float3 n,
                               float3 eye, uint kind, float sun) {
    float3 view = normalize(eye - p);
    if (kind == 14) return base * 1.58f + float3(.11f, .073f, .024f);
    float3 key = normalize(float3(9, 19, -10));
    float3 h = normalize(view + key);
    float spec = saturate(dot(h,n));
    float3 toArch = float3(abs(p.x-10.f)-3.02f,p.y-1.73f,p.z-10.55f);
    float arch = exp2(-.72f*dot(toArch,toArch));
    if (kind == 6) {
        float2 uv = p.xz - float2(10,15);
        float2 mineral = float2(uv.x * 1.8f + uv.y * 2.67f, uv.y - uv.x * .6f);
        float strata = stoneGrain(mineral * .61f);
        float flecks = stoneGrain(mineral * 6.7f);
        float pores = stoneGrain(uv * 94.f);
        float veins = 1 - smoothstep(.0f, .052f, abs(strata + .13f*flecks - .56f));
        float brass = saturate((base.r - base.b) * 1.75f) * saturate(2.1f*(base.g-.31f));
        float brushed = .893f + .084f*flecks + .117f*pores + .077f*strata;
        float3 stone = c * (brushed + .052f*veins - .028f);
        float2 shaft = float2(uv.x*.85f + uv.y*.527f, uv.y*.85f - uv.x*.527f);
        float2 opening = float2(abs(shaft.x)-2.18f, shaft.y*.47f);
        float pool = 1-smoothstep(.59f,1.43f,dot(opening,opening));
        pool *= .67f + .33f*smoothstep(.05f,.163f,abs(opening.x));
        float edge = smoothstep(2.65f,5.17f,length(uv));
        float3 diffuse = stone * mix(float3(.95f,1.01f,1.14f),float3(.54f,.66f,.91f),edge);
        float3 bounce = float3(.205f,.139f,.065f) * pool * (.16f + .84f*sun);
        float2 box = abs(float2(abs(uv.x)-1.82f,uv.y+3.2f))-float2(.416f,.84f);
        float ao = 1.f-.54f*exp2(-8.f*length(max(box,0.f)));
        ao *= 1.f-.49f*smoothstep(4.11f,4.46f,-uv.y);
        ao *= 1.f-.35f*smoothstep(4.52f,5.11f,abs(uv.x));
        float ray = abs(shaft.x)-2.15f;
        float glint = exp2(-1.9f*ray*ray);
        bounce += float3(.031f,.043f,.055f)*glint*edge;
        float gloss = pow(spec, 26.f + 97.f*brass) * (.045f + .164f*brass);
        return (diffuse + bounce + gloss * (.64f+.47f*pores)*sun * float3(1,.85f,.52f))*ao;
    }
    float edge = pow(1.f - saturate(dot(view,n)), 3.f);
    float warm = saturate(2.f*(base.r-base.b));
    float patina = stoneGrain(p.xy*35.f+p.z*10.f);
    float detail = .96f + .08f*patina;
    float3 tint = mix(float3(.91f,.98f,1.09f),float3(1,.91f,.76f),warm);
    float3 body = c * detail * tint;
    body += base * (.10f + .082f*warm) + float3(.069f,.072f,.05f)*edge*sun;
    body += float3(.34f,.21f,.074f) * sun*warm*pow(spec,47.f);
    float height = smoothstep(.35f,2.4f,p.y);
    float band = smoothstep(.1f,.73f,sin(p.x*2.47f+p.y*2.26f+p.z*.13f));
    body *= .86f + .16f*height;
    body += base * float3(.24f,.153f,.066f) * band * height;
    body += (base+.135f)*float3(.14f,.29f,.28f)*arch;
    body += float3(.22f,.095f,.028f)*warm*pow(spec,.85f)*(1.f-sun);
    return mix(body,float3(.147f,.225f,.278f),.49f*smoothstep(3.9f,9.f,15-p.z));
}
static inline float3 dojoAttenuate(float3 c, float3 p, float3 n, float4 lamp) {
    if (lamp.w <= 0.f) return c;
    float2 toHero = lamp.xy - p.xz;
    float r = length(toHero);
    float edge = r - lamp.z;
    float3 ray = float3(toHero.x, 1.1f - p.y, toHero.y);
    float facing = saturate(dot(n, ray) * rsqrt(.24f + dot(ray, ray)));
    float core = 1.f - smoothstep(.38f, 1.48f, r);
    float3 warm = c * float3(1.f, .966f, .889f)
                + float3(.057f, .026f, .009f) * facing * (.38f + .62f * core);
    float shoulder = smoothstep(-.78f, .18f, edge);
    float3 pool = mix(warm, c * float3(.31f, .43f, .64f), shoulder);
    float cover = smoothstep(-.43f, .43f, edge);
    float3 ink = float3(0.0014f, 0.0026f, 0.0078f);
    return mix(c, mix(pool, ink, cover), lamp.w);
}
template <typename T>
static inline void ashBlade(const device T *vertices, uint id, thread T &a,
                            thread float3 &p, float4 action, float4 coat) {
    const uint span = 23 * 5 * 5;
    float2 root = float3(short3(vertices[id - id % span].position)).xz / 768.f;
    int2 cell = int2(round(root)) + 2;
    uint site = uint(clamp(cell.x + 5 * cell.y, 0, 24));
    uint mask = uint(coat.x) | (uint(coat.y) << 15);
    uint row = id % 5;
    float flex = row < 2 ? 0.f : row < 4 ? .36f : 1.f;
    a.wind = uchar(255.f * flex);
    float wave = sin(dot(p.xz, float2(1.8f, .71f)) + 17.f * coat.z);
    float flutter = sin(dot(p.xz, float2(4.5f, -2.3f)) + 39.f * coat.z);
    p.xz += float2(.061f * wave + .017f * flutter, -.023f * wave) * flex * coat.w;
    if ((mask & (1u << site)) == 0) return;
    float t = site == uint(action.x) ? action.y : 1.f;
    float release = smoothstep(0.f, 1.f, t * 1.55f - .52f * (1.f - flex));
    float3 rgb = float3(a.r, a.g, a.b);
    float3 leaf = row < 2 ? float3(16, 44, 32) :
                  row < 4 ? float3(36, 87, 46) : float3(92, 130, 55);
    leaf *= .69f + .39f * rgb.g / (row < 4 ? 84.f : 140.f);
    uchar3 shade = uchar3(mix(rgb, leaf, release));
    a.r = shade.x;
    a.g = shade.y;
    a.b = shade.z;
    p.y *= 1.f - flex * (.085f * release + .24f * sin(M_PI_F * t));
}
static inline float roadDeckEase(float t) {
    t = t < 0 ? 0 : t > 1 ? 1 : t;
    return t*t*(3.f-2.f*t);
}
static inline float roadDeckDepth(float tag, float x, float y, float z) {
    bool actor = tag == 1.f;
    if (!actor && (tag != 2.f || y < .055f)) return 0.f;
    if (z < 19.f && x < 24.f) return 0.f;
    float start = z < 19.f ? 14.5f : z < 55.f ? 22.5f : 68.5f;
    float end = z < 19.f ? 15.5f : z < 55.f ? 41.5f : 85.5f;
    float d = z < start ? start-z : z > end ? z-end : 0.f;
    return .045f * roadDeckEase(1.f - (d - (actor ? 1.f : 0.f))*.5f);
}
static inline float roadDeckReveal(float dx, float dz, float reachX, float reachZ) {
    float t = (dx*reachX + dz*reachZ) / (reachX*reachX + reachZ*reachZ + .0001f);
    t = t < 0 ? 0 : t > 1 ? 1 : t;
    dx -= reachX*t;
    dz -= reachZ*t;
    return .96f * roadDeckEase((1.16f - dx*dx - dz*dz) / .94f);
}
static inline float3 roadDeckLight(float3 c, float3 p, float2 pixel, float3 eye,
                                   float2 hero, float2 layer) {
    if (layer.x == -1.f)
        return mix(c, c*float3(.48f,.68f,.86f)+float3(.011f,.022f,.042f), layer.y);
    if (layer.x != 2.f || layer.y <= 0.f || p.y < .055f) return c;
    float2 delta = p.xz - hero;
    if (any(abs(delta)>float2(4.f))) return c;
    float2 reach = (hero-eye.xz)*((1.7f-p.y)/max(1.f,eye.y-1.7f));
    float open = layer.y * roadDeckReveal(delta.x,delta.y,reach.x,reach.y)
               * roadDeckEase(roadDeckDepth(2.f,p.x,p.y,p.z)/.006f);
    uint2 q = uint2(pixel);
    uint2 a = q & 1u, b = (q >> 1u) & 1u;
    uint rank = ((a.x^a.y)*2u+a.y)*4u + (b.x^b.y)*2u+b.y;
    if (open > (float(rank)+.5f)/16.f) discard_fragment();
    return c;
}
static inline float2 diveBend(float3 p, float2 delta, float2 velocity, float t) {
    float flow = sin(dot(p.xz, float2(.83f,1.67f)) + 1.47f*t);
    float eddy = cos(dot(p.zx, float2(-.54f,.61f)) + .76f*t);
    float depth = smoothstep(.025f, 1.3f, p.y)*(1.f+.45f*sin(.31f*t+.12f*(p.x+p.z)));
    float drag = exp2(-1.38f*dot(delta,delta));
    float2 curl = float2(.155f*flow+.10f*eddy,.07f*flow-.085f*eddy);
    return depth*(curl+drag*(.54f*delta+.21f*velocity));
}
static inline float diveShoal(float2 light, float t) {
    float2 q = float2x2(.935f,.355f,-.355f,.935f)*light;
    q.x -= t*.83f;
    float2 period = float2(15,9);
    float2 cell = floor(q/period+.5f);
    q -= period*cell;
    float order = cell.x*4.3f + cell.y*1.88f;
    q -= float2(1.42f*sin(order),.97f*cos(order+1.35f)+.23f*sin(.88f*t+order));
    if (any(abs(q)>float2(3.5f,2.6f))) return 1.f;
    float shade = 0;
    for (int i=0; i<6; ++i) {
        float phase = order+float(i)*2.28f;
        float2 lane = float2(1.07f-.61f*abs(2.f-i), .46f*i-1.19f);
        lane.x += .69f*cos(phase)+.32f*sin(.97f*t-phase);
        lane.y += .25f*sin(phase+.71f*t);
        float2 d = (q-lane)*(.98f+.26f*cos(phase));
        d.y += .064f*sin(2.f*d.x+phase+6.1f*t)*smoothstep(.18f,.51f,-d.x);
        float2 body = (d-float2(.03f,0))*float2(2.48f,8.97f-2.5f*d.x);
        float fork = abs(d.y)-.082f+.75f*(d.x+.46f);
        float tail = max(abs(d.x+.46f)-.103f,max(fork,-fork-.092f));
        float fin = abs(d.x-.14f+1.17f*abs(d.y))+.42f*abs(d.y);
        float strength = 1.f-smoothstep(.15f,2.3f,dot(body,body));
        strength += .7f*(1.f-smoothstep(-.06f,.13f,tail));
        strength += .5f*(1.f-smoothstep(.0f,.20f,fin));
        shade = max(shade,strength);
    }
    return 1.f - .46f*saturate(shade);
}
static inline float2 diveNet(float2 p, float t) {
    float2 q = p + .30f*sin(p.yx*1.31f+float2(.53f,-.47f)*t) + .13f*sin(p.yx*3.3f+float2(-.9f,.8f)*t);
    float2 w = q + .11f*sin(q.yx*5.1f+float2(1.3f,-1.1f)*t), k = floor(w);
    float3 near = 8.f;
    for (int j=-1; j<=1; ++j) for (int h=-1; h<=1; ++h) {
        float2 c = k+float2(h,j);
        float2 s = fract(sin(float2(dot(c,float2(127.1f,311.7f)),dot(c,float2(269.5f,183.3f))))*43758.5f);
        float2 d = c+.5f+.40f*sin(6.283f*s+.71f*t)-w;
        float e = dot(d,d);
        near = e<near.x ? float3(e,near.xy) : e<near.y ? float3(near.x,e,near.y) : float3(near.xy,min(near.z,e));
    }
    float3 far = sqrt(near);
    float seam = far.y-far.x, knot = exp2(-5.5f*(far.z-far.x));
    float2 slow = p*.43f+float2(.21f,-.13f)*t;
    float swell = .5f+.5f*sin(slow.x+1.7f*sin(slow.y))*cos(1.3f*slow.y-.8f*slow.x);
    float width = mix(34.f,9.f,saturate(.15f+.45f*swell+.7f*knot));
    float strand = exp2(-width*seam)*(.10f+.42f*swell*swell+1.25f*knot);
    return float2(strand, exp2(-3.4f*seam)*(.25f+.75f*swell));
}
static __attribute__((noinline)) float diveThreads(float2 p, float t) {
    float2 q = p + .24f*sin(p.yx*1.7f+float2(.61f,-.53f)*t) + .09f*sin(p.yx*4.3f+float2(-.9f,.8f)*t);
    float2 k = floor(q);
    float3 near = 8.f;
    for (int j=-1; j<=1; ++j) for (int h=-1; h<=1; ++h) {
        float2 c = k+float2(h,j);
        float3 s = fract(c.xyx*float3(.1031f,.1030f,.0973f));
        s += dot(s,s.yzx+33.33f);
        float2 way = 2.f*fract((s.xx+s.yz)*s.zy+.132f*t)-1.f;
        float2 d = c+.5f+1.68f*way*(1.f-abs(way))-q;
        float e = dot(d,d);
        near = e<near.x ? float3(e,near.xy) : e<near.y ? float3(near.x,e,near.y) : float3(near.xy,min(near.z,e));
    }
    float3 far = sqrt(near);
    float seam = far.y-far.x, knot = exp2(-6.f*(far.z-far.x));
    float swell = .5f+.5f*sin(1.1f*p.x+1.6f*sin(.9f*p.y-.4f*t))*cos(1.3f*p.y-.7f*p.x+.5f*t);
    float width = mix(150.f,22.f,saturate(.08f+.62f*swell*swell+.5f*knot));
    return exp2(-width*seam*seam)*(.14f+.62f*swell*swell+.55f*knot);
}
static inline float diveLace(float2 p, float t) {
    float a = diveThreads(p*2.05f+float2(.10f,-.06f)*t,t);
    float2 q = float2x2(.80f,.60f,-.60f,.80f)*p*4.6f-float2(.41f,.23f)*t;
    float2 line = sin(q+1.5f*sin(.73f*q.yx+float2(.7f,-.9f)*t));
    float2 soft = .5f+.5f*sin(.47f*q.yx+float2(1.7f,.4f)-.3f*t);
    float2 thin = exp2(-mix(26.f,7.f,soft)*line*line)*soft;
    float b = thin.x+thin.y;
    return .52f*a+.27f*b+.62f*a*b;
}
static __attribute__((noinline, unused)) float diveShade(depth2d<float> depth, float3 p, float3 n, constant float4x4 &light) {
    constexpr sampler cmp(coord::normalized,filter::linear,compare_func::less_equal,address::clamp_to_edge);
    float3 T = normalize(cross(n,abs(n.y)<.9f ? float3(0,1,0) : float3(1,0,0))), B = cross(n,T);
    float3 at = (light*float4(p+.10f*n,1.f)).xyz;
    float3 dx = (light*float4(T,0.f)).xyz, dy = (light*float4(B,0.f)).xyz;
    float lit = 0.f, all = 0.f;
    float2 way = float2(1,0);
    for (int i=0; i<12; ++i) {
        float r = sqrt((float(i)+.5f)/12.f), weight = 1.15f-r*r;
        float3 s = at+.95f*r*(dx*way.x+dy*way.y);
        way = float2(-.73737f*way.x-.67549f*way.y,.67549f*way.x-.73737f*way.y);
        float2 st = s.xy*float2(.5f,-.5f)+.5f;
        float rim = saturate(20.f*min(min(st.x,1.f-st.x),min(st.y,1.f-st.y)));
        lit += weight*mix(1.f,depth.sample_compare(cmp,st,s.z-.0006f),rim);
        all += weight;
    }
    return .52f+.48f*lit/all;
}
static inline float3 diveLight(float3 c, float3 p, float3 n, float3 eye, float2 player,
                               float4 water, float sun, bool actor) {
    float t = water.z;
    float2 world = p.xz+water.xy;
    float3 V = normalize(eye-p);
    float2 plane = world + p.y*float2(-.52f,.27f);
    float clear = saturate((sun-.52f)/.48f);
    float lace = diveLace(plane,t)*(.22f+.78f*clear);
    float2 shafts = float2(dot(plane,float2(.77f,.49f)),dot(plane,float2(.41f,-.89f)));
    float window = .56f+.34f*sin(shafts.x*1.44f+.36f*t+.48f*cos(shafts.y));
    float beam = smoothstep(.51f,.9f,window)*(.67f+.33f*cos(shafts.x*8.6f-.41f*t));
    float exposure = actor ? .76f : mix(diveShoal(plane,t),1.f,smoothstep(1.1f,1.9f,p.y));
    float key = saturate(.36f+.76f*dot(n,normalize(float3(.52f,1.f,-.27f))))*sun*exposure;
    float2 xy = p.xz - player;
    float range = length(xy);
    float away = max(0.f,player.y-p.z);
    float distanceFog = 1.f-exp2(-.0165f*pow(max(range-2.4f+.45f*away,0.f),1.75f));
    float net = mix(.62f,1.f,smoothstep(0.f,3.5f,p.y))*exp2(-.14f*max(range-2.5f,0.f))*(.45f+.55f*saturate(n.y));
    float shade = actor ? 1.f : 1.f-.39f*exp2(-2.39f*dot(xy,xy));
    float edge = pow(1.f-saturate(dot(V,n)),3.f);
    float3 blue = float3(.033f,.23f,.34f);
    float3 trans = actor ? float3(.71f,.88f,.91f) : float3(.28f,.56f,.74f);
    c *= trans*(.76f+(.39f+.44f*window)*key)*shade*(actor ? 1.f : .58f+.42f*exposure);
    float3 bounce = float3(.053f,.39f,.49f)*(.16f+.115f*max(0.f,-n.y));
    c += bounce + edge*float3(.09f,.31f,.36f)*(actor ? .76f : .32f);
    c += (c+.24f)*float3(.21f,.77f,.82f)*(.17f*beam+.08f+lace*(actor ? .40f : .92f)*net)*max(key,.10f*exposure);
    c *= mix(float3(1),float3(.42f,.86f,1.f),saturate(range*.085f));
    float3 abyss = mix(blue,float3(.008f,.085f,.205f),.45f+.4f*distanceFog+.1f*sin(.4f*shafts.y));
    c = mix(c, abyss, distanceFog*.94f);
    return c;
}
static inline float2 diveSway(float2 uv, float aspect, float4 sea) {
    float k = smoothstep(.46f,.02f,uv.y), t = sea.z;
    float2 q = float2(uv.x*aspect,uv.y)+.02f*sea.xy;
    float2 bend = float2(sin(19.f*q.y+2.1f*t+3.f*sin(4.3f*q.x+.6f*t)),
                         .6f*sin(15.f*q.x-1.7f*t+2.f*cos(6.f*q.y+.8f*t)));
    return uv+bend*(.0052f*k*k+.0009f*k)/float2(aspect,1.f);
}
static inline float3 diveCeiling(float3 c, float2 uv, float aspect, float4 sea) {
    float t = sea.z;
    float2 q = float2((uv.x-.5f)*aspect,uv.y);
    float2 lamp = float2(.34f*aspect-.012f*sin(.3f*t),-.62f);
    float2 ray = q-lamp;
    float turn = ray.x/max(ray.y,.05f)+.011f*sea.x;
    float broad = sin(9.f*turn+.23f*t+1.3f*sin(3.7f*turn-.17f*t));
    float fine = sin(31.f*turn-.51f*t+2.f*sin(8.f*turn+.29f*t));
    float shaft = smoothstep(.15f,1.f,.72f*broad+.34f*fine);
    shaft *= .55f+.45f*sin(67.f*turn+.9f*t+3.f*broad);
    float reach = smoothstep(.92f,.05f,uv.y+.06f*sin(5.f*turn+.4f*t));
    float veil = shaft*reach*reach;
    c += (float3(.10f,.30f,.32f)+.32f*c)*veil;
    float lift = smoothstep(.55f,0.f,uv.y);
    c = mix(c,float3(.10f,.47f,.56f),.34f*lift*lift);
    float edge = .185f+.012f*sin(3.1f*q.x+.05f*sea.x+.7f*t)+.007f*sin(8.3f*q.x-1.1f*t);
    float s = 1.f-uv.y/edge;
    if (s <= 0.f) return c;
    float far = .55f/(s+.13f);
    float2 sheet = float2(q.x*far*4.1f,far*3.3f)+float2(.45f,-.45f)*sea.xy;
    float2 swell = sheet+.27f*sin(sheet.yx*1.3f+float2(1.1f,-.9f)*t);
    float2 net = diveNet(swell,1.5f*t);
    float2 w = float2(q.x-.16f*aspect,(uv.y+.05f)*2.7f)/float2(.62f*aspect,.47f);
    float window = smoothstep(1.15f,.25f,length(w)+.35f*(net.y-.5f)+.12f*sin(3.f*swell.x+2.f*t));
    float3 deep = float3(.045f,.30f,.41f), day = float3(.27f,.80f,.86f);
    float3 sky = mix(deep,day,saturate(.08f+.46f*window+.50f*net.y*(.35f+.65f*window)));
    sky += float3(.16f,.22f,.20f)*window*sin(1.9f*swell.y+1.1f*sin(1.3f*swell.x-.8f*t)+1.2f*t);
    sky += float3(.70f,.80f,.74f)*net.x*(.30f+.80f*window)*smoothstep(.05f,.55f,s);
    float cover = smoothstep(0.f,.62f,s)*(.72f+.28f*window);
    return mix(c,sky,cover);
}
static inline float waterfallEase(float x) {
    return x <= 0 ? 0 : x >= 1 ? 1 : x*x*(3.f - 2.f*x);
}
static inline float waterfallHeight(float x, float z, float mid, float radius,
                                    float top, float bottom) {
    if (radius <= 0 || z >= bottom || z <= top - 8.f) return 0;
    float side = (x > mid ? x - mid : mid - x) - radius;
    if (side >= 7.f) return 0;
    float width = 1.f - waterfallEase((side - .8f) / 6.2f);
    float basin = waterfallEase((z - top + 8.f) / 5.5f);
    float run = bottom - top;
    float t = (z - top) / run;
    float fall = waterfallEase((t - .07f) / .84f);
    float sill = waterfallEase((t + .1f) * 5.f) * (1.f - waterfallEase((t - .1f) * 6.f));
    return width * basin * ((1.03f + .273f * run) * (1.f - fall) + .097f * sill);
}
static inline float waterfallLevel(float2 p, float4 bank) {
    return waterfallHeight(p.x, p.y, bank.x, bank.y, bank.z, bank.w);
}
static inline float waterfallBase(float2 p, constant float4 *falls) {
    return waterfallLevel(p,falls[0]) + waterfallLevel(p,falls[1]);
}
static inline void waterfallFold(thread float3 &p, thread float3 &n, float4 bank) {
    float h = waterfallLevel(p.xz, bank);
    if (h <= 0.f) return;
    float2 grad = float2(waterfallLevel(p.xz + float2(.025f,0),bank),
                         waterfallLevel(p.xz + float2(0,.025f),bank));
    n.xz -= (grad - h) * (40.f * n.y);
    p.y += h;
}
static inline float3 waterfallLight(float3 c, float3 p, float3 n, float4 bank,
                                    float4 flow, bool actor, float sun) {
    float x = p.x - bank.x, z = p.z - bank.z, span = bank.w - bank.z;
    float side = bank.y - abs(x);
    if (bank.y <= 0 || side < -2.8f || z < -1.2f || z > span + 1.7f) return c;
    float y = p.y - waterfallLevel(p.xz, bank);
    float t = saturate(z / span);
    float toe = z - span + .33f;
    float splash = exp2(-2.4f*toe*toe);
    float envelope = smoothstep(-2.8f,0.f,side) * smoothstep(-1.2f,.1f,z)
        * (1.f - smoothstep(span,span + 1.7f,z));
    float time = flow.z;
    float3 ice = float3(.66f,.963f,1.f);
    if (actor) {
        float rim = saturate(.58f - dot(n,float3(0,.66f,.72f)));
        return c + ice * envelope * (.036f+.19f*splash+.12f*flow.w)
            * rim * saturate(1.28f-y);
    }
    float sheet = smoothstep(-.08f,.16f,side) * (1.f - smoothstep(.15f,.38f,abs(y)));
    float seam = sin(12.f*x + 4.6f*z) + .52f*cos(21.f*x - 9.f*z + 2.f*time);
    float stone = envelope * (1.f-sheet) * (1.f-smoothstep(.37f,1.86f,y));
    float damp = stone * (1.f - smoothstep(.15f,.92f,y));
    float layer = 9.f*p.y + 1.67f*sin(x*2.4f+.62f*z) + .42f*sin(8.f*z+x);
    float crack = smoothstep(.76f,.97f,cos(layer));
    float wet = exp2(-14.f*abs(cos(layer+.65f)-.98f));
    c *= 1.f - stone*(.09f+.24f*crack) - damp * float3(.34f,.18f,.071f);
    c += stone*(.076f+.17f*wet)*float3(.29f,.65f,.78f);
    c += damp * ice * (.045f + .34f*exp2(-96.f*abs(y-.12f-.044f*seam)));
    if (sheet <= 0.f) return c;
    float s = sqrt(max(.01f, .22f + z)) - .95f*time;
    float u = x*(1.04f-.08f*t) + .038f*sin(2.8f*z + x*5.3f - 2.f*time);
    float flutes = sin(12.4f*u + sin(5.7f*u) + .48f*cos(4.f*s)) + .55f*cos(31.f*u-3.f*s);
    float threadLine = exp2(-19.f*flutes*flutes);
    float crest = exp2(-9.4f*(z-.43f)*(z-.43f));
    float wave = sin(13.f*s+9.f*u) + .58f*cos(25.f*s-17.f*u) + .32f*seam;
    float lace = smoothstep(.51f,1.54f,wave) * (.19f+.8f*threadLine);
    float2 d = p.xz - flow.xy;
    float bow = flow.w * exp2(-19.f*dot(d,d));
    float wake = flow.w * exp2(-8.f*d.y*d.y-52.f*(abs(d.x)-.52f)*(abs(d.x)-.52f));
    float jet = 1.f - smoothstep(-.61f,.21f,toe);
    float fizz = cos(19.f*u+6.f*toe+sin(time*3.f+toe*8.f)) +
        sin(13.f*toe-6.f*time+2.7f*cos(5.f*x-time));
    float boil = smoothstep(.62f,1.16f,fizz) * exp2(-3.3f*toe*toe);
    float foam = saturate(jet*(.37f*threadLine + lace) + .49f*crest +
        splash*(.4f+.18f*wave) + .43f*boil + .52f*wake);
    float3 water = c * (.91f+jet*(.095f*flutes-.12f)) + jet*float3(.01f,.103f,.164f);
    water = mix(water,ice,foam*.78f) * (.82f+.18f*sun);
    water += float3(.6f,.91f,.94f)*lace*crest;
    return mix(c,water*(1.f-.41f*bow),sheet*envelope);
}
static inline float3 fieldLegend(float3 paint, float3 n, float3 toEye,
                                 float sun, float theater, float power) {
  float3 v = normalize(toEye);
  float3 dir = normalize(float3(-.52f, .79f, .44f));
  float wrap = smoothstep(-.32f, .64f, dot(n, dir));
  float rim = pow(saturate(1.f - dot(n, v)), 3.5f);
  float gleam = pow(saturate(dot(n, normalize(v + dir))), 48.f);
  float3 sky = float3(.18f, .28f, .43f);
  float3 warm = float3(1.f, .23f, .022f);
  float3 cool = float3(.09f, .54f, .91f);
  float3 up = theater < 0.f ? sky : (theater > .5f ? cool : warm);
  float3 bounce = up * (.14f + .62f * saturate(-n.y)) * (.74f + .29f * power);
  float3 key = float3(1.25f, 1.07f, .91f) * (.46f + .54f * sun);
  float3 ink = paint * (sky * .66f + key * wrap + bounce);
  ink += gleam * (.12f + .14f * paint);
  ink += (up + .22f) * rim * (.28f + .19f * power);
  return ink;
}
static inline float3 pillarLight(float3 c, float3 p, float3 n, float3 eye,
                                 float4 marker, float4 root, float4 head,
                                 float4 pulse, bool actor, bool legend) {
  float3 view = normalize(eye - p);
  float3 light = float3(.16f, 1, .64f);
  float3 solar = float3(1, .84f, .39f);
  float power = head.w;
  float3 front = head.xyz - p;
  float2 offset = p.xz - root.xz;
  float d = length(offset);
  float radial = exp2(-.26f * d * d);
  float bounce = (saturate(dot(n, normalize(front + .0001f))) + .23f) * radial;
  float3 reflected =
      light * (.23f + .86f * power) + solar * (.086f + power * .24f);
  float3 cloud = float3(.55f, .75f, .89f);
  float3 original = mix(c, cloud, smoothstep(16.f, 40.f, distance(eye, p)));
  c *= mix(float3(1), float3(.41f, .54f, .72f), root.w);
  c += reflected * bounce * (.25f + .54f * c) * root.w * (legend ? .24f : 1.f);
  if (actor) {
    float rim = 1.f - saturate(dot(n, view));
    c +=
        rim * rim * reflected * (.58f + power) * root.w * (legend ? .33f : 1.f);
    c += c * root.w * .32f;
  } else if (abs(p.y) < .28f && d < 4.2f) {
    float t = marker.x;
    float gi = stoneGrain(p.xz * 11.85f + sin(p.y * 9.34f));
    float f = sin(d * 21.1f - t * .25f + gi * .77f);
    float beam = smoothstep(.77f, 1.f, f) * gi;
    c += (light + .35f * solar) * beam * power *
         (1.f - smoothstep(1.3f, 4.2f, d));
    c *= 1.f - .46f * exp2(-2.24f * d * d) * root.w;
  }
  float haze = smoothstep(8.f, 27.f, distance(eye, p));
  float3 result = mix(c, cloud, haze);
  return mix(original, result, pulse.x);
}
static inline float orbSplit(float3 p, float seam) {
    float fracture = .054f*sin(12.f*p.x+6.f*p.z)
                   + .03f*sin(34.f*p.z+19.f*p.y-9.f*p.x);
    return p.y + fracture - mix(-.35f, 3.82f, seam);
}
static inline float3 awakeningLight(float3 c, float3 p, float3 n, float3 eye,
                                    float4 marker, float4 orb, float4 head,
                                    float4 pulse, float4 action, bool actor) {
  if (marker.y < 0)
    return pillarLight(c, p, n, eye, marker, orb, head, pulse, actor,
                       action.z == -29.f);
  bool sea = marker.y > .5f;
  float3 dye = sea ? float3(1, .063, .017) : float3(.042, .23, 1);
  float3 hot = sea ? float3(.024, .68, 1) : float3(1, .19, .014);
  float3 view = normalize(eye - p);
  float t = marker.x;
  float3 field = mix(dye, hot, pulse.y);
  float darken = .31f * pulse.x + .23f * orb.w;
  c *= (1.f - darken) + .14f * field * pulse.x;
  float3 v = orb.xyz - p;
  float d = dot(v, v);
  float3 u = head.xyz - p;
  float h = dot(u, u);
  float rim = 1.f - saturate(dot(n, view));
  float angular = .21f + .79f * saturate(dot(n, v) * rsqrt(.0001f + d));
  float cone = .19f + .81f * saturate(dot(n, u) * rsqrt(.0001f + h));
  c += dye * (.13f + c) * orb.w * (2.f * angular / (.48f + d));
  c += hot * (action.z == -29.f ? .053f + .66f * c : .27f + c) * head.w *
       (2.5f * cone / (.84f + h));
  if (actor) {
    c += (.19f * pulse.x + .43f * head.w) * field * rim * rim;
    if (action.w == -29.f) {
      float seam = abs(orbSplit(p, action.x));
      float split = exp2(-seam * 4.4f) + 2.4f * exp2(-seam * 39.f);
      float strength = smoothstep(0.f, .1f, action.x) *
                       (1.f - smoothstep(.86f, 1.f, action.x));
      c += (mix(hot, dye, .42f) + .29f) * strength * split;
      float groove =
          sea ? saturate((c.r - c.b) * 3.f)
              : 1.f - smoothstep(.048f, .15f, max(max(c.r, c.b), c.g));
      c += hot * (.057f + .36f * pulse.w) * pulse.y * groove;
      c += (.072f + .35f * head.w) * hot * (1.f - smoothstep(.07f, .9f, p.y));
    }
  } else {
    float r = length(u.xz);
    float reach = (1.f - smoothstep(2.f, 7.f, r)) *
                  (1.f - smoothstep(.21f, 1.3f, abs(p.y)));
    float sweep =
        r * 10.f - t * .21f + .63f * sin(dot(p.xz, float2(2.17f, 3.47f)));
    float line = max(0.f, cos(sweep));
    line *= line;
    line *= line;
    line *= line;
    float gleam = saturate(dot(n, normalize(view + normalize(u + .0001f))));
    c += reach * field * (.23f * line + .064f + .59f * pow(gleam, 27.f)) *
         (pulse.x + head.w);
    c *= 1.f - .56f * pulse.y * exp2(-1.2f * r * r);
  }
    if (orb.w>0) {
        float along = dot(v,view);
        float3 closest = v - along*view;
        float r2 = dot(closest,closest);
        float cover = smoothstep(-.085f,.10f,along);
        float radius = .178f*saturate(orb.w);
        float inside = 1.f-smoothstep(radius-.012f,radius+.012f,sqrt(r2));
        float3 g = closest/max(.012f,radius);
        float veins = sin(7*g.x+3*g.y+.09f*t+3*g.z)*cos(5*g.z-.1f*t);
        float gloss = exp2(-21.f*dot(g-float3(-.26,.51,0),g-float3(-.26,.51,0)));
        float3 marble = dye*(.51f+1.72f*dot(g,g)+.58f*veins)+.1f+gloss*2.1f;
        c = mix(c,marble,cover*inside);
        float halo = .35f*exp2(-r2*1.7f)+.86f*exp2(-r2*17.f);
        float flare = exp2(-abs(closest.y)*74.f-2.f*r2);
        c += (dye+.075f)*cover*orb.w*(halo+.65f*flare);
    }
    float mist = smoothstep(16.f-5.f*pulse.x,40.f-13.f*pulse.x,distance(p,eye));
    return mix(c, mix(float3(.55f,.75f,.89f),.15f*field+.022f,pulse.x),mist);
}
static inline float3 legendHeaven(float3 d, float above, float day, float flash, float4 sun) {
    float up=saturate(d.y);
    float3 storm=mix(float3(.060f,.128f,.158f),float3(.008f,.015f,.040f),smoothstep(-.02f,.34f,up));
    float3 high=mix(float3(.93f,.62f,.38f),float3(.10f,.27f,.42f),smoothstep(-.04f,.20f,up)); high=mix(high,float3(.012f,.055f,.17f),smoothstep(.12f,.62f,up));
    float3 clear=mix(float3(.86f,.93f,.90f),float3(.12f,.40f,.72f),smoothstep(-.02f,.60f,up));
    float3 c=mix(mix(storm,high,above),clear,day);
    float s=saturate(dot(d,sun.xyz));
    c+=float3(1,.86f,.55f)*sun.w*(.35f*pow(s,9.f)+1.6f*pow(s,420.f));
    return c+float3(.34f,.44f,.56f)*flash*(.55f+.45f*up)*(1-above);
}
static inline float3 legendDistance(float3 c, float3 p, float3 eye, float above, float day, float flash, float mist, float4 sun) {
    float3 d=p-eye; float r=length(d); d/=r;
    float a=1-exp(-max(0.f,r-6)*mix(mix(.017f,.010f,above),.006f,day)*(1+.6f*mist)*exp(-max(p.y,0.f)*.04f));
    return mix(c,legendHeaven(normalize(float3(d.x,max(d.y,0.f)*.5f+.015f,d.z)),above,day,flash,sun),saturate(a));
}
static inline float3 legendTown(float3 c, float3 p, float3 n, float3 eye, float4 clock, float4 pulse, float4 hole) {
    float day=clock.y, key=dot(n,normalize(float3(-.35f,.8f,.45f)));
    float grey=dot(c,float3(.3f,.55f,.15f));
    float3 wet=mix(float3(grey),c,.72f)*mix(float3(.06f,.10f,.15f),float3(.22f,.30f,.34f),smoothstep(-.15f,.35f,key));
    wet*=1+2.2f*pulse.x;
    float2 d=p.xz-hole.xz; float in=1-smoothstep(hole.y*.8f,hole.y*2.6f,length(d));
    wet+=c*float3(.30f,.60f,.42f)*pulse.w*(.10f+.6f*in)*smoothstep(-.1f,.5f,n.y);
    float3 L=float3(25.6f,1.2f,45.2f)-p; float l=length(L);
    wet+=c*float3(1.5f,.36f,.05f)*hole.w*saturate(dot(n,L/l)+.2f)/(1+.12f*l*l);
    wet=mix(wet,c,day);
    return legendDistance(wet,p,eye,pulse.y,day,pulse.x,pulse.z,float4(0));
}
static inline float3 calderaSky(float3 ray, float clock, float high, float sun, float strike) {
    float t = clock*.0023f;
    float2 q = ray.xy*float2(4.72f,6.61f);
    float broad = stoneGrain(q + float2(t,-t*.27f));
    float2 p = q*2.27f + broad*1.37f+float2(-.8f*t,.16f*t);
    float base = stoneGrain(p)+.53f*stoneGrain(p*2.14f+t*.39f);
    float shape = base*.42f+.58f*broad;
    float curl = .1f*stoneGrain(8.3f*p+float2(1.53f*t,t));
    float rim = smoothstep(.6f,.89f,shape+curl);
    float line = smoothstep(.39f,.88f,shape+curl);
    float3 storm = mix(float3(.018f,.029f,.113f),float3(.167f,.259f,.438f),high);
    float3 blue = mix(storm,float3(.184f,.52f,.826f),sun);
    float3 silver = float3(.524f,.662f,.78f);
    float3 light = mix(float3(.158f,.254f,.404f),silver,high);
    light = mix(light,float3(.903f,.97f,1.f),sun);
    float fog = exp2(-5.f*abs(ray.y+.09f));
    float3 cloud = mix(blue,light,line)+float3(.058f,.091f,.126f)*fog;
    float opening = exp2(-2.66f*dot(ray.xy,ray.xy));
    cloud += float3(.34f,.87f,.71f)*(1-line)*opening*high*.43f;
    cloud += silver*rim*(.14f+.24f*high);
    float flash = (1.f-line+.33f)*strike*.81f;
    return cloud + float3(.59f,.73f,1)*flash;
}
static inline float3 calderaLight(float3 c, float3 p, float3 n, float3 eye,
                                  float4 clock, float4 pulse, float4 serpent,
                                  float4 beam, bool actor) {
    if (beam.w>1.5f) return mix(legendTown(c,p,n,eye,clock,pulse,serpent),c,beam.y);
    float3 ray = normalize(p-eye);
    float haze = smoothstep(10.f,30.f,distance(eye,p));
    float3 sky = haze>0 ? calderaSky(ray,clock.x,pulse.z,serpent.w,pulse.x) : float3(0);
    float3 weather = mix(float3(1,.97f,.83f),float3(.39f,.52f,.83f),clock.y);
    float3 base = c*weather;
    float3 cold = float3(.26f,.77f,1.f), fire = float3(1.f,.32f,.062f);
    float3 rim = mix(fire,cold,smoothstep(30.f,32.f,p.x));
    float3 from = p-float3(31.f,1.19f,44.f);
    float3 direction = normalize(from+float3(0,.01f,0));
    float radiance = exp2(-.24f*dot(from,from));
    float3 gleam = (rim*.83f + .3f)*(pulse.x*2.38f+pulse.y*.45f)*radiance;
    base += gleam*(.17f+c)*(.56f+.78f*saturate(-dot(n,direction)));
    float3 verdant = float3(.16f,1,.61f);
    float2 axis = p.xz-serpent.xz;
    float light = exp2(-.092f*dot(axis,axis))*beam.x;
    base += verdant*light*(c+.15f)*(.7f+.44f*n.y);
    if (beam.x>0) {
        float len=distance(p,eye);
        float approach=dot(serpent.xz-eye.xz,ray.xz)/max(.04f,dot(ray.xz,ray.xz));
        float3 closest=eye+ray*clamp(approach,0.f,len);
        float2 v=closest.xz-serpent.xz;
        float shade=exp2(-.18f*dot(v,v));
        float curtain=smoothstep(-.42f,3.f,len-approach);
        float2 shear=v*float2(2.94f,2.44f)+float2(.0015f*clock.x,closest.y*.071f-clock.x*.005f);
        float shafts=stoneGrain(shear);
        float beams=shade*curtain*(.37f+.68f*shafts)*beam.x;
        float3 sunbeam=float3(.24f,.85f,.59f)+float3(.7f,.24f,.15f)*shafts;
        base+=sunbeam*beams*(.19f+pulse.w*.59f+.25f*pulse.z);
    }
    if(actor){
        float edge = 1.f-saturate(-dot(n,ray));
        float3 lip = mix(rim,verdant,saturate(p.y*.38f)*beam.x);
        base += c*(.43f*clock.y+.16f*pulse.x)+lip*(edge*edge)*(.22f+.44f*pulse.y+.42f*light);
        if (haze>0) haze*=.34f;
    } else if (abs(p.y)<.17f && n.y>.65f && c.b>c.r) {
        float2 s=p.xz*float2(4.3f,27.f)+float2(.007f,-.048f)*clock.x;
        float grain = stoneGrain(s);
        float highlight = smoothstep(.69f,.945f,grain);
        float churn=stoneGrain(p.xz*float2(2.74f,5.2f)+.008f*clock.x);
        float offset=3.f-.97f*pulse.y;
        float2 d=float2(abs(from.x)-offset,from.z);
        float basin=length(d*float2(p.x > 31.f ? .76f : .56f,.88f))+.27f*(churn-.5f);
        float surf=exp2(-2.62f*abs(basin-1.27f))*beam.y;
        float phase=basin*17.2f-clock.x*.243f;
        float wave=smoothstep(.42f,1.f,sin(phase+4.24f*churn+grain));
        base*=1.f-.77f*exp2(-1.1f*basin*basin)*beam.y;
        base+=cold*(.258f*highlight+.45f*wave*surf);
        float reflection=exp2(-1.12f*d.x*d.x-.124f*d.y*d.y);
        base+=rim*beam.y*(.19f*reflection+.33f*surf)*grain;
        base+=verdant*.33f*light*(.31f+highlight);
        float burst=length(from.xz)+.11f*churn;
        base+=float3(1.45f,1.59f,1.81f)*exp2(-4.54f*abs(burst-2.21f))*pulse.x*grain;
    }
    float3 normalFog = mix(c,float3(.55f,.75f,.89f),smoothstep(16.f,40.f,distance(eye,p)));
    return mix(normalFog,mix(base,sky,haze),beam.w);
}

struct Air { metal::float4 at, sky; };
static constant metal::float2 windWay = metal::float2(.885f,-.465f);
struct Lean { metal::float2 low, late, crown; float trod, gust; };
static inline float windLattice(int i, int j, int k) {
    uint h = uint(i)*73856093u ^ uint(j)*19349663u ^ uint(k)*83492791u;
    h ^= h>>15; h *= 0x2c1b3c6du; h ^= h>>12; h *= 0x297a2d39u; h ^= h>>15;
    return float(h>>8)/16777216.f;
}
static inline float windNoise(metal::float2 p, int k) {
    metal::float2 c = metal::floor(p), u = p-c; u = u*u*(3.f-2.f*u); int i = int(c.x), j = int(c.y);
    return metal::mix(metal::mix(windLattice(i,j,k),windLattice(i+1,j,k),u.x),metal::mix(windLattice(i,j+1,k),windLattice(i+1,j+1,k),u.x),u.y);
}
static inline Lean windAt(metal::texture2d_array<float> wind, metal::float2 w, constant Air &air) {
    constexpr metal::sampler s(metal::filter::linear, metal::address::repeat);
    metal::float2 uv = (w+air.at.xy)*air.at.z;
    metal::float4 a = wind.sample(s,uv,0,metal::level(0))*air.at.w, b = wind.sample(s,uv,1,metal::level(0))*air.at.w, c = wind.sample(s,uv,2,metal::level(0))*air.at.w;
    return { a.xy, a.xy-.09f*a.zw, b.xy, c.x, c.z };
}
static inline float cloudValue(metal::float2 p, int k, const device metal::float4 *grid) {
    metal::float2 c = metal::floor(p), offset = c - (k == 61 ? grid[0].xy : grid[0].zw);
    if (metal::any(offset < 0.f) || metal::any(offset >= 32.f)) return windNoise(p,k);
    metal::float4 v = grid[1 + (k-61)*1024 + int(offset.y)*32 + int(offset.x)];
    metal::float2 u = p-c; u = u*u*(3.f-2.f*u);
    return metal::mix(metal::mix(v.x,v.y,u.x),metal::mix(v.z,v.w,u.x),u.y);
}
static inline float windCloud(metal::float2 w, constant Air &air, const device metal::float4 *grid) {
    if (air.at.w <= 0.f) return 1.f;
    metal::float2 q = w+air.at.xy-windWay*air.sky.x*.55f;
    float n = .68f*cloudValue(q*.115f,61,grid)+.32f*cloudValue(q*.29f,62,grid);
    return 1.f-air.sky.z*metal::smoothstep(.42f,.70f,n);
}
struct Frame {
    meadow::Frame shared;
    float4 dojo;
    float4 falls[3];
    float4 tide;
    float4 bather;
    float4 sea;
};
static_assert(sizeof(Frame) == 576, "Scene frame layout mismatch");
struct Varyings {
    float4 clip [[position]];
    float3 world;
    half3 n [[centroid_perspective]];
    half3 color [[centroid_perspective]];
    float2 uv;
    half tree;
};
float3 mapWater(bool pond, float3 p, float3 n, float3 pigment, float2 uv,
                float lap, float3 wake, float3 eye, float time, float2 home,
                constant float4x4 &sun, constant float4 *contacts, float cloud,
                texture2d<half> tile, depth2d<float> depth);
float4 canopySurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra,
    float3 eye, float time, constant float4x4 &sun, constant float4 *contacts,
    depth2d<float> depth, constant marks::Sheet *artwork);
float3 stoneFloor(float3 p, float3 n, float extra, float3 eye,
                  constant float4x4 &sunView, constant float4 *contacts,
                  depth2d<float> depth);
float3 stoneSurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra,
    float3 eye, float time, constant float4x4 &sun, constant float4 *contacts,
    texture2d<half> tile, depth2d<float> depth);
float3 cavernSurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra,
    float3 eye, float time, constant float4x4 &sun, constant float4 *contacts,
    depth2d<float> depth);
float3 quaySurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra,
    float3 eye, float time, constant float4x4 &sun, constant float4 *contacts,
    texture2d<half> tile, depth2d<float> depth);
float3 iceSurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra,
    float3 eye, float time, constant float4x4 &sun, constant float4 *contacts,
    texture2d<half> tile, depth2d<float> depth);
float3 onsenSurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra,
    float3 eye, float time, constant float4x4 &sun, constant float4 *contacts,
    texture2d<half> tile, depth2d<float> depth);
float3 crownSurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra,
    float3 eye, float time, constant float4x4 &sun, constant float4 *contacts,
    texture2d<half> tile, depth2d<float> depth);
float3 dojoSurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra,
    float3 eye, float time, constant float4x4 &sun, constant float4 *contacts,
    depth2d<float> depth);
float3 balanceSurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra,
    float3 eye, float time, constant float4x4 &sun, constant float4 *contacts,
    texture2d<half> tile, depth2d<float> depth, constant marks::Sheet *artwork);
float3 turbineSurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra,
    float3 eye, float time, constant float4x4 &sun, constant float4 *contacts,
    depth2d<float> depth, constant marks::Sheet *artwork);
float3 rocketSurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra,
    float3 eye, float time, constant float4x4 &sun, constant float4 *contacts,
    depth2d<float> depth);
float3 orbitSurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra,
    float3 eye, float time, constant float4x4 &sun, constant float4 *contacts,
    texture2d<half> tile, depth2d<float> depth);
void cavernVertex(thread float3 &p, uint kind, float2 uv, float wind, float time, bool casting);
void quayVertex(thread float3 &p, uint kind, float2 uv, float wind, float time, bool casting);
void crownVertex(thread float3 &p, uint kind, float2 uv, float time, bool casting);
void dojoVertex(thread float3 &p, thread float3 &n, uint kind, float2 uv, float wind, float tree, float time, bool casting);
void turbineVertex(thread float3 &p, thread float3 &n, float wind, float time, bool casting);
void rocketVertex(thread float3 &p, uint kind, float wind, float3 eye, bool casting);
void orbitVertex(thread float3 &p, thread float3 &n, float wind, float tree, float time, bool casting);
bool iceAside(float3 p, float3 eye, float2 uv, float2 pixel);
bool turbineCut(uint kind, float finish, float3 p, float3 eye);
float3 orbitMood(float3 c);
static inline float surfHeight(float2 p, constant meadow::Frame &f) {
    float4 body=f.fronts[1], ring=f.fronts[2];
    float distanceToBody=distance(p, body.xy);
    float bow=1.f-smoothstep(.02f,.58f,abs(distanceToBody-.57f));
    float shell=distance(p,ring.xy)-(.22f+1.56f*(1.f-(1.f-ring.z/44.f)*(1.f-ring.z/44.f))*sqrt(ring.w));
    float wave=exp2(-18.f*shell*shell)*cos(shell*9.f);
    return bow*body.z*.038f+.094f*wave*(1.f-ring.z/44.f)*ring.w;
}
static inline float3 trailing(float2 d, float2 course, float bend) {
  float speed = length(course);
  if (speed < .03f)
    return 0.f;
  float2 ahead = course / speed, side = float2(ahead.y, -ahead.x);
  float x = .35f - dot(d, ahead);
  if (x < 0.f)
    return 0.f;
  float y = dot(d, side) - .5f * bend * x * x, away = abs(y),
        hand = y < 0.f ? -1.f : 1.f;
  float start = smoothstep(0.f, .7f, x),
        fade =
            exp2(-.30f * x) * speed * start * (1.f - smoothstep(7.5f, 9.5f, x));
  float arm = away - (.26f + .34f * x), band = exp2(-2.4f * arm * arm);
  float2 out = normalize(side * hand + ahead * .34f);
  float2 slope = out * (sin(7.4f * arm) * band * .30f * fade);
  float inside = 1.f - smoothstep(-.35f, .05f, arm);
  slope += ahead * (sin(5.2f * x + 1.6f * y * y) * inside * .10f * fade);
  float width = .20f + .055f * x;
  float churn = exp2(-away * away / (width * width)) * exp2(-.42f * x) * .62f;
  float crest =
      exp2(-26.f * (arm + .06f) * (arm + .06f)) * exp2(-.62f * x) * .70f;
  return float3(slope, max(churn, crest) * speed * start);
}
static inline float3 mapWake(float2 p, constant meadow::Frame &f) {
    float2 d = p-f.player.xy;
    float r = length(d);
    if (f.direction.z == -27) {
      float3 w = 0.f;
      if (r < 3.f) {
        float h = surfHeight(p, f);
        w = float3((h - surfHeight(p + float2(.05f, 0), f)) * 20.f,
                   (h - surfHeight(p + float2(0, .05f), f)) * 20.f,
                   saturate(9.f * h - .10f));
      }
      return r < 10.f ? w + trailing(p - f.fronts[1].xy, f.direction.xy,
                                     f.fronts[0].w)
                      : w;
    }
    if (r > 3.f)
      return 0.f;
    float ring = cos(26.f*r-2.6f*f.player.z)*exp2(-30.f*(r-.24f)*(r-.24f));
    return float3(d/max(r,.05f)*.30f*ring,.34f*exp2(-160.f*(r-.20f)*(r-.20f)));
}
static inline float2x2 orbitTurn(float a) {
    float s = sin(a), c = cos(a);
    return float2x2(c,s,-s,c);
}
static inline float orbitBeat(float q) {
    return .103f*sin(6*q)+.009f*sin(12*q);
}
static inline float3 orbitBody(float side, float tilt) {
    return float3(float2(10.8125f,.1875f)+orbitTurn(tilt)*float2(2.8125f*side,0),10.875f);
}
vertex Varyings fieldVertex(const device Vertex* frameA [[buffer(0)]],
                           const device Vertex* frameB [[buffer(1)]],
                           constant Frame &sceneFrame [[buffer(2)]],constant Draw &d [[buffer(3)]],
                           const device Skin *skin [[buffer(4)]],
                           constant float4x4 *palette [[buffer(5)]],
                           texture2d_array<float> wind [[texture(6)]],constant Air &air [[buffer(7)]],
                           uint id [[vertex_id]] ) {
    constant meadow::Frame &f=sceneFrame.shared;
    Vertex a=frameA[id];
    float3 p=geometry::position(a);
    float3 n=geometry::normal(a);
    float rare = 0;
    if ((d.flags.x == 82 || d.flags.x == 83) && !d.flags.z)
        orbitVertex(p,n,float(a.wind),float(a.tree),sceneFrame.dojo.x,d.flags.w != 0);
    if (sceneFrame.dojo.w == -8 && d.flags.x < 41 && !d.flags.z && a.wind) {
        float q = .130899694f*fmod(sceneFrame.dojo.x,48.f);
        float2 pin = float2(short2(a.uv))/1024.f;
        if (a.wind <= 3) {
            if (a.wind != 1) {
                float side = a.wind == 2 ? -1.f : 1.f;
                float3 center = orbitBody(side,0.f);
                float2x2 unpitch = float2x2(.8f,.6f,-.6f,.8f);
                float2x2 spin = orbitTurn((side < 0 ? 3.f : -4.f)*q);
                p -= center;
                p.yz = unpitch*p.yz;
                n.yz = unpitch*n.yz;
                p.xy = spin*p.xy;
                n.xy = spin*n.xy;
                p.yz = transpose(unpitch)*p.yz;
                n.yz = transpose(unpitch)*n.yz;
                p += center;
            }
            float2 axle = float2(10.8125f,.1875f);
            float2x2 rock = orbitTurn(orbitBeat(q));
            p.xy = axle+rock*(p.xy-axle);
            n.xy = rock*n.xy;
        } else if (a.wind <= 6) {
            float a0 = a.wind == 4 ? -.085f*sin(6*q) : (a.wind == 5 ? 2.f : -3.f)*q;
            float2x2 turn = orbitTurn(a0);
            p.xy = pin+turn*(p.xy-pin);
            n.xy = turn*n.xy;
        } else {
            float2x2 turn = orbitTurn((a.wind == 7 ? 5.f : -4.f)*q);
            p.xz = pin+turn*(p.xz-pin);
            n.xz = turn*n.xz;
        }
    }
    if (sceneFrame.dojo.w == -5 && !d.flags.z && d.flags.x == 14 && a.wind) {
        float2 w = float2(short2(a.uv))/1024.f;
        float t = sceneFrame.dojo.x;
        if (a.wind == 1) p.y += w.y*sin(w.x + 2.4f*t);
        if (a.wind == 2) {
            float q = w.x + 2.1f*t;
            p.xy += w.y*float2(.32f*sin(q-.7f),sin(q)+.19f*sin(2*q));
        }
    }
    if (sceneFrame.dojo.w == -6 && !d.flags.z && a.wind && (d.flags.x < 41 || d.flags.x > 47)) {
        float2 pin = float2(short2(a.uv)) / 1024.f;
        float t = sceneFrame.dojo.x;
        if (a.wind == 3) {
            p.xz += pin*smoothstep(.4f, 4.2f, t);
        } else {
            float q = 1.25663706f*fmod(t,5.f);
            float a0 = .082f*sin(q) + .006f*sin(2.f*q);
            float2x2 R = float2x2(cos(a0),sin(a0),-sin(a0),cos(a0));
            float2 axle = float2(9.6875f,1.25f);
            float2 anchor = axle + R*(pin-axle);
            if (a.wind == 2) {
                float b = sign(pin.x-axle.x)*.022f*(sin(2.f*q)-.42f*sin(3.f*q));
                R = float2x2(cos(b),sin(b),-sin(b),cos(b));
            }
            p.xy = anchor + R*(p.xy-pin);
            n.xy = R*n.xy;
        }
    }
    if (sceneFrame.dojo.w == -7 && !d.flags.z && a.wind && (d.flags.x < 41 || d.flags.x == 61)) {
        float t = fmod(sceneFrame.dojo.x, 48.f);
        float2 pin = float2(short2(a.uv)) / 1024.f;
        float q = 0.130899694f*t;
        float angle = 0.f, scale = 1.f;
        float3 drift = 0.f;
        if (a.wind <= 3) {
            float turns = a.wind == 1 ? 6.f : (a.wind == 2 ? -5.f : 4.f);
            angle = turns*(q+.016f*sin(5*q)+.004f*sin(11*q));
        } else if (a.wind == 4) {
            float phi = 24*q-pin.y;
            drift.yz = pin.x*float2(.089f*sin(phi), .086f*cos(phi));
            drift.yz -= pin.x*float2(-.089f*sin(pin.y),.086f*cos(pin.y));
        } else if (a.wind < 128) {
            float u = 12*q-0.09817477f*float(a.wind-16);
            scale = .13f+2.65f*smoothstep(.86f,1.f,cos(u));
            angle = .22f*sin(u);
        } else {
            float phase = float(a.wind-128)/128.f;
            float u = fract(phase+t*(5.f/48.f));
            float arc = 6.2831853f*u;
            float flutter = 9*arc+float(a.wind);
            scale = smoothstep(0.f,.095f,min(u,1.f-u));
            drift = float3(19.f*(u-phase), .39f*sin(3*arc)+.12f*cos(flutter)-.61f*u,
                           .19f*cos(4*arc));
            angle = 4*arc+.86f*sin(flutter);
            float2 pivot = float2(pin.y,9.125f+.125f*float(a.wind&15));
            float roll = 1.36f*sin(7*arc-float(a.wind));
            float2x2 tilt = float2x2(cos(roll),sin(roll),-sin(roll),cos(roll));
            p.yz = pivot+tilt*(p.yz-pivot);
            p.z = pivot.y+(p.z-pivot.y)*scale;
            n.yz = tilt*n.yz;
        }
        if (a.wind != 4) {
            float2x2 R = float2x2(cos(angle),sin(angle),-sin(angle),cos(angle));
            p.xy = pin+R*(p.xy-pin)*scale;
            n.xy = R*n.xy;
        }
        p += drift;
    } else
    if (sceneFrame.dojo.w == -3 && !d.flags.z && d.flags.x == 14 && a.wind) {
        float2 swell = float2(short2(a.uv)) / 1024.f;
        float phi = 6.2831853f * float(a.wind) / 255.f;
        float u = phi + 2.15f * sceneFrame.dojo.x;
        p.yz += swell * float2(sin(u)-sin(phi), cos(phi)-cos(u));
    } else if (sceneFrame.dojo.w == -2 && !d.flags.z && d.flags.x < 40 && a.wind) {
        float2 pin = float2(short2(a.uv))/1024.f;
        float q = 0.78539816f * fmod(sceneFrame.dojo.x, 8.f);
        if (a.wind == 1 || a.wind == 2) {
            float angle = (a.wind == 1 ? 1.f : -1.f)*(q+.075f*sin(2*q));
            float2x2 R = float2x2(cos(angle),sin(angle),-sin(angle),cos(angle));
            p.xy = pin+R*(p.xy-pin);
            n.xy = R*n.xy;
        } else if (a.wind >= 16) {
            float phase = float(a.wind-16)/240.f;
            float flash = smoothstep(.93f,1.f,cos(2*q-6.2831853f*phase));
            p.xy = pin+(p.xy-pin)*(1.f+2.f*flash);
        }
    } else if(sceneFrame.dojo.w==-1 && !d.flags.z && d.flags.x==13 && a.wind){
        float2 pin=float2(short2(a.uv))/1024.f;
        float phi=6.2831853f*float(a.wind)/255.f;
        bool fast=a.wind==214;
        float angle=(fast ? .32f : .12f)*(sin(sceneFrame.dojo.x*(fast ? 4.4f : 2.22f)+phi)-sin(phi));
        float sa=sin(angle), ca=cos(angle);
        float2x2 turn=float2x2(ca,sa,-sa,ca);
        p.xy=pin+turn*(p.xy-pin);
        n.xy=turn*n.xy;
    }
    if (sceneFrame.dojo.w == -3 && !d.flags.z && d.flags.x != 41)
      p.z += sceneFrame.tide.x;
    if(!d.flags.z && d.action.z!=1 && d.pose.w>=1 && a.tree==1)p=float3(0,-900,0);
    if(!d.flags.z && d.action.z!=1 && d.pose.w==2 && d.flags.x==5 && a.g>2*a.r)p=float3(0,-900,0);
    if(!d.flags.z && d.action.z>0){
        float c=cos(d.pose.z),s=sin(d.pose.z);
        float2x2 rotation=float2x2(c,-s,s,c);
        p*=d.motion.y;
        if(d.action.z==1 && a.tree && (d.flags.x<41 || d.flags.x>49)){
            float2 rel=d.pose.xy-f.player.xy;
            float reach=(f.eye.z-f.player.y)/(f.eye.y-.6);
            float lane=abs(rel.y-2.1*reach);
            float lower=(1-smoothstep(.6f,2.45f,abs(rel.x)))*
                        (1-smoothstep(1.4f,4.3f,lane));
            p*=1-.68*lower;
        }
        p.xz=rotation*p.xz+d.pose.xy;
        p.y+=d.motion.x;
        n.xz=rotation*n.xz;
        if (f.eye.w == .75f && d.flags.x == 34) {
            float seed = dot(d.pose.xy,float2(.31f,2.08f)) + float(a.r)*.03f;
            float t = f.player.z;
            p += float3(-.57f*t+.23f*sin(seed+t*1.8f),
                        -.26f*t+.47f*sin(seed*.79f+.93f*t), .39f*cos(seed+t));
        }
    }
    if (d.action.w == -113.f && !d.flags.z && d.flags.x == 6)
        ashBlade(frameA, id, a, p, d.action, d.expression);
    if(!d.flags.z && !d.flags.w && d.flags.x==6 && a.wind && f.direction.w<0
        && all(abs(p.xz-f.player.xy)<float2(11))){
        meadow::bendGrass(p,a,f,d.action.z==1);
    }
    if(d.flags.z){
        geometry::blend(p,n,frameB[id],d.pose.w);
        if(d.flags.z<=255 && d.flags.z!=5 && d.flags.z!=6){
            float clock=f.player.z+float(d.flags.z)*3.71;
            float idle=smoothstep(.23f,1.29f,p.y)*d.motion.w;
            float glance=idle*.21*sin(clock*1.57)*smoothstep(.2f,.92f,sin(clock*.63));
            float2x2 turn=float2x2(cos(glance),-sin(glance),sin(glance),cos(glance));
            p.xz=turn*p.xz;
            n.xz=turn*n.xz;
            p.x+=idle*.029*sin(clock*1.26);
            p.y+=idle*.016*sin(clock*2.45);
            if(air.at.w>0 && d.flags.x==8){
                Lean w=windAt(wind,d.pose.xy,air);
                float2 blow=mix(w.crown,w.late,.4f)+(1-.85f*air.sky.y)*.10f*length(w.low)*float2(sin(clock*7.1f+p.y*9.f),cos(clock*5.9f+p.x*11.f));
                float r=length(p.xz), hair=smoothstep(.98f,1.32f,p.y)*smoothstep(.13f,.30f,r), hem=smoothstep(.12f,.24f,r)*smoothstep(.42f,.52f,p.y)*(1-smoothstep(.60f,.74f,p.y));
                float cy=cos(d.pose.z), sy=sin(d.pose.z);
                p.xz+=(.085f*hair+.035f*hem)*(float2x2(cy,sy,-sy,cy)*blow);
            }
        }
        if(d.flags.z<=255 && d.flags.x==8 && d.action.w==0){
            float legs=1-smoothstep(.08f,.68f,p.y);
            float front=smoothstep(-.055f,.055f,p.x);
            float stride=d.action.y*legs;
            p.z+=stride*p.z*.34;
            p.z+=d.action.x*legs*mix(.13f,-.24f,front);
            p.y+=d.action.x*legs*mix(.15f,.08f,front);
            p.y*=1-.085*d.action.z;
        }
        if (d.expression.w > 0)
          rare =
              d.expression.w >= 2048.f
                  ? rareCoil(p)
                  : rareAlong(p, d.action.w > 0 && d.action.z > 0 ? d.action.z
                                                                  : 1.12f);
        if(d.action.w>0){
          if (d.action.w == 2.f) {
            float2 lip = fract(float2(short2(a.uv)) / 1024.f);
            float x = abs(lip.x * 2.f - 1.f), y = lip.y * 4.f;
            float rim = (1.f - smoothstep(.60f, .95f, x)) *
                        smoothstep(.21f, .47f, y) *
                        (1.f - smoothstep(.68f, .96f, y));
            float chin = rim * (1.f - smoothstep(.06f, .54f, x)) *
                         smoothstep(.41f, .65f, y) * d.action.y;
            p.y -= .0027f * rim * smoothstep(.09f, .62f, x) * d.action.x +
                   .012f * chin;
            p.z += .003f * chin;
          }
          geometry::deform(p, n, skin[id], palette);
        } else if(d.flags.z==277 && abs(p.x)>.092 && p.y>.61 && p.y<.81){
            float side=sign(p.x);
            float a=-side*smoothstep(.092f,.18f,abs(p.x))*(1.21+.083*sin(f.player.z*2.8+side)-d.action.y*(side>0?1.76:.69));
            float2 hinge=float2(side*.105,.712);
            float2x2 arm=float2x2(cos(a),sin(a),-sin(a),cos(a));
            p.xy=hinge+arm*(p.xy-hinge);
            n.xy=arm*n.xy;
        }
        if(d.flags.z>255 && d.flags.z<400 && d.action.w==0){
            float breath=sin(f.player.z*3.15+float(d.flags.z));
            p.y*=1+.024*breath*smoothstep(.08f,.61f,p.y);
            p.xz*=1-.018*breath;
            float tail=smoothstep(.12f,.67f,-p.z);
            float a=tail*(.24*sin(f.player.z*4)+d.action.z);
            float2x2 wag=float2x2(cos(a),sin(a),-sin(a),cos(a));
            p.xz=wag*p.xz;
            n.xz=wag*n.xz;
            if(d.flags.z==280){
                float kick=smoothstep(.27f,.43f,.44f-p.y)*d.action.y;
                p.z+=kick*(p.x>0?.38:-.16);
                p.y+=kick*.16;
            }
            p.y*=1-d.action.x;
            p.xz*=1+.31*d.action.x;
            float bank=d.action.z;
            float2x2 lean=float2x2(cos(bank),sin(bank),-sin(bank),cos(bank));
            p.xy=lean*p.xy;
            n.xy=lean*n.xy;
        }
        if(d.flags.z==410){
            float pitch=d.action.x;
            float stride=smoothstep(.07f,.19f,abs(p.x))*(1-smoothstep(.2f,.81f,p.y));
            p.z+=stride*sign(p.x)*(.09+.11*pitch);
            p.y-=smoothstep(.04f,.78f,p.y)*.045*pitch;
            p.z+=smoothstep(.13f,1.34f,p.y)*.13*pitch;
        }
        if(d.flags.x==12 && d.action.x>0 && a.r>a.g*2){
            float turn=-1.42*d.action.x;
            float2x2 hinge=float2x2(cos(turn),sin(turn),-sin(turn),cos(turn));
            p.yz=hinge*(p.yz+float2(0,.11))-float2(0,.11);
            n.yz=hinge*n.yz;
        }
        geometry::place(p,n,d);
    } else if(!d.flags.w) {
        bool grass=d.flags.x==10 && p.y>.001 && p.z>12.6;
        if(grass){
            meadow::gust(p,f,abs(p.x-10)<3.8 && abs(p.z-15)<2.8);
        }
        if((grass||d.flags.x==1) && f.source.w>0 && p.y>.001){
            meadow::kick(p,f);
        }
        if(d.flags.x==2)p.x+=smoothstep(.16f,2.f,p.y)*.041*sin(f.player.z*1.45+p.x*.97+p.z*.71);
    }
    if(f.direction.z == -27 && d.action.z == 1 && d.flags.x==0 && !d.flags.z &&
       abs(p.y)<.14f && a.b>a.r && a.g>a.r && all(abs(p.xz-f.player.xy)<float2(4.f))){
        p.y+=surfHeight(p.xz,f);
    }
    if(f.direction.z == -28 && !d.flags.z && d.action.z==1 &&
       p.y>.025f && p.y<3.4f && a.g>a.b && a.b>a.r) {
        float4 water=f.fronts[1];
        p.xz+=diveBend(p+float3(water.x,0,water.y),p.xz-f.player.xy,f.direction.xy,water.z);
    }
    if(f.direction.z == -25) {
        uint part=d.flags.x;
        float4 ride=f.tracks[0], gate=f.tracks[1];
        if(part==24 || part==25){
            p.x+=ride.x;
        }else if(part==23){
            float2 axle=float2(p.x<0?-2.853:2.689,-.75);
            float t=ride.x/.72, c=cos(t), s=sin(t);
            float2x2 spin=float2x2(c,s,-s,c);
            p.xy=axle+spin*(p.xy-axle);
            n.xy=spin*n.xy;
        }else{
            if(part==20){
                float2 pivot=float2(4.5,-.007);
                float a=2.038*(1-gate.x);
                float2x2 hinge=float2x2(cos(a),sin(a),-sin(a),cos(a));
                p.xy=pivot+hinge*(p.xy-pivot);
                n.xy=hinge*n.xy;
            }
            if(part==26) {
                p.y+=gate.y*.11*sin(p.z*11+gate.z*.031);
                p.z+=gate.y*.084*cos(p.x*9+gate.z*.027);
            }
            if(part==21 || part==22 || d.flags.z){
                float height=part==22 ? max(0.f,p.y-.78f)*1.45 : max(0.f,p.y);
                p.x+=ride.w*height;
            }
            p.y+=ride.y+(p.x-1.25)*ride.z;
            p.x-=p.y*ride.z;
        }
    }
    if (!d.flags.z && d.action.z == 1) for (int i=0; i<2; ++i)
        if (sceneFrame.falls[i].y > 0) waterfallFold(p,n,sceneFrame.falls[i]);
    if (d.flags.x > 40 && d.flags.x < 48 && !d.flags.z)
        natureVertex(p,d.flags.x,float2(short2(a.uv))/1024.f,float(a.wind),
                     sceneFrame.dojo.w < 0 ? sceneFrame.dojo.x : f.player.z,d.flags.w != 0);
    if (d.flags.x > 59 && d.flags.x < 84 && !d.flags.z) {
        uint kind = d.flags.x;
        float2 w = float2(short2(a.uv))/1024.f;
        bool casting = d.flags.w != 0;
        if (kind == 63) natureVertex(p,45,w,float(a.wind),sceneFrame.dojo.w < 0 ? sceneFrame.dojo.x : f.player.z,casting);
        if (kind == 64 || kind == 65) cavernVertex(p,kind,w,float(a.wind),sceneFrame.dojo.x,casting);
        if (kind == 66 || kind == 67) quayVertex(p,kind,w,float(a.wind),sceneFrame.dojo.x,casting);
        if (kind == 72 || kind == 73) crownVertex(p,kind,w,sceneFrame.dojo.x,casting);
        if (kind == 74 || kind == 75) dojoVertex(p,n,kind,w,float(a.wind),float(a.tree),sceneFrame.dojo.x,casting);
        if (kind == 78 || kind == 79) turbineVertex(p,n,float(a.wind),sceneFrame.dojo.x,casting);
        if (kind == 80 || kind == 81) rocketVertex(p,kind,float(a.wind),f.eye.xyz,casting);
        if ((kind == 68 || kind == 70) && casting) p = float3(0,-900,0);
        if (kind == 70 && sceneFrame.dojo.w == -5 && sceneFrame.dojo.z > 0.f && w.y < -.5f && w.y > -8.f) {
            float v = -1.f-w.y, pull = sceneFrame.dojo.z*smoothstep(0.f,.3f,v)*min(v,1.6f);
            p.xz += float2(-.35f,.94f)*pull*(1.6f+.25f*sin(sceneFrame.dojo.x*7.f+p.x*2.1f));
            p.y += pull*(.55f+.12f*sin(sceneFrame.dojo.x*9.f+p.x*3.3f));
        }
    }
    if (sceneFrame.dojo.w == -8 && d.flags.w && !d.flags.z && d.flags.x == 45 && float(short2(a.uv).y) < 512) p = float3(0,-900,0);
    Varyings o;
    if (f.direction.z == -30 && f.fronts[2].z > 0) p.y -= 40*step(f.fronts[2].z,p.z);
    o.world=p;
    o.clip=(d.flags.w?f.sun:f.clip)*float4(p,1);
    if (d.flags.x == 41) o.clip.z = o.clip.w*.99999f;
    if (d.flags.x > 59 && d.flags.x < 84 && !d.flags.z && !d.flags.w) {
        if (d.flags.x < 62) o.clip.z -= .81f*max(o.clip.z-.9995f*o.clip.w,0.f);
        if (d.flags.x == 60 && float(short2(a.uv).y) < -30.f*1024.f) o.clip.z = o.clip.w*.99998f;
        if (d.flags.x == 73) o.clip.z = min(o.clip.z,o.clip.w*.99998f);
        if (d.flags.x == 83 && a.tree > 31) o.clip.z = o.clip.w*.99999f;
    }
    if (!d.flags.w && d.expression.z != 0.f) {
        float2 u = d.flags.z ? d.pose.xy : p.xz;
        o.clip.z -= roadDeckDepth(d.expression.z,u.x,p.y,u.y);
    }
    o.n=half3(normalize(n+float3(0,.0001,0)));
    o.color=geometry::color(a);
    if (sceneFrame.dojo.w == -5 && !d.flags.z && d.flags.x == 14 && a.wind) {
        float2 w = float2(short2(a.uv))/1024.f;
        float t = sceneFrame.dojo.x;
        float gain = a.wind == 1 ? 8.f*w.y : a.wind == 2 ? 2.f*w.y : w.y;
        float speed = a.wind == 1 ? 2.4f : a.wind == 2 ? 2.1f : a.wind == 3 ? 8.f : 1.6f;
        float q = w.x + speed*t;
        o.color *= half(1.f + gain*(.65f*sin(q)+.35f*cos(2*q+.5f)));
    }
    if (sceneFrame.dojo.w == -2 && !d.flags.z && d.flags.x < 40 && a.wind == 3) {
        float2 path = float2(short2(a.uv))/1024.f;
        float wave = cos(1.57079633f*fmod(sceneFrame.dojo.x,4.f)-6.2831853f*path.x);
        float heat = smoothstep(.50f,.99f,wave)*path.y;
        float3 hot = float3(1.78f,.50f,.039f)*max(.16f,float(o.color.b));
        o.color = half3(mix(float3(o.color),hot,heat));
    }
    o.uv = d.action.w == 2.f && d.flags.x == 8 ? float2(short2(a.uv)) / 1024.f
                                               : geometry::uv(a, d);
    o.tree = d.flags.z && d.expression.w > 0 ? half(rare) : half(a.tree);
    return o;
}
constexpr sampler painted(filter::linear,mip_filter::linear,address::clamp_to_edge);
constexpr sampler surfaced(filter::linear,mip_filter::linear,address::clamp_to_edge,max_anisotropy(8));
constant bool cuts [[function_constant(0)]];
constant bool hasPaint [[function_constant(6)]];
constant bool suppliedInk = is_function_constant_defined(hasPaint) && hasPaint;
enum SurfaceGroup { canopyGroup, stoneGroup, cavernGroup, quayGroup, iceGroup, onsenGroup,
                    crownGroup, dojoGroup, balanceGroup, turbineGroup, rocketGroup, orbitGroup, strandGroup, leagueGroup };
constant uint brushMaterial [[function_constant(3)]];
constant bool dryStone [[function_constant(4)]];
constant uint wantedGroups [[function_constant(1)]];
constant uint groups = is_function_constant_defined(wantedGroups) ? wantedGroups : ~0u;
fragment void castShadow(Varyings in [[stage_in]],texture2d<half> paint [[texture(0)]],
                         constant Draw &d [[buffer(3)]]) {
    if(d.action.w == -29.f && orbSplit(in.world,d.action.x)*d.action.y > 0.f)discard_fragment();
    if(!d.flags.z && d.action.z==2 && in.world.z<d.pose.y-.5)discard_fragment();
    if(d.flags.x==2 && paint.sample(painted,in.uv).a<.45h)discard_fragment();
}
static inline float3 takeLight(float3 base, float3 p, float3 n, constant meadow::Frame &f) {
    float3 delta=f.source.xyz-p;
    float d2=dot(delta,delta), radius=f.source.w-100;
    float reach=saturate(1-d2/(radius*radius));
    float fall=reach*reach/(.35f+d2*1.6f/max(radius,.5f));
    float facing=.25f+.75f*saturate(dot(n,delta*rsqrt(.0001f+d2)));
    float3 lit=f.tint.rgb*(f.impulse.w*fall*facing);
    return base*f.tint.w+lit*(.10f+1.7f*base);
}
static inline float3 skywayLight(float3 c, float3 pigment, float3 p, float3 n, float sun,
                                uint kind, constant meadow::Frame &f) {
    float3 ray=normalize(p-f.eye.xyz);
    float t=f.player.z;
    float warm=smoothstep(-.54f,.73f,ray.x);
    float3 haze=mix(float3(.53f,.72f,.97f),float3(1.24f,.819f,.54f),warm*.71f);
    if (kind==7) {
        float2 uv=ray.xz/(.24f+max(ray.y,0.f));
        uv.x+=.039f*t;
        float bank=.65f*stoneGrain(uv*float2(.72f,1.32f))+.35f*stoneGrain(uv*3.5f);
        float3 sky=mix(haze,float3(.061f,.276f,.684f),smoothstep(-.05f,.52f,ray.y));
        return mix(sky,float3(1.12f,.87f,.74f),smoothstep(.52f,.69f,bank)*smoothstep(0.f,.25f,ray.y));
    }
    if (kind==31 || kind==32) {
        float grain=stoneGrain(p.xz*3.8f+p.y*2.9f);
        float lobe=saturate(.41f+dot(n,float3(.58f,.48f,.22f)));
        float dapple=stoneGrain(p.xz*.19f+.029f*t);
        float3 sky=float3(.29f,.40f,.64f)*(.88f+.17f*n.y);
        float3 amber=float3(1.25f,.95f,.53f)*lobe*(.38f+.62f*sun)*smoothstep(.07f,.64f,dapple);
        c=pigment*(sky+amber)*(.84f+.34f*grain);
    } else if (kind==33) {
        float2 uv=float2(p.x*2.1f,p.z*11.f)+t*float2(.46f,.53f);
        float wave=stoneGrain(uv+3.72f*stoneGrain(uv*.293f));
        c=pigment*(.62f+.55f*wave)+smoothstep(.69f,.84f,wave)*float3(.88f,.68f,.37f);
    } else if (kind==34) {
        c=pigment*1.34f;
    } else if (kind==0) {
        float sheen=pow(saturate(dot(n,normalize(float3(.76f,.6f,.34f)-ray))),38.f);
        c+=sun*float3(.64f,.39f,.24f)*sheen+.091f*pigment;
    }
    float range=distance(f.eye.xyz,p);
    float low=1.f-smoothstep(.2f,7.f,p.y);
    float depth=smoothstep(9.f,48.f,range);
    float mist=saturate(.094f*low+.65f*depth+.12f*smoothstep(15.f,32.f,range));
    c=mix(c,haze,mist);
    float rise=p.y-f.eye.y;
    if (rise<-.1f && f.eye.y>6.9f && p.y<6.9f) {
        float2 uv=mix(f.eye.xz,p.xz,(6.9f-f.eye.y)/rise)*float2(.146f,.33f);
        uv.x+=.057f*t;
        float curl=.64f*stoneGrain(uv)+.24f*stoneGrain(uv*3.f)+.12f*stoneGrain(uv*7.f);
        float steam=smoothstep(.42f,.73f,curl)*smoothstep(.1f,2.6f,6.9f-p.y);
        c=mix(c,haze+float3(.19f,.14f,.1f),steam*.73f*smoothstep(1.f,4.f,f.eye.y-6.9f));
    }
    return c;
}
static inline float3 leafPaint(float3 raw,float3 lit,float3 n,float sun,bool leaf){
    const float3 k[6]={float3(0.0072f,0.0452f,0.0156f),float3(0.0256f,0.0992f,0.0248f),float3(0.0729f,0.1810f,0.0343f),float3(0.1641f,0.2807f,0.0449f),float3(0.3148f,0.4057f,0.0675f),float3(0.5439f,0.5555f,0.1188f)};
    float green=leaf ? smoothstep(.80f,1.05f,raw.g/max(raw.r,.004f)) : smoothstep(1.04f,1.30f,raw.g/max(max(raw.r,raw.b),.004f));
    float t=-.05f+1.0f*sqrt(saturate(dot(raw,float3(.25f,.65f,.10f))))+sun*(.10f+.20f*smoothstep(-.1f,1.f,dot(n,float3(.83f,.512f,.22f))))-(leaf ? 0.f : .14f);
    float q=clamp(t,0.f,.84f)*5.f; int i=int(q);
    return mix(lit,mix(k[i],k[i+1],q-i),leaf ? green : green*.6f);
}
static inline bool looseRock(float3 c){ return any(bool3(all(abs(c-float3(.186f,.232f,.197f))<.006f),all(abs(c-float3(.256f,.276f,.214f))<.006f),all(abs(c-float3(.170f,.226f,.181f))<.006f))); }
static inline float3 rockShade(float3 c,float3 p,float3 n,float sun){
    float2 u=float2(p.x+p.y*.45f,p.z-p.y*.62f)*float2(2.9f,3.7f), at=floor(u); float3 own=0; float best=9, next=9;
    for(int y=-1;y<2;++y)for(int x=-1;x<2;++x){
        float2 e=at+float2(x,y); float3 h=fract(sin(float3(dot(e,float2(12.7f,31.1f)),dot(e,float2(26.9f,18.3f)),dot(e,float2(41.3f,7.7f))))*4375.5f);
        float r=distance(e+.15f+.7f*h.xy,u); if(r<best){next=best;best=r;own=h;}else next=min(next,r); }
    float3 m=normalize(n+1.35f*(own-.5f)); float lit=smoothstep(.04f,.16f,dot(n,float3(.83f,.512f,.22f))*sun), w=fwidth(p.x)*2.f+.002f;
    float sky=saturate(.14f+.74f*dot(m,float3(-.38f,.86f,.34f)));
    float3 form=mix(float3(.30f,.37f,.33f),float3(1.22f,1.20f,1.08f),sky)*(1.f+.30f*(own.z-.5f))*(1.f-.13f*smoothstep(.04f+w,.04f-w,next-best));
    form*=mix(float3(1),float3(.80f,1.06f,.55f),.75f*smoothstep(.45f,.75f,own.y)*smoothstep(.25f,.80f,n.y));
    return c*mix(form,float3(1.f+.16f*(own.x-.5f)),lit);
}
static inline float3 rockPaint(float3 p,float3 n,float sun){
    float2 q=float2(p.x+p.y*.45f,p.z-p.y*.62f); float3 own[2]; float gap=0;
    for(int k=0;k<2;++k){
        float2 u=q*(k ? float2(9.f,15.f) : float2(2.7f,3.3f)), c=floor(u); float best=9, next=9;
        for(int y=-1;y<2;++y)for(int x=-1;x<2;++x){
            float2 e=c+float2(x,y); float3 h=fract(sin(float3(dot(e,float2(12.7f,31.1f)),dot(e,float2(26.9f,18.3f)),dot(e,float2(41.3f,7.7f))))*4375.5f);
            float r=distance(e+.15f+.7f*h.xy,u); if(r<best){next=best;best=r;own[k]=h;}else next=min(next,r); }
        if(!k)gap=next-best; }
    float3 m=normalize(n+.62f*(own[0]-.5f)); float lit=saturate(dot(m,float3(.83f,.512f,.22f)))*sun, moss=n.y+.30f*(own[1].x-.5f)+.22f*(own[0].z-.5f), w=fwidth(p.x)*1.5f+.002f;
    float3 stone=mix(float3(.105f,.10f,.135f),float3(.56f,.48f,.38f),saturate(.14f+.80f*lit+.12f*m.y+.06f*(own[0].x-.5f)));
    stone*=1.f-.30f*smoothstep(.035f+w,.035f-w,gap);
    const float3 k[6]={float3(0.0240f,0.0880f,0.0220f),float3(0.0580f,0.1720f,0.0280f),float3(0.1450f,0.3050f,0.0360f),float3(0.2900f,0.4600f,0.0480f),float3(0.4600f,0.5950f,0.0680f),float3(0.7000f,0.7450f,0.1400f)};
    float t=clamp(.10f+.12f*n.y+.38f*saturate(dot(n,float3(.83f,.512f,.22f)))*sun+.26f*(own[1].y-.5f),0.f,.99f)*5.f; int i=int(t);
    return mix(stone*(1.f-.4f*smoothstep(.50f,.62f,moss)),mix(k[i],k[i+1],t-i),step(.62f,moss));
}
struct Shaded {
    half4 color [[color(0)]];
    uint mask [[sample_mask,function_constant(cuts)]];
};
fragment half4
shadeShore(Varyings in [[stage_in]], constant meadow::Frame &f [[buffer(2)]],
           constant Draw &d [[buffer(3)]], texture2d<half> tile [[texture(0)]],
           depth2d<float> depth [[texture(2)]], constant Air &air [[buffer(7)]],
           const device float4 *clouds [[buffer(8)]] ) {
  float3 p = in.world;
  float3 c =
      mapWater(d.flags.x == 49, p, normalize(float3(in.n)), float3(in.color),
               in.uv, float(in.tree) / 255.f, mapWake(p.xz, f), f.eye.xyz,
               f.player.z, d.action.xy, f.sun, f.contacts,
               windCloud(p.xz, air, clouds), tile, depth);
  c = min(c, .68f) + .32 * (1 - exp(-max(c - .68, 0.f) / .32));
  c = meadow::farAir(c, p, f);
  return half4(half3(c), 0.h);
}
fragment Shaded shade(Varyings in [[stage_in]],constant Frame &sceneFrame [[buffer(2)]],constant Draw &d [[buffer(3)]],
                    texture2d<half> paint [[texture(0)]],texture2d<half> bake [[texture(1)]],
                    depth2d<float> depth [[texture(2)]],texture3d<half> probes [[texture(3)]],
                    texture2d<half> village [[texture(4)]],constant Air &air [[buffer(7)]], const device float4 *clouds [[buffer(8)]],
                    constant marks::Sheet *paper [[buffer(13), function_constant(suppliedInk)]] ) {
    constant marks::Sheet *artwork = suppliedInk ? paper : nullptr;
    constant meadow::Frame &f=sceneFrame.shared;
    const bool fixedBrush = is_function_constant_defined(brushMaterial);
    const bool scenery = (fixedBrush && brushMaterial != 8u) ||
                         (is_function_constant_defined(dryStone) && dryStone);
    uint kind = fixedBrush ? brushMaterial : d.flags.x;
    uint actor = scenery ? 0u : d.flags.z;
    float effect = scenery ? 0.f : f.direction.z;
    uint coverage=15u;
    if(cuts && d.action.w == -29.f && orbSplit(in.world,d.action.x)*d.action.y > 0.f)discard_fragment();
    bool truck = effect == -25;
    if(kind==25)kind=5;
    if(cuts && kind==26 && truck && f.tracks[1].y<.28)discard_fragment();
    float3 p=in.world;
    if(cuts && f.eye.w>1 && kind==0 && (p.z>16.1 || (p.x>12.6 && p.z>11.9)))discard_fragment();
    if(cuts && f.eye.w>1 && kind==0 && abs(p.z-13.23)<.45 && p.y<.5 && abs(p.x-10)<2.7)discard_fragment();
    if (((groups & (1u << turbineGroup)) != 0) && cuts && sceneFrame.dojo.w == -2 && !actor &&
        turbineCut(kind, in.uv.x, p, f.eye.xyz))
      discard_fragment();
    if (((kind > 40 && kind < 48) || (kind > 59 && kind < 84)) && !actor) {
      float3 n = normalize(float3(in.n)), pigment = float3(in.color),
             eye = f.eye.xyz, c = 0.f;
      float2 w = in.uv;
      float extra = float(in.tree),
            clock = sceneFrame.dojo.w < 0 ? sceneFrame.dojo.x : f.player.z;
      if (kind < 48) {
        c = natureSurface(kind, p, n, pigment, w, extra, eye, clock, f.sun,
                          f.contacts, paint, depth);
        if (((groups & (1u << onsenGroup)) != 0) && sceneFrame.dojo.w == -5)
          c = onsenSurface(0, p, n, c, w, 0, eye, clock, f.sun, f.contacts,
                           paint, depth);
        if (((groups & (1u << orbitGroup)) != 0) && sceneFrame.dojo.w == -8)
          c = orbitMood(c);
        if (((groups & (1u << strandGroup)) != 0) && sceneFrame.dojo.w == -3 && kind != 41) {
          float grow = sceneFrame.sea.x, level = sceneFrame.sea.y;
          float3 V = normalize(eye - p),
                 top = float3(10, 0, 15) + (p - float3(10, 0, 15)) * grow;
          if (kind == 43 && top.y < level)
            top += V * ((level - top.y) / max(V.y, .15f));
          if (kind == 43 && sceneFrame.tide.y > 0.f)
            c = breachFoam(c, top, sceneFrame.bather, sceneFrame.tide.y,
                           sceneFrame.tide.z, clock);
        }
      }
      else if (((groups & (1u << canopyGroup)) != 0) && cuts && kind < 62) {
        float4 leafy = canopySurface(kind, p, n, pigment, w, extra, eye, clock,
                                     f.sun, f.contacts, depth, artwork);
        coverage = meadow::cutout(leafy.a);
        if (coverage == 0)
          discard_fragment();
        c = leafy.rgb;
      } else if (((groups & (1u << stoneGroup)) != 0) && cuts && kind < 64)
        c = stoneSurface(kind, p, n, pigment, w, extra, eye, clock, f.sun,
                         f.contacts, paint, depth);
      else if (((groups & (1u << stoneGroup)) != 0) && !cuts && kind == 62)
        c = stoneFloor(p, n, extra, eye, f.sun, f.contacts, depth);
      else if (((groups & (1u << cavernGroup)) != 0) && cuts && kind < 66)
        c = cavernSurface(kind, p, n, pigment, w, extra, eye, clock, f.sun,
                          f.contacts, depth);
      else if (((groups & (1u << iceGroup)) != 0) && cuts && (kind == 68 || kind == 69)) {
        if (kind == 69 && iceAside(p, eye, w, in.clip.xy))
          discard_fragment();
        c = iceSurface(kind, p, n, pigment, w, extra, eye, clock, f.sun,
                       f.contacts, paint, depth);
      }
      else if (((groups & (1u << quayGroup)) != 0) && kind < 68)
        c = quaySurface(kind, p, n, pigment, w, extra, eye, clock, f.sun,
                        f.contacts, paint, depth);
      else if (((groups & (1u << onsenGroup)) != 0) && kind < 72)
        c = onsenSurface(kind, p, n, pigment, w, extra, eye, clock, f.sun,
                         f.contacts, paint, depth);
      else if (((groups & (1u << crownGroup)) != 0) && kind < 74)
        c = crownSurface(kind, p, n, pigment, w, extra, eye, clock, f.sun,
                         f.contacts, paint, depth);
      else if (((groups & (1u << dojoGroup)) != 0) && kind < 76)
        c = dojoSurface(kind, p, n, pigment, w, extra, eye, clock, f.sun,
                        f.contacts, depth);
      else if (((groups & (1u << balanceGroup)) != 0) && kind < 78)
        c = balanceSurface(kind, p, n, pigment, w, extra, eye, clock, f.sun,
                           f.contacts, paint, depth, artwork);
      else if (((groups & (1u << turbineGroup)) != 0) && kind < 80)
        c = turbineSurface(kind, p, n, pigment, w, extra, eye, clock, f.sun,
                           f.contacts, depth, artwork);
      else if (((groups & (1u << rocketGroup)) != 0) && kind < 82)
        c = rocketSurface(kind, p, n, pigment, w, extra, eye, clock, f.sun,
                          f.contacts, depth);
      else if (((groups & (1u << orbitGroup)) != 0))
        c = orbitSurface(kind, p, n, pigment, w, extra, eye, clock, f.sun,
                         f.contacts, paint, depth);
      if (f.source.w > 0 && f.source.w < 15)
        c = meadow::impactLight(c, p, n, f);
      else if (f.source.w > 100)
        c = takeLight(c, p, n, f);
      if (sceneFrame.sea.z + sceneFrame.sea.w > 0.f)
        c = rareHush(
            c, float3(10, 0, 15) + (p - float3(10, 0, 15)) * sceneFrame.sea.x,
            float3(sceneFrame.bather.xy, 0), sceneFrame.sea.z,
            sceneFrame.sea.w);
      if (((groups & (1u << strandGroup)) != 0) && sceneFrame.dojo.w == -3 && kind < 48 &&
          kind != 41 && sceneFrame.tide.w > 0.f) {
        float3 V = normalize(eye - p),
               top = float3(10, 0, 15) +
                     (p - float3(10, 0, 15)) * sceneFrame.sea.x;
        if (kind == 43 && top.y < sceneFrame.sea.y)
          top += V * ((sceneFrame.sea.y - top.y) / max(V.y, .15f));
        c = rareCast(c, top, kind == 43 ? float3(0, 1, 0) : n,
                     float3(sceneFrame.bather.xy, 2.2f), sceneFrame.tide.w,
                     clock, eye);
      }
      c = meadow::grade(c);
      Shaded o;
      o.color = half4(half3(c), 0.h);
      if (cuts)
        o.mask = coverage;
      return o;
    }
    if (cuts && !actor && d.action.z == 1 && d.motion.w != 0) {
      float grain =
          fract(52.9829189f *
                fract(dot(floor(in.clip.xy), float2(.06711056f, .00583715f))));
      if ((grain < abs(d.motion.w)) == (d.motion.w > 0))
        discard_fragment();
    }
    float2 uv=in.uv;
    if (cuts && !actor && d.action.z == 2 &&
        p.z < d.pose.y - .5f - 1.5f * fwidth(p.z))
      discard_fragment();
    bool creature = kind == 8 && actor > 255 && actor < 400;
    constexpr sampler wrapped(filter::linear,mip_filter::linear,address::repeat,max_anisotropy(8));
    half4 sample=half4(1);
    if (creature && d.action.w == 2.f) {
      float2 st = fract(uv);
      float x = st.x * 2.f - 1.f, y = st.y * 4.f;
      float tension = d.action.x * smoothstep(.23f, .39f, y) *
                      (1.f - smoothstep(.62f, .89f, y));
      float u = x * mix(1.f, 1.34f, tension), a = abs(u);
      float bow = .052f * smoothstep(.013f, .402f, a) -
                  .125f * powr(saturate((a - .39f) / .36f), 2.f);
      float set = .012f + .023f * smoothstep(.04f, .71f, a);
      float v = y + tension * (bow - set);
      float2 closed = float2(.5f + clamp(u, -.94f, .94f) * .5f, v * .25f);
      sample = paint.sample(wrapped, closed);
      if (d.action.y > 0.f) {
        float open = d.action.y;
        float lower = max(0.f, y - .418f - set);
        float jaw = v + lower * (1.f / (.11f + .78f * open) - 1.f);
        float2 cry = float2(closed.x, .25f + .25f * clamp(jaw, .30f, .86f));
        float seal = smoothstep(0.f, .19f, open) *
                     (1.f - smoothstep(.44f, .56f, a)) * tension;
        sample = mix(sample, paint.sample(wrapped, cry), half(seal));
      }
    } else if (d.flags.y) {
      sample =
          creature ? paint.sample(wrapped, uv) : paint.sample(surfaced, uv);
    }
    float rare = fmod(d.expression.w, 2048.f);
    if(cuts && (kind==2||kind==8)){
        coverage=meadow::cutout(float(sample.a));
        if(coverage==0)discard_fragment();
        if(kind==2)sample.rgb=min(sample.rgb/max(sample.a,.2h),1.h);
    }
    if(cuts && f.eye.w==1 && kind==0 && p.y>0.48 && p.z>f.player.y){
        float reach=(f.eye.z-f.player.y)/(f.eye.y-.55);
        float2 v=p.xz-f.player.xy;
        if(length(float2(v.x,v.y-(p.y-.55)*reach))<.94)discard_fragment();
    }
    if (cuts && !actor &&
        (d.action.z != 1 ? in.tree > .5h
                         : f.eye.w < 1 && (kind == 2 || kind == 5))) {
      if (p.y > (d.action.z == 1 ? .5f : 1.2f) &&
          meadow::canopyGap(p, f.eye.xyz, f.player.xy, f.contacts[3]))
        discard_fragment();
      if (distance(f.eye.xyz, p) < 3.4)
        discard_fragment();
    }
    float3 c=float3(in.color*sample.rgb), raw=c;
    if (actor == 401 && d.action.y > 0 && d.action.y < 4 && c.r > 2 * c.g)
      c = ballPaint(c, p - float3(d.pose.x, d.motion.x + .012f, d.pose.y),
                    d.pose.z, d.motion.z, int(d.action.y), artwork);
    float3 n=normalize(float3(in.n));
    bool person=kind==8 && !creature;
    float sun=meadow::sunlight(depth,p,person,f);
    if (effect == -28)
      sun = actor != 0 ? .52f + .48f * sun : diveShade(depth, p, n, f.sun);
    sun*=windCloud(p.xz,air,clouds);
    float4 gi=float4(1,0,1,0);
    const float3 keyDir=normalize(float3(9,19,-10));
    if(f.eye.w>1){
        gi=float4(probes.sample(painted,(p.xzy-float3(4,9,0))/float3(12,12,3.2)).rgba);
        sun*=.37+.63*gi.b;
    }
    float skyLight=(.22+gi.r*1.14)*(1-.68*gi.a);
    float2 town=(p.xz+.5)/20;
    if (!actor && d.action.z == 2)
      town -= d.pose.xy / 20;
    float3 light = f.eye.w > 0 || (!actor && d.action.z == 1)
                       ? float3(.86, .91, .0)
                       : float3(bake.sample(painted, town).rgb);
    float fade=smoothstep(.0f,.19f,length(max(abs(town-.5)-.5,0.f)));
    light=mix(light,float3(.87,.81,.01),fade);
    if(kind==1 && d.action.z==1 && d.action.x==1){
        float z = p.z-d.action.y;
        float2 bank = float2((p.x+16.)/52.,1.-(z+25.)/60.);
        c=mix(c,float3(village.sample(painted,bank).rgb),smoothstep(-3.4f,-.54f,z));
    }
    if(kind==10||kind==1||kind==6||kind==7){
      if (!actor && d.action.z == 2) {
        float bank = 1 - smoothstep(-.32f, 2.6f, p.z - d.pose.y);
        light = mix(light, float3(.91, .91, 0), bank);
        fade = mix(fade, 1.f, bank);
      }
      if (!actor && d.action.z == 1) {
        meadow::brush(c, light, fade, p);
      }
        c=meadow::ground(c,p,n,light,fade,sun,gi,skyLight,kind,f);
    } else if(kind==12){
        float3 view=normalize(f.eye.xyz-p),key=keyDir;
        float highlight=pow(saturate(dot(n,normalize(view+key))),54.f);
        float fres=pow(1-saturate(dot(n,view)),3.f);
        c=c*(.32*skyLight+1.1*sun*smoothstep(-.3f,.45f,dot(n,key)))+highlight*sun*1.6;
        c+=float3(.12,.17,.05)*gi.g*(1-n.y)*.45;
        c+=float3(.19,.31,.45)*fres*skyLight;
        c+=float3(.28,.43,.58)*pow(1-saturate(dot(n,view)),3.f);
        c+=d.motion.w*float3(.42,.69,1.24);
    } else if(creature){
      c = d.action.z == -29.f
              ? fieldLegend(c, n, f.eye.xyz - p, sun,
                            effect == -29 ? f.direction.y : -1.f,
                            effect == -29 ? f.fronts[1].w : 0.f)
              : meadow::actor(c, p, n, sun, gi, skyLight, f, d);
      if (d.expression.w > 0 && (d.expression.z == 0 || d.expression.z < -5.f))
        c = rareSurface(
            c * mix(float3(1), float3(.36f, .42f, .58f), sceneFrame.sea.z), p,
            n, in.uv, f.eye.xyz, sun, rare, float(in.tree));
      if (d.expression.z < -5.f) {
        float h = p.y - d.motion.x + 10.f + d.expression.z;
        float edge = 1.f - saturate(dot(n, normalize(f.eye.xyz - p)));
        float band = exp2(-32.f * h * h);
        c *= 1.f - float3(.68f, .52f, .16f) * band;
        c += float3(.24f, .42f, 1.f) *
             (exp2(-480.f * h * h) +
              .48f * exp2(-640.f * (h - .17f) * (h - .17f))) *
             (.6f + edge);
      }
        if (((groups & (1u << strandGroup)) != 0) && sceneFrame.dojo.w == -3 &&
            sceneFrame.tide.x > 0.f && p.y < sceneFrame.sea.y &&
            distance(p.xz, sceneFrame.bather.xy) < 4.f)
          c = breachWater(c, p, normalize(f.eye.xyz - p), sceneFrame.bather,
                          sceneFrame.tide, sceneFrame.sea.y, sceneFrame.dojo.x);
    } else {
        if(kind==3){
            float grain=dot(float3(sample.rgb),float3(.32,.55,.13));
            if(uv.x<.5&&uv.y>.5){
                float3 clay=in.color.b>1.4h?float3(.068,.28,.38):float3(.77,.135,.071);
                c=clay*(.693+.29*in.color.g)*(.68+.66*grain);
            }else if(uv.y>.5)c=mix(float3(.113,.049,.058),float3(.41,.161,.084),smoothstep(.033f,.43f,float(in.color.g)))*(.738+1.4*grain);
            else if(uv.x<.5)c=float3(1,.873,.64)*float3(in.color)*(.71+.42*grain);
            else c=mix(float3(.44,.316,.284),float3(sample.rgb),.55f)*float3(in.color);
        }
        if(kind==4){
            float2 tile=fract(uv*2);
            if(uv.x<.5){
                float2 q=(float2(uv.x*2,uv.y)-float2(.5,.704))*float2(1,1.85);
                float diamond=abs(q.x)+abs(q.y);
                c=mix(mix(float3(.033,.136,.157),float3(.112,.383,.352),uv.y),c,.34f);
                if(diamond<.293)c=float3(.58,.33,.114);
                if(diamond<.242)c=float3(1,.85,.45);
            } else if(uv.y>.5){
                float2 edge=min(tile,1-tile);
                float3 glass=mix(float3(.44,.78,.84),float3(.061,.175,.242),tile.y);
                if(min(edge.x,edge.y)<.08)glass=float3(.275,.131,.071);
                else if(abs(tile.x-.5)<.023||abs(tile.y-.58)<.019)glass=float3(.87,.675,.436);
                c=mix(glass,c,.25f);
            }
        }
        if(kind==5)c=float3(in.color)*.72;
        c=meadow::litSurface(c,p,n,sun,gi,skyLight,f,in.color*sample.rgb,kind,person);
        if(f.eye.w>1 && (kind==11 || kind==0)) {
            c+=float3(.015,.046,.061)*(.72+.28*n.y);
            c+=float3(.12,.15,.018)*max(0.f,n.y)*gi.b;
        }
        if(kind==11)c=mix(c*(.84+.24*n.y+.13*n.x)+float3(.045,.063,.008)*smoothstep(.5f,.8f,n.y),float3(.42,.69,.79),.04+.29*smoothstep(4.f,12.f,15-p.z));
    }
    if(f.eye.w>1 && (kind==6 || kind==13 || kind==14)){
        if (((groups & (1u << iceGroup)) != 0) && sceneFrame.dojo.w == -10) {
            float q = .130899694f*fmod(sceneFrame.dojo.x,48.f);
            float3 base = float3(in.color), V = normalize(f.eye.xyz-p);
            float3 R = reflect(-V,n);
            float2 u = p.xz-float2(10,15);
            float r = length(u), tag = in.uv.y, phase = in.uv.x;
            float aa = min(.7f,.35f*fwidth(tag)/.375f);
            float3 azure = float3(.066f,.6f,1.f), mint = float3(.32f,1.f,.91f);
            float3 honey = float3(1.f,.55f,.182f);
            float glancing = pow(1.f-saturate(dot(n,V)),3.f);
            float3 side = normalize(float3(-.59f,.68f,.41f));
            float key = saturate(dot(n,normalize(side+V)));
            float glint = .5f+.5f*cos(6.f*R.x-3.f*R.y+2.f*R.z);
            if (kind == 6) {
                bool flood = tag > 4.5f;
                float grain = stoneGrain(u*82.f);
                float2 waves = float2(sin(5.f*q),cos(4.f*q));
                float curl = stoneGrain(u*float2(2,15)+.58f*waves)-.5f;
                float chop = stoneGrain(u*float2(5,56)-waves)-.5f;
                float ripple = sin(31.f*r+4.f*curl-17.f*q);
                float2 slope = float2(.23f*chop+.45f*curl,.47f*chop+curl+.16f*ripple);
                float3 ray = float3(-V.x,V.y,-V.z);
                float back = (u.y+5.55f)/max(.03f,-ray.z);
                float along = (ray.x>0.f ? 7.72f-u.x : u.x+5.87f)/max(.03f,abs(ray.x));
                float travel = min(back,along);
                float3 hit = float3(u.x,p.y,u.y)+ray*travel;
                float joint = smoothstep(0.f,1.03f,abs(back-along));
                float2 mirror = float2(back<along ? hit.x-.8f : hit.z-.23f,hit.y);
                mirror += slope*(flood ? .83f : .108f);
                float x = abs(fract(mirror.x/4.2f+.5f)-.5f)*4.2f;
                float y = mirror.y;
                float arc = length(float2(x,max(0.f,y-1.32f)));
                float mullion = smoothstep(1.49f,1.86f,arc);
                float reed = exp2(-29.f*abs(arc-1.53f));
                float flame = exp2(-11.f*abs(x-2.1f)-1.1f*abs(y-1.38f));
                float crown = 1.f-smoothstep(2.37f,3.3f,y);
                float3 echo = mix(float3(.02f,.34f,.82f),float3(.018f,.028f,.14f),mullion);
                echo += .62f*reed*mint+flame*honey*1.72f;
                echo += mint*(1.f-mullion)*(.37f+.23f*sin(12.f*x+curl))*crown;
                float2 bowl = float2(mirror.x-.41f*ray.x,mirror.y-.94f*ray.y);
                float steps = 1.f-smoothstep(1.19f,1.56f,abs(bowl.x)+max(0.f,bowl.y)*1.19f);
                echo += mint*steps*(.47f+.29f*sin(16.f*x+chop));
                echo = mix(float3(.035f,.056f,.147f),echo,joint);
                float2 roof = u+ray.xz*((4.76f-p.y)/max(.13f,ray.y))+slope*float2(.54f,.68f);
                float rib = abs(cos(1.496f*(roof.x-.8f)));
                float brace = abs(sin(1.496f*(roof.y+.59f)));
                float3 vault = mix(float3(.006f,.027f,.09f),float3(.018f,.21f,.65f),
                    smoothstep(.16f,.6f,min(rib,brace)));
                vault += float3(.21f,.65f,.94f)*exp2(-16.f*abs(rib-.59f));
                vault += honey*.47f*exp2(-15.f*abs(brace-.16f));
                echo = mix(echo,vault,smoothstep(3.25f,4.88f,hit.y));
                if (flood) {
                    float d = length(u-float2(.8f,-5.223f))-1.47f;
                    float wave = cos(26.f*d+curl*3.f-22.f*q);
                    float surge = exp2(-2.4f*abs(d));
                    float bank = exp2(-5.f*abs(r-2.94f));
                    float blot = .46f+.29f*sin(5.8f*u.y+3.f*curl+8.f*q)+.25f*cos(7.f*u.x+3.f*chop-6.f*q);
                    float caustic = exp2(-18.f*abs(blot-.48f));
                    float3 bed = float3(.003f,.018f,.056f)+azure*(.017f+.035f*caustic+.025f*blot);
                    float fresnel = .37f+.41f*glancing+.23f*curl;
                    float toe = r-2.94f + .095f*slope.y;
                    float shadow = (1.f-smoothstep(.02f,.33f,toe))*smoothstep(.0f,.89f,u.y);
                    float reflectRim = exp2(-41.f*abs(toe-.116f))+.51f*exp2(-32.f*abs(toe-.215f));
                    echo = mix(echo,float3(.016f,.031f,.083f)+reflectRim*honey,shadow);
                    c = bed + echo*fresnel*(.79f+.47f*chop+.16f*ripple);
                    c += mint*surge*(.114f+.131f*wave+.14f*curl);
                    c += azure*bank*(.13f+.14f*ripple);
                    c *= (.53f+.47f*sun)*(1.f-.57f*bank);
                    float line = abs(chop+.54f*curl+.13f*ripple-.48f);
                    c += mint*(1.f-smoothstep(.0f,.084f,line))*(.35f+surge*.39f);
                    c += surge*azure*(.1f+.15f*wave);
                    c = max(c,0.f);
                    c += exp2(-22.f*abs(toe-.052f))*.28f*mint;
                } else {
                    float light = .22f+.78f*sun;
                    float2 strata = float2(u.x+u.y,u.y-u.x);
                    float stria = stoneGrain(strata*float2(2.2f,4.4f)+u.y*.53f);
                    float vein = stoneGrain(u*14.f+stria);
                    float pools = .5f+.5f*sin(4.2f*u.x+2.97f*u.y+stria+.23f*sin(4.f*q));
                    float brushed = .87f+.11f*grain+.089f*vein+.06f*stria;
                    float frost = smoothstep(2.5f,3.f,tag);
                    float trim = step(.5f,tag)*(1.f-step(1.5f,tag));
                    float basalt = 1.f-step(.5f,tag);
                    float edge = smoothstep(1.35f,2.18f,r);
                    float visibility = saturate((c.g+.004f)/(base.g+.035f));
                    float3 fill = mix(float3(.75f,.91f,1.12f),float3(.65f,.78f,1.f),edge);
                    c = c*fill*brushed*mix(.75f,1.17f-.26f*edge,frost);
                    float shaft = u.x+.73f*u.y-.84f+.049f*stria;
                    float cut = smoothstep(.028f,.071f,abs(shaft-.13f))
                        * (1.f-smoothstep(.22f,.61f,abs(shaft)));
                    c *= .884f+.072f*pools+.199f*cut;
                    c += visibility*frost*(.052f*cut+.1f*exp2(-31.f*abs(shaft+.9f)))*mint;
                    c += frost*visibility*(.058f+.06f*pools)*float3(.92f,1.f,.88f)*(1.f-edge);
                    float caustic = exp2(-28.f*abs(stria+.16f*vein-.58f));
                    c += azure*light*(.039f*caustic+.016f*grain);
                    c += echo*(.025f+.11f*glancing+.027f*basalt)*visibility;
                    c += trim*honey*(.037f+.21f*glint)*light;
                    c += azure*(.061f*exp2(-24.f*abs(r-2.153f))+.064f*exp2(-18.f*abs(r-.62f)));
                    if (tag > 3.5f) {
                        float pulse = .5f+.5f*cos(phase+7.f*q);
                        if (tag > 4.41f) c += base*(.44f+.39f*pulse)+azure*.057f;
                        else {
                            float cutAt = (tag-4.f)/.375f;
                            float core = 1.f-smoothstep(.12f-aa,.43f+aa,abs(cutAt));
                            float lip = 1.f-smoothstep(.14f,.96f,abs(cutAt+.064f));
                            float shade = 1.f-smoothstep(.0f,.29f,abs(cutAt-.43f));
                            c *= 1.f-shade*.56f;
                            c += (.76f+.46f*pulse)*(.24f*lip*mint+core*float3(.79f,1.13f,1.26f));
                        }
                    }
                }
            } else if (kind == 13) {
                float gilding = step(.5f,tag)*(1.f-step(1.5f,tag));
                float china = step(1.5f,tag);
                float h = smoothstep(-.29f,1.68f,p.y);
                float3 light = mix(float3(.24f,.31f,.59f),float3(1.19f,1.08f,.96f),
                    saturate(.42f+.53f*dot(n,side)+.21f*n.y));
                float grain = stoneGrain(p.xy*39.f+p.z*13.f);
                float band = exp2(-12.f*abs(R.x+.42f*R.y-.19f));
                float horizon = exp2(-13.f*abs(R.y+.28f*R.z-.27f));
                float bounce = sin(5.f*u.x+8.f*p.y+4.f*q)+cos(6.f*u.y-7.f*p.y-5.f*q);
                float dapples = exp2(-4.f*abs(bounce+.12f*sin(17.f*u.x+5.f*q)));
                float3 toLamp = float3(abs(u.x-.8f)-2.1f,p.y-1.37f,u.y+4.807f);
                float amber = exp2(-3.8f*dot(toLamp,toLamp));
                float3 spec = mix(float3(.81f,.93f,1.f),honey,gilding);
                c = base*light*(.58f+.42f*sun)*(.67f+.33f*h);
                c *= 1.f+(.5f-grain)*(.21f-.17f*china);
                float film = exp2(-37.f*abs(R.x+.21f*R.z-.42f));
                float glaze = saturate(.27f+base.r);
                c += (.011f+.157f*china+.23f*gilding)*spec*(band+.63f*horizon+film);
                c += base*china*glaze*(.1f+.18f*glint);
                c += (.033f+.34f*china+.52f*gilding)*pow(key,54.f)*spec;
                c += gilding*base*(.14f+.28f*glint);
                c += (.026f+.076f*china)*glancing*azure;
                c += (.008f+.075f*dapples)*(1.f-h)*azure;
                c *= .76f+.24f*smoothstep(-.09f,.31f,p.y);
                c += (.31f+base)*honey*amber*.63f;
            } else if (tag < 6.5f) {
                float glow = .5f+.5f*cos(phase*3.f+3.f*q+p.y);
                float glass = stoneGrain(p.xy*13.f+u.y*6.f);
                float transom = smoothstep(.49f,1.78f,p.y);
                c = base*(.54f+.28f*glow+.116f*glass)*(.37f+.63f*transom);
                c += .068f*azure*exp2(-3.f*abs(p.y-1.64f));
            } else if (tag < 7.5f) {
                float facet = .5f+.5f*sin(4.f*R.x+3.f*R.y+2.f*q);
                float fire = exp2(-9.f*abs(R.x-.37f*R.y-.23f*sin(4.f*q)));
                c = base*(.82f+.48f*facet)+mint*(.09f+.39f*glancing);
                c += float3(.69f,.89f,1.f)*(1.18f*fire+.67f*pow(key,22.f));
            } else if (tag < 8.5f) {
                c = base*(1.33f+.24f*cos(phase+6.f*q))*(1.f-.48f*glancing);
            } else if (tag < 9.9f) {
                float t = (tag-9.f)/.75f;
                float flow = 21.f*t-74.f*q+3.f*phase;
                float streak = sin(39.f*phase+1.07f*sin(flow*.5f));
                float stream = cos(18.f*phase-.61f*cos(flow));
                float lace = smoothstep(.39f,.91f,.53f*streak+.47f*sin(flow+stream));
                float white = smoothstep(.78f,1.04f,t+.044f*stream+.029f*streak);
                float silk = .5f+.5f*cos(84.f*phase+.67f*stream+.32f*streak);
                c = base*(.53f+.17f*stream+.1f*streak+.09f*cos(flow)+.27f*silk);
                c = c*float3(.84f,.99f,1.39f)+mint*(lace*.57f+.085f*glancing)
                    +white*float3(.51f,.5f,.4f);
                c *= .79f+.21f*sun;
            } else {
                float scatter = .5f+.5f*sin(phase+28.f*q+11.f*u.x);
                c = base*(.83f+scatter*.54f)+azure*.095f;
                if (tag>11.5f) {
                    float wave = sin(29.f*phase+scatter-21.f*q);
                    c = base*(.63f+.097f*wave+.18f*scatter)+azure*.09f;
                    c += mint*.23f*smoothstep(.74f,1.f,wave);
                } else if (tag>10.5f) c *= .87f+1.37f*scatter*scatter;
            }
            if (kind != 6) {
                float3 toPearl = p-float3(10.8f,1.69f,9.93f);
                float foot = exp2(-1.78f*dot(toPearl,toPearl));
                c += mint*(.006f+.127f*foot)*smoothstep(.0f,.85f,p.y);
                float3 lightA = float3(abs(u.x-.8f)-2.1f,p.y-1.37f,u.y+4.807f);
                float column = exp2(-4.8f*dot(lightA,lightA));
                c += honey*.24f*column;
                float subject = 0.f;
                for (int i=0;i<4;i++) {
                    float4 mark = f.contacts[i];
                    float3 delta = float3(mark.x,.84f,mark.y)-p;
                    float alongRay = dot(delta,V);
                    float3 off = delta-alongRay*V;
                    subject = max(subject,saturate(1.8f*mark.w)*smoothstep(.0f,1.f,alongRay)
                        * exp2(-dot(off,off)*1.86f));
                }
                c = mix(c,c*.26f+float3(.006f,.032f,.075f),subject);
                float shade = smoothstep(.39f,1.f,abs(V.x+.05f)*.65f+abs(u.x-.8f)*.12f);
                c *= 1.f-.35f*shade;
            }
        } else
        if (((groups & (1u << leagueGroup)) != 0) && sceneFrame.dojo.w == -11) {
            float t = .130899694f*fmod(sceneFrame.dojo.x,48.f);
            int room = clamp(int(sceneFrame.dojo.y+.5f),0,3);
            float3 dye = room==0 ? float3(.62,.016,.061) : room==1 ? float3(.36,.051,.82)
                       : room==2 ? float3(.036,.36,.94) : float3(.013,.43,.236);
            float3 light = room==0 ? float3(1,.47,.18) : room==1 ? float3(.22,1,.83)
                         : room==2 ? float3(.58,.92,1) : float3(1,.404,.08);
            float3 fill = room==0 ? float3(.31,.33,.76) : room==1 ? float3(.49,.24,.93)
                        : room==2 ? float3(.34,.82,1.26) : float3(.18,.68,.57);
            float3 brass = room==2 ? float3(.52,.92,1.17) : float3(1,.71,.31);
            float3 base = float3(in.color);
            float tag = in.uv.y, phase = in.uv.x;
            float chosen = 1.f-step(.45f,abs(float(room)-phase));
            float3 V = normalize(f.eye.xyz-p), R = reflect(-V,n);
            float3 u = p-float3(10.56,0,15);
            float side = u.x < 0.f ? -1.f : 1.f;
            float pulse = .5f+.5f*cos(4*t);
            float flutter = .88f+.105f*sin(39*t+side*1.24f)+.067f*sin(76*t-2*side)
                                 +.036f*sin(117*t+.6f*side);
            float3 bowl = float3(2.181f*side,1.31f,-4.124f);
            float3 aisle = float3(5.697f*side,1.31f,clamp(round((u.z+1.14f)/3.28f),0.f,2.f)*3.28f-1.14f);
            bool flanking = distance_squared(u,aisle)<distance_squared(u,bowl);
            float3 flame = flanking ? aisle : bowl;
            flame.x += .043f*sin(27*t+side+flame.z);
            flame.y += .39f*(flutter-.83f);
            float3 dFire = flame-u;
            float heat = flutter/(.24f+dot(dFire,dFire));
            float3 warm = light*float3(1,.58,.55);
            if (room==1 || room==2) warm = light*float3(.58,.87,1);
            if (sceneFrame.dojo.z>0) {
                float turn = (flanking ? (5.42f-aisle.z)/6.56f*.50f : .66f)+(side>0 ? .09f : 0.f);
                float lit = smoothstep(turn,turn+.10f,sceneFrame.dojo.z*1.0f), flare = lit*(1.f-smoothstep(turn+.08f,turn+.30f,sceneFrame.dojo.z));
                flame.y += .16f*flare;
                heat *= 1.f+.45f*lit+1.6f*flare;
                light = mix(light,float3(1.16f,.46f,.12f),lit);
                warm = mix(warm,float3(1.12f,.36f,.08f),lit);
                fill = mix(fill,fill*float3(1.25f,.80f,.66f),saturate(sceneFrame.dojo.z));
                if (tag>6.5f) dye = mix(dye,float3(1.f,.10f,.012f),lit);
                float blaze = saturate(sceneFrame.dojo.z-1.f);
                fill = mix(fill,float3(1.9f,.62f,.20f),.75f*blaze);
            }
            if (kind==6) {
                float2 a = p.xz-float2(10,15);
                float r = length(a);
                float2 vein = float2(.95f*a.x+.31f*a.y,.48f*a.x-1.47f*a.y);
                float layer = stoneGrain(vein*1.77f);
                float chip = stoneGrain(vein*7.5f+layer);
                float grit = stoneGrain(a*float2(61,124));
                float quartz = smoothstep(.95f,.997f,cos(layer*8.f+.52f*chip+vein.y*.88f));
                float edge = smoothstep(2.08f,4.26f,r);
                float wall = smoothstep(-4.36f,-2.81f,a.y)*smoothstep(-6.17f,-3.64f,-abs(u.x));
                float foot = length((flanking ? aisle : bowl).xz-u.xz);
                float ao = .37f+.63f*smoothstep(.39f,.78f,foot);
                float2 stair = max(abs(u.xz-float2(0,-4.85f))-float2(1.79f,1.165f),float2(0));
                ao *= 1.f-.73f*exp2(-14.f*length(stair));
                float incidence = (room&1) ? -.39f : .39f;
                float lead = abs(a.x+incidence*a.y-.25f+.093f*sin(3*t)+chip*.067f);
                float beam = 1.f-smoothstep(.37f,1.48f,abs(lead-1.64f));
                beam *= .54f+.46f*smoothstep(.013f,.17f,abs(lead-1.58f));
                float radiant = .51f+.39f*beam+.24f*layer;
                float stone = .81f+.13f*chip+.117f*grit+.054f*quartz;
                float key = .42f+.58f*sun;
                float shine = pow(1.f-saturate(V.y),2.f);
                float warp = .08f*(chip-.5f)+.033f*(grit-.5f);
                float gloss = .5f+.5f*sin(5.f*R.x-3.2f*R.z+2.7f*vein.x+warp+.21f*sin(6*t));
                float3 paint = c;
                if (tag>.5f && tag<1.5f) {
                    paint *= brass*(.43f+.91f*gloss);
                    paint += brass*key*(.046f+.16f*pow(gloss,5.f));
                } else if (tag>1.5f && tag<2.5f) {
                    paint = dye*(.21f+.49f*gloss)*key+.024f*fill;
                    paint += (.071f+.061f*pulse)*gloss*light;
                } else if (tag>4.5f && tag<5.5f) {
                    paint = light*(.68f+.26f*sin(phase*3-5*t))+.18f;
                } else if (tag>5.5f) {
                    float cut = smoothstep(.12f,.79f,base.r);
                    float3 inlay = mix(float3(2.41,3.08,3.47),float3(.43,.5,.71),cut);
                    paint = c*inlay*(.39f+.76f*fill)*(.54f+.29f*gloss);
                    paint += chosen*cut*c*(.21f+.09f*pulse)*light;
                } else {
                    paint *= mix(float3(.41,.39,.51)+.55f*fill,.45f*fill,edge)*radiant;
                    paint += (.031f*beam+.015f*quartz)*key*fill*(1-edge);
                }
                c = paint*stone*(.27f+.73f*wall);
                float travel = max(0.f,u.z+5.11f)/max(.065f,-R.z);
                float2 hit = u.xy+R.xy*travel-float2(0,2.136f);
                hit += float2(warp,.064f*chip+warp*1.8f);
                float hoop = length(hit);
                float diff = abs(hoop-1.59f);
                float pane = length(abs(hit)-.587f);
                float lobe = 1.f-smoothstep(.22f,.56f,pane);
                float divider = exp2(-46.f*(pane-.49f)*(pane-.49f));
                float2 reflectedSeal = float2((room&1) ? .587f : -.587f,(room&2) ? -.587f : .587f);
                float3 pigment = hit.y>0 ? (hit.x>0 ? float3(.32,.08,.76) : float3(.86,.057,.12))
                                         : (hit.x>0 ? float3(.03,.58,.31) : float3(.14,.51,1));
                float3 echo = pigment*.16f*lobe+brass*(.177f*divider+.29f*exp2(-41.f*diff*diff));
                echo += (light+.27f*dye)*(.21f+.19f*pulse)*exp2(-9.f*distance_squared(hit,reflectedSeal));
                echo += (.054f+.037f*beam)*fill*(1.f-smoothstep(1.42f,1.89f,hoop));
                float2 mirror = u.xy+R.xy*max(0.f,(u.z+4.124f)/max(.07f,-R.z));
                float column = (abs(mirror.x)-2.181f)*2.27f+warp;
                float height = mirror.y-1.31f-.16f*(flutter-.88f);
                float streak = exp2(-2.1f*column*column-1.29f*height*height);
                float tongue = exp2(-24.f*column*column-4.f*height*height);
                float2 reflection = u.yz+R.yz*((5.697f-sign(R.x)*u.x)/max(.05f,abs(R.x)));
                float sideZ = clamp(round((reflection.y+1.14f)/3.28f),0.f,2.f)*3.28f-1.14f;
                float2 offset = (reflection-float2(1.31f,sideZ))*float2(1.01f,1.95f)+warp;
                float flash = .84f*streak+.59f*tongue+.73f*exp2(-2.4f*dot(offset,offset));
                c += (echo*(.34f+.93f*shine)+flash*warm*flutter*(.65f+.63f*grit))*(.34f+.66f*wall)*key;
                c += .134f*heat*warm*(.43f+edge)*wall;
                c *= ao;
            } else if (tag>6.5f) {
                if (tag>7.5f) {
                    float seed = floor(phase);
                    float rise = fract(phase);
                    float age = fract(seed*.618f+flame.z+side*.41f+t*.159154943f*(33.f+seed));
                    float fade = smoothstep(0.f,.35f,age)*(1.f-smoothstep(.59f,1.f,age));
                    float size = abs(age-rise)*28.f+abs(tag-8.f)*2.6f;
                    if (cuts && size>.93f*fade) discard_fragment();
                    c = (light+.071f)*fade*(2.24f-size);
                } else {
                    float h = phase;
                    float bend = sin(36*t+u.x*14.f+7*u.z-8*h)+.56f*sin(63*t+u.z*21.f-11*h);
                    float cut = h+.154f*bend+.081f*sin(51*t-h*20.f+u.x*32.f);
                    if (cuts && cut>.834f+.069f*flutter) discard_fragment();
                    float core = 1.f-smoothstep(.04f,.79f,cut*.75f+h*.25f);
                    float3 tip = room==0 || room==3 ? float3(1,.045,.006) : dye;
                    c = mix(tip,light*1.47f,core)+float3(1,.85,.48)*core*core;
                    c += .16f*pow(saturate(dot(n,V)),3.f)*light;
                }
            } else {
                float2 rose = u.xy-float2(0,2.136f);
                float radius = length(rose);
                float arch = exp2(-3.f*abs(radius-1.77f)-1.19f*abs(u.z+5.33f));
                float patina = stoneGrain(p.xy*33.f+p.z*13.f);
                float3 key = normalize(float3(-.56,.83,.41));
                float facing = saturate(.38f+.62f*dot(n,key));
                float glint = saturate(dot(n,normalize(key+V)));
                float rim = pow(1.f-saturate(dot(n,V)),3.f);
                float line = R.x+.47f*R.y+.24f*sin(2*t)+.27f*p.y;
                float strip = pow(saturate(1.f-abs(line-.23f)),8.f);
                float wash = .25f+.75f*smoothstep(.04f,1.75f,p.y);
                float chapel = smoothstep(2.67f,4.67f,abs(u.x));
                float seam = 1.f-smoothstep(0.f,.11f,abs(radius-1.763f));
                float shelter = 1.f-.74f*chapel-.19f*seam;
                float rake = saturate(.54f-.189f*u.x+.16f*p.y);
                float flood = (.44f+.66f*rake)*shelter;
                float keyLight = kind==13 ? .57f+.43f*sun : 1.f;
                float3 ambience = .41f*fill+.08f*dye;
                float3 direct = float3(1.13,.89,.72)*facing*keyLight;
                float firelight = heat*(.19f+.81f*saturate(dot(n,normalize(dFire))));
                float3 spill = warm*firelight;
                float3 diffuse = (ambience+.59f*direct*flood)*wash;
                float3 scatter = .042f*dye*arch;
                float center = 1.f-smoothstep(.08f,.48f,length(abs(rose)-.587f));
                if (tag<.5f) {
                    float grain = stoneGrain(p.xy*5.f+p.z*2.f);
                    c = base*diffuse*(.49f+.25f*patina+.31f*grain);
                    c += .035f*pow(glint,23.f)+.014f*rim*fill;
                    c += scatter*(1.f+3.f*base);
                    c += (.044f+.47f*base)*spill;
                } else if (tag<1.5f) {
                    float polish = .5f+.5f*cos(6*R.y-3*R.x+.26f*patina);
                    c = base*(diffuse+.11f*brass)*(.52f+.77f*polish);
                    c += (.31f*strip+.84f*pow(glint,49.f)+.064f*rim)*brass;
                    c += (.067f+.53f*base)*spill;
                } else if (tag<3.5f) {
                    float weave = .84f+.23f*patina;
                    c = (.024f*fill+dye*(.154f+.52f*facing))*(.37f+.63f*wash)*weave;
                    c += tag<2.5f ? .27f*strip*light+.32f*pow(glint,24.f) : .057f*rim*light;
                    c += .112f*spill;
                    if (kind==13 && tag>2.5f) {
                        float chevron = abs(fract((u.z-.12f)*2.41f-.43f*abs(u.x))-.5f);
                        float braid = 1.f-smoothstep(.017f,.049f,chevron);
                        float hem = smoothstep(.21f,.93f,abs(u.x));
                        c += (.041f+.17f*hem)*braid*brass*saturate(n.y);
                        c *= .73f+.54f*hem+.09f*pulse;
                    }
                } else if (tag<4.5f) {
                    float flaw = stoneGrain(rose*16.f+u.z);
                    float wave = .5f+.5f*sin(4*t-6*radius+flaw*.74f);
                    float3 pane = phase<-.5f ? mix(base,dye,.61f) : base;
                    float gain = phase<-.5f ? .62f : .38f+chosen*(.39f+.39f*wave);
                    gain *= 1.f-.62f*center;
                    float fringe = abs(length(abs(rose)-.587f)-.425f);
                    float halo = exp2(-32.f*fringe);
                    gain += chosen*halo*.57f;
                    c = pane*gain*(.81f+.24f*flaw+.21f*wave)+(.021f+.19f*strip)*light;
                    c += chosen*.072f*wave*light;
                } else if (tag<5.5f) {
                    c = base*(.66f+.49f*light+.28f*sin(4*t-phase))+.19f*light;
                } else {
                    float frost = stoneGrain(p.xy*34.f);
                    c = base*(.43f+chosen*(.92f+.21f*pulse))*(.59f+.48f*brass);
                    c *= .68f+.14f*frost+.46f*center+.42f*strip;
                }
                if (tag>3.5f && u.z< -4.76f && radius<1.62f) {
                    float slope = rose.x+.47f*rose.y-3.6f*V.x-1.27f*V.y+.19f*sin(3*t);
                    float streak = abs(fract(.37f*slope)-.5f);
                    float gleam = 1.f-smoothstep(.014f,.075f,streak);
                    gleam += .63f*(1.f-smoothstep(.002f,.008f,abs(streak-.092f)));
                    c += float3(.092,.103,.136)*gleam;
                }
                c *= 1.f-.24f*chapel;
                float along = dot(dFire,V);
                float3 perp = dFire-along*V;
                float glow = exp2(-4.8f*dot(perp,perp))*smoothstep(-.07f,.23f,along);
                c += warm*glow*flutter*.39f;
            }
        } else
        if (((groups & (1u << crownGroup)) != 0) && sceneFrame.dojo.w == -12) {
            float3 base = float3(in.color);
            float3 V = normalize(f.eye.xyz-p);
            float3 R = reflect(-V,n);
            float2 u = p.xz-float2(10,15);
            float s = in.uv.x;
            int finish = int(round(in.uv.y));
            float q = .130899694f*fmod(sceneFrame.dojo.x,48.f);
            float3 aqua = float3(.15f,.91f,1);
            float3 champagne = float3(1,.73f,.34f);
            float rim = pow(1.f-saturate(abs(dot(n,V))),3.f);
            float nl = dot(n,keyDir);
            float spec = saturate(dot(keyDir,R));
            float shade = kind==14 ? 1.f : sun;
            float key = .33f+.67f*shade;
            float3 lit = float3(.30f,.46f,.64f)*(.86f+.27f*n.y)
                       + float3(1.04f,.88f,.63f)*shade*smoothstep(-.25f,.85f,nl);
            float2 a = u + p.y*float2(.17f,.67f);
            float swell = sin(2.7f*a.x+1.3f*a.y+4*q) + .45f*cos(5.4f*a.y-5*q);
            float2 beam = float2(2.75f*a.y+1.41f*a.x+5*q+.61f*swell,
                                 4.8f*a.x-3.1f*a.y-3*q+.69f*cos(3.6f*a.y+6*q));
            float2 stripe = sin(beam);
            float2 focus = exp2(-float2(29,18)*stripe*stripe);
            float ribbon = focus.x*(.56f+.38f*sin(beam.y))+focus.y*(.31f+.29f*cos(beam.x));
            float line = R.y+.42f*R.x-.32f+.07f*cos(4*R.z+3*q);
            float window = exp2(-79.f*line*line)+.32f*exp2(-290.f*(line-.29f)*(line-.29f));
            float3 gleam = champagne*(.44f*window+1.2f*pow(spec,59.f));
            if (finish == 9) {
                float y = max(0.f,p.y+.24f);
                float h = sqrt(max(.015f,3.41f-y));
                float x = s+.017f*sin(14*s+5*p.y-19*q)+.011f*sin(28*s-11*q);
                float rush = 11.f*h-56*q;
                float curl = sin(19*x+1.4f*sin(6*x+9*q)+.7f*cos(rush));
                float filament = sin(74*x+.74f*sin(rush+21*x)+.49f*cos(31*x+17*q));
                float foam = smoothstep(.73f,1.f,filament)*smoothstep(-.3f,.96f,sin(33*x+2*rush));
                float mist = 1.f-smoothstep(.04f,.53f+.09f*curl,y);
                c = base*(.59f+.17f*curl+.077f*filament+.07f*sin(rush+curl));
                c += aqua*(.085f*pow(saturate(curl),6.f)+.034f*filament*filament);
                c += float3(.52f,.91f,1)*(.33f*foam+.5f*mist+.11f*window);
                c *= .64f+.36f*smoothstep(.03f,.83f,abs(y-2.54f));
                c += .072f*champagne*smoothstep(.83f,.99f,cos(8*s-3*q+1.64f*p.y));
            } else if (finish == 10) {
                float r = length(u);
                float2 eddy = float2(sin(5*q+4*a.x),cos(7*q+2*a.y));
                float broken = stoneGrain(a*float2(4,11)+eddy);
                float chop = stoneGrain(a*float2(9,24)+1.71f*eddy+1.3f*broken);
                float crest = sin(37*r-32*q+1.7f*swell+8*broken);
                float ripple = sin(23*a.y+5*a.x+21*q+.7f*crest+4*chop);
                float2 bend = float2(.043f*swell+.011f*crest,.038f*ripple+.03f*stripe.y);
                float2 ray = R.xy+bend;
                float2 hit = float2(u.x-.82f,p.y)+ray*((u.y+5.04f)/max(.15f,-R.z));
                float fall = abs(abs(hit.x)-2.14f);
                float veil = (1.f-smoothstep(.5f,1.55f,fall))*(1.f-smoothstep(2.5f,3.7f,hit.y));
                float flash = pow(saturate(dot(reflect(-V,normalize(float3(bend.x,1,bend.y))),keyDir)),142.f);
                float edge = exp2(-6.f*abs(r-3.02f));
                c = base*(.41f+.12f*swell+.15f*crest+.14f*focus.y+.42f*broken);
                c += aqua*(.28f*veil+.17f*edge+.14f*ribbon+.029f*ripple);
                c += (.026f+.37f*rim)*mix(float3(.1f,.42f,.85f),float3(.92f,1,1),smoothstep(.1f,.7f,ray.y));
                c += champagne*(flash*1.7f+smoothstep(2.26f,2.86f,crest+ripple+chop)*1.51f);
                float2 foam = float2(abs(u.x-.82f)-2.42f,u.y+4.87f+.155f*abs(u.x-.82f)-.044f*pow(abs(u.x-.82f),2.f));
                float white = exp2(-14.f*foam.y*foam.y)*saturate(2.23f-abs(foam.x)*1.65f);
                c += white*(.34f+.49f*chop+.16f*crest)*float3(.6f,.88f,1);
                float2 mir = u + (R.xz+3.f*bend)*(.34f/max(.19f,R.y));
                float2 pot = float2(abs(mir.x-.82f),mir.y+4.244f);
                float d = min(length(pot-float2(1.882f,0))-.64f,
                              length(pot-float2(3.483f,-.132f))-.81f);
                float basin = 1.f-smoothstep(-.17f,.11f,d);
                c = mix(c,float3(.011f,.07f,.091f)+champagne*.32f*exp2(-25.f*abs(d+.057f)),basin*.73f);
                float under = u.x<0 ? .22f-.096f*u.x-.036f*(u.x+3)*(u.x+3) : -.392f*u.x;
                c *= key*(.57f+.43f*smoothstep(.87f,1.6f,abs(u.y-under)));
            } else if (finish == 11) {
                float2 sky = float2(s,p.y)*float2(.69f,1.53f);
                float billow = stoneGrain(sky+.31f*float2(cos(q),sin(q)))
                             + .36f*stoneGrain(sky*2.8f+.25f*sin(2*q));
                float cloud = smoothstep(.47f,.80f,billow-.13f*abs(p.y-.64f));
                c = mix(base,float3(.94f,.96f,1),cloud*.86f);
            } else if (finish == 12) {
                c = base*(.83f+.48f*pow(saturate(cos(11*q+s)),4.f));
            } else {
                float r = length(u);
                float glint = .5f+.5f*cos(5.3f*R.x+8.4f*R.y+2.4f*R.z+1.5f*s+.23f*swell);
                float3 pearl = .5f+.5f*cos(float3(0,2.1f,4.2f)+4.f*dot(R,float3(.62f,1,.49f))+s+.39f*swell);
                if (kind==6) {
                    float grain = stoneGrain(u*134.f);
                    float shell = stoneGrain(u*float2(5,9))+.13f*stoneGrain(u*37);
                    float vein = 1.f-smoothstep(.01f,.077f,abs(shell-.58f));
                    float opening = smoothstep(-1.96f,1.49f,u.x+.61f*u.y+.42f*swell);
                    c *= (.81f+.14f*grain+.14f*shell+.09f*vein)*float3(.77f,1.f,1.27f);
                    float band = u.y-.45f*u.x+.18f*swell+.086f*cos(6.f*u.x+3*q);
                    float canopyShade = .54f+.45f*smoothstep(-1.4f,.04f,band);
                    c *= (.63f+.39f*opening)*canopyShade;
                    float ripple = smoothstep(.44f,.8f,sin(2.3f*band+2*q));
                    float caustic = (.84f*ribbon+.083f*ripple)*smoothstep(.19f,1.8f,r);
                    c += key*float3(.092f,.131f,.14f)*caustic;
                    float silk = u.x+.53f*u.y-.63f+.29f*sin(3*u.y-4*q)+.26f*cos(5*q);
                    float lightPath = exp2(-6*silk*silk)+.47f*exp2(-45*(silk+.61f)*(silk+.61f));
                    c += key*lightPath*float3(.143f,.127f,.069f)*(.61f+.46f*shell);
                    float2 hit = float2(u.x-.82f,p.y)+R.xy*((u.y+5.04f)/max(.2f,-R.z));
                    hit += .043f*swell+.055f*(grain-.5f);
                    float blade = hit.y-(2.61f+.16f*abs(hit.x)+.074f*hit.x*hit.x);
                    float reflection = exp2(-4.6f*blade*blade);
                    float arch = abs(abs(hit.x)-2.1f);
                    float veil = exp2(-1.7f*arch*arch)*saturate(3.32f-hit.y);
                    float outer = smoothstep(1.9f,2.94f,r);
                    float3 reflected = aqua*(.133f*veil+.025f*ribbon+.024f*outer)
                                     + float3(.77f,.95f,1)*reflection*.175f;
                    c += key*reflected*mix(.57f,1.34f,outer);
                    c *= 1.f-.28f*smoothstep(1.86f,2.35f,r);
                    c *= 1.f-.35f*smoothstep(2.96f,5.65f,r);
                    if (finish == 2) {
                        c = mix(c,base*(.56f+.56f*pearl+.22f*grain)*key,.48f);
                        c += key*(.065f*pearl+.093f*reflection+.076f*ribbon);
                    }
                    if (finish == 1) {
                        c *= float3(1.22f,.82f,.52f)*(.54f+.94f*glint);
                        c += key*(champagne*(.11f+.25f*glint*glint)+.24f*gleam);
                    }
                    if (finish == 4) c = c*.56f+base*(.57f+.29f*glint)*key;
                    if (finish == 5) c = c*.58f+base*(.31f+.35f*glint)*key+.19f*gleam;
                } else {
                    float foot = .51f+.49f*smoothstep(-.26f,.31f,p.y);
                    c = base*lit*foot;
                    c += key*(.024f*ribbon+.073f*rim)*aqua;
                    if (finish == 1) {
                        c = base*(.44f+.97f*glint)*(.54f+.67f*lit)*key+gleam*key;
                        c += (.24f*rim+.058f*ribbon)*champagne;
                    } else if (finish == 2) {
                        c = base*(.66f+.28f*pearl)*(.32f+.76f*lit);
                        c += (.13f*window+.16f*rim+.08f*ribbon)*aqua+.39f*gleam;
                    } else if (finish == 4) {
                        c = base*(1.04f+.27f*cos(11*q+s*3.f))+aqua*.19f;
                    } else if (finish == 5) {
                        c = base*(.47f+.72f*glint+.23f*lit)+gleam;
                        c += (.16f*window+.23f*rim+.14f*ribbon)*aqua;
                    } else if (finish == 6) {
                        float seam = abs(fract(2.f*s)-.5f);
                        float frost = .33f*window+.32f*rim+.18f*smoothstep(.46f,.5f,seam);
                        float glimmer = smoothstep(.72f,.99f,cos(4*s-9*q+R.x));
                        c = base*(.65f+.22f*glint+.12f*ribbon)+aqua*(.086f+.17f*glimmer);
                        c += float3(.64f,.98f,1)*frost;
                        if (p.y<.06f && n.y>.87f) {
                            float2 panel = u+R.xz*(.39f/max(.17f,R.y));
                            float mid = panel.x<0 ? .22f-.096f*panel.x-.036f*(panel.x+3)*(panel.x+3) : -.392f*panel.x;
                            float rail = abs(panel.y-mid)-1.07f;
                            float reflected = exp2(-127*rail*rail);
                            float stream = .5f+.5f*sin(7*panel.x+2*panel.y+1.7f*swell-5*q);
                            float streak = panel.x-.75f*panel.y+.09f*swell;
                            float skyRay = pow(saturate(cos(2.7f*streak)),7.f);
                            c *= float3(.34f,.58f,.74f)*(.67f+.29f*stream);
                            c += aqua*(.18f*stream+.084f*ribbon+.076f*window);
                            c += reflected*champagne*.34f+float3(.24f,.37f,.43f)*skyRay;
                        }
                    } else if (finish == 7) {
                        c += base*(.13f+.24f*rim)+.061f*gleam;
                        c *= .67f+.33f*smoothstep(-.24f,.72f,p.y);
                    } else {
                        c += (.072f*window+.027f*ribbon+.023f)*aqua;
                    }
                }
                if (finish == 3) {
                    float grain = stoneGrain(float2(s*172.f,(p.z-p.y)*98.f));
                    float comb = sin(s*55.f+.39f*sin(7*p.z));
                    float nap = .76f+.29f*grain+.061f*comb+.15f*sin(8.f*s+1.6f*p.z);
                    float3 dye = kind==6 ? mix(c*float3(1.39f,.46f,.74f),base*key,.51f) : base*(.22f+.71f*lit);
                    c = dye*nap + float3(.14f,.026f,.033f)*key*(.32f*rim+.35f*ribbon+.14f*grain);
                    float stitch = smoothstep(.986f,1.f,cos(19.f*s+2.4f*sin(9.f*u.y)));
                    c *= .86f+.096f*stitch;
                }
            }
            float wings = smoothstep(.56f,2.76f,abs(u.x-.82f));
            float garden = 1.f-smoothstep(.34f,2.32f,p.y);
            float shadeBed = smoothstep(2.81f,4.5f,-u.y)*garden;
            c *= mix(float3(1),float3(.55f,.64f,.82f),shadeBed*(.37f+.63f*wings));
            if (kind==14 && finish!=11) {
                float haze = smoothstep(6.4f,12.5f,length(u));
                c = mix(c,float3(.29f,.64f,.77f),.43f*haze);
            }
        } else
        if (((groups & (1u << quayGroup)) != 0) && sceneFrame.dojo.w == -13) {
            float clock = .130899694f*fmod(sceneFrame.dojo.x,48.f);
            float3 paintColor = float3(in.color);
            float3 V = normalize(f.eye.xyz-p);
            float3 R = reflect(-V,n);
            float2 u = p.xz-float2(10,15);
            float r = length(u);
            float phase = in.uv.x;
            int finish = int(round(in.uv.y));
            float3 cold = float3(.11f,.73f,1.f);
            float3 warm = float3(1.f,.52f,.087f);
            float3 port = float3(1.f,.064f,.023f);
            float3 starboard = float3(.02f,1.f,.61f);
            float flash = smoothstep(.24f,.99f,cos(clock*26.f));
            float tide = .5f+.5f*cos(clock*7.f);
            if (kind == 6) {
                float2 axis = float2(u.x+.41f*u.y,u.y-.41f*u.x);
                float brush = stoneGrain(axis*float2(6,113));
                float pits = stoneGrain(u*88.f);
                float pool = exp2(-.33f*dot(u,u));
                float edge = smoothstep(1.69f,2.49f,r);
                float flank = 1.f-smoothstep(2.3f,5.6f,abs(u.x));
                float beam = .5f+.5f*cos(2.35f*axis.x+.68f);
                float lit = .14f+.86f*sun;
                float2 bulb = float2(abs(u.x-.67f)-2.254f,u.y+3.88f);
                float wet = exp2(-.32f*dot(bulb,bulb));
                c *= (.73f+.23f*brush+.14f*pits)*(.65f+.35f*flank)*(.71f+.29f*beam);
                c *= (.62f+.38f*sun)*(1.f+.32f*pool);
                c *= mix(float3(.67f,.96f,1.26f),float3(.49f,.69f,.98f),edge);
                float2 hit = float2(u.x-1.27f,p.y+.16f)+R.xy*((u.y+6.7f)/max(.17f,-R.z));
                float seal = length(hit)+.15f*(brush-.5f);
                float reflection = exp2(-2.4f*abs(seal-2.38f));
                float2 sky = u+R.xz*(3.02f/max(.09f,R.y));
                float strip = cos(2.65f*sky.x+.38f*sky.y+.25f*brush);
                float spec = exp2(-11.f*strip*strip);
                float glint = .52f+.48f*cos(4.3f*R.x-2.4f*R.z+axis.x*1.7f);
                c += lit*(.22f*reflection*cold+.073f*spec*float3(.64f,.85f,1.f)
                    +pool*float3(.051f,.041f,.029f))*(.68f+.52f*brush);
                if (finish == 1) {
                    c *= float3(1.54f,1.14f,.58f)*(.78f+.52f*glint);
                    c += warm*(.06f+.21f*spec)*lit;
                } else if (finish == 2) {
                    float2 cell = float2(u.x*7.45f+u.y*10.2f,u.x*7.45f-u.y*10.2f);
                    float2 fw = clamp(fwidth(cell)*.51f,.015f,.49f);
                    float2 d = abs(fract(cell)-.5f);
                    float2 bar = 1.f-smoothstep(.157f-fw,.157f+fw,d);
                    float grid = max(bar.x,bar.y);
                    float lip = max(bar.x*(1.f-bar.y),bar.y)*saturate(1.f-3.2f*min(d.x,d.y));
                    float2 below = u-.039f*V.xz/max(V.y,.1f);
                    float joist = smoothstep(.36f,.43f,abs(fract(below.x*2.2f)-.5f));
                    float current = stoneGrain(below*float2(3,11)+float2(cos(clock*6),sin(clock*8)));
                    float3 well = float3(.003f,.021f,.046f)+(.02f+.23f*current*current)*cold*(1.f-joist);
                    float2 wall = abs(fract(cell-.112f*V.y)-.5f);
                    float bevel = 1.f-smoothstep(.08f,.2f,min(wall.x,wall.y));
                    well *= (1.f-.68f*bevel)*(.38f+.62f*sun);
                    float3 mesh = mix(well,c*(.51f+.88f*lip),grid);
                    c = mix(mesh,c*.68f,smoothstep(.18f,.46f,max(fw.x,fw.y)));
                } else if (finish == 3) {
                    float pulse = smoothstep(.41f,.99f,cos(phase-13.f*clock));
                    c += paintColor*(.54f+.79f*pulse);
                }
                float ring = exp2(-19.f*abs(r-.61f))+.73f*exp2(-18.f*abs(r-2.31f));
                c += .115f*cold*ring*(.69f+.31f*tide);
                c += wet*(u.x<.67f ? port : starboard)*(.024f+.184f*flash);
                c += .096f*cold*edge*exp2(-2.3f*abs(r-2.3f))*(1.f-.72f*beam);
            } else if (finish == 6) {
                float2 xy = u*float2(2.7f,12.7f);
                float swell = sin(u.y*6.f-13.f*clock+1.8f*sin(2.5f*u.x+7.f*clock));
                float shift = sin(u.x*4.f+u.y*3.f+9.f*clock);
                float noise = stoneGrain(xy*.61f+float2(shift,1.5f*swell));
                float fine = stoneGrain(xy*1.86f+float2(1.1f*sin(11.f*clock),.74f*swell+noise*2.1f));
                float drift = stoneGrain(u*float2(8.5f,18.3f)+float2(2.f*cos(6.f*clock),sin(9.f*clock)));
                float2 tilt = float2(noise-.5f+.26f*shift,fine-.5f+.32f*swell);
                float3 ray = reflect(-V,normalize(float3(.17f*tilt.x,1,.24f*tilt.y)));
                float3 sea = mix(float3(.001f,.026f,.145f),float3(.004f,.38f,.52f),.11f+.69f*noise);
                float2 wash = float2(abs(u.x-.8395f)-4.9915f,u.y+4.84f);
                float boil = length(wash*float2(.82f,1));
                float surge = sin(boil*26.f-clock*21.f+1.6f*drift);
                sea += float3(.032f,.47f,.58f)*exp2(-1.37f*boil)*(.72f+.64f*surge);
                float wall = min(u.y+6.98f,5.97f-abs(u.x-.65f));
                float dock = abs(abs(u.x-.67f)-2.64f);
                float sill = max(dock-.52f,abs(u.y+4.46f)-.48f);
                float gap = min(wall,sill);
                sea *= .43f+.57f*smoothstep(.02f,1.33f,gap);
                float line = abs(swell+.51f*shift+.95f*fine-.42f);
                sea += float3(.046f,.52f,.42f)*exp2(-31.f*line*line)*(.18f+.72f*noise)*(.34f+.93f*drift);
                float3 reflected = float3(.015f,.063f,.18f);
                float2 gate = float2(u.x-1.27f,p.y+.16f)+ray.xy*((u.y+6.7f)/max(.12f,-ray.z));
                float arch = length(gate);
                reflected += cold*(.18f+.89f*exp2(-6.f*abs(arch-2.38f)))*(1.f-smoothstep(2.5f,3.6f,arch));
                float2 crane = float2(u.x,p.y)+ray.xy*((u.y+4.25f)/max(.12f,-ray.z));
                float bridge = 1.f-smoothstep(.23f,.52f,abs(crane.y-3.f));
                float post = 1.f-smoothstep(.2f,.54f,abs(abs(crane.x-.67f)-2.64f));
                float heightMask = (1.f-smoothstep(3.04f,3.47f,crane.y))*smoothstep(.12f,.74f,crane.y);
                float span = (1.f-smoothstep(2.78f,3.27f,abs(crane.x-.67f)));
                reflected += warm*(.43f+.63f*fine)*max(post*heightMask,bridge*span);
                float stripe = ray.x*1.58f+.83f*ray.z+drift*.04f;
                reflected += cold*.13f*pow(saturate(1.f-abs(stripe+.67f)),7.f);
                float2 beacon = float2(u.x-.67f,p.y-.91f)+ray.xy*((u.y+3.88f)/max(.12f,-ray.z));
                float3 lantern = beacon.x<0.f ? port : starboard;
                beacon.x = abs(beacon.x)-2.254f;
                reflected += lantern*exp2(-12.f*beacon.x*beacon.x-1.36f*beacon.y*beacon.y)*(.54f+2.25f*flash);
                float lee = smoothstep(2.4f,3.19f,r);
                c = mix(sea,reflected,.38f+.38f*(1.f-saturate(V.y)));
                c *= (.53f+.47f*sun)*(.57f+.43f*lee);
                float foam = abs(r-2.56f-.064f*shift-.14f*noise-.085f*tide);
                float2 pier = float2(abs(u.x-.67f)-2.254f,u.y+3.88f);
                float wake = abs(length(pier)-.34f-.08f*noise-.09f*tide);
                float scatter = exp2(-3.3f*dot(pier, pier))*(.23f+.77f*drift);
                c += (u.x<.67f ? port : starboard)*scatter*(.09f+.63f*flash);
                c += float3(.008f,.34f,.48f)*exp2(-2.9f*abs(u.y+6.94f))*(.36f+fine);
                float wetEdge = abs(gap-.075f*noise-.063f*tide);
                float froth = exp2(-30.f*min(min(foam,wake),wetEdge))*smoothstep(.19f,.75f,fine);
                float washLine = r-2.81f-.24f*tide+.057f*shift+.077f*drift;
                float rimFlow = exp2(-28.f*abs(washLine))+.35f*exp2(-53.f*abs(washLine-.135f));
                froth += rimFlow*smoothstep(.46f,.74f,drift+.19f*noise);
                froth += (1.f-smoothstep(.08f,.56f,boil))*(.34f+smoothstep(.39f,.72f,drift));
                float2 look = u+ray.xz*(.17f/max(.1f,ray.y));
                float belt = abs(length(look)-2.562f+.05f*shift);
                c *= .73f+.27f*smoothstep(.03f,.95f,gap);
                c += float3(.015f,.43f,.65f)*exp2(-12.f*belt)*(.44f+drift);
                c += .42f*float3(.13f,.71f,.52f)*exp2(-3.7f*abs(r-2.94f))*(.22f+.68f*noise);
                c += float3(.24f,1.13f,.89f)*(froth+.71f*smoothstep(.81f,.98f,fine)*noise);
            } else {
                float3 L = normalize(float3(-.49f,.78f,.38f));
                float key = saturate(.45f+.52f*dot(n,L)+.16f*n.y);
                float rim = pow(1.f-saturate(dot(n,V)),3.f);
                float softbox = pow(saturate(1.f-abs(R.x+.38f*R.y+.23f)),14.f);
                float bar = pow(saturate(1.f-abs(R.y-.18f*R.x-.34f)),22.f);
                float spec = pow(saturate(dot(n,normalize(V+L))),57.f);
                float sunlit = kind==13 ? .54f+.46f*sun : 1.f;
                float low = exp2(-1.81f*max(0.f,p.y+.17f));
                float ripple = sin(7.f*u.x+3.5f*u.y+6.f*p.y+1.4f*sin(9.f*clock+5.f*p.y));
                float caustic = exp2(-12.f*ripple*ripple);
                float gold = finish==1 ? 1.f : 0.f;
                float chrome = finish==2 ? 1.f : 0.f;
                float grain = stoneGrain(p.xy*float2(24,83)+p.z*19.f);
                float3 light = mix(float3(.17f,.29f,.57f),float3(1.24f,1.16f,.98f),key);
                float gantry = exp2(-1.98f*abs(u.y+4.18f));
                float2 arch = float2(u.x-1.27f,p.y+.16f);
                float gate = exp2(-1.9f*abs(u.y+6.87f));
                float seal = exp2(-6.1f*abs(length(arch)-2.38f))*gate;
                float shaft = .5f+.5f*cos(3.45f*u.x+1.31f*p.y+.32f*sin(3.f*clock));
                float cone = exp2(-.46f*abs(u.x+.76f)-2.9f*abs(p.y-2.67f));
                float craneShade = smoothstep(1.28f,3.1f,p.y);
                light *= .72f+.28f*shaft+.29f*cone;
                light *= mix(float3(.68f,.8f,.98f),float3(1.08f,1.f,.91f),craneShade);
                c = paintColor*light*sunlit*(.93f+.12f*grain);
                c += paintColor*(.23f*softbox+.24f*bar)+spec*(.11f+.38f*chrome);
                c += (.021f+.08f*chrome+.064f*gold)*(softbox+bar+rim)*mix(cold,warm,gold);
                c += low*(.19f+.79f*caustic)*cold*(.051f+.37f*paintColor);
                c += (.18f+paintColor*.51f)*seal*cold*(.7f+.44f*tide);
                c += gantry*(.019f*warm+.047f*gold*warm)*(shaft+cone);
                float girders = smoothstep(2.67f,2.88f,p.y)*(1.f-smoothstep(3.19f,3.34f,p.y));
                float web = smoothstep(.061f,.18f,-4.04f-u.y);
                c *= 1.f-.44f*girders*web*gantry;
                c *= 1.f-.43f*gantry*exp2(-6.f*abs(p.y-2.61f));
                c += paintColor*warm*gold*pow(saturate(.5f+.5f*cos(u.x*3.71f-p.y*.63f)),5.f)*.24f;
                c *= 1.f-.29f*gate*exp2(-7.f*abs(length(arch-float2(0,1.034f))-.945f));
                if (finish==2) {
                    c *= .52f+.48f*smoothstep(-.43f,.12f,R.y);
                    c += float3(.23f,.39f,.47f)*bar+.29f*spec;
                } else if (finish==3) {
                    float side = sign(u.x);
                    float entry = side<0.f ? -2.06955f : -2.544415f;
                    float2 pane = float2(u.y*side,p.y);
                    bool outer = pane.x>1.f;
                    pane -= outer ? float2(side<0.f ? 3.97f : 3.71f,1.812f) : float2(entry,1.689f);
                    pane /= outer ? .936f : .477f;
                    float2 refractUV = pane-.24f*float2(V.z*side,V.y);
                    float litSea = smoothstep(-1.17f,1.21f,pane.y+.26f*pane.x);
                    float beam = .5f+.5f*cos(13.f*refractUV.x-6.f*pane.y+sin(4.f*clock));
                    c = mix(float3(.003f,.014f,.124f),float3(.005f,.61f,.73f),litSea*litSea);
                    c += cold*.17f*beam*beam*litSea;
                    float2 bubbles = refractUV*float2(5,4)-float2(.14f*sin(5.f*clock),clock*2.86478898f);
                    float2 cell = floor(bubbles);
                    cell.y -= 18.f*floor(cell.y/18.f);
                    float seed = stoneGrain(cell*2.326f);
                    float2 center = .24f+.52f*float2(seed,fract(seed*9.28f));
                    float ring = length((fract(bubbles)-center)*float2(.8f,1));
                    c += cold*exp2(-119.f*abs(ring-.15f*seed))*smoothstep(.45f,.83f,seed);
                    float rail = abs(R.z+.5f*R.y+.43f*side);
                    c += cold*(.32f*rim+.32f*bar+.16f*softbox+.16f*exp2(-14.f*rail))+.71f*spec;
                    c *= .52f+.54f*saturate(2.1f-1.83f*length(pane));
                } else if (finish==4) {
                    c = paintColor*(1.27f+.34f*key+.21f*tide);
                } else if (finish==5) {
                    float chase = smoothstep(.24f,.99f,cos(clock*26.f-phase));
                    c = paintColor*(.36f+2.23f*chase+.29f*bar)+.26f*spec;
                } else if (finish==7) {
                    float path = sqrt(phase+.04f);
                    float plume = sin(path*19.f-26.f*clock+2.41f*sin(36.f*u.x));
                    float stream = stoneGrain(float2(u.x*32.f+.48f*plume,path*3.f+sin(9.f*clock)));
                    float spray = smoothstep(.57f,.96f,phase+.19f*plume+.17f*stream);
                    c = mix(float3(.009f,.141f,.293f),paintColor,stream)*(.94f+.31f*plume);
                    c += cold*(.21f*rim+.32f*bar)+.37f*smoothstep(.67f,.83f,stream);
                    c += float3(.67f,1.f,.87f)*spray*(.53f+.74f*stream);
                }
                float2 lamps = float2(abs(u.x-.67f)-2.254f,u.y+3.88f);
                float glow = exp2(-5.f*dot(lamps,lamps)-6.f*(p.y-.91f)*(p.y-.91f));
                c += (u.x<.67f ? port : starboard)*glow*(.11f+.42f*flash);
                float3 trace = float3(u.x-.67f,p.y-.92f,u.y+3.88f);
                trace.x -= trace.x<0.f ? -2.254f : 2.254f;
                float3 nearRay = trace+V*clamp(-dot(trace,V),0.f,6.f);
                float haze = exp2(-11.f*dot(nearRay,nearRay));
                c += haze*(u.x<.67f ? port : starboard)*(.071f+.37f*flash);
                float recess = smoothstep(4.f,11.4f,-u.y);
                c = mix(c,float3(.009f,.097f,.22f),.39f*recess);
            }
        } else
        if (((groups & (1u << rocketGroup)) != 0) && sceneFrame.dojo.w == -9) {
            float t = .130899694f*fmod(sceneFrame.dojo.x,48.f);
            float3 base = float3(in.color), V = normalize(f.eye.xyz-p);
            if (kind==14) base *= 1.6f;
            float3 R = reflect(-V,n);
            float tag = in.uv.y;
            float phase = in.uv.x;
            float3 honey = float3(1,.54f,.14f), blue = float3(.19f,.78f,1);
            float3 L = normalize(float3(-.72f,.69f,.31f));
            float3 H = normalize(L+V);
            float gloss = saturate(dot(H,n));
            float rim = pow(1.f-saturate(dot(n,V)),3.f);
            if (kind == 6) {
                float2 u = p.xz-float2(10,15);
                float r = length(u);
                float grain = stoneGrain(float2(u.x+u.y,u.y-u.x)*float2(27,93));
                float brush = stoneGrain(u*float2(3,112));
                float brass = step(.5f,tag)*(1.f-step(1.5f,tag));
                float light = .34f+.66f*sun;
                float edge = smoothstep(1.96f,3.77f,r);
                float side = abs(u.x-.57f);
                float ao = (1.f-.75f*smoothstep(2.35f,3.42f,-u.y))*(1.f-.78f*smoothstep(3.79f,5.04f,side));
                float beam = saturate(.48f-.16f*u.x-.12f*u.y);
                float wash = smoothstep(.32f,.56f,abs(u.x+.36f*u.y-.36f));
                float key = .71f+.32f*beam+.23f*wash;
                c *= (.82f+.105f*grain+.105f*brush)*mix(float3(.62f,.87f,1.18f),float3(.43f,.54f,.77f),edge)*key;
                c += light*float3(.066f,.051f,.033f)*beam*wash*(1.f-edge);
                c *= ao*(.74f+.26f*sun);
                float warp = .064f*(brush-.5f)+.032f*(grain-.5f);
                float3 ray = float3(-V.x,V.y,-V.z);
                float d = max(.12f,-ray.z-.39f*ray.y);
                float2 hit = p.xy-float2(10.69f,-1.35f)+ray.xy*((p.z-11.19f)/d);
                hit += warp;
                float radial = length(hit*float2(1,1.095f));
                float bar = abs(abs(hit.x)-1.68f-.263f*(hit.y-1.35f));
                float sky = (1.f-smoothstep(3.48f,4.18f,radial))*(.36f+.64f*smoothstep(.034f,.32f,bar));
                float arch = exp2(-5.f*pow(abs(radial-4.38f),2.f));
                float2 roof = u+ray.xz*(3.5f/max(.25f,ray.y));
                float rib = sin(1.78f*roof.y+.17f*cos(roof.x)+warp);
                float caustic = exp2(-10.f*rib*rib);
                float sheen = .38f+.62f*pow(1.f-V.y,2.f);
                c += light*sheen*(ao*(.48f*sky*float3(.23f,.71f,1.f)+.53f*arch*float3(1,.9f,.67f))
                    +(.045f+.045f*edge)*caustic*blue)*(.89f+.22f*grain);
                float travel = (p.z-10.87f)/max(.07f,-ray.z);
                float2 console = p.xy+travel*ray.xy-float2(10.69f,.84f);
                console.x = abs(console.x)-2.922f;
                float reflectedPanel = exp2(-2.f*dot(console,console));
                c += reflectedPanel*light*float3(.01f,.15f,.29f)*(.6f+.8f*brush);
                float glint = .5f+.5f*cos(5.f*ray.x+8.f*ray.z+.21f*brush);
                c *= 1.f+brass*(.86f*glint-.29f);
                c = mix(c,base*float3(1.28f,.83f,.49f)*(.34f+1.38f*glint)*light,brass*.59f);
                c += brass*(.08f+.24f*glint)*honey*light;
                c += blue*(.21f*exp2(-24.f*abs(r-3.096f))+.07f*exp2(-13.f*abs(r-.574f)));
                c += .21f*exp2(-23.f*abs(r-.966f))*blue;
                if (tag > 1.5f) {
                    float scan = .5f+.5f*cos(phase*4.f-3.f*t);
                    c += base*(tag>3.5f ? .28f : .87f+.35f*scan)*light;
                }
            } else if (kind == 13 || tag < -.5f) {
                float metal = saturate((base.r-base.b)*2.1f);
                float enamel = smoothstep(.1f,.7f,base.r);
                float strip = pow(saturate(1.f-abs(R.y+.26f*R.x-.24f)),13.f);
                float spec = pow(gloss,48.f);
                float a = saturate(.43f+.51f*dot(n,L)+.27f*n.y);
                float3 u = p-float3(10.69f,-1.35f,11.19f);
                float r = length(u.xy*float2(1,1.095f));
                float height = smoothstep(-.05f,1.74f,p.y);
                float corner = smoothstep(4.18f,5.65f,abs(u.x));
                float pool = exp2(-9.f*abs(r-4.04f))+.31f*exp2(-8.f*abs(r-5.6f));
                c = base*float3(.52f+.62f*a,.57f+.56f*a,.81f+.34f*a)*(.5f+.5f*a);
                c += (.033f+.097f*enamel+.38f*metal)*strip*mix(blue,honey,metal);
                float wall = .5f+.5f*cos(3.526f*p.z+1.262f);
                float glossBand = pow(saturate(1.f-abs(R.x-.41f*R.y+.15f)),7.f);
                c += (.058f+.27f*enamel)*spec+rim*.054f*blue;
                c *= mix(float3(.31f,.43f,.67f),float3(1.31f,1.12f,.94f),.18f+.67f*height);
                c *= 1.f-.32f*corner*(1.f-wall);
                c += (.024f+.16f*enamel+.24f*metal)*glossBand*mix(blue,honey,metal);
                c += pool*blue*(.26f+.36f*base);
                c += .105f*exp2(-7.f*abs(p.y-.42f))*corner*blue;
                if (kind==13) c *= .54f+.46f*sun;
            } else if (tag>.5f && tag<5.5f) {
                c = base;
                if (tag>3.5f) {
                    float direct = smoothstep(-.11f,.536f,dot(n,L));
                    float band = pow(saturate(1.f-abs(R.x+.7f)),11.f);
                    c *= mix(float3(.29f,.44f,.73f),float3(1.29f,1.12f,.9f),direct);
                    c += .42f*pow(gloss,61.f)+.095f*rim*blue+.082f*band;
                } else if (tag>2.5f) {
                    float wave = stoneGrain(p.xz*float2(3,19)+float2(sin(3*t),cos(4*t)));
                    c *= .58f+.49f*wave;
                    if (phase>.5f) c += honey*.56f*smoothstep(.4f,1.f,cos(phase+14*t));
                } else if (tag>1.5f) {
                    float soft = stoneGrain(p.xy*3.4f+1.8f*p.z);
                    c *= .87f+.15f*soft;
                    c += .13f*pow(gloss,3.f);
                }
                float3 N = normalize(float3(0,.39f,1));
                float3 pane = p+V*((11.19f-p.z-.39f*p.y)/max(.09f,V.z+.39f*V.y));
                float3 reflected = reflect(-V,N);
                float line = reflected.x+.56f*reflected.y+.031f*pane.x;
                float flare = pow(saturate(1.f-abs(line-.43f)),12.f);
                float seam = abs(abs(pane.x-10.69f)-1.68f-.263f*pane.y);
                float foot = 1.f-smoothstep(.09f,.62f,pane.y);
                float fringe = exp2(-15.f*seam);
                float shine = saturate(1.f-abs(line-.116f)*10.f);
                float rail = pane.x-10.69f+.53f*pane.y+reflected.x*3.8f;
                rail += .36f*sign(rail)*smoothstep(1.6f,1.8f,abs(pane.x-10.69f));
                float stripe = abs(fract(rail*.268f+.471f)-.5f);
                float film = .078f*shine+.087f*(1.f-smoothstep(.064f,.08f,stripe))
                    +.091f*(1.f-smoothstep(.005f,.012f,abs(stripe-.099f)));
                float fine = smoothstep(.973f,.998f,cos(18.f*line+.5f));
                c = c*float3(.95f,.99f,1)+float3(.008f,.028f,.067f);
                c *= 1.f-.24f*foot-.23f*fringe;
                c += (.21f*flare+.026f*fine+film)*float3(.64f,.9f,1.f)*(tag>3.5f ? .52f : 1.f);
                c += blue*(.13f*fringe+.064f*foot);
                if (tag<3.5f) c *= float3(.72f,.92f,1.12f)+.26f*smoothstep(.42f,.87f,base.r);
            } else {
                c = base;
                if (tag>8.5f) {
                    float sweep = pow(saturate(1.f-abs(.73f*R.x+R.y-.55f)),13.f);
                    c += .11f*sweep*blue;
                } else if (tag>7.5f) c *= 1.f+1.8f*smoothstep(.65f,1.f,cos(17*t-phase));
                else if (tag>6.5f) c *= 1.5f;
                else if (tag>5.5f) c *= .86f+.59f*smoothstep(.49f,1.f,cos(14*t-phase));
            }
        } else
        if (((groups & (1u << orbitGroup)) != 0) && sceneFrame.dojo.w == -8) {
            float3 base = float3(in.color);
            float3 V = normalize(f.eye.xyz-p);
            float q = .130899694f*fmod(sceneFrame.dojo.x,48.f);
            float tilt = orbitBeat(q);
            float3 day = orbitBody(-1.f,tilt)-p;
            float3 night = orbitBody(1.f,tilt)-p;
            float3 amber = float3(1.f,.39f,.058f), ice = float3(.09f,.57f,1.f);
            float nv = saturate(dot(n,V));
            float rim = pow(1.f-nv,3.f);
            float tag = in.uv.y;
            if (kind == 6) {
                float2 u = p.xz-float2(10,15);
                float2 cut = float2(1.4f*u.x+u.y,3.8f*u.y-2.4f*u.x);
                float drift = stoneGrain(cut*.69f);
                float vein = stoneGrain(cut*2.3f+1.45f*drift);
                float dust = stoneGrain(u*112.f);
                float calcite = 1.f-smoothstep(.01f,.045f,abs(.68f*drift+.32f*vein+.039f*dust-.50f));
                float pyrite = smoothstep(.829f,.94f,dust)*smoothstep(.52f,.71f,vein);
                float inlay = step(.5f,tag);
                float light = .37f+.63f*sun;
                c = max(float3(.0f),c-float3(.027f,.019f,.009f)*(1.f-inlay));
                c *= (1.f-.34f*(1.f-smoothstep(.13f,.57f,sun)))*float3(.87f,.92f,1.18f);
                c *= mix(.63f+.26f*drift+.23f*vein+.17f*dust+.15f*calcite,1.06f,inlay);
                c += (1.f-inlay)*(.14f*pyrite*float3(1,.7f,.22f)+.016f*calcite*float3(.55f,.68f,1))*light;
                if (tag > 1.5f || tag < 0.f) {
                    float trace = smoothstep(.71f,1.f,cos(12*q-in.uv.x));
                    float3 glow = tag < 0.f ? .37f*tag*tag*ice : base;
                    c += glow*(.14f+1.25f*trace)*light;
                }
                float3 ray = float3(-V.x,V.y,-V.z);
                float3 ds = day-ray*dot(ray,day);
                float3 dm = night-ray*dot(ray,night);
                float blur = .83f+.58f*vein;
                float3 glint = amber*exp2(-1.7f*dot(ds,ds)*blur)+ice*exp2(-1.7f*dot(dm,dm)*blur);
                float2 dome = u+ray.xz*(3.4f/max(.25f,ray.y));
                float streak = abs(sin(1.35f*dome.x+.43f*dome.y+.054f*(vein-.5f)));
                float lantern = exp2(-19.f*streak*streak);
                float sheen = .11f*lantern*pow(1.f-.77f*nv,2.f)*(.4f+.6f*drift);
                c += sheen*float3(.57f,.69f,1.f)*light;
                float flash = smoothstep(.7f,1.f,cos(2.7f*dome.x+1.8f*dome.y));
                c *= 1.f+inlay*(.26f*flash-.13f);
                float shine = pow(saturate(dot(ray,normalize(float3(.36f,.68f,-.65f)))),26.f);
                c += light*(.32f*glint+(.046f+.16f*inlay)*shine*float3(.68f,.76f,1))*(.73f+.42f*dust);
            } else if (kind == 13) {
                float3 L = normalize(float3(-.48f,.69f,.54f));
                float spec = saturate(dot(n,normalize(V+L)));
                float metal = saturate(2.5f*(base.r-base.b));
                float3 R = reflect(-V,n);
                float band = pow(saturate(1.f-abs(R.y+.16f*R.x-.24f)),12.f);
                float streak = pow(saturate(1.f-abs(R.x+.37f*R.z)),15.f);
                float polish = .5f+.5f*sin(8.f*R.x+7.f*R.y-2.3f*R.z);
                c = .28f*c+base*(.31f+.53f*saturate(dot(n,L)));
                c *= mix(1.f,.68f+.39f*polish,metal);
                c += (.047f+.69f*metal)*band*float3(1,.69f,.31f);
                c += (.031f+.23f*metal)*streak*float3(1,.83f,.59f);
                c += (.38f+.41f*metal)*pow(spec,64.f)*float3(1,.88f,.69f);
                c += rim*mix(float3(.12f,.32f,.48f),float3(.4f,.19f,.076f),metal);
                c += .16f*(amber*saturate(dot(n,day))/(.33f+dot(day,day))+
                           ice*saturate(dot(n,night))/(.33f+dot(night,night)));
                float3 haze = float3(.021f,.024f,.105f);
                c = mix(c,haze,.63f*smoothstep(4.4f,10.f,length(p.xz-float2(10,15)))+
                                 .24f*smoothstep(.81f,2.76f,-p.y));
            } else {
                c = base;
                if (tag < -.95f) {
                    float2 sky = float2(p.x+.57f*p.z,p.y-.35f*p.x-.27f*p.z);
                    float haze = stoneGrain(sky*.51f);
                    float plume = stoneGrain(sky*float2(.51f,1.4f)+1.85f*haze);
                    float cloud = stoneGrain(sky*3.9f+2.f*plume);
                    c *= .21f+.48f*haze+.39f*plume+.16f*cloud;
                    c += float3(.085f,.061f,.19f)*smoothstep(.6f,.96f,.41f*haze+.42f*plume+.17f*cloud);
                    float glow = saturate(-1.f-tag);
                    c += ice*glow*glow*(.19f+.59f*smoothstep(.64f,1.f,cos(14*q-in.uv.x)));
                } else if (tag > 2.5f) {
                    float flash = smoothstep(.64f,1.f,cos(14*q-in.uv.x));
                    c *= .63f+1.42f*flash;
                } else if (tag > .5f) {
                    float spec = saturate(dot(n,normalize(V+float3(-.48f,.69f,.54f))));
                    c *= .77f+.26f*nv+.11f*sin(12*q);
                    c += .56f*pow(spec,29.f)+.48f*rim*(tag < 1.5f ? amber : ice);
                } else {
                    float3 R = reflect(-V,n);
                    float caustic = saturate(1.f-abs(R.x+.46f*R.y-.13f));
                    c += pow(caustic,22.f)*float3(.25f,.39f,.45f);
                }
            }
            float2 along = float2(dot(V,day),dot(V,night));
            float3 a0 = day-V*along.x, a1 = night-V*along.y;
            float2 halo = smoothstep(.03f,.64f,along)*exp2(-4.8f*float2(dot(a0,a0),dot(a1,a1)));
            c += .6f*halo.x*amber+.43f*halo.y*ice;
        } else if (((groups & (1u << canopyGroup)) != 0) && sceneFrame.dojo.w == -7) {
            float3 base = float3(in.color);
            if (kind == 14) c = base;
            if (kind == 13) {
                float3 V = normalize(f.eye.xyz-p);
                float3 H = normalize(V+normalize(float3(-.44f,.73f,.52f)));
                float warm = saturate((base.r-base.b)*2.7f);
                float gloss = pow(saturate(dot(n,H)),42.f);
                float rim = pow(1.f-saturate(dot(n,V)),3.f);
                c = .64f*c+base*(.28f+.42f*saturate(dot(n,float3(-.4f,.64f,.62f))));
                c += (.045f+.48f*warm)*gloss*float3(1,.82f,.49f);
                c += float3(.09f,.18f,.24f)*rim*saturate(n.y+.52f);
            }
            if (kind == 6) {
                float2 uv = p.xz-float2(10,15);
                float2 wood = float2(.96f*uv.x-.28f*uv.y,.28f*uv.x+.96f*uv.y);
                float drift = stoneGrain(wood*float2(1.5f,5.f));
                float fibre = stoneGrain(wood*float2(4.f,108.f)+2.f*drift);
                float leaf = stoneGrain(uv*4.4f+drift*.68f);
                float edge = smoothstep(1.17f,3.39f,length(uv));
                float sky = smoothstep(.36f,.68f,.57f*leaf+.51f*stoneGrain(uv*1.53f));
                c *= .93f+.10f*fibre+.04f*drift;
                c *= 1.f-edge*(1.f-sky)*float3(.55f,.4f,.16f);
                float3 V = normalize(f.eye.xyz-p);
                float gloss = pow(saturate(dot(V,normalize(float3(-.38f,.6f,.72f)))),26.f);
                c += (.027f+.034f*fibre)*gloss*float3(1,.83f,.59f)*sun;
            }
        } else if (((groups & (1u << balanceGroup)) != 0) && sceneFrame.dojo.w == -6) {
            float3 base = float3(in.color);
            float3 V = normalize(f.eye.xyz-p);
            if (kind == 14) c = base;
            if (kind == 13) {
                float3 K = normalize(float3(-.48f,.63f,.61f));
                float gloss = pow(saturate(dot(n,normalize(V+K))), 43.f);
                float metal = saturate((base.g-base.b)*3.f);
                c = .46f*c + base*(.46f+.51f*saturate(dot(n,K)));
                c += (.058f+.39f*metal)*gloss*float3(1,.78f,.48f);
            }
            if (kind == 6) {
                float2 u = p.xz-float2(10,15);
                float2 fiber = u*float2(1.68f,49.f);
                fiber.y += 1.6f*stoneGrain(u*float2(1.13f,7.f));
                float grain = stoneGrain(fiber);
                float2 L = (float2(6.55f,5.45f)+u*sign(V.xz))/max(abs(V.xz),float2(.001f));
                float side = smoothstep(-.8f,.8f,L.y-L.x);
                float h = V.y*min(L.x,L.y)+.42f*(grain-.5f);
                float x = u.x-V.x*L.y+.3125f;
                float2 ray = float2(x,h-1.96f);
                float silk = (1.f-side)*(1.f-smoothstep(1.27f,2.61f,length(ray)));
                float door = mix(abs(x)-4.55f, u.y-V.z*L.x+3.29f,side);
                float paper = smoothstep(.68f,1.43f,abs(door))*(1.f-smoothstep(1.64f,2.12f,abs(door)));
                float gap = 1.f-smoothstep(.54f,1.47f,abs(door));
                float3 light = float3(1,.60f,.24f)*(silk+.81f*paper)+float3(.39f,.68f,.62f)*gap;
                float gloss = (1.f-smoothstep(2.72f,5.36f,h))*saturate(V.z*5.f);
                c *= float3(.965f,.941f,.993f)*(.887f+.165f*grain+.049f*stoneGrain(p.xz*126.f));
                c += light*gloss*(.065f+.119f*grain)*(.42f+.58f*sun);
            }
        } else if (((groups & (1u << onsenGroup)) != 0) && sceneFrame.dojo.w == -5) {
            if (kind == 14) c = float3(in.color);
            else {
                float3 V = normalize(f.eye.xyz-p);
                float polish = in.uv.y;
                float2 q = p.xz+p.y*float2(.46f,1.f);
                float grain = stoneGrain(q*91.f);
                float spec = saturate(dot(n,normalize(V+normalize(float3(-.42f,.65f,-.63f)))));
                if (kind == 13) c = .68f*c + float3(in.color)*(.32f+.12f*n.y);
                float2 cut = float2(q.x*2.64f+q.y*3.84f,q.y*1.42f-q.x);
                float seam = stoneGrain(cut + .36f*stoneGrain(cut*3.f))+.12f*grain;
                float salt = 1.f-smoothstep(.01f,.06f,abs(seam-.56f));
                c *= .797f + grain*.152f + .20f*seam + .064f*salt;
                c += float3(1,.72f,.41f)*(.033f+.46f*polish)*pow(spec,29.f+42.f*polish);
            }
            float2 h = p.xz-float2(10,15);
            if (kind != 6 && dot(h,h)>12.f && p.y<2.21f && p.y>-.14f) {
                float t = sceneFrame.dojo.x;
                float s = h.x-.61f*h.y;
                float eddy = stoneGrain(float2(2.1f*s+.35f*t,4.1f*p.y-.78f*t));
                float fume = stoneGrain(float2(.86f*s-.23f*t,4.f*p.y-.12f*t)+eddy*.77f);
                float y = (p.y-.22f-.083f*sin(s*2.45f+.84f*t)-.066f*fume)/(.073f+.20f*fume);
                float haze = exp2(-y*y)*smoothstep(12.f,21.f,dot(h,h));
                c = mix(c,float3(.96f,.79f,.65f),haze*(.026f+.23f*fume*fume));
                float u = abs(h.x-.295f)-2.825f+.37f*(eddy-.5f)*p.y;
                float3 jet = float3(u*2.48f,(p.y-.76f)*1.48f,(h.y+4.1f)*.78f);
                float plume = exp2(-dot(jet,jet))*(.22f+.12f*sin(2.1f*t+(h.x<0 ? .48f : 2.76f)-2.f*p.y));
                c += float3(1,.81f,.55f)*plume*(.15f+fume);
                if (kind == 13) c += float3(1,.41f,.074f)*in.uv.x*(.91f+.09f*sin(1.6f*t+s));
            }
        } else if (((groups & (1u << cavernGroup)) != 0) && sceneFrame.dojo.w == -4) {
            float t = 1.32f * sceneFrame.dojo.x;
            if (kind == 14) c = float3(in.color) * 1.37f;
            else c += float3(.22f,.90f,1.f)*dot(in.uv,float2(cos(t)-1.f,sin(t)));
        } else if (((groups & (1u << strandGroup)) != 0) && sceneFrame.dojo.w == -3) {
            if (kind == 6) c *= .95f + .10f*stoneGrain(p.xz*119.f);
            if (kind == 14) c = float3(in.color);
        } else if (((groups & (1u << turbineGroup)) != 0) && sceneFrame.dojo.w == -2) {
            float3 base = float3(in.color);
            if (kind == 14) c = base*1.43f+float3(.028f,.032f,.039f);
            if (kind == 13) {
                float3 V = normalize(f.eye.xyz-p);
                float3 H = normalize(V+normalize(float3(-.55f,.74f,.62f)));
                float spec = pow(saturate(dot(n,H)),48.f);
                float copper = saturate((base.r-base.b)*2.3f);
                float key = saturate(dot(n,float3(-.64f,.54f,.54f)));
                float edge = pow(1.f-saturate(dot(n,V)),3.f);
                c = .66f*c+base*(.22f+.51f*key);
                c += (.084f+.64f*copper)*spec*float3(1,.76f,.45f);
                c += float3(.083f,.166f,.192f)*edge*saturate(n.y+.5f);
            }
            if (kind == 6) {
                float grain = stoneGrain(p.xz*81.f);
                c *= .942f+.105f*grain;
                float3 V = normalize(f.eye.xyz-p);
                float sheen = pow(saturate(dot(V,normalize(float3(-.39f,.59f,.71f)))),30.f);
                c += (.034f+.074f*grain)*sheen*float3(1,.84f,.6f)*sun;
            }
        } else if (((groups & (1u << dojoGroup)) != 0) && sceneFrame.dojo.w == -1) {
            if(kind==14) c=float3(in.color)*1.37f+float3(.09f,.049f,.018f);
            if(kind==6) {
                float2 grain=p.xz*float2(1.75f,35.f);
                grain.y+=stoneGrain(p.xz*2.7f);
                float varnish=pow(saturate(dot(normalize(f.eye.xyz-p),reflect(normalize(float3(-4,-6,5)),n))),22.f);
                c*=.92f+.14f*stoneGrain(grain);
                c+=float3(1,.86,.59)*(.145f*varnish+.012f)*sun;
            }
        } else c=stoneLight(c,float3(in.color),p,n,f.eye.xyz,kind,sun);
    }
    if(f.direction.w>0 && (kind==10 || creature)){
        c=meadow::pressureWave(c,p,f);
    }
    if (actor == 450 && d.action.w == -233.f) {
      float value = dot(c, float3(.3, .6, .1));
      float3 enamel =
          mix(float3(.65, .83, .91), float3(2.3, .12, .06), d.motion.w);
      c = mix(c, value * enamel, .87);
    }
    if(creature && (f.source.w==0 || f.source.w>28))c=mix(c,float3(1,.84,.58),d.motion.w*.68);
    if(f.source.w>0 && f.source.w<15)c=meadow::impactLight(c,p,n,f);
    else if(f.source.w>100)c=takeLight(c,p,n,f);
    if (actor == 401 && sceneFrame.dojo.w == -3 && d.action.z < -.5f) {
      float above = p.y - sceneFrame.sea.y;
      if (above < 0.f)
        discard_fragment();
      c = mix(c, float3(.76f, .99f, 1.f),
              .84f * (1.f - smoothstep(0.f, .009f, above)));
    }
    if(truck){
        float closed=1-f.tracks[1].y;
        if(d.flags.x==24 || d.flags.x==25){
            c*=mix(float3(1),float3(.46,.58,.72),closed);
        }else if(d.flags.x!=23){
            float lamp=saturate(1-length(p-float3(1.61,2.18,-.49))*.28);
            float spill=smoothstep(2.3f,4.58f,p.x);
            float3 dim=float3(.63,.51,.67)*(1-.63*spill);
            c=mix(c,c*dim+float3(.23,.089,.016)*lamp*lamp,closed);
        }
    }
    if (effect == -27 && d.action.z == 1 && kind == 0 && !actor &&
        abs(p.y - waterfallBase(p.xz, sceneFrame.falls)) < .24f &&
        in.color.b > in.color.r && in.color.g > in.color.r &&
        all(abs(p.xz - f.player.xy) < float2(4.f))) {
      float h = surfHeight(p.xz, f);
      float shade =
          (1.f - smoothstep(.23f, .81f, distance(p.xz, f.fronts[1].xy))) *
          f.fronts[1].z;
      c *= 1.f - .42f * shade;
      c += float3(.38f, .72f, .91f) * h * 3.5f;
      c += float3(.43f, .49f, .46f) * smoothstep(.053f, .104f, h);
    }
    for (int i = 0; i < 2; ++i)
      if (!scenery && sceneFrame.falls[i].y > 0)
        c = waterfallLight(c, p, n, sceneFrame.falls[i], sceneFrame.falls[2],
                           actor != 0, sun);
    if (effect == -28)
      c = diveLight(c, p, n, f.eye.xyz, f.player.xy, f.fronts[1], sun,
                    actor != 0);
    else if (effect == -30)
      c = calderaLight(c, p, n, f.eye.xyz, f.direction, f.fronts[0],
                       f.fronts[1], f.fronts[2], actor != 0);
    else if (effect == -29)
      c = awakeningLight(c, p, n, f.eye.xyz, f.direction, f.fronts[0],
                         f.fronts[1], f.fronts[2], d.action, actor != 0);
    else if (!scenery && f.eye.w == .75f)
      c = skywayLight(c, float3(in.color), p, n, sun, kind, f);
    else c=meadow::farAir(c,p,f);
    if (cuts && d.expression.z != 0.f) c=roadDeckLight(c,p,in.clip.xy,f.eye.xyz,f.player.xy,d.expression.zw);
    if (sceneFrame.sea.z + sceneFrame.sea.w > 0.f &&
        !(creature && d.expression.w > 0.f))
      c = rareHush(c,
                   float3(10, 0, 15) + (p - float3(10, 0, 15)) *
                                           (actor ? 1.f : sceneFrame.sea.x),
                   float3(sceneFrame.bather.xy, 0), sceneFrame.sea.z,
                   sceneFrame.sea.w);
    if (((groups & (1u << strandGroup)) != 0) && sceneFrame.dojo.w == -3 && !actor &&
        sceneFrame.tide.w > 0.f)
      c = rareCast(
          c, float3(10, 0, 15) + (p - float3(10, 0, 15)) * sceneFrame.sea.x, n,
          float3(sceneFrame.bather.xy, 2.6f), sceneFrame.tide.w,
          sceneFrame.dojo.x, f.eye.xyz);
    c=meadow::grade(c);
    c=dojoAttenuate(c,p,n,sceneFrame.dojo);
    if (!actor && d.action.z != 1 && d.pose.w == 2)
      c = leafPaint(raw, c, n, sun, kind == 2 || kind == 5);
    if (!actor && d.action.z != 1 &&
        (d.pose.w == 3 || (d.pose.w == 2 && kind == 5 && raw.b > .25f * raw.r)))
      c = rockPaint(p, n, sun);
    if (!actor && kind == 0 &&
        (d.action.z != 1 ? d.pose.w == 1 : d.pose.w == 4) &&
        looseRock(float3(in.color)))
      c = rockShade(c, p, n, sun);
    if (kind == 8 && actor && d.action.w >= -1.f && d.action.w < 0.f) {
      float t = 1.f + d.action.w;
      float2 offset = in.world.xz - d.pose.xy;
      float height = (in.world.y - d.motion.x - .012f) / d.motion.y;
      float belt = .35f + .034f * sin(dot(offset, float2(22, 14)));
      float edge = abs(height - belt) - .76f * t;
      float gleam = (1.f - smoothstep(0.f, .085f, abs(edge))) * (1.f - t);
      c = mix(c, float3(.66f, 1.f, .88f), .54f * gleam);
    }
    Shaded o;
    o.color = half4(half3(c), creature && d.action.z != -29.f ? 1.h : 0.h);
    if(cuts)o.mask=coverage;
    return o;
}
static half4 inkPaint(InkOut in) {
  if (in.brush.z > 117.f && in.brush.z < 121.f) {
    float2 q = in.brush.xy;
    float a = float(in.color.a);
    float3 e = float3(0);
    if (in.brush.z < 118.5f) {
      float u = .5f + .5f * q.y, x = q.x / mix(.22f, 1.f, u);
      e = rareFilm(.12f - .42f * x + in.brush.w) *
          rareFilm(.12f - .42f * x + in.brush.w) * exp2(-3.2f * x * x) *
          (1.f - smoothstep(.75f, 1.f, abs(q.x))) * smoothstep(0.f, .10f, u) *
          pow(1.f - u, 1.4f);
    } else if (in.brush.z < 119.5f) {
      float2 s = abs(q);
      float r = length(q), v = pow(s.x + 1e-4f, .40f) + pow(s.y + 1e-4f, .40f);
      float3 tip = rareFilm(fract(in.brush.w) + r * .8f);
      e = (mix(float3(1.f), tip, smoothstep(.05f, .55f, r)) * 1.7f *
               smoothstep(1.02f, .80f, v) +
           tip * .55f * exp2(-7.f * r * r)) *
          (1.f - smoothstep(.7f, 1.f, r));
    } else {
      float r = length(q), x = (r - .90f) / .045f;
      e = rareFilm(.02f - .40f * x) * exp2(-1.6f * x * x) *
              (1.f - smoothstep(.97f, 1.f, r)) +
          float3(.55f, .65f, 1.f) * .03f * (1.f - smoothstep(0.f, .9f, r));
    }
    return half4(half3(e * a), 0);
  }
    if(in.brush.z!=14.f && in.brush.z!=15.f && in.brush.z!=17.f)return meadow::inkPaint(in);
    float3 hue=float3(in.color.rgb);
    if(in.brush.z==15.f) {
        float mote=float(in.color.a)*exp2(-5.f*dot(in.brush.xy,in.brush.xy));
        return half4(half3(hue*mote),half(.35f*mote));
    }
    float power=float(in.color.a);
    if(in.brush.z==17.f) {
        float2 p=in.brush.xy;
        float r=dot(p,p), rim=1.f-smoothstep(.5f,1.f,r);
        float cross_=in.brush.w>0 ? 0 : exp2(-90.f*abs(p.y))*exp2(-4.f*abs(p.x))+exp2(-90.f*abs(p.x))*exp2(-6.f*abs(p.y));
        float3 e=float3(1,.98f,.9f)*exp2(-60.f*r)+hue*(.75f*exp2(-9.f*r)+cross_);
        return half4(half3(e*(power*rim)),0);
    }
    float3 sky=calderaSky(normalize(float3(in.brush.xy,hue.x)),in.brush.w,
                          saturate(hue.y),saturate(-hue.y),hue.z);
    return half4(half3(meadow::grade(sky)*float(in.color.a)),in.color.a);
}
struct InkPaint {
    half4 color [[color(0), index(0)]];
    half4 cover [[color(0), index(1)]];
};
fragment InkPaint inkFragment(InkOut in [[stage_in]]) {
    half4 c=inkPaint(in);
    half hidden=saturate(max(c.a,max3(c.r,c.g,c.b)*1.2h));
    return {half4(c.rgb,.5h*hidden),half4(c.aaa,hidden)};
}
fragment void inkDepth(InkOut in [[stage_in]]) {
    half4 c=inkPaint(in);
    if(max(c.a,max3(c.r,c.g,c.b))<.12h) discard_fragment();
}
