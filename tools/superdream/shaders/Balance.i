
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
constant float3 sunColor = float3(1.42f,1.17f,.82f);
constant float3 skyColor = float3(.40f,.50f,.70f);
constant float3 shadeColor = float3(.52f,.40f,.50f);
constant float3 bounceColor = float3(.46f,.27f,.13f);
constant float3 lampColor = float3(1.30f,.66f,.24f);
constant float3 mirrorColor = float3(1.f,1.f,1.f);
constant float3 key = float3(.38630f,.81552f,-.42922f);
constant float3 middle = float3(10.f,0.f,15.f);
constant float2 gate = float2(-.3125f,1.96f);
constexpr sampler tiling(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4));
static inline float softNoise(float2 xy) {
    float2 cell = floor(xy), f = xy-cell;
    float4 x = cell.x+float4(0,1,0,1), y = cell.y+float4(0,0,1,1);
    float4 h = fract(x*.03773f+y*.1171f);
    h = fract((h*17.334f+2.121f)*h*(h+17.61f));
    f = f*f*(3.f-2.f*f);
    float2 row = mix(h.xz,h.yw,f.x);
    return mix(row.x,row.y,f.y);
}
static inline float2 scatter(float2 cell) {
    uint2 u = uint2(int2(cell)+65536)*1664525u+1013904223u;
    u.x += u.y*1664525u; u.y += u.x*1664525u;
    u ^= u>>16;
    u.x += u.y*1664525u; u.y += u.x*1664525u;
    u ^= u>>16;
    return float2(u&0xffffffu)/16777216.f;
}
static inline float sunlight(float3 p, float3 n, constant float4x4 &sun, depth2d<float> depth) {
    constexpr sampler cmp(coord::normalized, filter::linear, compare_func::less_equal, address::clamp_to_edge);
    float3 q = (sun*float4(p+n*.022f+float3(0,.012f,0),1)).xyz;
    float2 st = q.xy*float2(.5f,-.5f)+.5f;
    if (any(st < 0.f) || any(st > 1.f)) return 1.f;
    float2 o = float2(.00100f,.00042f);
    float s = depth.sample_compare(cmp,st,q.z-.0005f)
            + depth.sample_compare(cmp,st+o,q.z-.0005f)
            + depth.sample_compare(cmp,st-o,q.z-.0005f)
            + depth.sample_compare(cmp,st+float2(-o.y,o.x),q.z-.0005f)
            + depth.sample_compare(cmp,st-float2(-o.y,o.x),q.z-.0005f);
    float2 edge = min(st,1.f-st);
    return mix(1.f,.2f*s,smoothstep(0.f,.05f,min(edge.x,edge.y)));
}
static inline float broadSunlight(float3 p, constant float4x4 &sun, depth2d<float> depth) {
    constexpr sampler cmp(coord::normalized, filter::linear, compare_func::less_equal, address::clamp_to_edge);
    float3 q = (sun*float4(p+float3(0,.034f,0),1)).xyz;
    float2 st = q.xy*float2(.5f,-.5f)+.5f;
    if (any(st < 0.f) || any(st > 1.f)) return 1.f;
    float s = depth.sample_compare(cmp,st,q.z-.0006f);
    for (int i = 0; i < 8; ++i) {
        float a = .785398f*float(i)+.3f, r = (i&1)!=0 ? .00205f : .00115f;
        s += depth.sample_compare(cmp,st+r*float2(cos(a),sin(a)),q.z-.0006f);
    }
    float2 edge = min(st,1.f-st);
    return mix(1.f,s/9.f,smoothstep(0.f,.05f,min(edge.x,edge.y)));
}
static inline float standing(float2 p, constant float4 *contacts) {
    float o = 0.f;
    for (int i = 0; i < 4; ++i) {
        float2 d = p-contacts[i].xy;
        o = max(o,contacts[i].w*exp(-dot(d,d)*contacts[i].z));
    }
    return o;
}
static inline float timber(float l, float w, float own, float foot) {
    float wander = softNoise(float2(l*.42f+own*17.f,w*2.6f+own*9.f))+.35f*softNoise(float2(l*1.3f+own*5.f,w*7.f));
    float ring = abs(fract(w*7.f+1.9f*wander+own*3.f)-.5f)*2.f;
    float a = (1.f-smoothstep(.10f,.40f,foot*7.f))*smoothstep(.62f,1.f,ring);
    float fibre = softNoise(float2(l*3.1f+own*31.f,w*92.f))-.5f;
    float b = 1.f-smoothstep(.20f,.70f,foot*92.f);
    float broad = softNoise(float2(l*.55f+own*7.f,w*3.4f+own*3.f))-.5f;
    return 1.f+.20f*broad-.17f*a+.20f*fibre*b;
}
static inline float planed(float l, float w, float2 own, float foot) {
    float wander = softNoise(float2(l*.36f+own.x*17.f,w*2.2f+own.y*9.f))+.30f*softNoise(float2(l*1.5f+own.y*5.f,w*8.f));
    float pitch = mix(9.f,17.f,own.x), ring = fract(w*pitch+(1.2f+1.6f*own.y)*wander+own.x*3.f);
    float e = clamp(foot*pitch*1.5f,.03f,.5f);
    float late = smoothstep(.45f,1.f-e,ring)*(1.f-smoothstep(1.f-e,1.f,ring))*(1.f-smoothstep(.15f,.45f,foot*pitch));
    float coarse = (softNoise(float2(l*2.3f+own.x*31.f,w*44.f))-.5f)*(1.f-smoothstep(.25f,.80f,foot*44.f));
    float fine = (softNoise(float2(l*4.7f+own.y*23.f,w*118.f))-.5f)*(1.f-smoothstep(.25f,.80f,foot*118.f));
    float2 g = float2(l*7.f+own.x*13.f,w*74.f), id = floor(g), at = fract(g)-.5f;
    float2 h = scatter(id);
    float pore = step(.80f,h.x)*(1.f-smoothstep(.10f,.34f,abs(at.y)))*(1.f-smoothstep(.25f,.48f,abs(at.x)))*(1.f-smoothstep(.30f,.80f,foot*74.f));
    float broad = softNoise(float2(l*.55f+own.x*7.f,w*3.4f+own.y*3.f))-.5f;
    return 1.f+.12f*broad-.20f*late+.17f*coarse+.15f*fine-.22f*pore;
}
static inline float3 surroundings(float3 r) {
    float3 side = mix(float3(.17f,.075f,.055f),float3(.42f,.62f,.50f),smoothstep(-.2f,.7f,sin(5.f*atan2(r.x,-r.z)+.7f)));
    float3 c = mix(side,float3(.62f,.84f,1.12f),smoothstep(.18f,.62f,r.y));
    return mirrorColor*mix(float3(.58f,.33f,.15f),c,smoothstep(-.30f,.04f,r.y));
}
static inline float line(float d, float half_, float foot) { return 1.f-smoothstep(half_-foot,half_+foot,abs(d)); }
static inline float inside(float d, float foot) { return smoothstep(foot,-foot,d); }
static float3 boards(float2 u, float foot, thread float &edge, thread float3 &n, thread float &gloss, thread float &brass, constant marks::Sheet *artwork) {
    const float wide = .38f;
    float row = floor(u.y/wide), v = u.y/wide-row;
    float shift = scatter(float2(row,5.f)).x*3.4f, cell = (u.x+shift)/3.4f, plank = floor(cell);
    float2 own = scatter(float2(plank,row+40.f));
    float tone = planed(u.x,u.y,own,foot);
    float3 c = mix(float3(.290f,.104f,.028f),float3(.440f,.192f,.058f),own.y)*tone;
    c *= mix(float3(.80f,.76f,.70f),float3(.56f,.48f,.42f),smoothstep(3.36f-foot,3.36f+foot,length(u)));
    float across = min(v,1.f-v)*wide, along = min(fract(cell),1.f-fract(cell))*3.4f;
    float seam = max(1.f-smoothstep(.0025f,.0055f+foot,across),1.f-smoothstep(.0025f,.0055f+foot,along));
    float lip = (1.f-smoothstep(.006f+foot,.017f+foot*1.6f,across))*(1.f-seam)*(1.f-smoothstep(.006f,.018f,foot));
    n.z += lip*(v < .5f ? -.20f : .20f);
    edge = lip*(v < .5f ? 1.f : .25f);
    c *= 1.f-.62f*seam*min(1.f,.011f/max(foot,.004f));
    gloss = 1.f-.7f*seam;
    float r = length(u);
    float2 lane = float2(.8f,-.6f), k = float2(dot(u,lane),dot(u,float2(.6f,.8f)));
    float3 green = float3(.030f,.170f,.125f), red = float3(.330f,.040f,.030f), dark = float3(.085f,.034f,.026f), pale = float3(.60f,.335f,.115f);
    float half_ = smoothstep(-foot-.002f,foot+.002f,k.x);
    float3 stain = mix(green,red,half_)*(.86f+.28f*softNoise(float2(atan2(u.y,u.x)*30.f,r*40.f)));
    float turn = atan2(k.y,k.x)*(24.f/M_PI_F), seg = fract(turn)-.5f, arc = r*(M_PI_F/24.f);
    float ring = inside(abs(r-3.36f)-.150f,foot);
    c = mix(c,dark*tone,inside(abs(r-3.36f)-.176f,foot));
    c = mix(c,stain*tone,ring*(1.f-line((abs(seg)-.5f)*arc,.006f,foot)*.75f));
    float metal = max(line(r-3.195f,.013f,foot),line(r-3.525f,.013f,foot));
    metal = max(metal,line(r-3.08f,.006f,foot)*.8f);
    float s6 = turn/6.f, f6 = (fract(s6+.5f)-.5f)*6.f*arc;
    float big = abs(k.y) < .6f ? 1.35f : 1.f;
    float loz = (abs(f6)*.60f+abs(r-3.36f))-.096f*big;
    metal = max(metal,inside(loz,foot));
    float run = smoothstep(.56f,.56f+.004f+foot,abs(k.x))*smoothstep(3.03f,3.026f-foot,abs(k.x));
    float rule = max(line(k.y-.040f,.0065f,foot),line(k.y+.040f,.0065f,foot))*run;
    metal = max(metal,rule*.85f);
    if (artwork && artwork->balance.pin.w > 0.f) {
        constant marks::Marquetry &style = artwork->balance;
        float4 e = style.edge, rings = style.rings, trim = style.trim;
        float d = r-e.x;
        c = mix(c,dark*tone,inside(d-e.y,foot));
        c = mix(c,stain*tone,inside(d+e.z,foot));
        float rim = line(d-e.w,rings.x,foot);
        metal = max(metal,rim);
        metal = max(metal,line(r-rings.y,rings.z,foot)*step(rings.w,abs(k.x)));
        float sill = inside(max(abs(k.x)-trim.x,d),foot);
        c = mix(c,dark*1.2f,sill);
        metal = max(metal*(1.f-sill),max(line(abs(k.x)-trim.x,trim.y,foot)*inside(d,foot),rim));
        c = mix(c,dark,inside(r-trim.z,foot));
        metal = mix(metal,0.f,inside(r-trim.z,foot));
        metal = max(metal,max(line(r-trim.z,trim.w,foot),inside(r-style.pin.x,foot)));
    } else {
        float lozenge = abs(k.x)+abs(k.y);
        c = mix(c,dark*tone,inside(lozenge-.52f,foot));
        c = mix(c,green*tone,inside(lozenge-.42f,foot));
        metal = max(metal,max(line(lozenge-.47f,.012f,foot),line(lozenge-.30f,.008f,foot)));
    }
    brass = saturate(metal);
    c = mix(c,pale,brass);
    return c;
}
static float3 waxLight(float2 u, float3 V, float rough) {
    float3 d = float3(-V.x,V.y,-V.z);
    float2 L = float2((6.55f-u.x*sign(d.x))/max(abs(d.x),.001f),(5.45f-u.y*sign(d.z))/max(abs(d.z),.001f));
    bool back = L.y < L.x;
    float far = min(L.x,L.y), h = d.y*far, soft = .04f+rough*far*.10f;
    float3 sky = mix(float3(.30f,.56f,.50f),float3(.72f,.88f,1.f),smoothstep(1.0f,3.2f,h));
    float open;
    if (back) {
        float x = u.x+d.x*far;
        open = smoothstep(1.86f+soft,1.86f-soft,length(float2(x,h)-gate));
        float bay = abs(x-gate.x)-4.42f;
        open = max(open,.85f*smoothstep(1.55f+soft,1.55f-soft,abs(bay))*smoothstep(.4f,.7f,h)*smoothstep(3.7f+soft,3.7f-soft,h));
    } else {
        float z = u.y+d.z*far, bay = fract((z+5.45f)/4.25f)-.5f;
        open = smoothstep(.40f,.28f,abs(bay))*smoothstep(3.7f+soft,3.7f-soft,h)*.8f;
    }
    open *= exp2(-.16f*far);
    float over = smoothstep(4.7f-soft,4.9f+soft,h);
    return mirrorColor*mix(mix(float3(.14f,.055f,.035f),sky,open),float3(.50f,.60f,.62f),over);
}
static inline float4 cobbles(float2 p, float scale, float crowd, float foot) {
    float2 q = p*scale, cell = floor(q), h = scatter(cell), k = scatter(cell+71.f);
    if (h.x > crowd) return 0.f;
    float2 d = fract(q)-mix(float2(.36f),float2(.64f),scatter(cell+19.f));
    float turn = 6.2832f*h.y, r = mix(.17f,.33f,k.x), c = cos(turn), s = sin(turn);
    float2 e = float2(d.x*c+d.y*s,(d.y*c-d.x*s)*(1.2f+.4f*k.y));
    float l = length(e)/(r*(1.f+.10f*sin(3.f*atan2(e.y,e.x)+9.f*k.x))), soft = max(foot*scale/r,.05f);
    float round_ = .62f+.55f*saturate(.55f-.5f*l+.55f*(d.x*.6f-d.y*.75f)/r);
    float3 tone = mix(mix(float3(.23f,.21f,.20f),float3(.46f,.37f,.25f),k.x),float3(.66f,.61f,.48f),step(.80f,k.y));
    return float4(tone*round_,1.f-smoothstep(1.f-soft,1.f+soft,l));
}
static float3 pond(float3 p, float3 V, float range, float depth, float sun, float t, texture2d<half> tile) {
    float2 q = p.xz;
    float2 a = float2(tile.sample(tiling,q*.105f+t*float2(.0030f,.0044f)).rg)-.5f;
    float2 b = float2(tile.sample(tiling,q.yx*.27f-t*float2(.0056f,.0038f)).gr)-.5f;
    float calm = smoothstep(.30f,.80f,softNoise(q*.17f+3.f));
    float2 chop = (a+.45f*b)*mix(.035f,.13f,calm);
    float3 N = normalize(float3(-chop.x,1.f,-chop.y)), R = reflect(-V,N);
    R.y = abs(R.y);
    float2 flat = normalize(R.xz);
    float2 u = q-middle.xz;
    float along = dot(u,flat), reach = -along+sqrt(max(along*along-dot(u,u)+400.f,1.f));
    float high = reach*R.y/max(length(R.xz),.001f), turn = atan2(flat.x,-flat.y);
    float ridge = 2.8f+1.9f*softNoise(float2(turn*3.1f,1.f))+.7f*softNoise(float2(turn*11.f,3.f));
    float3 sky = mix(float3(.52f,.80f,.96f),float3(.16f,.50f,.90f),smoothstep(0.f,.60f,R.y));
    float crowns = softNoise(float2(turn*13.f,high*1.1f))*.7f+softNoise(float2(turn*31.f,high*2.4f))*.3f;
    float3 wood = mix(float3(.020f,.125f,.080f),float3(.200f,.400f,.110f),smoothstep(.25f,.75f,crowns)*smoothstep(-.1f,.7f,high/ridge));
    float3 seen = mirrorColor*mix(wood,sky,smoothstep(ridge-.8f,ridge+1.1f,high));
    float3 down = refract(-V,N,.75f);
    float path = depth/max(-down.y,.4f);
    float2 g = q+down.xz*path+chop*depth*1.2f;
    float foot = range*.00036f/max(V.y,.2f);
    float3 bed = mix(float3(.40f,.33f,.19f),float3(.25f,.27f,.13f),softNoise(g*.9f))*(.86f+.28f*softNoise(g*float2(9.f,11.f)));
    if (depth < 1.3f) {
        float4 s = cobbles(g,6.5f,.55f,foot); bed = mix(bed,s.rgb,s.a);
        s = cobbles(g+3.7f,2.7f,.50f,foot); bed = mix(bed,s.rgb,s.a);
        float w = softNoise(g*2.6f+float2(.23f,.17f)*t)+.5f*softNoise(g*5.3f-float2(.21f,.29f)*t);
        bed *= 1.f+.55f*sun*pow(1.f-saturate(abs(w-.75f)*5.f),2.f);
    }
    bed *= mix(float3(.55f,.62f,.72f),float3(1.12f,1.06f,.92f),sun);
    float3 clear = exp(-float3(2.1f,.50f,.68f)*path);
    float3 deep = mix(float3(.010f,.215f,.245f),float3(.022f,.330f,.310f),softNoise(q*.24f+9.f))*mix(.68f,1.f,sun);
    float3 body = mix(deep,bed,clear);
    float f = .05f+.85f*pow(1.f-saturate(dot(N,V)),3.1f);
    float3 c = mix(body,seen,saturate(f));
    c = mix(c,c*1.25f+.05f,.7f*(1.f-smoothstep(.02f,.07f,depth)));
    float3 H = normalize(V+normalize(float3(.30f,.62f,-.72f)));
    float glint = pow(saturate(dot(normalize(float3(-chop.x*3.f,1.f,-chop.y*3.f)),H)),420.f);
    return c+sunColor*glint*sun;
}
static float3 woods(float3 p, float3 n, float3 pigment, float open, float range, bool loose) {
    const float3 from = float3(.529f,.794f,.300f);
    float body = 1.f, tip = 0.f;
    if (!loose) {
        float2 at = p.xz-middle.xz, q = float2(atan2(at.x,-at.y)*21.f,p.y);
        float e = .10f, mass = softNoise(q*2.1f);
        float2 lean = float2(softNoise((q+float2(e,0))*2.1f),softNoise((q+float2(0,e))*2.1f))-mass;
        float2 right = normalize(float2(-at.y,at.x)+1e-4f);
        n = normalize(n-2.6f*(lean.x*float3(right.x,0,right.y)+lean.y*float3(0,1,0)));
        body = mix(.42f,.62f,mass);
        for (int i = 0; i < 3; ++i) {
            float s = i == 0 ? 6.1f : i == 1 ? 8.3f : 7.1f, foot = max(range*.00036f*s,.02f);
            float w = .8f*float(i)+.3f, cw = cos(w), sw = sin(w);
            float2 g = float2(q.x*cw+q.y*sw,q.y*cw-q.x*sw)*s+float2(3.7f,1.9f)*float(i);
            float2 cell = floor(g), h = scatter(cell+37.f*float(i)), k = scatter(cell+91.f+float(i));
            if (k.x > (i == 0 ? .92f : .40f+.60f*mass)) continue;
            float turn = (h.x-.5f)*(h.x+k.y > 1.f ? 6.2f : 2.6f)-w, c = cos(turn), sn = sin(turn);
            float2 d = fract(g)-.5f-(k-.5f)*.16f;
            d = float2(d.x*c+d.y*sn,d.y*c-d.x*sn);
            float along = d.y/mix(.34f,.50f,k.y), half_ = mix(.15f,.25f,h.y)*max(1.f-along*along,0.f)*(1.f+.35f*along);
            float cover = smoothstep(-foot,foot,half_-abs(d.x))*step(abs(along),1.f);
            float tone = .68f+.16f*float(i)+.44f*(h.y-.5f)+(d.x > 0.f ? .05f : -.05f);
            body = mix(body,tone,cover);
            tip = mix(tip,h.y*float(i)*.42f,cover);
        }
    } else tip = .5f;
    float direct = saturate(.22f+.78f*dot(n,from)), up = .5f+.5f*n.y;
    float3 c = pigment*body;
    float3 light = skyColor*float3(.62f,.98f,.90f)*(.40f+.60f*up)*mix(.42f,1.f,open)+sunColor*direct*direct*mix(.10f,1.f,open);
    return c*light+pigment*float3(.30f,.26f,.02f)*sunColor*tip*direct*open;
}
float3 balanceSurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra,
                      float3 eye, float t, constant float4x4 &sunView, constant float4 *contacts,
                      texture2d<half> tile, depth2d<float> depth, constant marks::Sheet *artwork) {
    float3 to = eye-p;
    float range = length(to), foot = range*.00036f, open;
    float3 V = to/range, at = p-middle;
    int finish;
    float2 grain;
    if (kind == 77) {
        int code = int(extra+.5f);
        finish = (code>>3)&7;
        open = float(code&7)/7.f;
        grain = float2(at.x,at.y+at.z);
        if (code < 128) {
            float q = 1.25663706f*fmod(t,5.f), a0 = .082f*sin(q)+.006f*sin(2.f*q);
            float2 r = p.xy-float2(9.6875f,1.25f);
            if (code < 64) grain = float2(r.x*cos(a0)+r.y*sin(a0),r.y*cos(a0)-r.x*sin(a0)+.6f*at.z);
        } else {
            float2 rest = at.xz-uv*smoothstep(.4f,4.2f,t);
            grain = float2(at.y,rest.x+rest.y);
        }
    } else {
        finish = int(uv.y*.25f);
        grain = float2(uv.x,uv.y-4.f*float(finish));
        open = extra/255.f;
    }
    float sun = 1.f;
    if (finish == 7) {
        if (uv.x > 12.f) return woods(p,n,pigment,extra/255.f,range,uv.x > 20.f);
        if (uv.x > 4.f) return pond(p,V,range,extra*(1.5f/255.f),sunlight(p,n,sunView,depth),t,tile);
        float gloss, brass, edge, lean = foot/max(V.y,.22f);
        float2 u = at.xz;
        float3 m = n;
        float3 c = boards(u,lean,edge,m,gloss,brass,artwork);
        m = normalize(m);
        float wall = min(6.55f-abs(u.x),u.y+5.45f);
        float shade = mix(.46f,1.f,smoothstep(-.1f,2.7f,wall))*mix(1.f,.74f,smoothstep(2.6f,8.5f,u.y));
        float contact = standing(p.xz,contacts);
        sun = broadSunlight(p,sunView,depth);
        float3 light = shadeColor*shade*1.02f+bounceColor*.50f*shade+sunColor*sun*saturate(dot(m,key))*mix(.80f,1.06f,shade);
        float3 lit = c*light*(1.f+edge*mix(.16f,.42f,sun));
        float f = .012f+.26f*pow(1.f-saturate(V.y),3.f);
        float2 bent = u+float2(0,.03f*(m.z-n.z));
        lit = mix(lit,waxLight(bent,V,.22f)*mix(.62f,.85f,shade),saturate(f*gloss*mix(1.f,.55f,sun)));
        float3 R = reflect(-V,m);
        lit += brass*float3(.95f,.62f,.26f)*pow(saturate(dot(R,normalize(float3(-.20f,.52f,-.83f)))),9.f)*.55f*shade;
        return lit*(1.f-contact*float3(.78f,.74f,.62f));
    }
    sun = sunlight(p,n,sunView,depth);
    float3 c = pigment;
    float shine = .05f, spec = 24.f, gloss = .10f;
    float3 glow = 0.f;
    float own = scatter(floor(float2(grain.y*0.f+pigment.r*97.f,pigment.g*131.f+pigment.b*71.f))).x;
    if (finish == 0) c *= timber(grain.x,grain.y,own,foot)*1.02f;
    else if (finish == 5) {
        float cell = grain.y/.27f, id = floor(cell), v = min(fract(cell),1.f-fract(cell))*.27f;
        float2 h = scatter(float2(id,3.f));
        c *= (.90f+.20f*h.x)*mix(1.f,timber(grain.x,grain.y,h.y,foot),.75f);
        float seam = 1.f-smoothstep(.004f,.009f+foot,v);
        n.x += (fract(cell) < .5f ? -.30f : .30f)*(1.f-smoothstep(.006f,.026f,v));
        n = normalize(n);
        c *= 1.f-.60f*seam;
        gloss = .16f; spec = 30.f; shine = .09f;
    } else if (finish == 1) {
        c *= .95f+.10f*softNoise(grain*float2(1.4f,9.f)+own*9.f);
        gloss = .26f; spec = 70.f; shine = .20f;
    } else if (finish == 3) {
        float pulp = softNoise(grain*5.f)*.6f+softNoise(grain*13.f+4.f)*.4f;
        float strand = softNoise(float2(grain.x*7.f+grain.y*31.f,grain.y*9.f-grain.x*38.f));
        c *= .93f+.12f*pulp+.05f*(strand-.5f)*(1.f-smoothstep(.006f,.02f,foot));
        if (abs(n.y) > .01f || kind == 76 && pigment.b < .12f) {
            float face_ = saturate(dot(n,V));
            c *= .50f;
            float3 hot = mix(float3(.50f,.115f,.016f),float3(1.05f,.66f,.22f),face_*face_*smoothstep(-.9f,.35f,n.y+.25f));
            c *= .4f; glow = hot*(.82f+.30f*smoothstep(-.35f,.35f,n.y));
        } else {
            float2 g = float2(at.x+at.z,at.y);
            float sway = .05f*sin(.7f*t+g.y);
            float leaf = softNoise(g*float2(2.3f,1.7f)+sway)*.6f+softNoise(g*float2(5.9f,4.3f)-sway*2.f)*.4f;
            float dapple = smoothstep(.36f,.62f,leaf+.10f*(at.y-1.9f)*-.5f);
            c *= .62f;
            glow = pigment*mix(float3(.40f,.27f,.15f),float3(.86f,.62f,.34f),dapple)*mix(.72f,1.f,smoothstep(.2f,1.4f,at.y))*mix(1.f,.70f,smoothstep(2.5f,3.6f,at.y));
        }
        gloss = 0.f; shine = 0.f;
    } else if (finish == 6) {
        float2 g = p.xy*5.f+p.z*3.f;
        float vein = softNoise(g+2.4f*softNoise(g*.8f+3.f)), thin = 1.f-smoothstep(0.f,.09f,abs(vein-.5f));
        c = mix(c*(.72f+.56f*vein),c*1.5f+float3(.10f,.09f,.07f),.55f*thin);
        glow = pigment*pow(1.f-saturate(dot(n,V)),2.f)*.45f;
        gloss = .75f; spec = 160.f; shine = .24f;
    } else if (finish == 4) {
        float drift = softNoise(grain*float2(5.f,3.f))-.5f;
        c *= .92f+.26f*drift+.30f*(own-.5f);
        gloss = .34f; spec = 46.f; shine = .16f;
    }
    float direct = saturate(.06f+1.02f*dot(n,key))*sun;
    float up = .5f+.5f*n.y;
    float reach = exp2(-.34f*max(at.y,0.f))*saturate(.62f+.38f*n.z*step(at.z,0.f)-.25f*n.y);
    float3 light = skyColor*(.52f+.66f*up)*mix(.50f,1.f,open)+bounceColor*(1.35f*reach+.30f)*mix(.55f,1.f,open)+sunColor*direct;
    float3 R = reflect(-V,n);
    float fres = pow(1.f-saturate(dot(n,V)),4.f);
    float3 H = normalize(V+key), side = normalize(V+normalize(float3(-.35f,.55f,.76f)));
    float glint = pow(saturate(dot(n,H)),spec)*sun+.42f*pow(saturate(dot(n,side)),spec*.6f)*open;
    if (finish == 2) {
        float wear = .92f+.14f*softNoise(p.xy*23.f+p.z*17.f);
        float3 seen = surroundings(R)*mix(.62f,1.f,open);
        c = pigment*wear*(seen*1.55f+light*.52f)+float3(1.f,.80f,.46f)*glint*.9f;
        return c;
    }
    c = c*light+glow;
    c = mix(c,surroundings(R)*mix(.35f,1.f,open),saturate(shine*.35f+shine*3.f*fres));
    return c+float3(1.f,.92f,.78f)*glint*gloss;
}
