using namespace metal;
constant float3 key = float3(.38630f,.81552f,-.42922f);
constant float3 sunColor = float3(1.36f,1.06f,.68f);
constant float3 dayColor = float3(.36f,.45f,.56f);
constant float3 deepColor = float3(.120f,.122f,.215f);
constant float3 bounceColor = float3(.34f,.15f,.10f);
constant float3 riverGlow = float3(.030f,.235f,.250f);
constant float3 riverColor = float3(.012f,.46f,.47f);
constant float3 riverDeep = float3(.004f,.190f,.345f);
constant float2 middle = float2(10,15);
constant float stagePool = 6.9f, grottoPool = 4.4f, basinPool = 2.9f, returnPool = 3.0f, spurPool = 3.1f;
constant float2 grotto = float2(2.2f,-16.6f), basins = float2(6.9f,-9.3f), returning = float2(-1.7f,10.4f), spur = float2(8.0f,-3.3f);
constant float3 lamps[4] = {float3(-3.6f,.9f,-7.7f),float3(9.3f,1.5f,-5.6f),float3(-8.3f,1.3f,-2.2f),float3(8.3f,1.0f,4.6f)};
constant float3 lampColor[4] = {float3(.03f,.36f,.38f),float3(.46f,.21f,.05f),float3(.23f,.14f,.48f),float3(.03f,.36f,.38f)};
static inline float hash1(float3 c) {
    uint3 u = uint3(int3(c)+65536)*uint3(1664525u,22695477u,1013904223u);
    uint h = u.x^(u.y>>3)^(u.z<<5)^(u.y*7u);
    h = (h^(h>>15))*2246822519u;
    h = (h^(h>>13))*3266489917u;
    return float((h^(h>>16))&0xffffffu)/16777215.f;
}
static float4 relief(float3 p) {
    float3 i = floor(p), f = p-i;
    float3 u = f*f*f*(f*(f*6.f-15.f)+10.f), d = 30.f*f*f*(f*(f-2.f)+1.f);
    float a = hash1(i), b = hash1(i+float3(1,0,0)), c = hash1(i+float3(0,1,0)), e = hash1(i+float3(1,1,0));
    float g = hash1(i+float3(0,0,1)), h = hash1(i+float3(1,0,1)), k = hash1(i+float3(0,1,1)), l = hash1(i+float3(1,1,1));
    float k1 = b-a, k2 = c-a, k3 = g-a, k4 = a-b-c+e, k5 = a-c-g+k, k6 = a-b-g+h, k7 = -a+b+c-e+g-h-k+l;
    return float4(a+k1*u.x+k2*u.y+k3*u.z+k4*u.x*u.y+k5*u.y*u.z+k6*u.z*u.x+k7*u.x*u.y*u.z,
                  d*float3(k1+k4*u.y+k6*u.z+k7*u.y*u.z,k2+k5*u.z+k4*u.x+k7*u.z*u.x,k3+k6*u.x+k5*u.y+k7*u.x*u.y));
}
static inline float3 flat3(float2 p, float z) { return float3(p.x,z,p.y); }
static inline float2 toss(float2 c) { return float2(hash1(float3(c,3)),hash1(float3(c,17))); }
static float causticNet(float2 p, float t) {
    p += .16f*float2(sin(p.y*2.1f+t*.8f),sin(p.x*2.6f-t*.7f));
    float2 cell = floor(p), f = p-cell;
    float a = 9.f, b = 9.f;
    for (int y = -1; y <= 1; ++y) for (int x = -1; x <= 1; ++x) {
        float2 o = float2(x,y), d = o+.5f+.40f*sin(t+6.2832f*toss(cell+o))-f;
        float e = dot(d,d);
        if (e < a) { b = a; a = e; } else b = min(b,e);
    }
    float wall = sqrt(b)-sqrt(a);
    return exp2(-13.f*wall)+.42f*exp2(-3.6f*wall);
}
struct Cell { float edge; float2 to, from, id; };
static Cell cellAt(float2 p) {
    float2 c = floor(p), f = p-c, na = 9.f, nb = 9.f, id = 0.f;
    float a = 99.f, b = 99.f;
    for (int y = -1; y <= 1; ++y) for (int x = -1; x <= 1; ++x) {
        float2 o = float2(x,y), d = o+.12f+.76f*toss(c+o)-f;
        float e = dot(d,d);
        if (e < a) { b = a; nb = na; a = e; na = d; id = c+o; }
        else if (e < b) { b = e; nb = d; }
    }
    float2 to = nb-na;
    float l = max(length(to),.05f);
    return Cell((b-a)/(2.f*l),to/l,-na,id);
}
static inline float bedding(float3 q) {
    float b = q.y*1.05f+.26f*sin(.37f*q.x+.9f)+.20f*sin(.46f*q.z+2.1f)+.07f*sin(1.3f*q.x+.9f*q.z);
    return b+.16f*sin(2.7f*b);
}
static float shadowed(float3 p, float3 n, constant float4x4 &sun, depth2d<float> depth) {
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
static float throughRoof(float3 q, float soft) {
    float2 g = q.xz-key.xz/key.y*q.y;
    float rag = relief(flat3(g*.62f,4.f)).x+.45f*relief(flat3(g*1.9f,9.f)).x-.72f;
    float a = length(g*float2(.92f,1.f)-float2(.2f,-.1f))+1.5f*rag, b = length(g-grotto)+1.7f*rag, c = length((g-basins)*float2(.8f,1.f))+1.6f*rag;
    float d = length((g-returning)*float2(.7f,1.f))+1.6f*rag;
    float e = length((g-spur)*float2(.85f,1.f))+1.2f*rag;
    a = min(a,e+stagePool-spurPool);
    return max3(1.f-smoothstep(stagePool-soft,stagePool+soft,a),1.f-smoothstep(grottoPool-soft,grottoPool+soft,b),max(1.f-smoothstep(basinPool-soft,basinPool+soft,c),1.f-smoothstep(returnPool-soft,returnPool+soft,d)));
}
static float3 caveAir(float3 q, float3 n, float open) {
    float3 a = float3(1.6f,9.f,-3.2f)-q, b = float3(3.6f,9.f,-18.f)-q;
    float da = dot(a,a), db = dot(b,b);
    float fill = (.44f+.56f*dot(n,a/sqrt(da)))*78.f/(48.f+da)+(.44f+.56f*dot(n,b/sqrt(db)))*62.f/(38.f+db);
    float3 s = float3(0,-.4f,0)-q;
    float ds = dot(s,s);
    float warm = max(.30f+.70f*dot(n,s/sqrt(ds+.01f)),0.f)*20.f/(18.f+ds);
    float3 c = deepColor*(.74f+.26f*n.y)+dayColor*max(fill,0.f)+bounceColor*warm;
    c += riverGlow*exp2(-1.05f*max(q.y+.24f,0.f))*(.80f-.45f*n.y)*smoothstep(4.4f,6.2f,length(q.xz));
    c *= mix(.32f,1.f,open);
    for (int i = 0; i < 4; ++i) {
        float3 l = lamps[i]-q;
        float d = dot(l,l);
        c += lampColor[i]*(.55f+.45f*dot(n,l/sqrt(d+.02f)))*(.62f/(.75f+d))*mix(.5f,1.f,open);
    }
    return c;
}
static float4 ammonite(float2 q, float foot) {
    const float growth = .1103f, last = 4.05f;
    float r = max(length(q),.035f), around = atan2(q.y,q.x);
    float turns = (log(r/last)/growth-around)/6.283185f;
    float n = ceil(turns), w = 1.f-(n-turns);
    float angle = around+6.283185f*n;
    float here = 1.f-smoothstep(-1.9f,-.15f,angle);
    float tube = sqrt(saturate(4.f*w*(1.f-w)));
    float phase = angle*3.02f+1.9f*w*w-.5f*w;
    float cut = abs(fract(phase)-.5f);
    float tip = smoothstep(.10f,.30f,w)*(1.f-smoothstep(.95f,1.f,w));
    float rib = 1.f-tip*(1.f-smoothstep(.010f,.018f+foot*1.3f,cut*r*.33f));
    return float4(tube+.10f*rib,1.f-smoothstep(.020f,.026f+foot*1.4f,min(w,1.f-w)*r*.62f),rib,here*smoothstep(.05f,.20f,r));
}
static float3 stoneDetail(float3 q, thread float3 &n, float3 c, float level, float foot, float range) {
    float3 base = n;
    float wall = 1.f-smoothstep(.45f,.85f,abs(n.y));
    float4 a = relief(q*float3(.95f,.55f,.95f)+3.f);
    float4 b = relief(q*float3(3.1f,2.4f,3.1f)+a.x*1.4f);
    float4 e = relief(q*float3(9.7f,6.1f,9.7f)+7.f);
    float mid = 1.f-smoothstep(.05f,.20f,foot*3.1f), fine = 1.f-smoothstep(.04f,.16f,foot*9.7f);
    float calm = mix(1.f,.34f,(1.f-smoothstep(5.2f,6.3f,length(q.xz)))*smoothstep(-.8f,-.4f,q.y));
    float3 g = a.yzw*float3(.95f,.55f,.95f)*.16f+b.yzw*float3(3.1f,2.4f,3.1f)*.046f*mid+e.yzw*float3(9.7f,6.1f,9.7f)*.0065f*(1.f+1.3f*wall)*fine;
    n -= (g-base*dot(g,base))*calm*(1.f+.9f*wall*smoothstep(.4f,.9f,calm));
    c *= 1.f+calm*(.12f*(a.x-.5f)+.16f*(b.x-.5f)*mid+(.09f+.10f*wall)*(e.x-.5f)*fine);
    float lime = smoothstep(.10f,.24f,c.r-c.b);
    float cut = wall*(1.f-lime)*smoothstep(-.1f,.25f,q.y-level);
    if (cut > .01f) {
        float3 w = q+.10f*(a.x-.5f)+.055f*(b.xxx-.5f)+.016f*(e.x-.5f)*fine;
        float lift = bedding(w), id = floor(lift), f = lift-id;
        float pick = hash1(float3(id,2,5));
        float3 tone = pick < .36f ? float3(.86f,.90f,1.00f) : pick < .68f ? float3(1.16f,.98f,.96f) : float3(1.70f,1.30f,1.00f);
        float2 lean2 = (float2(hash1(float3(id,4,1)),hash1(float3(id,4,7)))-.5f)*2.2f;
        Cell k = cellAt((w.xz+lean2*w.y+.45f*(a.xz-.5f))*(.42f+.6f*pick)+id*float2(7.3f,3.1f));
        float3 own = float3(toss(k.id+id*13.f),hash1(float3(k.id,id+31.f)));
        float reach = 1.f/(.42f+.6f*pick), side = k.edge*reach, top = (1.f-f)*.95f, low = f*.95f;
        float thin = 1.f-smoothstep(.03f,.085f,foot);
        c *= mix(float3(1.f),tone*(.84f+.32f*own.z),cut);
        float leaf_ = fract(lift*(5.f+4.f*own.z)), lw = foot*9.f;
        c *= 1.f-.20f*cut*step(.5f,hash1(float3(id,9,1)))*(1.f-smoothstep(.10f,.10f+lw+.06f,leaf_))*(1.f-smoothstep(.02f,.05f,foot));
        float3 lean = float3(own.x-.5f,(own.y-.5f)*.6f,own.z-.5f)*.72f;
        float3 out = float3(k.to.x,0,k.to.y);
        out -= base*dot(out,base);
        float chip = .05f+.10f*b.x;
        float corner = 1.f-smoothstep(chip*.35f,chip,side), crown = 1.f-smoothstep(chip*.5f,chip*1.3f,top), belly = 1.f-smoothstep(.02f,.16f,low);
        n += cut*(lean+out*.75f*corner*thin+float3(0,1.05f*crown-.75f*belly,0)*thin);
        float aa = foot*1.3f, open_ = smoothstep(.56f,.70f,.62f*b.x+.55f*hash1(float3(floor(k.to*1.5f),id+dot(k.id,float2(3,7)))));
        float gap = max((1.f-smoothstep(.010f,.018f+aa,side))*open_,(1.f-smoothstep(.006f+.03f*b.x,.018f+.03f*b.x+aa,low))*smoothstep(.30f,.48f,b.x+.25f*a.x));
        c *= 1.f-.55f*gap*cut*mix(.45f,1.f,thin);
        c *= 1.f+cut*thin*(.34f*crown+.14f*corner*(.3f+.7f*b.x)*(1.f-gap));
    }
    float skinned = wall*lime*(1.f-smoothstep(.012f,.035f,foot));
    if (skinned > .01f) {
        float l = q.y*8.f+3.4f*a.x+2.6f*b.x, g = abs(fract(l)-.5f);
        c *= 1.f-.17f*skinned*(1.f-smoothstep(.02f,.05f+foot*9.f,g))*smoothstep(.42f,.6f,b.x);
    }
    float seep = relief(q*float3(2.3f,.16f,2.3f)+11.f).x;
    float run = smoothstep(.66f,.74f,seep)*wall*smoothstep(.2f,1.4f,q.y);
    c *= 1.f+.30f*run;
    n = normalize(n);
    return c;
}
static float3 stagePolish(float3 q, thread float3 &n, float3 c, float foot, thread float &gloss) {
    float2 at = q.xz-float2(-.05f,.12f);
    float4 w = relief(flat3(q.xz*.40f,41.f)), v = relief(flat3(q.xz*1.5f,47.f));
    float band = w.x*11.f+v.x*1.3f-min(q.y+.012f,0.f)*17.f, id = floor(band), f = band-id;
    float wide = max(.03f,foot*(length(w.yzw)*4.4f+3.f)*1.2f);
    float tone = mix(hash1(float3(id-1.f,5,9)),hash1(float3(id,5,9)),smoothstep(0.f,wide,f));
    float thread_ = smoothstep(0.f,wide,f)*(1.f-smoothstep(wide*1.5f,wide*4.f,f))*step(.55f,hash1(float3(id,8,2)));
    float bands = .95f*(1.f-smoothstep(.10f,.35f,foot*11.f));
    c *= mix(float3(1.f),mix(float3(.86f,.80f,.76f),float3(1.09f,1.08f,1.06f),tone),bands*.75f);
    c *= 1.f+.10f*thread_*bands;
    float grainy = 1.f-smoothstep(.007f,.019f,foot);
    if (grainy > .01f) {
        float3 z = float3(.80f*q.x+.60f*q.z,q.y,.80f*q.z-.60f*q.x);
        float4 s = relief(z*46.f+.8f*v.yzw), r = relief(z*17.f+s.yzw*.12f);
        c *= 1.f+grainy*(.085f*(s.x-.5f)+.075f*(r.x-.5f));
        c = mix(c,c*float3(.74f,.67f,.76f),.60f*grainy*smoothstep(.66f,.76f,s.x)*smoothstep(.42f,.6f,r.x));
        n = normalize(n-(s.yzw*.030f+r.yzw*.030f)*grainy*float3(1,0,1));
    }
    float4 e1 = relief(flat3(q.xz*.72f+.10f*v.yw,61.f)), e2 = relief(flat3(q.xz*1.9f+.12f*v.yw,67.f));
    float v1 = abs(e1.x-.5f)/max(length(e1.yw)*.72f,.12f), v2 = abs(e2.x-.52f)/max(length(e2.yw)*1.9f,.3f);
    float some = smoothstep(.44f,.60f,v.x), others = smoothstep(.52f,.66f,w.x);
    c = mix(c,c*float3(.56f,.47f,.60f),.62f*some*(1.f-smoothstep(.002f,.005f+foot,v1)));
    c = mix(c,c*1.20f+.05f,.40f*others*some*(1.f-smoothstep(.002f,.005f+foot,v2)));
    float damp = smoothstep(.0f,.02f+foot,.30f*(length(q.xz)-4.05f)+.70f*(w.x-.5f)+.30f*(v.x-.5f)-.04f);
    c *= mix(float3(1.f),float3(.76f,.72f,.80f),damp);
    gloss = max(gloss,.30f+.55f*damp);
    float4 k = ammonite(at,foot);
    if (k.w <= 0.f) return c;
    const float e = .010f;
    float fine = k.w*(1.f-smoothstep(.012f,.04f,foot));
    float2 g = (float2(ammonite(at+float2(e,0),foot).x,ammonite(at+float2(0,e),foot).x)-k.x)/e;
    g *= .030f*min(length(at)*.42f,1.f)*fine;
    g = clamp(g,-.36f,.36f);
    n = normalize(n-float3(g.x,0,g.y));
    float4 cloud = relief(flat3(at*1.7f,31.f));
    float3 opal = mix(float3(.030f,.30f,.31f),float3(.20f,.10f,.30f),smoothstep(.34f,.66f,cloud.x));
    c *= mix(float3(1.f),mix(float3(.52f,.42f,.52f),float3(1.03f,1.02f,1.01f),k.z),.62f*k.w*(1.f-smoothstep(.10f,.20f,foot*4.f)));
    c = mix(c,opal,.72f*k.y*k.w);
    gloss = max(gloss,(.45f+.30f*k.y)*k.w);
    return c;
}
static float3 river(float3 q, float3 under, float drop, float level, float3 V, float range, float t, float lit, float open) {
    float2 at = q.xz+V.xz/max(V.y,.14f)*drop;
    float main = 1.f-smoothstep(-.20f,-.10f,level);
    float2 flow = float2(.05f,.30f)*main+.03f;
    float4 a = relief(float3(at.x*.9f-t*flow.x,t*.13f,at.y*.62f-t*flow.y));
    float4 b = relief(float3(at.x*2.7f+a.x*1.8f-t*flow.x*2.f,t*.24f+5.f,at.y*1.9f-t*flow.y*1.7f));
    float4 d = relief(float3(at.x*7.1f+b.x*1.2f,t*.40f+9.f,at.y*5.3f-t*flow.y*4.f));
    float near = 1.f-smoothstep(9.f,30.f,range);
    float2 slope = (a.yw*.055f+b.yw*.070f+d.yw*.040f*near)*mix(.55f,1.f,main);
    float3 N = normalize(float3(-slope.x,1.f,-slope.y));
    float path = drop*(1.f+.55f/max(V.y,.30f));
    float veil = 1.f-exp(-.95f*path);
    float3 clear = exp(-float3(1.65f,.26f,.24f)*path);
    float3 body = mix(riverColor,riverDeep,smoothstep(.35f,1.75f,path+.5f*(a.x-.5f)));
    float bright = mix(.66f,1.10f,lit)*mix(.55f,1.f,open);
    body *= mix(float3(.7f,1.10f,1.16f),float3(1.f),lit);
    float3 c = under*clear*(1.f-.72f*veil)+body*veil*bright*(1.f+2.1f*(slope.x-slope.y));
    float3 R = reflect(-V,N);
    float3 hole = normalize(float3(1.6f,9.f,-3.2f)-float3(at.x,level,at.y));
    float3 far = normalize(float3(3.2f,7.f,-18.f)-float3(at.x,level,at.y));
    float3 mirror = deepColor*1.25f+float3(.05f,.10f,.10f)*saturate(R.y);
    mirror += dayColor*(.55f*smoothstep(.86f,.99f,dot(R,hole))+1.2f*smoothstep(.70f,.97f,dot(R,far)));
    float fresnel = .025f+.75f*pow(1.f-saturate(dot(N,V)),4.2f);
    c = mix(c,mirror,min(fresnel,.38f));
    float4 s = relief(float3(at.x*33.f+b.x*3.f,t*.9f,at.y*41.f-t*flow.y*9.f));
    c += float3(.95f,.86f,.66f)*smoothstep(.86f,.93f,s.x)*smoothstep(.52f,.72f,b.x)*lit*smoothstep(11.f,14.f,range)*(1.f-smoothstep(15.f,22.f,range))*.7f;
    float churn = 1.f-smoothstep(.6f,4.6f,length((at-float2(2.9f,-22.3f))*float2(.75f,1.f)));
    float feet = min(min(length((at-float2(7.3f,-8.1f))*float2(.8f,1.f)),length((at-float2(-.4f,19.2f))*float2(.8f,1.f))),min(length(at-float2(-12.6f,1.5f)),length(at-float2(10.6f,11.f))));
    churn = max(churn,1.f-smoothstep(.2f,2.0f,feet));
    if (churn > 0.f) {
        float4 z = relief(float3(at.x*15.f+d.x*2.f,t*.7f,at.y*13.f-t*1.2f));
        float froth = 1.30f*churn-1.16f+.62f*b.x+.50f*d.x+.26f*z.x, aa = .03f+range*.004f;
        float cover_ = smoothstep(.0f,aa,froth), thick = saturate(froth*2.4f);
        float3 foam = mix(float3(.34f,.72f,.80f),float3(.98f,1.f,.96f),saturate(.25f+.75f*thick+.55f*(z.x-.5f)-.22f*(d.y+d.w)));
        c = mix(c,foam*mix(float3(.60f,.76f,.90f),float3(1.f),lit),cover_*.93f);
        float2 fromFall = (at-float2(2.9f,-22.3f))*float2(.75f,1.f);
        float ring = min(length(fromFall),feet), wave_ = abs(fract(ring*1.7f-t*.45f+.5f*a.x)-.5f);
        float ringed = (1.f-smoothstep(.05f,.05f+aa*2.f,wave_))*smoothstep(.42f,.58f,b.x)*smoothstep(.02f,.4f,churn)*(1.f-cover_);
        c = mix(c,float3(.62f,.93f,.92f)*mix(.7f,1.f,lit),.55f*ringed);
    }
    float lip = drop+.030f*(b.x-.5f);
    c = mix(c,float3(.56f,.86f,.82f)*mix(.42f,1.f,lit),.55f*smoothstep(.30f,.62f,b.x)*(1.f-smoothstep(.006f,.020f+range*.0006f,lip)));
    return c;
}
void cavernVertex(thread float3 &p, uint kind, float2 uv, float wind, float t, bool casting) {
    bool plant = kind == 64 && uv.y > 1.5f;
    if (casting && ((kind == 64 && !plant && wind > .5f) || (kind == 65 && (uv.y > 1.5f || uv.y < 0.f)))) {
        p = float3(0,-900,0);
        return;
    }
    if (plant) {
        float phase = wind*.024639942f;
        float a = sin(.8f*t+phase)-sin(phase), b = sin(1.9f*t+2.3f*phase)-sin(2.3f*phase);
        p += uv.x*float3(a+.3f*b,-.22f*a,.55f*a-.28f*b);
    }
}
float3 cavernSurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra, float3 eye, float t,
                     constant float4x4 &sunView, constant float4 *contacts, depth2d<float> depth) {
    float3 to = eye-p;
    float range = length(to);
    float3 V = to/range, q = p-float3(middle.x,0,middle.y);
    float open = extra/255.f;
    float3 lens = eye-float3(middle.x,.6f,middle.y);
    float away = length(lens);
    if (away > 7.f && q.y > .9f && dot(q-float3(0,.6f,0),lens) > away*min(6.6f,away-.4f)) discard_fragment();
    if (kind == 65) {
        if (uv.y < -.5f) {
            return mix(float3(.62f,.86f,.98f),float3(.24f,.60f,.96f),smoothstep(0.f,4.f,length(q.xz-float2(5,-6))));
        }
        if (uv.y > 1.5f) {
            float fall = uv.y-2.f, x = uv.x, out = pigment.x, down = pigment.y, front = step(.5f,pigment.z);
            float stretch = sqrt(fall+.25f)*1.7f;
            x += .10f*(relief(float3(x*1.3f,stretch*.8f-t*.5f,29.f+front*9.f)).x-.5f);
            float4 a = relief(float3(x*4.6f,stretch*1.1f-t*1.25f,2.f+front*5.f)), b = relief(float3(x*13.f+a.x*.8f,stretch*1.7f-t*2.3f,7.f+front*5.f));
            float4 d = relief(float3(x*37.f+b.x,stretch*2.3f-t*3.2f,13.f+front*5.f));
            float fine = 1.f-smoothstep(16.f,42.f,range), aa = .02f+range*.0022f;
            float body_ = .42f*a.x+.36f*b.x+.22f*mix(.5f,d.x,fine);
            float ragged = out+.62f*(.5f-body_)+.30f*(.5f-b.x)*(.4f+down);
            float hold = front > .5f ? body_-.47f-.10f*down-.30f*max(out-.6f,0.f) : .86f-ragged;
            hold = min(hold,1.04f-down-.34f*(.5f-.5f*b.x-.5f*a.x)-.10f*out);
            if (hold < 0.f) discard_fragment();
            float white = .20f*a.x+.40f*b.x+.40f*mix(.5f,d.x,fine);
            float3 m = normalize(n+float3(a.y*.10f+b.y*.10f+d.y*.05f*fine,0,0));
            float lit = throughRoof(q,.09f), foot_ = smoothstep(.72f,1.f,down+.25f*(b.x-.5f));
            float3 air = caveAir(q,m,1.f);
            float thread_ = smoothstep(.50f-aa,.50f+aa*2.f,white);
            float bright_ = smoothstep(.60f-aa,.60f+aa,white);
            float rim = 1.f-smoothstep(.0f,.05f+aa,hold);
            float foam = saturate(.62f*thread_+.38f*bright_+.45f*foot_+.35f*rim+.18f*front);
            float3 body = mix(float3(.035f,.36f,.44f),float3(.80f,.95f,.96f),foam);
            body *= .82f+.36f*a.x;
            return body*(air*1.15f+float3(.12f,.20f,.21f)+sunColor*float3(.80f,.92f,1.2f)*lit*(.20f+.28f*saturate(dot(m,key))+.24f*foam*foam));
        }
        float3 N = n, R = reflect(-V,N), T = refract(-V,N,.66f);
        float facing = saturate(dot(N,V));
        float lit = throughRoof(q,.09f)*shadowed(p,n,sunView,depth);
        float3 inside = q+T*.16f;
        float4 v = relief(inside*float3(3.1f,1.1f,3.1f)+19.f);
        float plane = smoothstep(.47f,.53f,fract(dot(inside,float3(2.1f,.55f,1.7f))));
        float height = saturate(uv.y);
        float3 deep = pigment*pigment*.75f;
        float3 c = mix(deep,pigment,saturate(.16f+.70f*height+.34f*(plane-.5f)+.5f*(v.x-.5f)));
        float held = .22f+.62f*height*height;
        float3 air = caveAir(q,N,open);
        c = c*(air*.72f+held)+pigment*sunColor*lit*(.18f+.55f*saturate(dot(N,key))+.30f*saturate(dot(-N,key)));
        c = mix(c,pigment*1.15f+.05f,.36f*pow(1.f-facing,3.f));
        float edge = 1.f-smoothstep(.010f+range*.0005f,.026f+range*.0013f,uv.x);
        c = mix(c,mix(pigment,float3(1.f),.34f)*(.70f+.50f*height),.60f*edge);
        float window = smoothstep(.86f,.95f,dot(R,normalize(float3(1.6f,9.f,2.f)-q)));
        return c+float3(.62f,.80f,.88f)*window*.55f*(.4f+.6f*lit);
    }
    float foot = range*.00075f;
    if (uv.y > 1.5f) {
        float lit = throughRoof(q,.09f)*shadowed(p,n,sunView,depth);
        float3 N = dot(n,V) < 0.f ? -n : n;
        float direct = saturate(.42f+.58f*dot(N,key)), through = saturate(dot(-N,key))*.55f;
        float3 cool = pigment*(caveAir(q,normalize(N+float3(0,.8f,0)),1.f)*1.15f)+float3(.001f,.010f,.012f);
        float gloss = pow(saturate(dot(N,normalize(V+key))),18.f)*(uv.y-2.f);
        return (cool+pigment*(float3(1.40f,1.14f,.46f)*direct+float3(.9f,1.f,.20f)*through)*lit
                +float3(.28f,.30f,.22f)*gloss*lit)*mix(.36f,1.f,open);
    }
    float level = uv.x, drop = level-q.y;
    float3 at = q;
    if (drop > 0.f) {
        float4 s = relief(float3(q.x*1.9f,t*.24f,q.z*1.5f-t*.35f));
        at.xz += s.yw*min(drop,.7f)*.045f;
    }
    float3 m = n, c = stoneDetail(at,m,pigment,level,foot,range);
    float gloss = 0.f;
    if (drop > .10f && n.y > .75f && foot < .05f) {
        Cell k = cellAt(at.xz*3.6f);
        float2 h = toss(k.id+91.f);
        float crowd = smoothstep(.36f,.62f,relief(flat3(at.xz*.55f,83.f)).x);
        float r = (.14f+.24f*h.x)*step(h.y,.30f+.62f*crowd), l = length(k.from*float2(1.f,1.2f)), soft = .02f+foot*3.6f;
        r = min(r,l+k.edge-.03f);
        c *= 1.f-.40f*(1.f-smoothstep(r,r+.10f,length(k.from+float2(.05f,-.05f))))*step(.05f,r);
        float on = (1.f-smoothstep(r-soft,r+soft,l))*step(.05f,r);
        float3 pebble_ = h.x < .35f ? float3(.62f,.54f,.50f) : h.x < .7f ? float3(.24f,.25f,.34f) : float3(.50f,.32f,.30f);
        c = mix(c,pebble_*(1.12f-.5f*l/max(r,.05f)),on);
        m = normalize(m+float3(k.from.x,0,k.from.y)*1.6f*on);
    }
    if (q.y > level && q.y < .9f && n.y > .25f && uv.y < .9f && ((q.y < .05f && dot(q.xz,q.xz) < 60.f) || length((q.xz-float2(8.6f,-3.4f))*float2(.75f,1.f)) < 2.3f)) c = stagePolish(q,m,c,foot,gloss);
    float grown = 0.f;
    if (uv.y > .01f) {
        float4 f = relief(q*float3(3.4f)+3.f), h = relief(q*19.f);
        Cell k = cellAt(q.xz*15.f+1.1f*h.yw+.5f*f.yw);
        float tuft = saturate(1.f-length(k.from)*1.15f), tight = 1.f-smoothstep(.012f,.040f,foot);
        float rise_ = uv.y+.46f*(f.x-.5f)+.15f*(tuft-.45f)+.09f*(h.x-.5f)-.40f;
        float grow = smoothstep(0.f,.022f+foot*.8f,rise_), lip = 1.f-smoothstep(0.f,.10f,rise_);
        c *= 1.f-.42f*smoothstep(-.085f,-.005f,rise_)*(1.f-grow);
        float own = hash1(float3(k.id,3));
        float3 green = mix(float3(.040f,.165f,.052f),float3(.25f,.46f,.070f),saturate(.10f+.62f*f.x+.15f*tuft*tight+.05f*(own-.5f)*tight+.42f*(h.x-.5f)*tight));
        c = mix(c,green*(1.f+.22f*lip),grow);
        grown = grow;
        gloss *= 1.f-grow;
        float3 dome = float3(k.from.x,0,k.from.y)*.55f*tight;
        m = normalize(m+(dome-h.yzw*.10f*tight-f.yzw*.30f*lip)*grow);
    }
    float roof = throughRoof(q,.09f);
    float lit = roof*shadowed(p,n,sunView,depth);
    float wet = (1.f-smoothstep(.02f,.075f,q.y-level+.05f*(relief(flat3(q.xz*2.1f,3.f)).x-.5f)))*step(drop,0.f)*(1.f-grown);
    c *= mix(float3(1.f),float3(.80f,.76f,.76f),wet);
    float slant = clamp(1.f+1.5f*(dot(m.xz,key.xz)-dot(n.xz,key.xz))/(max(n.y,.35f)*key.y),.55f,1.40f);
    float direct = saturate(.06f+1.04f*dot(n,key))*slant;
    float3 air = caveAir(q,m,open);
    float3 light = air*mix(float3(.84f,.86f,1.26f),float3(1.f),lit*saturate(direct*3.f))+sunColor*direct*lit;
    float contact = 0.f;
    for (int i = 0; i < 4; ++i) {
        float2 d = p.xz-contacts[i].xy;
        contact = max(contact,contacts[i].w*exp(-dot(d,d)*contacts[i].z));
    }
    light *= 1.f-contact*float3(1.f,.93f,.80f)*step(-.1f,q.y);
    if (drop > 0.f) {
        float gather = smoothstep(.01f,.16f,drop)*exp2(-.42f*drop)*(1.f-smoothstep(.05f,.18f,foot))*smoothstep(.40f,.85f,n.y);
        if (gather > .02f) {
            float4 some = relief(float3(at.x*.85f,t*.10f+3.f,at.z*.7f));
            float net = causticNet(at.xz*2.35f+some.yw*.35f,t*.8f+.7f)*smoothstep(.30f,.66f,some.x);
            float through = throughRoof(q,.9f);
            light *= 1.f+gather*(.95f*net-.06f)*mix(.22f,1.f,through);
        }
    } else {
        float climb = exp2(-1.5f*(q.y+.24f))*smoothstep(4.9f,6.2f,length(q.xz))*(1.f-smoothstep(.75f,.95f,n.y))*open;
        if (climb > .03f) light += float3(.03f,.20f,.20f)*climb*causticNet(float2(q.x+q.z*.6f,q.y*1.25f+q.z*.4f)*1.25f,t*.7f);
    }
    float3 lookup = c*light;
    float shine = max(gloss,.40f*wet);
    if (shine > .01f) {
        float f = .04f+.5f*pow(1.f-saturate(dot(m,V)),4.f);
        lookup += shine*(f*dayColor+sunColor*lit*.5f*pow(saturate(dot(m,normalize(V+key))),60.f));
    }
    if (drop > 0.f) lookup = river(q,lookup,drop,level,V,range,t,throughRoof(q,1.5f),open);
    return lookup;
}
