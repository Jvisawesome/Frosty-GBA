using namespace metal;
constant float3 iceKey = float3(.38630f,.81552f,-.42922f);
constant float3 iceSun = float3(1.26f,1.06f,.80f);
constant float3 iceSky = float3(.40f,.55f,.86f);
constant float3 iceBounce = float3(.22f,.36f,.40f);
constant float3 iceGlow = float3(.68f,.52f,.41f);
constant float3 iceMirror = float3(.46f,.76f,.98f);
constant float3 iceLamp = float3(1.f,.62f,.26f);
constant float3 iceWarm = float3(1.19f,1.05f,.88f);
constant float3 iceShade = float3(.40f,.53f,.76f);
constexpr sampler icePaint(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4));
static inline float2 iceHash(float2 cell) {
    uint2 u = uint2(int2(cell)+65536)*1664525u+1013904223u;
    u.x += u.y*1664525u; u.y += u.x*1664525u;
    u ^= u>>16;
    u.x += u.y*1664525u; u.y += u.x*1664525u;
    u ^= u>>16;
    return float2(u&0xffffffu)/16777216.f;
}
static inline float iceNoise(float2 xy) {
    float2 cell = floor(xy), f = xy-cell;
    float4 x = cell.x+float4(0,1,0,1), y = cell.y+float4(0,0,1,1);
    float4 h = fract(x*.03773f+y*.1171f);
    h = fract((h*17.334f+2.121f)*h*(h+17.61f));
    f = f*f*(3.f-2.f*f);
    float2 row = mix(h.xz,h.yw,f.x);
    return mix(row.x,row.y,f.y);
}
static float iceShadow(float3 p, float3 n, constant float4x4 &sun, depth2d<float> depth) {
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
static inline float iceContact(float2 p, constant float4 *contacts) {
    float o = 0.f;
    for (int i = 0; i < 4; ++i) {
        float2 d = p-contacts[i].xy;
        o = max(o,contacts[i].w*exp(-dot(d,d)*contacts[i].z));
    }
    return o;
}
static inline float3 iceSnow(float3 n, float sun, float ao) {
    float direct = saturate(.12f+.98f*dot(n,iceKey));
    return .80f*(iceSky*(.70f+.30f*n.y)*ao+.60f*iceSun*direct*direct*sun)+float3(.03f,.03f,.02f);
}
static inline float iceDrift(float2 u, float foot, float crisp) {
    float swell = iceNoise(u*1.05f+31.f), fine = iceNoise(u*3.1f+7.f);
    float crust = iceNoise(float2(u.x*.9f+u.y*.5f,u.y*1.9f-u.x*.7f)+.35f*fine+60.f);
    return .115f*swell+.018f*fine+crisp*(.016f*smoothstep(.50f,.525f+foot,crust)+.012f*smoothstep(.68f,.70f+foot,crust));
}
static inline float3 iceDriftNormal(float2 u, float foot, float crisp) {
    float e = max(.012f,foot), h = iceDrift(u,foot,crisp);
    return normalize(float3(h-iceDrift(u+float2(e,0),foot,crisp),e*.8f,h-iceDrift(u+float2(0,e),foot,crisp)));
}
static inline float iceFault(float2 p, thread float &own) {
    p += .30f*float2(iceNoise(p*1.7f),iceNoise(p*1.7f+9.f))+.05f*float2(iceNoise(p*9.f),iceNoise(p*9.f+3.f));
    float2 cell = floor(p), f = p-cell, id = 0.f;
    float a = 9.f, b = 9.f;
    for (int y = -1; y <= 1; ++y) for (int x = -1; x <= 1; ++x) {
        float2 o = float2(x,y), d = o+iceHash(cell+o)-f;
        float e = dot(d,d);
        if (e < a) { b = a; a = e; id = o; } else b = min(b,e);
    }
    own = iceHash(cell+id+17.f).x;
    return sqrt(b)-sqrt(a);
}
static inline float iceSegment(float2 p, float2 a, float2 b, thread float &h) {
    float2 d = b-a;
    h = saturate(dot(p-a,d)/dot(d,d));
    return length(p-a-d*h);
}
static inline float iceBand(float x, float half_, float aa) { return 1.f-smoothstep(half_-aa,half_+aa,abs(x)); }
static float3 iceEcho(float2 u, float3 R, float soft) {
    float2 o = u-float2(.4f,-.4f), d = R.xz;
    float a = max(dot(d,d),1e-4f), b = dot(o,d), k = b*b-a*(dot(o,o)-84.6f);
    float3 far = mix(float3(.36f,.62f,.80f),iceMirror,smoothstep(.10f,.55f,R.y));
    if (k < 0.f) return far;
    float s = (sqrt(k)-b)/a, y = s*R.y;
    float2 h = o+d*s;
    float bay = atan2(h.x,-h.y)/.455f;
    float x = (fract(bay+.5f)-.5f)*4.16f, arc = length(float2(x,max(0.f,y-2.28f)));
    float ring = smoothstep(2.62f+soft,2.42f-soft,abs(bay));
    float open = smoothstep(1.62f+soft,1.62f-soft,arc), fan = open*smoothstep(2.28f-soft,2.28f+soft,y);
    float petals = .5f+.5f*cos(9.f*atan2(x,y-2.0f));
    float3 glass = mix(float3(.06f,.34f,.72f),float3(.36f,.88f,.86f),petals);
    float3 wall = mix(float3(.46f,.70f,.76f),far,smoothstep(4.55f-soft,4.75f+soft,y));
    float3 c = mix(wall,mix(far,glass*1.25f,fan),open);
    c += iceLamp*1.5f*exp2(-9.f*(2.08f-abs(x))*(2.08f-abs(x))-3.f*(y-1.25f)*(y-1.25f));
    return mix(far,c,ring);
}
static void iceEmblem(float2 q, float aa, thread float3 &enamel, thread float &blue, thread float &gold) {
    float r = length(q), turn = atan2(q.x,q.y);
    blue = gold = 0.f;
    enamel = float3(.075f,.215f,.400f);
    if (r > 2.95f) return;
    if (r > 2.05f) {
        const float pitch = 6.2831853f/32.f;
        float s = turn/pitch, x = abs(fract(s)-.5f)*pitch*r, y = r-2.45f;
        blue = iceBand(y,.262f,aa);
        enamel = mix(float3(.070f,.195f,.385f),float3(.105f,.270f,.450f),saturate(.5f+2.f*y));
        float v = (y+.02f)/.165f, wide = .064f*sqrt(saturate(1.f-v*v))*(1.f-.42f*v);
        float drop = 1.f-smoothstep(-aa,aa,x-wide);
        drop *= step(abs(v),1.f);
        enamel = mix(enamel,mix(float3(.30f,.62f,.68f),float3(.62f,.98f,.96f),saturate(.5f-.6f*v)),drop);
        float h, d = iceSegment(float2(x,y),float2(.028f,-.215f),float2(.192f,.175f),h);
        gold = 1.f-smoothstep(-aa,aa,d-.024f*sin(3.1416f*min(1.f,h*.93f+.07f)));
        gold = max(gold,iceBand(r-2.165f,.012f,aa));
        gold = max(gold,max(iceBand(r-2.735f,.020f,aa),iceBand(r-2.835f,.007f,aa)));
        return;
    }
    if (r < .66f) {
        blue = 1.f-smoothstep(-aa,aa,r-.60f);
        const float pitch = 6.2831853f/8.f;
        float x = abs(fract(turn/pitch)-.5f)*pitch*r, y = r-.385f;
        float v = -(y+.012f)/.135f, wide = .098f*sqrt(saturate(1.f-v*v))*(1.f-.42f*v);
        float drop = (1.f-smoothstep(-aa,aa,x-wide))*step(abs(v),1.f);
        enamel = mix(enamel,mix(float3(.30f,.62f,.68f),float3(.66f,1.f,.96f),saturate(.5f+.5f*v)),drop);
        enamel = mix(enamel,float3(.62f,.98f,.95f),1.f-smoothstep(-aa,aa,r-.13f));
        gold = max(iceBand(r-.60f,.017f,aa),iceBand(r-.165f,.014f,aa));
        return;
    }
    float2 across = float2(.6f,.8f);
    float off = dot(q,float2(.8f,-.6f)), along = abs(dot(q,across));
    float reach = smoothstep(.62f,.64f,along);
    blue = iceBand(off,.026f,aa)*reach;
    gold = iceBand(abs(off)-.036f,.0065f,aa)*reach;
}
static float3 iceCourt(float3 p, float edge, float3 V, float range, float sun, float contact, float t, texture2d<half> tile) {
    float2 u = p.xz-float2(10.f,15.f);
    float r = length(u), foot = range*.00075f/max(V.y,.15f);
    if (p.y < -.02f) {
        float3 n = iceDriftNormal(u,foot,smoothstep(.22f,.50f,edge));
        return iceSnow(n,sun,1.f)*(1.f+.04f*(iceNoise(u*31.f)-.5f)*(1.f-smoothstep(.01f,.03f,foot)));
    }
    float2 lean = V.xz/max(V.y,.22f)*.72f;
    float ring = 1.f-smoothstep(2.842f-foot,2.846f+foot,r);
    float2 low = u-lean*.62f;
    float cloud = iceNoise(low*.55f+3.f);
    float3 clear = mix(float3(.010f,.205f,.315f),float3(.035f,.375f,.460f),smoothstep(.15f,.85f,cloud));
    clear = mix(clear,float3(.20f,.70f,.72f),.62f*exp2(-3.2f*max(edge,0.f)));
    float3 planed = mix(float3(.390f,.590f,.745f),float3(.500f,.705f,.825f),smoothstep(.2f,.8f,cloud));
    float3 c = mix(clear,planed,.94f*ring);
    float field = 1.f-ring, line = 0.f;
    if (ring > .5f) {
        float a, b, wide = max(.006f,1.1f*foot);
        float g = iceFault((u-lean*.16f)*.70f+13.f,a);
        iceFault((u-lean*.23f)*.70f+13.f,b);
        c *= 1.f+.07f*(a-.5f);
        c = mix(c,float3(.62f,.80f,.90f),.22f*(abs(a-b) > .0005f ? 1.f : 0.f)+.34f*(1.f-smoothstep(wide*.4f,wide,g)));
    }
    if (field > .01f) {
        float a, b, d;
        float g = iceFault(u*.62f,a), g1 = iceFault((u-lean*.085f)*.62f,b), g2 = iceFault((u-lean*.30f)*.62f+31.f,d);
        float wide = max(.0065f,1.1f*foot);
        float broken = 1.f-smoothstep(wide*.35f,wide,g1);
        float grain = iceNoise(float2(dot(u,float2(7.f,3.f)),dot(u,float2(-2.f,9.f))));
        float pane = abs(a-b) > .0005f ? 1.f : 0.f;
        c *= 1.f+.16f*(b-.5f)*field;
        c = mix(c,float3(.17f,.60f,.66f),.42f*(1.f-smoothstep(wide*.5f,wide*1.4f,g2))*field);
        c = mix(c,float3(.42f,.83f,.86f),(.30f+.26f*grain)*pane*field);
        c = mix(c,float3(.62f,.93f,.94f),.50f*broken*field);
        line = (1.f-smoothstep(wide*.4f,wide,g))*field;
    }
    float beads = smoothstep(3.0f,3.4f,r)*smoothstep(.64f,.72f,iceNoise(u*.95f+40.f))*(1.f-smoothstep(.012f,.026f,foot));
    if (beads > .01f) for (int i = 0; i < 3; ++i) {
        float2 q = (u-lean*(.05f+.07f*float(i)))*7.5f, cell = floor(q);
        float2 h = iceHash(cell), e = q-cell-mix(float2(.3f),float2(.7f),iceHash(cell+5.f));
        float size = (.06f+.20f*h.x*h.x)*(1.f-.22f*float(i)), d = length(e), aa = max(7.5f*foot,.012f);
        float disc = 1.f-smoothstep(size-aa,size+aa,d), rim = smoothstep(size*.55f,size*.9f,d);
        c = mix(c,float3(.70f,.94f,.95f),disc*(.22f+.58f*rim)*beads*(.85f-.24f*float(i))*step(.60f,h.y));
    }
    float2 q = u-lean*.045f;
    float3 enamel; float blue, gold;
    float aa = clamp(foot*.75f,.0012f,.02f);
    iceEmblem(q,aa,enamel,blue,gold);
    c = mix(c,mix(enamel,c,.20f),blue);
    float sheen = .5f+.5f*sin(3.f*atan2(q.x,q.y)+2.2f*V.x+1.1f);
    c = mix(c,mix(float3(.62f,.36f,.13f),float3(1.02f,.76f,.38f),.35f+.65f*sheen),gold);
    float pool = smoothstep(3.4f,.6f,length((u-float2(.5f,.3f))*float2(.62f,.85f)))*.75f+.25f*iceNoise(u*.6f+8.f);
    c *= mix(iceShade,mix(float3(1.02f,1.02f,1.f),iceWarm,pool),sun)*(1.f-contact*float3(.76f,.66f,.50f));
    float2 brush = float2(dot(u,float2(.8f,-.6f)),dot(u,float2(.6f,.8f)));
    float rime = .65f*iceNoise(brush*float2(.8f,1.9f)+2.f)+.35f*iceNoise(brush*float2(2.6f,9.f));
    float hoar = .02f+.07f*smoothstep(.56f,.80f,rime);
    hoar *= (1.f-.75f*max(blue,gold))*mix(.25f,1.f,ring);
    float3 white = iceSnow(float3(0,1,0),sun,1.f)*(1.f-contact*float3(.72f,.64f,.52f));
    c = mix(c,white,hoar);
    c = mix(c,white*1.04f,.80f*line);
    float drift = .50f*iceNoise(u*.85f+31.f)+.32f*iceNoise(u*2.3f+7.f)+.18f*iceNoise(u*6.1f);
    float lie = drift+.34f*smoothstep(3.05f,4.9f,r)+.32f*exp2(-2.6f*max(edge,0.f))+.62f*(1.f-smoothstep(.28f,.50f,edge))-.98f;
    float fresh = smoothstep(0.f,.022f+foot,lie);
    if (lie > -.10f) {
        float3 n = iceDriftNormal(u,foot,.6f*smoothstep(.36f,.75f,edge));
        const float e = .05f;
        float2 lift = float2(iceNoise((u+float2(e,0))*2.3f+7.f),iceNoise((u+float2(0,e))*2.3f+7.f))-iceNoise(u*2.3f+7.f);
        float bank = 1.f-smoothstep(0.f,.11f,lie);
        n = normalize(n+float3(-lift.x,0,-lift.y)*5.f*bank);
        float3 snow = iceSnow(n,sun,1.f)*(1.f-contact*float3(.74f,.66f,.54f));
        snow *= 1.f+.04f*(iceNoise(u*31.f)-.5f)*(1.f-smoothstep(.01f,.03f,foot));
        c = mix(c*mix(1.f,.80f,smoothstep(-.025f,0.f,lie)),snow,fresh);
    }
    float gloss = 1.f-.94f*fresh;
    float3 N = normalize(float3(.014f*(rime-.5f),1.f,.022f*(rime-.5f)));
    float f = .030f+.70f*pow(1.f-saturate(dot(N,V)),4.f);
    c = mix(c,iceEcho(u,reflect(-V,N),.09f),min(f*1.15f,.55f)*gloss);
    float s = saturate(dot(N,normalize(V+iceKey)));
    c += iceSun*gloss*sun*(.10f*pow(s,14.f)+.55f*pow(s,420.f));
    return c;
}
static float3 icePool(float3 p, float out, float foam, float3 V, float range, float sun, float t, texture2d<half> tile) {
    float2 q = p.xz, u = q-float2(10.f,15.f);
    float foot = range*.00075f/max(V.y,.15f), near = 1.f-smoothstep(12.f,30.f,range);
    float2 a = float2(tile.sample(icePaint,q*.13f+t*float2(.0050f,.0080f)).rg)-.5f;
    float2 b = float2(tile.sample(icePaint,q.yx*.31f+t*float2(.0120f,-.0070f)).gr)-.5f;
    float2 d = u-float2(.5f,-6.7f);
    float away = length(d), ring = sin(11.f*away-3.1f*t)*exp2(-1.1f*max(away-1.55f,0.f));
    float2 c0 = float2(tile.sample(icePaint,(q+.3f*a)*float2(.83f,1.07f)+t*float2(.016f,.021f)).rg)-.5f;
    float patch_ = smoothstep(.30f,.75f,iceNoise(q*.7f+t*.05f));
    float2 chop = (a*.50f+b*.24f+c0*.20f*patch_*near)*(.45f+.55f*near)+d/max(away,.1f)*ring*.10f;
    float shelf = out+.16f*(iceNoise(q*2.3f+chop*.8f)-.5f)+.05f*(iceNoise(q*7.f+chop)-.5f);
    float ledge = 1.f-smoothstep(.20f,.235f+foot,shelf), skirt = exp2(-1.5f*max(shelf-.1f,0.f));
    float big = .6f*iceNoise(q*.33f+5.f)+.4f*iceNoise(q*.8f+chop*.5f);
    float3 c = mix(float3(.006f,.170f,.300f),float3(.016f,.355f,.455f),smoothstep(.2f,.8f,big));
    c = mix(c,float3(.040f,.500f,.560f),.70f*skirt);
    if (near > .01f && ledge < 1.f) {
        float own; float2 sunk = q-V.xz/max(V.y,.22f)*.42f+chop*.12f;
        float g = iceFault(sunk*1.15f+50.f,own), seam = smoothstep(.012f,.035f+foot,g);
        float show = near*(.35f+.65f*skirt);
        c *= 1.f+show*(.40f*(own-.45f)-.22f*(1.f-seam));
        c += float3(.012f,.045f,.045f)*show*smoothstep(.035f,.045f+foot,g)*smoothstep(.085f,.06f,g)*step(.4f,own);
    }
    c = mix(c,mix(float3(.17f,.66f,.70f),float3(.36f,.84f,.84f),smoothstep(.18f,.0f,shelf)),.80f*ledge);
    float2 w = q*2.1f+chop*1.1f;
    float net = iceNoise(w+t*float2(.10f,.06f))-iceNoise(w*1.13f+8.f-t*float2(.07f,.09f));
    c *= 1.f+.28f*exp2(-420.f*net*net)*skirt*sun*near;
    c *= mix(float3(.56f,.70f,.84f),float3(1.10f,1.03f,.93f),sun)*clamp(1.f+.55f*(chop.x+chop.y*.5f),.8f,1.25f);
    float3 N = normalize(float3(-chop.x*.55f,1.f,-chop.y*.55f));
    float f = .025f+.60f*pow(1.f-saturate(dot(N,V)),4.5f);
    c = mix(c,iceEcho(u,reflect(-V,N),.10f),min(f*1.5f,.62f));
    float s = saturate(dot(normalize(float3(-chop.x*1.3f,1.f,-chop.y*1.3f)),normalize(V+iceKey)));
    c += iceSun*sun*(.10f*pow(s,24.f)+.11f*smoothstep(.9960f,.9999f,s)*near);
    float lap = iceBand(out-.012f,.010f,max(foot,.004f));
    float lace = .6f*float(tile.sample(icePaint,q*.52f+t*float2(.01f,.02f)).b)+.4f*float(tile.sample(icePaint,q.yx*1.3f-t*float2(.02f,.01f)).b);
    float froth = smoothstep(1.02f-foam,1.16f-foam,lace)*smoothstep(0.f,.12f,foam);
    return mix(c,iceSnow(float3(0,1,0),sun,1.f),max(.8f*froth,.45f*lap));
}
static float3 iceFall(float3 p, float3 n, float3 pigment, float around, float3 V, float sun, float t, float extra) {
    float thread_ = iceNoise(float2(around*7.f,p.y*1.6f+t*2.4f)), fine = iceNoise(float2(around*23.f,p.y*3.1f+t*3.6f));
    float body = smoothstep(.34f,.86f,.58f*thread_+.42f*fine);
    float3 c = mix(float3(.09f,.58f,.70f),float3(.44f,.90f,.94f),body);
    c = mix(c,float3(.95f,1.f,1.f),saturate(smoothstep(.62f,.95f,fine)*.7f+pigment.r));
    float through = .55f+.45f*saturate(dot(-n,iceKey));
    c *= iceSky*.95f+iceSun*(.30f+.35f*through)*mix(.5f,1.f,sun);
    return (c+iceMirror*.30f*pow(1.f-saturate(abs(dot(n,V))),3.f))*mix(.6f,1.f,extra);
}
bool iceAside(float3 p, float3 eye, float2 uv, float2 pixel) {
    if (int(uv.y+.5f) == 8) return false;
    float2 mine = p.xz-float2(10.4f,14.6f), yours = eye.xz-float2(10.4f,14.6f);
    float far = length(mine), off = length(yours), along = dot(mine,yours);
    float gone = 0.f;
    if (far > 7.9f && far < 10.9f && p.y > -.4f)
        gone = smoothstep(7.0f,8.2f,off)*smoothstep(.66f,.74f,along/(far*off))*step(along,off*off);
    float2 bowl = float2(10.5f,8.1f);
    if (p.y > 1.16f && distance(p.xz,bowl) < 1.6f)
        gone = max(gone,smoothstep(6.8f,5.6f,distance(eye.xz,bowl))*step(6.f,off));
    if (gone <= 0.f) return false;
    return fract(52.9829189f*fract(dot(pixel,float2(.06711056f,.00583715f)))) < gone;
}
float3 iceSurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra,
                  float3 eye, float t, constant float4x4 &sunView, constant float4 *contacts,
                  texture2d<half> tile, depth2d<float> depth) {
    float3 V = eye-p;
    float range = length(V);
    V /= range;
    extra /= 255.f;
    int finish = int(uv.y+.5f);
    float sun = iceShadow(p,n,sunView,depth);
    if (kind == 68) {
        if (finish == 0) return iceCourt(p,uv.x,V,range,sun,iceContact(p.xz,contacts),t,tile);
        if (finish == 1) return icePool(p,uv.x,extra,V,range,sun,t,tile);
        return iceFall(p,n,pigment,uv.x,V,sun,t,extra);
    }
    if (finish == 8) {
        float2 o = p.xz-float2(10.f,15.f);
        float turn = atan2(-.3429f*o.y+.9394f*o.x,-(.9394f*o.y+.3429f*o.x))*16.f, foot8 = range*.00075f;
        float sway = .55f*iceNoise(float2(turn*.33f,p.y*.35f))+.06f*iceNoise(float2(turn*2.3f,p.y*2.f));
        float bed = p.y*1.55f+1.6f*sway, at = fract(bed), row = floor(bed);
        float2 h = iceHash(float2(row,3.f));
        float soft8 = .030f+2.f*foot8;
        float shelf = smoothstep(0.f,soft8,at)*(1.f-smoothstep(1.f-soft8*2.4f,1.f,at));
        shelf = mix(1.f,shelf,smoothstep(.46f,.66f,iceNoise(float2(turn*.38f+row*5.3f,row*3.1f))));
        float3 side = float3(-n.z,0,n.x);
        float3 m = normalize(n+side*.20f*(iceNoise(float2(turn*1.1f+p.y*.6f,p.y*.9f))-.5f)+float3(0,.24f*(h.y-.5f)-.26f*(1.f-shelf)*step(.5f,at)+.30f*(1.f-shelf)*step(at,.5f),0));
        float grain = iceNoise(float2(turn*1.3f,p.y*5.f+sway*6.f));
        float3 c = pigment*(1.f+.07f*(h.x-.5f)+.12f*(grain-.5f));
        c = mix(c,float3(.36f,.62f,.80f),.22f*smoothstep(.62f,.86f,iceNoise(float2(turn*.5f+9.f,p.y*.7f))));
        float direct = saturate(dot(m,iceKey))*sun;
        c *= iceSky*(.86f+.26f*m.y)*mix(.55f,1.f,extra)+iceBounce*.34f*extra+iceSun*direct*1.02f;
        float lie = uv.x+.7f*(iceNoise(float2(turn*2.1f,p.y*4.f))-.5f);
        float white = smoothstep(.50f,.56f+8.f*foot8,lie);
        return mix(c,iceSnow(normalize(n+float3(0,.25f,0)),sun,mix(.8f,1.f,extra)),white);
    }
    if (dot(n,V) < 0.f) n = -n;
    float foot = range*.00075f;
    float direct = saturate(dot(n,iceKey))*sun, rim = pow(1.f-saturate(dot(n,V)),3.f);
    float3 ambient = iceSky*(.60f+.30f*n.y)*extra+iceBounce*saturate(.55f-.5f*n.y)*mix(.4f,1.f,extra);
    float2 to = float2(10.4f,14.6f)-p.xz;
    float facing = saturate(.35f+.75f*dot(n.xz,normalize(to)));
    ambient = mix(ambient,ambient*.62f+iceGlow*facing*mix(.45f,1.f,extra),smoothstep(12.5f,10.5f,length(to)));
    float post = atan2(-to.x,to.y)/.455f, side = (fract(post)-.5f)*4.16f;
    float lamp = exp2(-3.2f*side*side-2.6f*(p.y-1.25f)*(p.y-1.25f)-3.f*(length(to)-8.8f)*(length(to)-8.8f))*step(abs(post),2.8f);
    ambient += iceLamp*.75f*lamp;
    float3 half_ = normalize(V+iceKey), R = reflect(-V,n);
    if (finish == 0) {
        float2 q = p.xz+p.y*float2(.37f,-.61f);
        float tone = .6f*iceNoise(q*1.3f+p.y)+.4f*iceNoise(float2(q.x*3.1f,p.y*4.3f+q.y));
        float vein = abs(iceNoise(q*1.9f+float2(p.y*1.7f,0))-.5f);
        float3 c = pigment*(1.f+.20f*(tone-.5f))*(1.f-.05f*(1.f-smoothstep(.0f,.05f+foot,vein)));
        c *= 1.05f*ambient+iceSun*direct;
        return c+iceMirror*.10f*rim*extra;
    }
    if (finish == 9) {
        float s = post*4.16f, foot9 = range*.00075f, y = p.y-2.28f;
        float row = floor(y/.43f), at = y-row*.43f, shift = .52f*fract(row*.5f)*2.f+.12f*(iceHash(float2(row,1.f)).x-.5f);
        float block = floor((s+shift)/1.04f), x = s+shift-block*1.04f;
        float gap9 = min(min(at,.43f-at),min(x,1.04f-x)), w9 = max(.010f,1.2f*foot9);
        float joint = 1.f-smoothstep(w9*.5f,w9*1.3f,gap9), lit = 1.f-smoothstep(0.f,w9*1.4f,abs(at-w9*2.f));
        float tone = iceNoise(float2(s*1.7f,p.y*2.2f))-.5f;
        float3 c = pigment*(1.f+.10f*(iceHash(float2(block,row+9.f)).x-.5f)+.08f*tone);
        float cut9 = 0.f, band = p.y-4.33f;
        if (abs(band) < .15f) {
            float y9 = band+.13f, tier9 = step(.13f,y9), x9 = abs(fract(s/.26f+.5f*tier9)-.5f)*.26f, d9 = length(float2(x9,y9-.13f*tier9));
            cut9 = max(1.f-smoothstep(.006f,.011f+foot9,abs(d9-.118f)),.7f*(1.f-smoothstep(.005f,.010f+foot9,abs(d9-.062f))));
            cut9 *= smoothstep(.135f,.125f,abs(band));
            joint = 0.f; lit = 0.f;
        }
        float line9 = 1.f-smoothstep(.007f,.012f+foot9,abs(abs(band)-.155f));
        c *= mix(float3(1.f),float3(.60f,.64f,.78f),max(.55f*joint,max(.60f*cut9,.60f*line9)));
        c *= 1.f+.08f*lit*(1.f-joint);
        c *= .55f*ambient+float3(.50f,.55f,.74f)*mix(.55f,1.f,extra)+iceSun*direct;
        float hang = 4.62f-p.y-.40f*iceNoise(float2(s*1.6f,3.f))-.16f*iceNoise(float2(s*6.f,p.y*1.5f));
        float frost = smoothstep(.10f,-.02f-foot9,hang)*.80f+.16f*smoothstep(.55f,.0f,hang);
        return mix(c,float3(.62f,.76f,.95f)*mix(.7f,1.f,extra)+iceSun*direct*.6f,frost);
    }
    if (finish == 1) {
        float env = smoothstep(-.35f,.75f,R.y+.12f*sin(7.f*R.x+3.f*R.z));
        float3 seen = mix(float3(.40f,.46f,.50f),float3(1.02f,1.06f,1.10f),env);
        float3 c = pigment*(seen*mix(.55f,1.f,extra)+iceSun*direct*.9f);
        return c+iceSun*pigment*1.7f*pow(saturate(dot(n,half_)),38.f)*sun;
    }
    if (finish == 2) {
        float across = p.x*.92f-p.z*.39f;
        float ream = iceNoise(float2(across*2.6f+1.4f*iceNoise(float2(across*3.f,p.y*3.f)),p.y*7.f));
        float thick = .5f*iceNoise(float2(across*1.1f,p.y*1.3f)+5.f)+.5f*ream;
        float3 c = pow(max(pigment,1e-3f),float3(.72f+.72f*thick))*(.70f+.42f*ream);
        c *= .72f+.34f*saturate((p.y-2.2f)*.55f);
        float2 seed = float2(across,p.y)*6.f, at = fract(seed)-.3f-.4f*iceHash(floor(seed));
        c *= 1.f+.5f*step(.7f,iceHash(floor(seed)+3.f).x)*smoothstep(.06f+3.f*foot,.02f,length(at));
        return c+iceMirror*(.03f+.26f*rim)+iceSun*.18f*pow(saturate(dot(n,half_)),30.f);
    }
    if (finish == 3) {
        float carry = .40f+.60f*saturate(.5f-.7f*dot(n,iceKey));
        float flaw = iceNoise(float2(p.x*3.f+p.z*4.f-V.x*1.5f,p.y*1.3f)+iceNoise(p.xz*5.f+p.y*.8f)*1.4f);
        float3 c = pigment*(.55f*iceSky+iceSun*(.42f*carry*mix(.55f,1.f,sun)+.34f*direct));
        c = mix(c,float3(.70f,.96f,.97f)*mix(.62f,1.f,sun),.34f*smoothstep(.62f,.86f,flaw));
        c = mix(c,mix(float3(.03f,.36f,.52f),float3(.72f,.97f,1.f),smoothstep(-.5f,.8f,R.y+.6f*R.x)),.34f);
        c += iceMirror*(.04f+.50f*rim)*mix(.5f,1.f,extra);
        c += iceSun*.9f*pow(saturate(dot(n,half_)),60.f)*sun;
        float under = smoothstep(.0f,-.15f,p.y);
        c = mix(c,float3(.050f,.56f,.64f)*mix(float3(.62f,.76f,.88f),float3(1.12f,1.04f,.94f),sun),.62f*under);
        return mix(c,iceSnow(n,sun,extra),smoothstep(.62f,.80f,n.y));
    }
    if (finish == 4) {
        float2 w = float2(dot(n,normalize(cross(float3(0,1,0),V))),n.y);
        float2 bent = w*(1.f+.55f*dot(w,w));
        float swirl = iceNoise(bent*1.7f+float2(t*.05f,-t*.11f)), fold = iceNoise(bent*3.1f+2.4f*swirl+float2(0,-t*.09f));
        float light = smoothstep(.55f,-.95f,w.y*.95f-w.x*.45f+.55f*(swirl-.5f));
        float3 c = mix(float3(.004f,.060f,.27f),float3(.020f,.40f,.66f),smoothstep(0.f,.55f,light));
        c = mix(c,float3(.22f,.90f,.84f),smoothstep(.55f,1.f,light));
        c += float3(.20f,.62f,.60f)*exp2(-120.f*(fold-.5f)*(fold-.5f))*(.12f+.5f*light);
        c += float3(.30f,.62f,.72f)*.30f*smoothstep(.10f,.02f,abs(bent.y+.10f+.35f*bent.x*bent.x))*(1.f-smoothstep(.5f,.8f,abs(bent.x)));
        c += iceMirror*(.62f*rim+.14f*smoothstep(.25f,.85f,R.y));
        float pane = smoothstep(.17f,.14f,length((w-float2(-.38f,.46f))*float2(1.25f,.72f)));
        pane = max(pane,smoothstep(.055f,.040f,length(w-float2(-.52f,.12f))));
        return mix(c,float3(1.12f,1.16f,1.14f),.92f*pane);
    }
    if (finish == 7) {
        float direct2 = saturate(.45f+.55f*dot(n,iceKey))+.35f*saturate(dot(-n,iceKey));
        return pigment*((iceSky*.62f+iceGlow*.62f)*mix(.5f,1.f,extra)+iceSun*.78f*direct2*sun);
    }
    if (finish == 5) return iceSnow(n,sun,extra);
    float core = saturate(dot(n,V));
    return iceLamp*(1.05f+.75f*core*core)+float3(.10f,.14f,.10f)*core;
}
