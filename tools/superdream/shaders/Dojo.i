using namespace metal;
constant float3 key = float3(.38630f,.81552f,-.42922f);
constant float3 sunColor = float3(1.42f,1.18f,.84f);
constant float3 skyColor = float3(.34f,.47f,.76f);
constant float3 bounceColor = float3(.40f,.27f,.13f);
constant float3 deckSun = float3(1.12f,1.03f,.82f), deckShade = float3(.50f,.455f,.47f);
constant float3 skyGlow = float3(.40f,.68f,.95f);
constant float3 paleGlow = float3(.21f,.105f,-.03f);
constant float2 middle = float2(10.f,15.f);
constant float courtIn = 2.92f, courtOut = 3.70f;
constant float2 lane = float2(.8f,-.6f);
constant float3 indigo = float3(.020f,.075f,.165f), jade = float3(.030f,.36f,.33f), cream = float3(.86f,.72f,.48f), coral = float3(.70f,.105f,.045f);
static inline float dice(float2 c) {
    uint2 u = uint2(int2(floor(c))+65536)*1664525u+1013904223u;
    u.x += u.y*1664525u; u.y += u.x*1664525u;
    u ^= u>>16;
    u.x += u.y*1664525u;
    return float((u.x^(u.x>>16))&0xffffffu)/16777216.f;
}
static inline float cloud(float2 p) {
    float2 c = floor(p), f = p-c;
    f = f*f*(3.f-2.f*f);
    return mix(mix(dice(c),dice(c+float2(1,0)),f.x),mix(dice(c+float2(0,1)),dice(c+1.f),f.x),f.y);
}
static inline float band(float x, float lo, float hi, float w) {
    w = max(w,1e-4f);
    return saturate((min(x+.5f*w,hi)-max(x-.5f*w,lo))/w);
}
static float sunlight(float3 p, float3 n, constant float4x4 &sun, depth2d<float> depth) {
    constexpr sampler cmp(coord::normalized, filter::linear, compare_func::less_equal, address::clamp_to_edge);
    float3 q = (sun*float4(p+n*.022f+float3(0,.012f,0),1)).xyz;
    float2 st = q.xy*float2(.5f,-.5f)+.5f;
    if (any(st < 0.f) || any(st > 1.f)) return 1.f;
    float2 o = float2(.00074f,.00031f);
    return .2f*(depth.sample_compare(cmp,st,q.z-.0005f)
        +depth.sample_compare(cmp,st+o,q.z-.0005f)+depth.sample_compare(cmp,st-o,q.z-.0005f)
        +depth.sample_compare(cmp,st+float2(-o.y,o.x),q.z-.0005f)+depth.sample_compare(cmp,st-float2(-o.y,o.x),q.z-.0005f));
}
static inline float standing(float2 p, constant float4 *contacts) {
    float o = 0;
    for (int i = 0; i < 4; ++i) {
        float2 d = p-contacts[i].xy;
        o = max(o,contacts[i].w*exp(-dot(d,d)*contacts[i].z));
    }
    return o;
}
static float grain(float2 q, float seed, float w) {
    float bend = .10f*cloud(float2(q.x*.9f,seed*7.1f))+.05f*cloud(float2(q.x*2.6f,seed*3.7f));
    float broad = cloud(float2(q.x*.55f+seed*9.f,(q.y+bend)*15.f))-.5f;
    float line = cloud(float2(q.x*1.1f-seed*5.f,(q.y+bend)*46.f))-.5f;
    float pore = cloud(float2(q.x*6.f,q.y*150.f+seed*31.f))-.5f;
    return .60f*broad*(1.f-smoothstep(.015f,.033f,w))+.62f*line*(1.f-smoothstep(.005f,.012f,w))+.24f*pore*(1.f-smoothstep(.0014f,.0034f,w));
}
static float rings(float2 q, float seed, float space, float w) {
    float bow = .050f*cloud(float2(q.x*.42f+seed*17.f,q.y*2.3f+seed*29.f))+.007f*cloud(float2(q.x*2.1f+seed*7.f,q.y*9.f));
    float h = (q.y+bow)/space+seed*61.f, id = floor(h), f = h-id;
    float one = dice(float2(id,seed*977.f)), a = w/space;
    float run = smoothstep(.30f,.62f,cloud(float2(q.x*.8f+one*37.f,id*3.7f)));
    float wide = mix(.07f,.19f,one)*run, line = band(f,.5f-wide,.5f+wide,a);
    return line*mix(.45f,1.f,one)*(1.f-smoothstep(.35f,.9f,a));
}
struct Plank { float seed, gap, lip, peg; float2 q; };
static Plank plank(float2 p, float wide, float len, float w) {
    Plank k;
    float row = floor(p.y/wide), v = p.y-row*wide;
    float slide = len*fract(row*.381966f+.17f), col = floor((p.x+slide)/len), u = p.x+slide-col*len;
    k.seed = dice(float2(col+57.f,row+113.f));
    k.q = float2(u+col*len,v);
    float side = min(v,wide-v), end = min(u,len-u);
    k.gap = max(band(side,-1.f,.0055f,w),band(end,-1.f,.0050f,w));
    k.lip = band(v,.0055f,.0175f,w)-.8f*band(wide-v,.0055f,.0150f,w);
    float2 d = float2(end-.075f,abs(v-.5f*wide)-.27f*wide);
    k.peg = 1.f-smoothstep(.0150f-.5f*w,.0150f+.5f*w,length(d));
    return k;
}
static float3 waveScales(float2 q, float w) {
    const float wide = .4636f, step = .150f;
    float3 c = indigo;
    for (int row = 3; row >= 0; --row) {
        float2 d = q-float2(0.f,float(row)*step-.10f);
        d.x -= wide*(.5f*float(row&1));
        d.x -= wide*round(d.x/wide);
        float r = length(d)/(.5f*wide), a = w/(.5f*wide);
        float in = band(r,-1.f,1.f,a);
        if (in <= 0.f) continue;
        float3 s = mix(indigo,jade*.62f,band(r,.60f,.83f,a));
        s = mix(s,cream,band(r,.89f,.985f,a));
        s = mix(s,jade,band(r,.27f,.50f,a));
        c = mix(c,s,in);
    }
    return c;
}
static float3 deck(float3 p, float w, float across, float3 V, float open, float sun, float contact) {
    float2 q = p.xz-middle;
    float r = length(q);
    bool mat = r < .5f*(courtIn+courtOut);
    float2 local = mat ? float2(dot(q,lane),dot(q,float2(-lane.y,lane.x))+.14f) : q;
    Plank k = mat ? plank(local,.28f,2.9f,w) : plank(local,.44f,3.6f,w);
    float worn = cloud(p.xz*.55f)*.6f+cloud(p.xz*1.5f+9.f)*.4f;
    float g = grain(k.q,k.seed,w);
    float3 wood = mat ? mix(float3(.54f,.235f,.072f),float3(.70f,.350f,.125f),.28f+.44f*k.seed+.35f*(worn-.5f))
                      : mix(float3(.53f,.325f,.175f),float3(.74f,.520f,.315f),.20f+.55f*k.seed+.55f*(worn-.5f));
    float3 c = wood*(1.f+(mat ? .30f : .16f)*g);
    if (!mat) c *= 1.f-float3(.25f,.33f,.38f)*rings(k.q,k.seed,.031f,across);
    c = mix(c,c*float3(.34f,.25f,.24f),k.peg*(mat ? .0f : .75f));
    float paint = 0.f;
    float3 ink = 0.f;
    float d = r-courtIn;
    if (d > -.05f && d < courtOut-courtIn+.05f) {
        float turn = atan2(q.y,q.x)*3.32035f;
        ink = indigo;
        ink = mix(ink,cream,band(d,.018f,.044f,w));
        ink = mix(ink,coral,band(d,.062f,.150f,w));
        ink = mix(ink,cream,band(d,.166f,.180f,w));
        float field = band(d,.180f,.610f,w);
        if (field > 0.f) ink = mix(ink,waveScales(float2(turn,d-.180f),w),field);
        ink = mix(ink,cream,band(d,.610f,.626f,w));
        ink = mix(ink,coral,band(d,.642f,.736f,w));
        ink = mix(ink,cream,band(d,.750f,.766f,w));
        paint = band(d,0.f,courtOut-courtIn,w);
    } else if (r < .52f) {
        float turn = atan2(q.y,q.x), s = sin(3.f*turn+5.4f*pow(max(r,.001f)/.40f,.62f)+1.1f);
        float edge = s*r/3.f, a = band(edge,0.f,9.f,1.4f*w);
        ink = mix(indigo,cream,a);
        ink = mix(ink,cream,band(r,.372f,.396f,w));
        ink = mix(ink,coral,band(r,.396f,.455f,w));
        ink = mix(ink,indigo,band(r,.455f,.47f,w));
        ink = mix(ink,coral,band(r,-1.f,.062f,w));
        paint = band(r,-1.f,.47f,w);
    } else {
        float across = abs(dot(q,float2(-lane.y,lane.x)));
        paint = .72f*band(across,-1.f,.011f,w)*step(r,courtIn);
        ink = cream;
    }
    float thin = smoothstep(.52f,.86f,cloud(p.xz*2.7f+3.f)*.6f+cloud(k.q*float2(3.f,34.f))*.4f);
    c = mix(c,ink*(1.f+.34f*g),paint*(.96f-.09f*thin));
    float gap = k.gap*(1.f-.55f*paint);
    float slant = 1.f+.05f*(k.seed-.5f)+(mat ? .20f : .34f)*k.lip*(1.f-.5f*paint);
    float3 shade = c*deckShade*mix(.45f,1.f,open), light = c*deckSun*slant;
    float3 o = mix(shade,light,sun);
    float gloss = mat ? 1.f : .35f;
    float3 N = normalize(float3(.030f*(k.seed-.5f)+.05f*g,1.f,.030f*(dice(float2(k.seed*999.f,2.f))-.5f)));
    float rim = pow(1.f-saturate(dot(N,V)),4.f);
    o += skyGlow*rim*.30f*gloss*(.5f+.5f*sun)*open;
    o += sunColor*pow(saturate(dot(N,normalize(V+key))),44.f)*.11f*gloss*sun;
    o = mix(o,o*float3(.17f,.12f,.13f),gap);
    return o*(1.f-contact*float3(1.f,.93f,.76f));
}
static float3 board(float2 uv, float w) {
    int kind = int(uv.x*.125f);
    float up = uv.x-8.f*float(kind), a = uv.y-.9f, e = abs(a);
    float3 gold = float3(.84f,.42f,.055f), honey = float3(.52f,.25f,.08f), sea = float3(.030f,.42f,.36f), navy = float3(.014f,.075f,.20f);
    float3 c = cream;
    if (kind == 0) {
        c = mix(c,sea,band(up,1.32f,1.43f,w));
        c = mix(c,gold,band(up,1.46f,1.54f,w));
        c = mix(c,coral,band(up,1.57f,9.f,w));
    } else if (kind == 1) {
        float r = .055f+.035f*sin(up*1.5f);
        c = mix(sea,coral,band(e,-1.f,r+.040f,w));
        c = mix(c,cream,band(e,-1.f,r,w));
    } else {
        float v = up+.55f*e;
        c = mix(gold,navy,band(v,-1.f,.92f,w));
        c = mix(c,cream,band(v,.92f,1.00f,w));
        c = mix(c,coral,band(v,1.04f,1.16f,w));
    }
    return kind == 1 ? c : mix(c,honey,band(e,-1.f,.0075f,w));
}
void dojoVertex(thread float3 &p, thread float3 &n, uint kind, float2 uv, float wind, float tree, float t, bool casting) {
    if (kind == 74) {
        if (casting && uv.y < 3.95f) p = float3(0,-900,0);
        return;
    }
    float phase = wind*.024639942f;
    if (uv.y < 0.f) {
        float2 pin = float2(uv.x,-uv.y);
        float quick = step(200.f,wind);
        float a = mix(.055f,.26f,quick)*(sin(t*mix(1.9f,4.4f,quick)+phase)-sin(phase));
        float s = sin(a), c = cos(a);
        float2x2 turn = float2x2(c,s,-s,c);
        p.xy = pin+turn*(p.xy-pin);
        n.xy = turn*n.xy;
        return;
    }
    float far = tree/255.f, run = uv.x*2.1f+uv.y*2.7f+phase;
    float a = sin(1.9f*t-run)-sin(-run), b = sin(3.4f*t-1.7f*run)-sin(-1.7f*run);
    p += far*float3(.05f*a,.012f*b,.16f*a+.06f*b);
    n = normalize(normalize(n)+far*float3(.35f*a,0.f,.18f*b));
}
float3 dojoSurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra, float3 eye, float t,
                   constant float4x4 &sunView, constant float4 *contacts, depth2d<float> depth) {
    float3 to = eye-p;
    float range = length(to);
    float foot = clamp(max(length(dfdx(p)),length(dfdy(p))),.0002f,.2f);
    float3 V = to/range;
    extra /= 255.f;
    float sun = sunlight(p,kind == 75 && uv.y >= 0.f && dot(n,key) < 0.f ? -n*2.f : n,sunView,depth);
    if (kind == 74 && uv.y < 3.95f) return deck(p,foot,clamp(length(float2(dfdx(p.z),dfdy(p.z))),.0002f,.2f),V,extra,sun,standing(p.xz,contacts));
    if (kind == 75 && uv.y >= 0.f) {
        float3 N = dot(n,V) < 0.f ? -n : n;
        float weave = (cloud(uv*float2(230.f,40.f))+cloud(uv*float2(40.f,230.f))-1.f)*(1.f-smoothstep(.0008f,.0021f,foot));
        float slub = cloud(float2(uv.x*5.f,uv.y*60.f))-.5f;
        if (uv.x > 7.f) {
            float up = .78f-uv.y, w = max(foot,.0006f);
            float3 hem = waveScales(float2(uv.x,up*1.75f-.02f),w*1.75f);
            pigment = mix(pigment,hem,band(up,-1.f,.262f,w));
            pigment = mix(pigment,cream,band(up,.262f,.280f,w));
            pigment = mix(pigment,coral,band(up,.292f,.306f,w));
        }
        else if (uv.x > 3.5f) {
            float u = uv.x-4.f, k = (2.35f-uv.y)/.62f+.42f*sin((u-.31f)*5.2f+.6f)-.35f*(u-.31f), w = max(foot,.0006f)*1.9f;
            float3 dye = pigment;
            pigment = mix(dye,dye*.55f,band(k,-9.f,.86f,w));
            pigment = mix(pigment,cream,band(k,.86f,.98f,w));
            pigment = mix(pigment,mix(dye,cream,.38f),band(k,1.08f,1.30f,w));
            pigment = mix(pigment,cream,max(band(k,1.38f,1.43f,w),band(min(u,.62f-u),-1.f,.022f,w*.6f)));
        }
        else if (uv.x > 1.5f) {
            float w = max(foot,.0006f);
            pigment = mix(pigment,cream,max(band(uv.y,.52f,.74f,w),band(uv.y,1.18f,1.40f,w)));
        }
        float3 c = pigment*(1.f+.10f*weave+.09f*slub*(1.f-smoothstep(.004f,.008f,foot)));
        float direct = saturate(.30f+.75f*dot(N,key)), through = saturate(-dot(N,key))*.62f;
        float3 cool = c*(skyColor*(.62f+.38f*N.y)+bounceColor*.5f+paleGlow*smoothstep(.20f,.46f,pigment.b));
        return cool+c*sunColor*(direct+through*float3(1.05f,.92f,.70f))*sun;
    }
    float3 c = pigment, N = n;
    float gloss = .05f, tight = 24.f;
    if (kind == 75) {
        float crease = cloud(float2(p.x*7.f+p.z*5.f,p.y*22.f))-.5f, pore = cloud(float2(p.x+p.z,p.y)*95.f)-.5f;
        c *= 1.f+.13f*crease+.10f*pore*(1.f-smoothstep(.0022f,.005f,foot));
        gloss = .16f; tight = 16.f;
    } else {
        uint make = uint(uv.y*.25f);
        float a = uv.y-4.f*float(make), g;
        if (make == 1) {
            g = grain(float2(uv.x,a),floor(pigment.r*97.f)*.13f,foot);
            c *= 1.f+.30f*g;
            c *= 1.f-float3(.26f,.33f,.36f)*rings(float2(uv.x,a),fract(floor(pigment.r*97.f)*.137f),.034f,foot);
            float split = cloud(float2(uv.x*.7f+3.f,a*47.f));
            c *= 1.f-.42f*smoothstep(.88f,.93f,split)*(1.f-smoothstep(.006f,.016f,foot));
            float facet = cloud(float2(uv.x*3.4f,a*9.f))-.5f;
            N = normalize(N+.10f*facet*float3(1.f,0.f,-1.f));
        } else if (make == 2 || make == 6) {
            if (make == 6) c = board(float2(uv.x,a),max(foot,.0005f));
            g = grain(float2(uv.x,a),.37f,foot);
            c *= 1.f+(make == 2 ? .16f : .07f)*g;
            float rub = smoothstep(.70f,.90f,cloud(float2(uv.x*2.6f,a*17.f)));
            if (make == 2) c = mix(c,c*1.35f+float3(.030f,.018f,.008f),.45f*rub);
            gloss = make == 2 ? .20f : .42f; tight = make == 2 ? 34.f : 90.f;
        } else if (make == 3) {
            float s = fract(a*3.f+uv.x*7.5f), near = 1.f-smoothstep(.010f,.022f,foot);
            float round = sin(M_PI_F*s);
            c *= mix(.82f,.40f+.68f*sqrt(max(round,0.f)),near);
            c *= 1.f+.26f*(cloud(float2(s*7.f,uv.x*26.f+a*40.f))-.5f)*(1.f-smoothstep(.005f,.012f,foot));
            gloss = 0.f;
        } else if (make == 4) {
            float2 dent = float2(cloud(float2(uv.x,a)*17.f),cloud(float2(uv.x,a)*17.f+31.f))-.5f;
            N = normalize(N+.22f*float3(dent.x,0.f,dent.y));
            float3 R = reflect(-V,N);
            c = c*(.60f+.75f*mix(float3(.50f,.42f,.34f),float3(.85f,1.f,1.12f),smoothstep(-.25f,.55f,R.y)));
            gloss = 1.0f; tight = 30.f;
        } else if (make == 7) {
            float2 q = float2(uv.x,a-.5f);
            float r = length(q), turn = atan2(q.y,q.x);
            float h = (r+.004f*cloud(float2(turn*2.f,r*30.f)))/.0135f, one = dice(float2(floor(h),pigment.g*311.f));
            float near = 1.f-smoothstep(.004f,.012f,foot);
            c *= 1.f-float3(.34f,.42f,.46f)*near*band(fract(h),.34f,.34f+.22f+.25f*one,foot/.0135f);
            float check = abs(fract(turn*.7958f+.17f)-.5f)*r/.7958f;
            c *= 1.f-.6f*band(check,-1.f,.0022f*(1.f-smoothstep(.02f,.09f,r)),foot);
            gloss = 0.f;
        } else if (make == 5) {
            float hoop = abs(fract(uv.x*17.f)-.5f), breathe = 1.f+.05f*sin(t*2.3f+p.x*3.f);
            float heart = .62f+.60f*saturate(dot(n,V));
            c *= heart*breathe*(1.f-.24f*smoothstep(.40f,.48f,hoop))*1.45f;
            return c;
        }
    }
    float direct = saturate(.10f+1.02f*dot(N,key));
    sun *= smoothstep(-.02f,.20f,dot(n,key));
    float3 ambient = (skyColor*(.62f+.38f*N.y)+bounceColor*saturate(.72f-.52f*N.y)+paleGlow*smoothstep(.20f,.46f,c.b)*(1.f-.6f*saturate(N.y)))*mix(.32f,1.f,extra);
    float shine = pow(saturate(dot(N,normalize(V+key))),tight)*gloss;
    float rim = pow(1.f-saturate(dot(N,V)),4.f)*min(gloss,.45f);
    return c*(ambient+sunColor*direct*sun)+sunColor*shine*sun+skyGlow*rim*.45f*extra;
}
