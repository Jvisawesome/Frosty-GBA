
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
constant float3 key = float3(.38630f, .81552f, -.42922f);
constant float3 sunTint = float3(1.46f, 1.19f, .82f);
constant float3 skyTint = float3(.27f, .39f, .64f);
constant float3 bounceTint = float3(.34f, .23f, .12f);
constant float3 dialTint = float3(.86f, .56f, .29f);
constant float3 woodKey = float3(.740f, .620f, .260f);
constant float3 flagShade = float3(2.148f,1.205f,.742f), dialShade = float3(1.593f,1.205f,.844f);
constant float3 floorSun = float3(.774f,.857f,1.f);
constant float3 turbineAir = float3(.17f, .47f, .86f);
constant float3 currentRest = float3(.05f, .52f, .56f), currentPeak = float3(.62f, 1.10f, .92f);
constant float3 boltGlow = float3(1.30f, .84f, .20f);
constant float3 zenith = float3(.10f, .36f, .82f), horizon = float3(.50f, .76f, .93f);
constant float2 hub = float2(12.91f, 2.016f);
enum Finish { plain, masonry, paving, voussoir, metalwork, wire, rotorA, rotorB, canopy };
static inline float grainAt(float2 xy) {
    float2 cell = floor(xy), f = xy-cell;
    float4 x = cell.x+float4(0,1,0,1), y = cell.y+float4(0,0,1,1);
    float4 h = fract(x*.03773f+y*.1171f);
    h = fract((h*17.334f+2.121f)*h*(h+17.61f));
    f = f*f*(3.f-2.f*f);
    float2 row = mix(h.xz,h.yw,f.x);
    return mix(row.x,row.y,f.y);
}
static inline float cloudAt(float2 p) { return .56f*grainAt(p)+.29f*grainAt(p*2.13f+3.1f)+.15f*grainAt(p*4.7f+7.7f); }
static inline float3 lot(float2 cell) {
    uint3 u = uint3(uint2(int2(cell)+65536),77u)*1664525u+1013904223u;
    u.x += u.y*u.z; u.y += u.z*u.x; u.z += u.x*u.y;
    u ^= u>>16;
    u.x += u.y*u.z; u.y += u.z*u.x; u.z += u.x*u.y;
    return float3(u&0xffffffu)/16777216.f;
}
static inline float inside(float d, float soft) { return 1.f-smoothstep(-soft,soft,d); }
static inline float segment(float2 p, float2 a, float2 b) {
    float2 v = b-a;
    return length(p-a-v*saturate(dot(p-a,v)/dot(v,v)));
}
static inline float sunOn(float3 p, float3 n, constant float4x4 &view, depth2d<float> depth, bool wide) {
    constexpr sampler cmp(coord::normalized, filter::linear, compare_func::less_equal, address::clamp_to_edge);
    float3 q = (view*float4(p+n*.026f+float3(0,.012f,0),1)).xyz;
    float2 st = q.xy*float2(.5f,-.5f)+.5f;
    if (any(st < 0.f) || any(st > 1.f)) return 1.f;
    float2 o = float2(.00086f,.00036f);
    float s = depth.sample_compare(cmp,st,q.z-.0005f)
            + depth.sample_compare(cmp,st+o,q.z-.0005f)
            + depth.sample_compare(cmp,st-o,q.z-.0005f)
            + depth.sample_compare(cmp,st+float2(-o.y,o.x),q.z-.0005f)
            + depth.sample_compare(cmp,st-float2(-o.y,o.x),q.z-.0005f);
    if (!wide) return s*.2f;
    for (int i = 0; i < 6; ++i) {
        float a = 1.0472f*float(i)+.3f;
        s += depth.sample_compare(cmp,st+.0019f*float2(cos(a),sin(a)),q.z-.0006f);
    }
    return s/11.f;
}
static inline float3 courtSky(float3 R, float blur) {
    float3 sky = mix(horizon,zenith,smoothstep(.05f,.75f,R.y));
    float turn = atan2(R.x,-R.z)*2.2f;
    float pier = smoothstep(.55f-blur,.80f+blur,abs(cos(turn)));
    float3 wall = mix(float3(.30f,.58f,.76f),float3(.74f,.52f,.32f),pier);
    float3 c = mix(wall,sky,smoothstep(.34f-blur,.44f+blur,R.y));
    c = mix(float3(.50f,.37f,.22f),c,smoothstep(-.10f-blur,.05f+blur,R.y));
    return c+float3(.85f,.55f,.25f)*pow(saturate(dot(R,key)),5.f);
}
static inline float pulse(float t, float arrival) {
    return smoothstep(.72f,1.f,cos(1.57079633f*fmod(t,4.f)-6.2831853f*arrival));
}
static inline float spin(float t, float wind) {
    float q = .78539816f*fmod(t,8.f);
    return (wind == 1.f ? 1.f : -1.f)*(q+.075f*sin(2.f*q));
}
static float plaqueShape(float2 p, constant marks::Sheet *artwork) {
    if (!artwork || artwork->vertices[0].z == 0.f) {
        float2 q = abs(p);
        return min(q.x+.25f*q.y-.14f, q.y+.32f*q.x-.12f);
    }
    constant float4 *v = artwork->vertices;
    int count = min(int(v[0].z),8);
    float d = dot(p-v[0].xy,p-v[0].xy), s = 1.f;
    for (int i = 0, j = count-1; i < count; j = i, ++i) {
        float2 e = v[j].xy-v[i].xy, w = p-v[i].xy, b = w-e*saturate(dot(w,e)/dot(e,e));
        d = min(d,dot(b,b));
        bool3 c = bool3(p.y >= v[i].y,p.y < v[j].y,e.x*w.y > e.y*w.x);
        if (all(c) || !any(c)) s = -s;
    }
    return s*sqrt(d);
}
struct Paint { float3 c; float metal, glow, gloss, worn; float2 slope; };
constant float4 plots[5] = {float4(-.95f,5.12f,1.05f,.56f),float4(2.25f,5.f,.72f,.46f),float4(-4.65f,2.3f,.62f,.95f),
                            float4(4.75f,3.3f,.62f,.8f),float4(-3.6f,6.3f,.8f,.5f)};
static float3 dressed(float3 c, float2 q, float2 id, float foot, float3 h) {
    float close = 1.f-smoothstep(.004f,.016f,foot);
    float grain = grainAt(q*27.f)*.55f+grainAt(q*61.f+5.f)*.45f;
    c *= 1.f+.17f*(grain-.5f)*close;
    float2 g = q*15.f, cell = floor(g);
    float3 k = lot(cell+float2(311.f,17.f));
    float2 d = g-cell-(.25f+.5f*k.xy);
    float dot_ = 1.f-smoothstep(.10f,.10f+.05f+foot*15.f,length(d*float2(1.f,1.f+k.y))-.09f*k.x);
    c *= 1.f+dot_*close*step(.70f,k.z)*(k.z > .86f ? -.20f : .22f);
    if (h.z > .58f) {
        float turn = h.x*6.2832f;
        float2 along = float2(cos(turn),sin(turn));
        float u = dot(q,along), v = dot(q,float2(-along.y,along.x))+h.y*3.f;
        float line = abs(fract(v*.42f+.16f*cloudAt(q*1.9f+id)+.05f*grainAt(q*9.f))-.5f)/.42f;
        float keep = smoothstep(.45f,.6f,grainAt(float2(u*.9f,h.y*37.f)));
        c *= 1.f-.34f*keep*close*(1.f-smoothstep(.0015f,.004f+foot,line));
    }
    return c;
}
static Paint pavingAt(float2 q, float foot, float t, constant marks::Sheet *artwork) {
    Paint k;
    float r = length(q), a = atan2(q.y,q.x), soft = max(foot,.0016f);
    float broad = cloudAt(q*.55f+9.f), fine = cloudAt(q*3.1f+2.f);
    k.metal = 0.f; k.glow = 0.f; k.gloss = .5f; k.worn = 0.f; k.slope = float2(0.f);
    float edge, joint = .0055f;
    float3 brass = float3(.62f,.345f,.085f);
    if (r > 3.64f) {
        float row = floor(q.y/1.32f), x = q.x/1.86f+.37f*row+.13f*sin(row*2.3f), col = floor(x);
        float2 id = float2(col,row), l = float2((x-col-.5f)*1.86f,(q.y/1.32f-row-.5f)*1.32f);
        float3 h = lot(id), h2 = lot(id+float2(57.f,113.f));
        float2 v = .075f-(float2(.93f,.66f)-abs(l)), m0 = max(v,0.f);
        edge = .075f-(length(m0)+min(max(v.x,v.y),0.f));
        float2 lip = (dot(m0,m0) > 1e-8f ? normalize(m0) : (v.x > v.y ? float2(1,0) : float2(0,1)))*sign(l);
        edge += .016f*(grainAt(q*6.1f+id)-.5f)+.007f*(grainAt(q*23.f)-.5f);
        edge -= .060f*smoothstep(.62f,.80f,grainAt(q*4.3f+id*5.7f))*(1.f-smoothstep(.035f,.055f,edge));
        if (h2.z > .74f) {
            float turn = h2.x*3.1416f;
            float2 way = float2(cos(turn),sin(turn));
            float cut = dot(l,way)+.16f*(h2.y-.5f)+.11f*(grainAt(q*2.7f+id)-.5f)+.03f*(grainAt(q*11.f)-.5f);
            float off = abs(cut)+.004f;
            if (off < edge) { edge = off; lip = -way*sign(cut); }
        }
        float soil = 9.f;
        for (int i = 0; i < 5; ++i) {
            float2 d = (q-plots[i].xy)/plots[i].zw;
            float len = length(d);
            if (len < 1.7f) {
                float gap = (len-.98f)*min(plots[i].z,plots[i].w)+.20f*(grainAt(q*3.3f+7.f)-.5f)+.05f*(grainAt(q*13.f)-.5f);
                if (gap < soil) { soil = gap; if (gap < edge) { edge = gap; lip = -normalize(d/plots[i].zw); } }
            }
        }
        float3 cream = float3(.640f,.525f,.365f), clayey = float3(.600f,.385f,.265f), cool = float3(.590f,.530f,.340f);
        k.c = h.x < .58f ? cream : (h.x < .82f ? clayey : cool);
        k.c = mix(k.c,cream,.35f)*(.90f+.20f*h.y);
        k.c *= 1.f+.16f*(cloudAt(q*1.1f+id*3.1f)-.5f);
        k.c = dressed(k.c,q,id,foot,h*float3(1,1,.7f));
        float close = 1.f-smoothstep(.006f,.020f,foot);
        float2 fine2 = float2x2(.8f,.6f,-.6f,.8f)*q;
        float g0 = grainAt(q*47.f)+.6f*grainAt(fine2*103.f), g1 = grainAt(q*47.f+float2(.4f,0))+.6f*grainAt(fine2*103.f+float2(.4f,0)), g2 = grainAt(q*47.f+float2(0,.4f))+.6f*grainAt(fine2*103.f+float2(0,.4f));
        k.slope = (h2.xy-.5f)*.13f+lip*.62f*(1.f-smoothstep(.006f,.052f,edge))*(1.f-smoothstep(.012f,.035f,foot))
                + float2(g0-g1,g0-g2)*.26f*close;
        joint = .009f;
        k.gloss = .25f;
        if (soil < 0.f) {
            float3 loam = mix(float3(.090f,.105f,.030f),float3(.190f,.235f,.060f),cloudAt(q*7.f));
            k.c = loam*mix(.55f,1.f,smoothstep(0.f,.09f,-soil));
            k.slope = float2(g0-g1,g0-g2)*.9f*close;
            k.gloss = 0.f;
            edge = 1.f;
        }
        float rail = 9.f;
        if (q.y < -1.9f) {
            float2 m = float2(abs(q.x),q.y);
            float d = min(segment(m,float2(.879f,-6.f),float2(.879f,-3.95f)),segment(m,float2(.879f,-3.95f),float2(.70f,-3.40f)));
            d = min(d,min(segment(m,float2(3.85f,-6.f),float2(3.85f,-3.9f)),segment(m,float2(3.85f,-3.9f),float2(2.50f,-2.55f))));
            rail = d;
        } else if (q.y > 1.9f) {
            float2 m = float2(abs(q.x),q.y);
            rail = min(segment(m,float2(2.98f,7.6f),float2(2.98f,4.6f)),segment(m,float2(2.98f,4.6f),float2(2.20f,2.78f)));
        }
        if (rail < .2f) {
            float d = rail, on = inside(d-.088f,soft);
            k.c = mix(k.c,float3(.045f,.130f,.150f),on);
            k.slope *= 1.f-on;
            k.metal = inside(abs(d-.075f)-.013f,soft);
            k.glow = inside(d-.022f,soft)*(.45f+pulse(t,.18f+.50f-.075f*abs(q.y)));
            edge = mix(edge,1.f,on);
        }
    } else if (r > 2.68f) {
        const float count = 32.f;
        float u = (a/6.2831853f)*count, id = floor(u), s = (u-id-.5f)*6.2831853f/count*r, v = r-3.10f;
        float3 h = lot(float2(id,41.f));
        k.c = mix(float3(.026f,.125f,.150f),float3(.050f,.190f,.200f),h.x*.7f+.5f*(fine-.3f));
        edge = min((.5f-abs(u-id-.5f))*6.2831853f/count*r,min(3.42f-r,r-2.76f));
        edge = r > 3.42f ? 1.f : edge;
        joint = .006f;
        int n = int(id)&3;
        float mark;
        if (n == 0) {
            mark = inside(plaqueShape(float2(-s,-v)*2.55f,artwork)/2.55f,soft);
        } else {
            float way = cos(a) > 0.f ? 1.f : -1.f, w = s*way+.62f*abs(v)-.075f;
            mark = inside(max(abs(w)-.024f,abs(v)-.120f),soft);
        }
        k.metal = mark;
        k.metal = max(k.metal,inside(abs(abs(r-3.490f)-.040f)-.0055f,soft));
        float groove = inside(abs(r-3.490f)-.030f,soft);
        k.c = mix(k.c,float3(.02f,.13f,.16f),groove);
        k.glow = groove*(.45f+pulse(t,.18f+.353f+.45f*acos(clamp(sin(a),-1.f,1.f))/3.14159265f));
        k.gloss = 1.f;
    } else {
        float ring = r < 1.62f ? 0.f : 1.f, count = ring > 0.f ? 18.f : 9.f;
        float u = a/6.2831853f*count+.25f+.31f*ring, id = floor(u);
        float3 h = lot(float2(id,ring+5.f));
        edge = min((.5f-abs(u-id-.5f))*6.2831853f/count*r,abs(r-1.62f));
        k.c = mix(float3(.690f,.430f,.215f),float3(.870f,.630f,.360f),saturate(.10f+.34f*h.x+.95f*(broad-.22f)));
        k.c *= 1.f+.10f*(fine-.45f);
        float vein = abs(cloudAt(q*1.15f+float2(.6f,.2f)*cloudAt(q*2.4f)+21.f)-.47f);
        k.c = mix(k.c,float3(.93f,.76f,.50f),.16f*(1.f-smoothstep(.0f,.012f+foot,vein)));
        k.c = dressed(k.c,q,float2(id,ring),foot,h*float3(1,1,.80f));
        joint = .0045f;
        float2 way = float2(.8f,-.6f);
        float along = abs(dot(q,way)), across = abs(q.x*way.y-q.y*way.x);
        if (r < .52f) {
            if (artwork && artwork->turbine.positive.w > 0.f) {
                constant marks::Inlay &ink = artwork->turbine;
                float4 fill = ink.fill, wire = ink.rim;
                float ramp = smoothstep(-soft,soft,q.x*way.y-q.y*way.x);
                k.c = mix(ink.negative.xyz,ink.positive.xyz,ramp)*(1.f+.14f*(fine-.45f));
                k.c = mix(k.c,float3(.88f,.76f,.54f),inside(r-fill.x,soft));
                k.metal = max(max(inside(abs(r-wire.x)-wire.y,soft),inside(abs(r-wire.z)-wire.w,soft)),
                              inside(max(across-fill.y,fill.z-r),soft));
            } else {
                k.c = float3(.06f,.22f,.235f)*(1.f+.14f*(fine-.45f));
                k.metal = max(inside(abs(r-.49f)-.017f,soft),inside(plaqueShape(q/.74f,artwork)*.74f,soft));
            }
            edge = 1.f;
        } else {
            k.metal = inside(max(abs(across-.020f)-.0055f,abs(along-1.49f)-.97f),soft);
            float mark = length(float2(along-2.50f,across));
            k.metal = max(k.metal,inside(abs(mark-.052f)-.012f,soft));
        }
    }
    k.metal = max(k.metal,max(inside(abs(r-2.695f)-.036f,soft),inside(abs(r-3.625f)-.030f,soft)));
    k.worn = (1.f-smoothstep(joint,joint+.045f,edge))*(1.f-smoothstep(.006f,.022f,foot));
    k.c *= 1.f+.13f*k.worn;
    k.c *= 1.f-.52f*inside(edge-joint,soft)*min(1.f,2.4f*joint/max(soft,.001f));
    k.c = mix(k.c,brass*(1.f+.22f*(fine-.45f)),k.metal);
    return k;
}
void turbineVertex(thread float3 &p, thread float3 &n, float wind, float t, bool casting) {
    if (wind == 1.f || wind == 2.f) {
        float angle = spin(t,wind), s = sin(angle), c = cos(angle);
        float2 pin = float2(wind == 1.f ? 20.f-hub.x : hub.x,hub.y);
        float2x2 R = float2x2(c,s,-s,c);
        p.xy = pin+R*(p.xy-pin);
        n.xy = R*n.xy;
    }
    if (casting && wind == 3.f) p = float3(0,-900,0);
}
bool turbineCut(uint kind, float finish, float3 p, float3 eye) {
    if (kind < 44 || (kind == 78 && (int(finish+.5f) == paving || finish > 7.5f))) return false;
    float2 q = p.xz-float2(10,15), e = eye.xz-float2(10,15);
    return (e.y > 7.2f && q.y > 7.3f && (q.y < 10.f || (q.y < 11.3f && abs(q.x) < 1.6f && p.y > .07f))) || (e.y < -3.3f && q.y < -3.35f && q.y > -8.f)
        || (e.x > 5.1f && q.x > 5.2f && q.x < 7.8f) || (e.x < -5.1f && q.x < -5.2f && q.x > -7.8f);
}
float3 turbineSurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra, float3 eye, float t,
                      constant float4x4 &view, constant float4 *contacts, depth2d<float> depth, constant marks::Sheet *artwork) {
    float3 to = eye-p;
    float range = length(to), ao = extra/255.f;
    float3 V = to/range;
    if (kind == 78 && uv.x > 7.5f) {
        float size = uv.y, foot = range*.00075f, crisp = 1.f-smoothstep(.30f,.75f,foot/size);
        float2 at = float2(p.x+.23f*p.z,p.y+.11f*p.z)/size;
        float tuft = grainAt(at*.21f+3.f), bough = grainAt(at*.085f+8.f);
        float3 tone = 0.f; float best = -1.f;
        float2 cell = floor(at), push = 0.f;
        for (int j = -1; j < 2; ++j) for (int i = -1; i < 2; ++i) {
            float2 c = cell+float2(i,j);
            float3 h = lot(c+float2(19.f,71.f));
            float2 d = at-c-.5f-.7f*(h.xy-.5f);
            float a = h.z*6.2832f;
            d = float2(d.x*cos(a)+d.y*sin(a),d.y*cos(a)-d.x*sin(a));
            if (abs(d.y) < .42f*(1.f-d.x*d.x*1.9f) && h.x+.3f*h.y > best) {
                best = h.x+.3f*h.y; tone = h; push = float2(cos(a),sin(a));
            }
        }
        float3 bent = normalize(n+float3((tuft-.5f)*.9f,(bough-.4f)*.7f,0.f)+float3(push*.38f,0.f)*crisp);
        float3 light = p.z < 15.f ? woodKey : float3(key.x,key.y*.8f,key.z);
        float direct = saturate(.18f+.86f*dot(bent,light))*mix(.30f,1.f,ao);
        float3 c = pigment*(1.f+crisp*(best < 0.f ? -.36f : .34f*(tone.y-.45f)));
        c *= mix(.72f,1.16f,smoothstep(.25f,.75f,tuft));
        float3 lit = c*((skyTint*(.70f+.30f*bent.y)+bounceTint*.2f)*mix(.35f,1.05f,ao)+sunTint*1.05f*direct);
        lit += pigment*float3(.22f,.26f,.03f)*direct*ao;
        float haze = max(1.f-exp2(-.0045f*max(range-28.f,0.f)),(uv.x-8.f)*1.05f);
        return mix(lit,turbineAir,haze);
    }
    if (dot(n,V) < 0.f && kind == 79) n = -n;
    float sun = sunOn(p,n,view,depth,kind == 78 && int(uv.x+.5f) == paving);
    float direct = saturate(.06f+1.02f*dot(n,key))*sun;
    float3 ambient = (skyTint*(.62f+.38f*n.y)+bounceTint*saturate(.55f-.55f*n.y))*mix(.34f,1.f,ao);
    float3 H = normalize(V+key);
    float glancing = pow(1.f-saturate(dot(n,V)),4.f);
    if (kind == 79 && uv.y < -.5f) {
        bool quay = p.z > 15.f;
        float k = quay ? .75f : 1.f;
        float2 way = float2(quay ? -1.f : 1.f,1.f), o = (p.xy-float2(10.f,quay ? 1.16f : 1.90f))/k*way;
        float3 ray = refract(-V,n,.70f);
        float2 seen = o+ray.xy*way*(.05f+.20f*saturate(1.f-dot(o,o)/.336f))/max(abs(ray.z),.35f);
        float d = plaqueShape(seen/.80f,artwork)*.80f, soft = max(range*.00075f/k,.002f), rim = length(seen)/.58f;
        float heat = pulse(t,.166f);
        float3 c = mix(float3(.006f,.170f,.240f),float3(.004f,.060f,.110f),smoothstep(.2f,1.f,rim))*(.55f+.75f*sun);
        float ring = .5f+.5f*cos(rim*88.f);
        c += boltGlow*(exp(-max(d,0.f)*15.f)*(.34f+.32f*heat)*(.72f+.28f*ring*(1.f-smoothstep(.004f,.012f,soft))));
        float3 core = mix(boltGlow*float3(.86f,.80f,.55f),float3(1.35f,1.12f,.62f),smoothstep(0.f,.055f,-d))*(.86f+.34f*heat);
        c = mix(c,core,inside(d,soft));
        c *= 1.f-.55f*smoothstep(.86f,1.04f,rim);
        float3 R = reflect(-V,n);
        c = mix(c,courtSky(R,.08f),.05f+.60f*glancing);
        float arc = length(o-float2(.05f,-.06f)), side = dot(normalize(o+1e-4f),normalize(float2(-.62f,.78f)));
        c += horizon*.62f*smoothstep(.505f,.52f,arc)*(1.f-smoothstep(.555f,.575f,arc))*smoothstep(.62f,.80f,side);
        c += float3(1.1f,1.05f,.95f)*smoothstep(.972f,.988f,dot(n,H))*mix(.4f,1.f,sun);
        return c;
    }
    if (kind == 79) {
        float2 out = p.xy-float2(p.x < 10.f ? 20.f-hub.x : hub.x,hub.y);
        float ring = length(out);
        bool lens = ring < .42f && n.z > .3f;
        float ridge = 0.f;
        if (lens) {
            float turn = 6.2832f*ring/.066f, keep = smoothstep(.115f,.135f,ring)*(1.f-smoothstep(.012f,.03f,range*.00075f));
            ridge = keep*(.5f+.5f*cos(turn));
            n = normalize(n+float3(out/max(ring,.001f)*(1.6f*ring+.42f*keep*sin(turn)),0.f));
        }
        float heat = uv.y > 0.f ? pulse(t,uv.x)*uv.y : 0.f;
        float face = saturate(dot(n,V));
        float3 deep = pigment*pigment*.55f, through = pigment*(.80f+.62f*sun)+pigment*float3(.02f,.10f,.10f);
        float3 c = mix(deep,through,smoothstep(.10f,.85f,face))*(.72f+.28f*ao);
        c += pigment*float3(.42f,.55f,.40f)*pow(saturate(dot(-n,key)*.5f+.5f),3.f)*sun;
        c = mix(c,courtSky(reflect(-V,n),.10f),.05f+.50f*glancing);
        c += float3(1.5f,1.4f,1.15f)*smoothstep(.955f,.985f,dot(n,H))*mix(.35f,1.f,sun);
        if (lens) {
            float eye_ = exp(-ring*ring*62.f), lit = .55f+.9f*heat;
            c = c*(.62f+.5f*ridge)+(float3(1.05f,.95f,.62f)*eye_+pigment*(.55f*ridge+.30f))*lit;
            return c;
        }
        return c+heat*(float3(1.05f,.66f,.20f)*(.35f+.65f*face)+pigment*.5f);
    }
    int finish = int(uv.x+.5f);
    float foot = range*.00075f;
    float near = 1.f-smoothstep(.02f,.08f,foot*3.f);
    float3 c = pigment;
    float shine = 0.f, rough = .25f;
    float3 metal = 0.f;
    float coat = 0.f;
    if (finish == paving) {
        Paint k = pavingAt(p.xz-float2(10,15),foot/max(V.y,.16f),t,artwork);
        float contact = 0.f;
        for (int i = 0; i < 4; ++i) {
            float2 d = p.xz-contacts[i].xy;
            contact = max(contact,contacts[i].w*exp(-dot(d,d)*contacts[i].z));
        }
        float speck = grainAt(p.xz*71.f)-.5f;
        float3 stone = k.c*(1.f+.05f*speck*(1.f-smoothstep(5.f,12.f,range)));
        bool flags = length_squared(p.xz-float2(10,15)) > 13.2f;
        float3 lit = mix(stone*(flags ? flagShade : dialShade)*skyTint,stone*floorSun*sunTint+float3(.022f,.017f,.010f),sun)*mix(.45f,1.f,ao);
        float3 R = reflect(-V,n);
        float film = (.015f+.42f*glancing)*k.gloss*(.6f+.8f*grainAt(p.xz*1.7f));
        lit = mix(lit,courtSky(R,.30f)*mix(.7f,1.f,sun)*mix(.4f,1.f,ao),film);
        float3 lean = normalize(float3(-k.slope.x,1.f,-k.slope.y));
        lit *= mix(1.f+1.1f*dot(lean.xz,float2(-.42f,.58f)),clamp(dot(lean,key)/key.y,.45f,1.5f),sun);
        float3 plate = k.c*(courtSky(R,.35f)*.80f+float3(.12f,.11f,.09f)+floorSun*sunTint*float3(.76f,.725f,.634f)*sun)*mix(.45f,1.f,ao);
        lit = mix(lit,plate,k.metal);
        float glow = k.glow*(1.f-k.metal);
        lit += currentRest*min(glow,.45f)*1.5f+currentPeak*max(glow-.45f,0.f);
        float2 q = p.xz-float2(10,15);
        float r = length(q), by = abs(r-3.490f);
        if (by < .6f) lit += currentRest*k.c*exp(-by*8.f)*(.5f+2.2f*pulse(t,.18f+.353f+.45f*acos(clamp(q.y/r,-1.f,1.f))/3.14159265f))*(1.f-k.metal);
        return lit*(1.f-contact*float3(.92f,.86f,.72f));
    }
    if (finish <= voussoir) {
        float2 q = abs(n.x) > .6f ? p.zy : p.xy;
        if (abs(n.y) > .8f) q = p.xz;
        float broad = cloudAt(q*.62f+float2(p.z,p.x)*.31f), fine = cloudAt(q*4.3f+p.zx);
        c *= 1.f+.56f*(broad-.45f)+.12f*(fine-.45f)*near;
        float edge = 1.f, soft = max(foot,.002f);
        float3 h = .5f;
        if (finish == masonry && abs(n.y) < .5f) {
            float row = floor(q.y/.46f), x = q.x/1.04f+.5f*fmod(row,2.f)+.12f*sin(row*1.9f), col = floor(x);
            h = lot(float2(col,row));
            edge = min((.5f-abs(fract(x)-.5f))*1.04f,(.5f-abs(q.y/.46f-row-.5f))*.46f);
        } else if (finish == voussoir) {
            float id = floor(uv.y);
            h = lot(float2(id,3.f));
            edge = (.5f-abs(uv.y-id-.5f))*.30f;
        }
        if (edge < 1.f) {
            c *= 1.f+.20f*(h.x-.5f);
            c = mix(c,c*float3(1.05f,.93f,.84f),h.y*.6f);
            c *= 1.f+.12f*(1.f-smoothstep(.006f,.034f,edge))*near;
            c *= 1.f-.48f*inside(edge-.0055f,soft)*min(1.f,.012f/soft);
        }
        float pit = smoothstep(.70f,.86f,grainAt(q*34.f+p.zx*11.f))*near;
        c *= 1.f-.06f*pit;
        float damp = smoothstep(.95f,.0f,p.y+.9f*(broad-.45f))*.55f+smoothstep(.55f,.95f,n.y)*smoothstep(.42f,.62f,broad)*.75f;
        c = mix(c,mix(float3(.150f,.250f,.070f),float3(.360f,.430f,.120f),fine),saturate(damp)*step(.06f,p.y)*.58f);
    } else {
        float3 q = p;
        if (finish == 6 || finish == 7) {
            float a = -spin(t,finish == 6 ? 1.f : 2.f), s = sin(a), k = cos(a);
            float2 d = p.xy-float2(finish == 6 ? 20.f-hub.x : hub.x,hub.y);
            q.xy = float2(d.x*k-d.y*s,d.x*s+d.y*k);
        }
        float broad = cloudAt(q.xy*1.35f+q.zx*.9f), fine = cloudAt(q.xy*7.1f+q.zz*5.f), fleck = grainAt(q.xy*31.f+q.zz*23.f);
        bool still = finish == metalwork;
        float cover = finish == wire ? 0.f : uv.y, worn = .34f*broad+.36f*fine+.10f*fleck;
        if (still) {
            worn += .09f*(grainAt(float2(q.x*17.f+q.z*13.f,q.y*1.6f))-.5f);
            float2 d = p.xy-float2(p.x < 10.f ? 20.f-hub.x : hub.x,hub.y);
            float r = length(d);
            if (r > 1.52f && r < 1.88f && n.z > .5f && p.z < 10.4f) {
                float a = (floor(atan2(d.y,d.x)/.2617994f)+.5f)*.2617994f;
                float2 e = d-1.722f*float2(cos(a),sin(a));
                worn += .20f*(1.f-smoothstep(.040f,.066f,length(e)));
                worn += .24f*(1.f-smoothstep(.008f,.030f,abs(e.x)+.012f*(fleck-.5f)))*smoothstep(-.20f,-.05f,e.y)*step(e.y,0.f);
            }
        }
        float seam = 1.f-ao, soft = max(fwidth(worn),.006f), skin, lip;
        if (cover > (still ? .85f : .95f)) {
            float d = .545f-worn+.22f*seam;
            skin = smoothstep(-soft,soft,d);
            lip = 1.f-smoothstep(0.f,.022f+soft,abs(d-.012f));
            c = float3(.062f,.290f,.262f)*(.92f+.22f*(broad-.5f)+.10f*(fleck-.5f)*near);
            c = mix(c,float3(.23f,.53f,.42f),.42f*lip);
        } else {
            float d = worn+.62f*seam+.16f*(cover-.6f)-.565f;
            skin = finish == wire ? 0.f : smoothstep(-soft,soft,d);
            c = mix(float3(.060f,.270f,.235f),float3(.190f,.500f,.390f),smoothstep(.40f,.62f,fine));
        }
        c = mix(pigment*.10f,c,skin);
        rough = mix(.18f,.5f,skin);
        shine = 1.f-skin;
        metal = pigment*(1.f+.10f*(broad-.45f));
        coat = skin;
        if (finish == wire) rough = .22f;
    }
    float3 dial = float3(10.f,.35f,15.f)-p;
    float3 thrown = dialTint*saturate(.18f+.82f*dot(n,normalize(dial)))*(14.f/(14.f+dot(dial,dial)*.50f))*mix(.35f,1.f,ao);
    if (finish <= voussoir) thrown *= .62f;
    float3 lit = c*(ambient+thrown+sunTint*direct);
    if (coat > 0.f) lit += coat*((.03f+.10f*glancing)*courtSky(reflect(-V,n),.3f)*mix(.3f,1.f,ao)+float3(.34f,.31f,.24f)*pow(saturate(dot(n,H)),36.f)*sun);
    if (shine > 0.f) {
        float3 R = reflect(-V,n);
        float3 seen = courtSky(R,rough);
        float low = smoothstep(.10f,-.28f,R.y)*(1.f-.55f*smoothstep(-.45f,-.95f,R.y));
        seen *= 1.f-mix(.72f,.25f,rough)*low;
        seen += float3(1.5f,1.45f,1.3f)*pow(saturate(dot(R,normalize(float3(-.42f,.70f,.58f)))),mix(60.f,10.f,rough));
        seen = (seen*seen*1.45f+.12f*seen+.52f*thrown)*mix(.25f,1.f,ao)*mix(.80f,1.f,sun);
        float spec = pow(saturate(dot(n,H)),mix(70.f,18.f,rough));
        lit += shine*(mix(metal,float3(1),.45f*glancing)*seen+metal*float3(1.9f,1.6f,1.1f)*spec*sun+metal*.55f*direct);
    } else lit += .05f*glancing*horizon;
    return lit;
}
