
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
constant float3 sunColor = float3(1.42f, 1.18f, .82f);
constant float3 skyColor = float3(.34f, .47f, .76f);
constant float3 bounceColor = float3(.24f, .22f, .10f);
constant float3 leafSun = float3(1.46f, 1.20f, .46f);
constant float3 leafShade = float3(.20f, .46f, .56f);
constant float3 leafGlow = float3(.95f, 1.02f, .20f);
constant float3 farColor = float3(.16f, .44f, .62f);
constant float3 chalk = float3(.70f, .60f, .42f), teal = float3(.045f, .30f, .30f), madder = float3(.58f, .10f, .06f);
static inline float cSoft(float2 xy) {
    float2 cell = floor(xy), f = xy-cell;
    float4 x = cell.x+float4(0,1,0,1), y = cell.y+float4(0,0,1,1);
    float4 h = fract(x*.03773f+y*.1171f);
    h = fract((h*17.334f+2.121f)*h*(h+17.61f));
    f = f*f*(3.f-2.f*f);
    float2 row = mix(h.xz,h.yw,f.x);
    return mix(row.x,row.y,f.y);
}
static inline float3 cScatter(float3 cell) {
    uint3 u = uint3(int3(cell)+65536)*1664525u+1013904223u;
    u.x += u.y*u.z; u.y += u.z*u.x; u.z += u.x*u.y;
    u ^= u>>16;
    u.x += u.y*u.z; u.y += u.z*u.x; u.z += u.x*u.y;
    return float3(u&0xffffffu)/16777216.f;
}
static inline float cSun(float3 p, float3 n, constant float4x4 &sun, depth2d<float> depth) {
    constexpr sampler cmp(coord::normalized, filter::linear, compare_func::less_equal, address::clamp_to_edge);
    float3 q = (sun*float4(p+n*.022f+float3(0,.012f,0),1)).xyz;
    float2 st = q.xy*float2(.5f,-.5f)+.5f;
    if (any(st < 0.f) || any(st > 1.f)) return 1.f;
    float2 o = float2(.00074f,.00031f);
    float s = depth.sample_compare(cmp,st,q.z-.0005f)
            + depth.sample_compare(cmp,st+o,q.z-.0005f)
            + depth.sample_compare(cmp,st-o,q.z-.0005f)
            + depth.sample_compare(cmp,st+float2(-o.y,o.x),q.z-.0005f)
            + depth.sample_compare(cmp,st-float2(-o.y,o.x),q.z-.0005f);
    float2 edge = min(st,1.f-st);
    return mix(1.f,.2f*s,smoothstep(0.f,.05f,min(edge.x,edge.y)));
}
static inline float3 cAir(float3 c, float range, float extra) {
    return mix(c,farColor,max(1.f-exp2(-.0045f*max(range-28.f,0.f)),.62f*extra));
}
static inline float quill(float2 q, float aa) {
    float w = .30f*sqrt(saturate(q.y))*sqrt(saturate((1.f-q.y)*1.6f));
    float edge = w-abs(q.x+.10f*q.y*q.y);
    float slit = abs(q.x+.10f*q.y*q.y)-.022f;
    return smoothstep(-aa,aa,edge)*smoothstep(-aa,aa,slit);
}
static float4 marking(float2 q, float foot, constant marks::Sheet *artwork) {
    float r = length(q), aa = max(foot,.0025f);
    float3 c = chalk; float a = 0.f;
    float turn = atan2(q.y,q.x)*(36.f/6.2831853f), id = floor(turn), f = (turn-id-.5f)*6.2831853f/36.f*r;
    if (r > 2.45f && r < 3.10f) {
        float feather = quill(float2(f/.52f,(r-2.50f)/.52f),aa/.52f);
        c = fmod(abs(id),3.f) < .5f ? madder : teal;
        a = feather;
    }
    float line = max((1.f-smoothstep((.016f)-aa,(.016f)+aa,abs(r-(2.42f)))),(1.f-smoothstep((.024f)-aa,(.024f)+aa,abs(r-(3.12f)))));
    c = mix(c,chalk,line); a = max(a,line);
    float2 along = normalize(float2(1.04f,-.78f));
    float across = dot(q,along);
    if (r < .52f) {
        if (artwork && artwork->canopy.positive.w > 0.f) {
            constant marks::Inlay &ink = artwork->canopy;
            float4 fill = ink.fill;
            float disc = 1.f-smoothstep(fill.x-aa,fill.x+aa,r);
            c = across > 0.f ? ink.positive.xyz : ink.negative.xyz;
            a = disc*smoothstep(fill.y-aa,fill.y+aa,abs(across))*smoothstep(fill.z-aa,fill.z+aa,r);
            float detail = max(1.f-smoothstep(fill.w-aa,fill.w+aa,r),(1.f-smoothstep((ink.rim.y)-aa,(ink.rim.y)+aa,abs(r-(ink.rim.x)))));
            c = mix(c,chalk,detail); a = max(a,detail);
        } else {
            float2 at = float2(dot(q,float2(-along.y,along.x)),across);
            float stroke = quill(float2(at.x,at.y+.31f)/.62f,aa/.62f);
            c = mix(chalk,teal,stroke);
            a = max(stroke,(1.f-smoothstep((.014f)-aa,(.014f)+aa,abs(r-(.43f)))));
        }
    }
    for (int s = -1; s <= 1; s += 2) {
        float2 e = q-float(s)*float2(1.04f,-.78f);
        float ring = 1.f-smoothstep(.014f-aa,.014f+aa,abs(length(e)-.74f));
        ring *= smoothstep(.22f,.30f,abs(dot(normalize(e),along)));
        c = mix(c,chalk,ring); a = max(a,ring);
    }
    return float4(c,a);
}
static float3 timber(float3 p, float2 uv, float3 c, thread float3 &n, float foot, thread float &sheen) {
    float2 q = uv;
    float bend = .30f*(cSoft(q*float2(.55f,1.7f))-.5f)+.05f*(cSoft(q*float2(2.1f,4.f)+7.f)-.5f);
    float cell = floor(q.x/1.7f), knot = 0.f;
    float3 h = cScatter(float3(cell,floor(q.y),3.f));
    if (h.x < .34f) {
        float2 e = float2(q.x-(cell+.25f+.5f*h.y)*1.7f,(fract(q.y)-.5f)-.10f*(h.z-.5f))*float2(1.f,2.3f);
        float d = dot(e,e);
        knot = exp(-d*420.f);
        bend += .11f*exp(-d*55.f)*(e.y > 0.f ? 1.f : -1.f);
    }
    float bands = (q.y+bend)*30.f, near = 1.f-smoothstep(.10f,.34f,foot*30.f);
    float ring = fract(bands), late = smoothstep(.35f,.88f,ring)*(1.f-smoothstep(.90f,1.f,ring));
    float fine = 1.f-smoothstep(.12f,.40f,foot*95.f);
    float fibre = cSoft(float2(q.x*3.f,(q.y+bend*.5f)*95.f))-.5f;
    float broad = cSoft(q*float2(.8f,5.f)+11.f)-.5f;
    c *= 1.f+.16f*broad-.17f*late*near+.13f*fibre*fine;
    c *= mix(float3(1.f),float3(.46f,.34f,.28f),knot*near);
    float split = cSoft(float2(q.x*1.15f+3.f,(q.y+bend*.4f)*44.f));
    c *= 1.f-.42f*smoothstep(.86f,.95f,split)*(1.f-smoothstep(.16f,.5f,foot*44.f));
    sheen = .55f+.45f*fibre*fine-.4f*late*near;
    return c;
}
static float3 barkRelief(float3 p, float2 uv, float3 c, thread float3 &n, float foot) {
    float a = (uv.y-16.f)/8.f*6.2831853f, seen = 1.f-smoothstep(.10f,.34f,foot*9.f);
    float2 q = float2(uv.x,(uv.y-16.f)*1.75f);
    float wander = 1.1f*cSoft(float2(q.x*.8f,a*1.6f))+.35f*cSoft(float2(q.x*2.3f,q.y*1.3f));
    float g = q.y+wander, f = fract(g), id = floor(g);
    float cross = fract(q.x*1.15f+cSoft(float2(id*3.7f,2.f))*5.f+.28f*sin(f*5.f));
    float furrow = min(smoothstep(0.f,.20f,f),1.f-smoothstep(.78f,1.f,f));
    furrow = min(furrow,.45f+.55f*min(smoothstep(0.f,.10f,cross),1.f-smoothstep(.92f,1.f,cross)));
    float tone = cScatter(float3(id,floor(q.x*1.15f+cSoft(float2(id*3.7f,2.f))*5.f),1.f)).x;
    float3 around = normalize(cross > 2.f ? n : float3(-n.z,.001f,n.x));
    n = normalize(n+around*seen*.42f*(smoothstep(0.f,.28f,f)*(1.f-smoothstep(.72f,1.f,f)) > .5f ? 0.f : (f < .5f ? -1.f : 1.f)));
    float streak = cSoft(float2(q.x*2.2f,q.y*11.f))-.5f;
    c *= mix(1.f,(.50f+.56f*furrow)*(.88f+.26f*tone)*(1.f+.16f*streak*(1.f-smoothstep(.1f,.3f,foot*18.f))),seen);
    return c;
}
static float3 foliage(float3 p, float3 c, thread float3 &n, float3 V, float scale, float foot, bool open, thread float &cover) {
    float3 base = n, axis = normalize(V+.45f*base);
    float facing = dot(base,V), solid = open ? saturate((facing-.40f)*9.f) : 1.f;
    float3 fall = float3(0,-1,0)-axis*dot(float3(0,-1,0),axis);
    float shown = 0.f, tone = 0.f, rib = 0.f;
    float3 lean = 0.f;
    float keep = 1.f-smoothstep(.20f,.46f,foot*scale);
    int layers = foot*scale > .052f ? 1 : 2;
    float full = layers == 1 ? .48f : .37f;
    for (int layer = 0; layer < layers && shown < .98f; ++layer) {
        float size = scale*(layer ? .83f : 1.f), aa = max(.018f,.95f*foot*size), top = -9.f, in = 0.f, light = 0.f, line = 0.f;
        float3 q = p*size+float(layer)*5.3f, cell = floor(q-.5f), turn = 0.f;
        for (int i = 0; i < 8; ++i) {
            float3 o = cell+float3(i&1,(i>>1)&1,i>>2), h = cScatter(o), d = q-o-.30f-.40f*h;
            float high = dot(d,axis), room = 1.f-1.9f*high*high;
            if (room <= .03f || dot(d,d) > .62f) continue;
            float3 dir = h.zxy*2.f-1.f;
            dir = normalize(dir-axis*dot(dir,axis)+.55f*fall+1e-4f);
            float3 wide = cross(axis,dir);
            float u = dot(d,dir)/(.76f*sqrt(room)), v = dot(d,wide);
            if (abs(u) >= 1.f) continue;
            float thin = open ? smoothstep(.06f+.30f*h.y,.15f+.30f*h.y,facing) : 1.f;
            float edge = full*sqrt(room)*(1.f-u*u)*(1.f-.30f*u)*thin-abs(v);
            float on = smoothstep(-aa,aa,edge);
            float order = h.x-.8f*high;
            if (on > .04f && (on > .5f ? order+2.f : order) > top) {
                top = on > .5f ? order+2.f : order;
                in = on;
                light = .52f*(h.x-.5f)+.20f*u+(v > 0.f ? .11f : -.09f);
                line = 1.f-smoothstep(.018f,.018f+1.6f*aa,abs(v));
                turn = dir*.30f+wide*(v > 0.f ? .34f : -.34f)+axis*.2f;
            }
        }
        float take = in*(1.f-shown);
        tone += take*(layer ? light*.6f-.34f : light);
        rib += take*line*(1.f-smoothstep(.05f,.14f,aa));
        lean += take*turn;
        shown += take;
    }
    cover = max(solid,shown);
    n = normalize(base+lean*.85f*keep);
    float3 leafy = c*(1.f+tone+.16f*rib), dark = c*float3(.26f,.42f,.48f);
    return mix(c*.92f,mix(dark,leafy,shown),keep);
}
constant float3 rangeNear = float3(.085f,.30f,.17f), rangeFar = float3(.25f,.55f,.88f);
static float4 vista(float3 ray) {
    float2 a = normalize(ray.xz), side = float2(a.y,-a.x);
    float turn = atan2(a.x,-a.y)/6.2831853f;
    const float w = .0008f;
    float4 c = float4(0.f);
    for (int i = 5; i >= 0; --i) {
        float k = float(i)/5.f, count = 1900.f-900.f*k;
        float2 q = a*(3.f+5.f*k)+float(i)*9.7f;
        float crest = -.052f-.215f*pow(k,1.1f)+(.060f-.018f*k)*(cSoft(q)-.45f)+.030f*(cSoft(q*2.7f+4.f)-.5f)+.008f*cSoft(q*9.f);
        float tall = 6.2831853f/count*.62f;
        float2 at = float2(turn*count,(crest-ray.y)/tall), cell = floor(at);
        if (at.y < -1.4f) continue;
        float best = 9.f, cover = 0.f; float3 id = 0.f; float2 off = 0.f, mid = at;
        float ragged = .46f*(cSoft(at*2.9f)-.5f)+.24f*(cSoft(at*6.7f+3.f)-.5f);
        for (int y = 1; y >= -1; --y) for (int x = -1; x <= 1; ++x) {
            float2 o = cell+float2(x,y);
            if (o.y < 0.f) continue;
            float3 h = cScatter(float3(o.x-count*floor(o.x/count),o.y,float(i)+40.f));
            float2 d = (at-o-float2(.2f+.6f*h.x,.15f+.6f*h.y))/float2(.52f+.52f*h.z,.74f+.56f*h.z);
            float r = length(d)+ragged, in = 1.f-smoothstep(1.f-w/tall,1.f+w/tall,r);
            if (in > .5f && best > 1.f) { best = r; id = h; off = d; mid = o+.5f; }
            cover = max(cover,in);
        }
        if (at.y > 1.4f) cover = 1.f;
        if (cover <= 0.f) continue;
        float drop = max(mid.y,0.f)*tall, shift = (mid.x-at.x)*6.2831853f/count;
        float2 qs = q-side*shift*(3.f+5.f*k);
        float2 s = qs*2.4f+side*drop*(15.f-5.f*k)*(.5f+cSoft(qs*.8f+2.f))+a*drop*(20.f-8.f*k);
        float slope = smoothstep(.40f,.60f,cSoft(s)+.30f*(cSoft(s*2.9f+5.f)-.5f)+.12f*(id.y-.5f));
        float head = best > 1.f ? .5f : saturate(.5f-.5f*off.y-.35f*off.x);
        float3 hill = mix(rangeFar,rangeNear,k*(.75f+.25f*k));
        hill *= mix(mix(float3(.86f,.94f,1.f),float3(.70f,.82f,.92f),k),mix(float3(1.08f,1.05f,1.f),float3(1.55f,1.32f,.92f),k),slope);
        hill *= 1.f+(.05f+.20f*k)*(id.x-.5f)+(.03f+.20f*k)*(head-.5f-.5f*ragged)*(.45f+.55f*slope);
        c += float4(hill,1.f)*cover*(1.f-c.a);
        if (c.a > .99f) return c;
    }
    float3 sky = float3(.40f,.74f,.95f)+float3(.30f,.16f,.03f)*(.35f+.65f*(.5f+.5f*ray.x));
    if (ray.y > 0.f) return float4(c.rgb/max(c.a,.001f),c.a);
    return float4(c.rgb+sky*(1.f-c.a),1.f);
}
float4 canopySurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra,
                     float3 eye, float t, constant float4x4 &sunView, constant float4 *contacts,
                     depth2d<float> depth, constant marks::Sheet *artwork) {
    float3 to = eye-p;
    float range = length(to);
    float3 V = to/range;
    extra /= 255.f;
    if (kind == 61) {
        float3 N = dot(n,V) < 0.f ? -n : n;
        float sun = cSun(p,N,sunView,depth);
        float direct = saturate(.16f+.90f*dot(N,key)), through = saturate(.10f+dot(-N,key))*.80f;
        float3 c = pigment*((skyColor*1.05f+bounceColor*saturate(.5f-.5f*N.y))*mix(.45f,1.f,extra)
                 + (sunColor*direct+sunColor*mix(float3(1.f),pigment*1.5f,.55f)*through)*mix(.35f,1.f,sun)*mix(.6f,1.f,extra));
        return float4(cAir(c,range,0.f),1.f);
    }
    if (uv.y < -30.f) return vista(-V);
    float sun = cSun(p,n,sunView,depth);
    float foot = range*.00075f;
    if (uv.y < 0.f) {
        bool open = uv.y > -16.f;
        float cover = 1.f;
        float3 m = n, c = foliage(p,pigment,m,V,open ? -uv.y : -uv.y-16.f,foot,open,cover);
        float direct = saturate(.20f+.84f*dot(m,key)), glow = saturate(dot(-V,key))*saturate(1.f-dot(n,V))*.55f;
        c = c*(leafShade*(.70f+.30f*m.y)*mix(.42f,1.f,extra)+(leafSun*direct+leafGlow*glow)*sun*mix(.10f,1.f,extra))+float3(.001f,.008f,.014f);
        return float4(cAir(c,range,uv.x),cover);
    }
    float3 c;
    float sheen = 0.f;
    if (uv.y < 16.f) {
        c = timber(p,uv,pigment,n,foot/max(abs(dot(n,V)),.25f),sheen);
        float2 q = p.xz-float2(10,15);
        if (n.y > .9f && p.y > -.05f && p.y < .02f && dot(q,q) < 10.2f) {
            float across = foot/max(V.y,.2f);
            float4 paint = marking(q,across,artwork);
            float worn = .55f*cSoft(float2(uv.x*3.2f,uv.y*46.f))+.45f*cSoft(q*2.7f+3.f);
            float scuff = .16f*exp2(-1.8f*min(distance_squared(q,float2(1.04f,-.78f)),distance_squared(q,float2(-1.04f,.78f))));
            c = mix(c,paint.rgb*(.80f+.35f*worn),paint.a*.80f*smoothstep(.20f+scuff,.44f+scuff,worn));
        }
    } else c = barkRelief(p,uv,pigment,n,foot);
    float direct = saturate(.10f+1.02f*dot(n,key));
    float3 sky = skyColor*(.62f+.38f*n.y), bounce = bounceColor*saturate(.5f-.6f*n.y);
    float contact = 0.f;
    for (int i = 0; i < 4; ++i) {
        float2 d = p.xz-contacts[i].xy;
        contact = max(contact,contacts[i].w*exp(-dot(d,d)*contacts[i].z));
    }
    if (p.y > .05f) contact = 0.f;
    c *= (sky+bounce)*mix(.30f,1.f,extra)+sunColor*direct*sun*mix(.55f,1.f,extra);
    float gloss = pow(saturate(dot(n,normalize(V+key))),20.f);
    c += float3(.17f,.14f,.10f)*gloss*sheen*sun;
    c *= 1.f-contact*float3(.62f,.58f,.48f);
    return float4(cAir(c,range,0.f),1.f);
}
