using namespace metal;
constant uint solid = 82;
constant float3 key = float3(.38630f,.81552f,-.42922f);
constant float3 sunInk = float3(1.30f,.98f,.56f);
constant float3 skyInk = float3(.25f,.36f,.70f);
constant float3 warmInk = float3(.24f,.15f,.09f);
constant float3 skyLow = float3(.98f,.54f,.29f), skyMid = float3(.34f,.60f,.68f),
                skyHigh = float3(.028f,.125f,.37f), skyTop = float3(.010f,.028f,.150f);
constant float3 cloudSun = float3(1.12f,.93f,.74f), cloudBody = float3(.47f,.47f,.66f), cloudShade = float3(.13f,.23f,.50f);
constant float3 plantMood = float3(.84f,.70f,.66f);
constant float skyDip = .245f;
constant float2 pin = float2(10,15);
static inline float2 cellHash(float2 cell) {
    uint2 u = uint2(int2(cell)+65536)*1664525u+1013904223u;
    u.x += u.y*1664525u; u.y += u.x*1664525u;
    u ^= u>>16;
    u.x += u.y*1664525u; u.y += u.x*1664525u;
    u ^= u>>16;
    return float2(u&0xffffffu)/16777216.f;
}
static inline float soft(float2 xy) {
    float2 c = floor(xy), f = xy-c;
    float4 x = c.x+float4(0,1,0,1), y = c.y+float4(0,0,1,1);
    float4 h = fract(x*.03773f+y*.1171f);
    h = fract((h*17.334f+2.121f)*h*(h+17.61f));
    f = f*f*(3.f-2.f*f);
    float2 row = mix(h.xz,h.yw,f.x);
    return mix(row.x,row.y,f.y);
}
static inline float soft(float3 p) {
    float z = floor(p.z), k = p.z-z;
    k = k*k*(3.f-2.f*k);
    return mix(soft(p.xy+z*float2(17.f,31.f)),soft(p.xy+(z+1.f)*float2(17.f,31.f)),k);
}
static inline float hump(float x) { return exp2(-1.4427f*x*x); }
static inline float stroke(float d, float w, float px) {
    return saturate((w-abs(d))/px+.5f)*saturate(2.f*w/px+.15f);
}
static inline float inside(float d, float px) { return saturate(.5f-d/px); }
static inline float2x2 spin(float a) { float s = sin(a), c = cos(a); return float2x2(c,s,-s,c); }
constant float3 axle = float3(10.8125f,.92f,10.26f);
constant float armSpan = 2.08f;
constant float2 posts[4] = { float2(5.365f,10.17f), float2(16.141f,10.03f), float2(4.887f,14.63f), float2(16.91f,14.383f) };
void orbitVertex(thread float3 &p, thread float3 &n, float wind, float tree, float t, bool casting) {
    uint kind = uint(tree/32.f), part = uint(wind+.5f);
    if (casting && (kind == 1 || kind >= 5 || part == 15)) { p = float3(0,-900,0); return; }
    if (part==0 || part == 15) return;
    float q = .130899694f*fmod(t,48.f);
    if (part < 5) {
        if (part > 1) {
            float side = part == 2 ? -1.f : 1.f;
            float3 hub = axle+float3(side*armSpan,0,0);
            float2x2 turn = spin(part == 2 ? 3.f*q : -4.f*q);
            p -= hub; p.xy = turn*p.xy; p += hub; n.xy = turn*n.xy;
        }
        float2x2 rock = spin(.085f*sin(6.f*q));
        p.xy = axle.xy+rock*(p.xy-axle.xy);
        n.xy = rock*n.xy;
    } else {
        uint i = (part-5)&3;
        const float rate[8] = { 3.f,-4.f,5.f,-3.f, -6.f,5.f,-7.f,8.f };
        float2x2 turn = spin(rate[min(part-5,7u)]*q);
        p.xz = posts[i]+turn*(p.xz-posts[i]);
        n.xz = turn*n.xz;
    }
}
static inline float daylight(float3 p, float3 n, constant float4x4 &sun, depth2d<float> depth) {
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
static inline float feet(float2 p, constant float4 *contacts) {
    float o = 0.f;
    for (int i = 0; i < 4; ++i) {
        float2 d = p-contacts[i].xy;
        o = max(o,contacts[i].w*exp(-dot(d,d)*contacts[i].z));
    }
    return o;
}
static inline float3 heaven(float3 ray) {
    float h = max(ray.y+skyDip,0.f);
    float3 c = mix(skyTop,skyHigh,exp(-3.6f*h*h*4.f));
    c = mix(c,skyMid,exp(-h*h*78.f-h*3.6f));
    return mix(c,skyLow,exp(-h*h*420.f-h*7.f));
}
static inline float3 mirrored(float3 R) {
    float3 c = heaven(float3(R.x,max(R.y,-.1f),R.z));
    c = mix(c,float3(.62f,.43f,.28f),smoothstep(-.02f,-.22f,R.y));
    return c+float3(1.6f,1.25f,.8f)*pow(saturate(dot(R,key)),24.f);
}
static inline float3 matte(float3 c, float3 n, float sun, float open) {
    float direct = saturate(.06f+.98f*dot(n,key));
    float3 fill = skyInk*(.62f+.38f*n.y)+warmInk*saturate(.5f-.6f*n.y);
    return c*(fill*mix(.34f,1.f,open)+sunInk*direct*sun);
}
static inline float dressed(float3 p, float foot) {
    float broad = soft(p*float3(.9f,2.1f,.9f)+3.f)-.5f, mid = soft(p*float3(3.7f,8.f,3.7f))-.5f;
    float fine = (soft(p*31.f)-.5f)*(1.f-smoothstep(.006f,.022f,foot));
    float vein = abs(soft(p*float3(1.3f,2.6f,1.3f)+2.4f*broad+11.f)-.5f);
    float pit = smoothstep(.80f,.93f,soft(p*13.f+5.f))*(1.f-smoothstep(.004f,.014f,foot));
    return 1.f+.20f*broad+.13f*mid+.08f*fine-.045f*(1.f-smoothstep(.0f,.030f+foot,vein))-.06f*pit;
}
static inline float paving(float r, float a, float first, float deep, float across, thread float &gap, thread float2 &id) {
    float row = floor((r-first)/deep), n = max(6.f,round(6.2831853f*(first+(row+.5f)*deep)/across));
    float s = (a/6.2831853f+.5f)*n+.5f*fmod(abs(row),2.f)+.37f*row;
    float col = floor(s);
    id = float2(fmod(col,n),row);
    float inR = (r-first)-row*deep, inA = (s-col)*6.2831853f*r/n;
    gap = min(min(inR,deep-inR),min(inA,6.2831853f*r/n-inA));
    return cellHash(id+9.f).x;
}
static inline float3 starBloom(float2 q, float r, float px, float points, float narrow) {
    float a = atan2(q.y,q.x), step = 6.2831853f/points;
    a = abs(a-step*round(a/step));
    float l = length(q);
    float2 e = l*float2(cos(a),sin(a));
    float d = (e.x-r)*narrow+e.y*sqrt(1.f-narrow*narrow);
    return float3(inside(d,px),e.y,l);
}
static float3 deck(float2 u, float3 pigment, float foot, thread float &metal, thread float &gloss, thread float2 &tilt) {
    const float3 night = float3(.030f,.105f,.300f), brass = float3(.92f,.60f,.22f), pearl = float3(.86f,.82f,.72f), lagoon = float3(.035f,.42f,.47f);
    float r = length(u), a = atan2(u.y,u.x), px = foot;
    float gap; float2 id;
    float tone = paving(r,a,.66f,.60f,.95f,gap,id);
    float3 p3 = float3(u.x,0,u.y);
    float3 c = pigment*mix(.86f,1.08f,tone)*dressed(p3+id.xyx*3.1f,foot);
    c *= mix(float3(.95f,.99f,1.06f),float3(1.06f,.99f,.88f),cellHash(id+3.f).y);
    float vein = soft(u*1.35f+2.2f*soft(u*.8f+id));
    c *= 1.f-.075f*smoothstep(.45f,.8f,vein);
    float joint = stroke(gap,.0065f,px);
    c = mix(c,pigment*float3(.42f,.40f,.44f),joint*.85f);
    gloss = .55f;
    tilt = float2(0.f);
    float2x2 lean = spin(.6435f);
    float2 v = lean*u;
    float m = 0.f;
    for (int s = -1; s <= 1; s += 2) {
        float2 e = (v-float2(0,.46f*s))/float2(2.14f,1.20f);
        float k = length(e), grad = length(e/float2(2.14f,1.20f))/max(k,1e-3f);
        m = max(m,stroke((k-1.f)/max(grad,1e-3f),.0085f,px));
    }
    m *= smoothstep(.70f,.74f,r)*(1.f-smoothstep(2.36f,2.40f,r));
    float heart = inside(r-.60f,px);
    if (r < .72f) {
        float3 h = night*(1.f+.5f*soft(u*5.f));
        float2 w = spin(.6435f)*u;
        for (int s = -1; s <= 1; s += 2) {
            float2 o = w*float(s);
            float lune = max(length(o)-.485f,.445f-length(o-float2(0,-.150f)));
            float k = inside(lune,px);
            h = mix(h,s < 0 ? lagoon*1.5f : brass,k);
            metal = max(metal,s > 0 ? k*heart : 0.f);
        }
        float3 star = starBloom(u,.265f,px,8.f,.30f), big = starBloom(u,.30f,px,4.f,.22f);
        float k = max(star.x*step(.0f,1.f),big.x);
        h = mix(h,mix(pearl,brass,step(.0f,sin(atan2(u.y,u.x)*8.f))*.55f),k);
        c = mix(c,h,heart);
        m = max(m*(1.f-heart),max(stroke(r-.60f,.017f,px),stroke(r-.655f,.0065f,px)));
        gloss = mix(gloss,1.f,heart);
    }
    float band = inside(abs(r-2.72f)-.215f,px);
    if (r > 2.44f && r < 3.02f) {
        float3 b = night*(.86f+.55f*soft(float2(a*7.f,r*4.f))+.22f*soft(u*13.f));
        float k = 72.f/6.2831853f, d = (fract(a*k)-.5f)/k*r, dayId = floor(a*k+36.f);
        float whole = step(fmod(dayId,6.f),.5f);
        float tick = stroke(d,.0062f,px)*inside(abs(r-(whole > 0.f ? 2.575f : 2.558f))-(whole > 0.f ? .040f : .022f),px);
        b = mix(b,pearl,tick*.9f);
        float k12 = 12.f/6.2831853f, id12 = floor(a*k12+6.f);
        float along = ((fract(a*k12)-.5f)/k12)*r, out = r-2.735f;
        float l = length(float2(along,out)), R = .112f;
        float phase = id12/12.f*2.f-1.f;
        float edge = (phase < 0.f ? 1.f : -1.f)*along-(1.f-2.f*(1.f-abs(phase)))*sqrt(max(R*R-out*out,0.f));
        float disc = inside(l-R,px);
        float moonlit = disc*saturate(edge/px+.5f);
        b = mix(b,night*.45f,disc);
        b = mix(b,pearl*(1.f-.10f*soft(float2(along,out)*38.f+id12)),moonlit);
        float ring = stroke(l-R-.013f,.0105f,px);
        float roll = (fract(a*k12+.0f)-.5f);
        float glyph = stroke((out+.045f-.022f*sin(roll*50.265f))/sqrt(1.f+.60f*pow(cos(roll*50.265f),2.f)),.0060f,px)*smoothstep(R+.075f,R+.085f,l)*.75f;
        b = mix(b,lagoon*1.7f,glyph);
        c = mix(c,b,band);
        metal = max(metal,ring*band);
        c = mix(c,brass,ring*band);
        m = max(m*(1.f-band),max(stroke(r-2.505f,.014f,px),stroke(r-2.935f,.014f,px)));
        m = max(m,stroke(r-2.462f,.005f,px));
        gloss = mix(gloss,1.f,band);
    }
    c = mix(c,brass,m);
    metal = max(metal,m);
    return c;
}
static inline float3 brassLight(float3 c, float3 p, float3 n, float3 V, float sun, float open, float foot) {
    float wear = soft(p*float3(5.f,5.f,5.f))*.65f+soft(p*17.f)*.35f;
    float green = smoothstep(.70f,.95f,wear+.42f*(1.f-open))*.30f;
    float3 R = reflect(-V,n);
    float nv = saturate(dot(n,V));
    float3 env = mirrored(R)*.85f+float3(.20f,.16f,.12f);
    float blur = 1.f-smoothstep(0.f,.05f,foot);
    float3 f = mix(c,float3(1.f,.95f,.85f),.75f*pow(1.f-nv,5.f));
    float3 H = normalize(V+key);
    float spec = pow(saturate(dot(n,H)),70.f)*1.5f+.35f*pow(saturate(dot(n,H)),14.f);
    spec *= smoothstep(0.f,.18f,dot(n,key));
    float3 gilt = f*(env*(.72f+.16f*(wear-.5f)*blur)*mix(.40f,1.f,open)+sunInk*(.42f*saturate(dot(n,key))+spec)*sun);
    float3 old = matte(float3(.075f,.31f,.27f)*(.8f+.4f*wear),n,sun,open);
    return mix(gilt,old,green);
}
static inline float3 glazeLight(float3 c, float3 n, float3 V, float sun, float open, float shine) {
    float nv = saturate(dot(n,V));
    float f = (.035f+.55f*pow(1.f-nv,5.f))*shine;
    float3 H = normalize(V+key);
    return mix(matte(c,n,sun,open),mirrored(reflect(-V,n)),f)
         + sunInk*(1.1f*pow(saturate(dot(n,H)),160.f)+.10f*pow(saturate(dot(n,H)),18.f))*sun*shine*smoothstep(0.f,.18f,dot(n,key));
}
static float3 globe(float index, float3 q, thread float &shine, float foot) {
    float3 w = q*2.1f+index*7.3f;
    float slow = soft(w)*.6f+soft(w*2.2f+3.f)*.28f+soft(w*5.1f)*.12f;
    float fine = soft(w*9.f)*.6f+soft(w*19.f)*.4f;
    shine = 1.f;
    if (index < .5f) {
        float land = smoothstep(.520f,.535f,slow+.03f*(fine-.5f)), shelf = smoothstep(.43f,.53f,slow);
        float3 c = mix(float3(.012f,.115f,.36f),float3(.03f,.50f,.56f),shelf);
        c = mix(c,mix(float3(.93f,.78f,.46f),float3(.20f,.42f,.10f),smoothstep(.53f,.57f,slow))*(.8f+.4f*fine),land);
        shine = 1.f-.8f*land;
        return mix(c,float3(.92f,.95f,.96f),smoothstep(.84f,.90f,abs(q.y)+.08f*fine));
    }
    if (index < 2.5f) {
        float lat = q.y+.045f*(soft(w*float3(1.6f,4.f,1.6f))-.5f)+.020f*(fine-.5f);
        float b = lat*4.6f+index, n = floor(b), k = b-n;
        float2 h = cellHash(float2(n,index)), g = cellHash(float2(n+1.f,index));
        float v = mix(h.x,g.x,smoothstep(.78f,1.f,k)), hue = mix(h.y,g.y,smoothstep(.78f,1.f,k));
        float3 lo = index < 1.5f ? float3(.030f,.27f,.36f) : float3(.62f,.20f,.055f), hi = index < 1.5f ? float3(.55f,.84f,.76f) : float3(.98f,.74f,.36f);
        float3 c = mix(lo,hi,v)*mix(float3(1.f),index < 1.5f ? float3(.75f,.95f,1.15f) : float3(1.05f,.85f,.72f),hue);
        c *= .93f+.14f*soft(float3(w.x,q.y*46.f,w.z));
        float2 s = float2(atan2(q.z,q.x)-.6f,(q.y+.24f)*2.6f);
        float storm = length(s*float2(1.f,1.35f));
        c = mix(c,mix(hi,float3(1.f,.95f,.85f),.5f),(1.f-smoothstep(.27f,.31f,storm))*(.75f+.25f*sin(storm*60.f)));
        return c;
    }
    if (index < 3.5f) {
        float3 c = mix(float3(.46f,.13f,.075f),float3(.86f,.44f,.24f),slow*1.3f-.1f);
        c = mix(c,float3(.93f,.72f,.50f),smoothstep(.56f,.58f,slow+.04f*fine));
        shine = .25f;
        c *= 1.f-.28f*hump((slow-.47f)/.012f);
        return mix(c*(.88f+.24f*fine),float3(.95f,.95f,.93f),smoothstep(.88f,.92f,abs(q.y)+.06f*fine));
    }
    if (index < 4.5f) {
        float a = abs(soft(w*1.7f)-.5f), b = abs(soft(w*3.3f+5.f)-.5f);
        float3 c = mix(float3(.17f,.13f,.46f),float3(.48f,.44f,.80f),slow);
        c = mix(c,float3(.82f,.90f,1.f),max(1.f-smoothstep(.012f,.028f,a),.6f*(1.f-smoothstep(.012f,.03f,b))));
        return mix(c,float3(.90f,.95f,1.f),smoothstep(.62f,.80f,q.y+.2f*fine));
    }
    float3 c = float3(.020f,.050f,.20f)*(.8f+.7f*slow);
    return c;
}
static inline float net(float2 p, float t) {
    p += .16f*float2(sin(p.y*2.1f+t*.8f),sin(p.x*2.6f-t*.7f));
    float2 cell = floor(p), f = p-cell;
    float a = 9.f, b = 9.f;
    for (int y = -1; y <= 1; ++y) for (int x = -1; x <= 1; ++x) {
        float2 o = float2(x,y), h = cellHash(cell+o);
        float2 d = o+.5f+.40f*sin(t+6.2832f*h)-f;
        float e = dot(d,d);
        if (e < a) { b = a; a = e; } else b = min(b,e);
    }
    float wall = sqrt(b)-sqrt(a);
    return exp2(-13.f*wall)+.42f*exp2(-3.6f*wall);
}
constant float channelIn = 3.36f, channelOut = 3.92f, channelDeep = .30f;
static float3 tide(float3 p, float3 V, float range, float t, constant float4x4 &sunView, depth2d<float> depth, constant float4 *contacts) {
    float2 u = p.xz-pin;
    float r = length(u), foot = range*.00075f/max(V.y,.15f);
    float2 out = u/r, round = float2(-out.y,out.x);
    float a = atan2(u.y,u.x)*3.6f, k = 1.f-smoothstep(.02f,.07f,foot);
    float2 q1 = float2(a*1.7f-t*.23f,r*5.2f), q2 = float2(a*3.1f-t*.40f,r*8.f+t*.12f);
    const float e = .06f;
    float w1 = soft(q1), w2 = soft(q2);
    float2 slope = float2(soft(q1+float2(e,0))-w1,soft(q1+float2(0,e))-w1)*.55f+float2(soft(q2+float2(e,0))-w2,soft(q2+float2(0,e))-w2)*.40f;
    slope *= k/e*.16f;
    float3 N = normalize(float3(0,1,0)-float3(round.x,0,round.y)*slope.x-float3(out.x,0,out.y)*slope.y);
    float3 T = refract(-V,N,.752f);
    float2 step2 = T.xz/max(-T.y,.2f);
    float2 b = u+step2*channelDeep;
    float R = length(b), deep = channelDeep;
    float wall = 0.f;
    if (R < channelIn || R > channelOut) {
        float lim = R < channelIn ? channelIn : channelOut;
        float f = saturate((lim-r)/(R-r));
        deep *= f; b = u+step2*deep; wall = 1.f;
    }
    float sun = daylight(float3(b.x+pin.x,p.y-deep*.6f,b.y+pin.y),float3(0,1,0),sunView,depth);
    float br = length(b), ba = atan2(b.y,b.x);
    float gap; float2 id;
    float tone = paving(br,ba,channelIn-.02f,.30f,.62f,gap,id);
    float3 stoneBed = float3(.70f,.60f,.44f)*mix(.86f,1.08f,tone)*dressed(float3(b.x,0,b.y)+id.xyx,foot);
    float3 bed = stoneBed*(1.f-.45f*stroke(gap,.009f,foot));
    bed = mix(bed,float3(.86f,.72f,.45f),.75f*smoothstep(.50f,.72f,soft(float2(ba*5.f,br*3.f))+.35f*(br-channelIn-.28f)));
    bed = mix(bed,float3(.62f,.52f,.40f)*(1.f-.45f*deep/channelDeep),wall);
    float gather = net(b*2.7f+.15f*slope,t*.9f), wide = net(b.yx*1.5f+7.f,t*.7f);
    float lit = sun*(1.f+.75f*(gather*(.4f+.8f*wide)-.18f)*(1.f-smoothstep(.02f,.08f,foot)));
    float3 c = bed*(skyInk*.85f+sunInk*.80f*lit);
    float path = deep*(1.f+.8f/max(-T.y,.3f));
    c = c*exp(-float3(3.6f,.62f,.40f)*path)+float3(.002f,.120f,.170f)*(1.f-exp(-2.2f*path))*(.5f+.5f*sun);
    float surf = daylight(p,float3(0,1,0),sunView,depth);
    float fres = .02f+.75f*pow(1.f-saturate(dot(N,V)),5.f);
    float3 Rr = reflect(-V,N);
    c = mix(c,heaven(Rr),fres);
    float3 H = normalize(V+key);
    c += float3(1.0f,.9f,.7f)*pow(saturate(dot(N,H)),900.f)*surf*k;
    float edge = min(r-channelIn,channelOut-r);
    c *= 1.f-.30f*exp2(-edge*22.f);
    c = mix(c,float3(.80f,.93f,.92f)*(skyInk+.5f*sunInk*surf),.55f*stroke(edge-.012f-.008f*w1,.006f,foot));
    return c*(1.f-.5f*feet(p.xz,contacts));
}
static inline float2 sward(float2 p, float size, float px, float salt) {
    float2 q = p/size, cell = floor(q), f = q-cell;
    px /= size;
    float best = -1.f, tone = 0.f, cover = 0.f;
    for (int y = -1; y <= 1; ++y) for (int x = -1; x <= 1; ++x) {
        float2 o = float2(x,y), h = cellHash(cell+o+salt), g = cellHash(cell+o+salt+57.f);
        float2 d = f-o-.15f-.7f*h, dir = float2(cos(6.2832f*g.x),sin(6.2832f*g.x));
        float u = dot(d,dir), len = .72f+.26f*g.y;
        float s = saturate(u/len), v = dot(d,float2(-dir.y,dir.x))-.16f*(h.x-.5f)*s*s;
        float half1 = .21f*sqrt(1.f-s)*(.45f+.55f*saturate(s*5.f))+.008f;
        float k = saturate((half1-abs(v))/px+.5f)*saturate(2.f*half1/px+.1f)*saturate(u/px+.5f)*saturate((len-u)/px+.5f);
        if (k > .02f && h.y > best) { best = h.y; tone = mix(tone,(.25f+.75f*s)*(.78f+.44f*g.y)+(v > 0.f ? .10f : 0.f),k); cover = max(cover,k); }
    }
    return float2(cover,tone);
}
static float3 sky(float3 ray, float t, texture2d<half> tile) {
    constexpr sampler tiling(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4));
    float h = ray.y+skyDip;
    float2 floorAt = ray.xz/max(.035f,-h+.03f)*float2(.55f,1.1f);
    float comb = soft(floorAt)*.6f+soft(floorAt*2.7f+4.f)*.4f;
    float3 deck = mix(mix(cloudShade,cloudBody,.45f+.45f*comb),cloudSun*.92f,.38f*smoothstep(.45f,.85f,comb));
    float3 c = mix(deck,heaven(ray),smoothstep(-.012f,.004f,h));
    float turn = atan2(ray.x,-ray.z), high = asin(clamp(ray.y,-1.f,1.f));
    float dusk = smoothstep(.085f,.24f,h);
    if (dusk > 0.f) {
        for (int layer = 0; layer < 2; ++layer) {
            float size = layer!=0 ? .085f : .034f, row = floor(high/size), n = max(1.f,floor(6.2831853f*cos((row+.5f)*size)/size));
            float x = (turn/6.2831853f+.5f)*n, col = floor(x);
            float2 id = float2(col,row+40.f*layer), rnd = cellHash(id), more = cellHash(id+77.f);
            if (rnd.x > (layer ? .50f : .46f)) continue;
            float2 d = (float2(x-col,high/size-row)-.2f-.6f*more)*size;
            d.x *= 1.f;
            float r = (layer ? .00090f : .00062f)*(.6f+.8f*more.x), l = length(d);
            float beat = .82f+.18f*sin(t*1.0471976f*(1.f+floor(3.f*rnd.y))+40.f*more.y);
            float glow = saturate((r-l)/.0006f+.5f)+(layer ? .22f*exp2(-l*620.f)+.55f*(exp2(-abs(d.x)*2600.f-abs(d.y)*330.f)+exp2(-abs(d.y)*2600.f-abs(d.x)*330.f)) : 0.f);
            c += mix(float3(1.f,.84f,.62f),float3(.70f,.86f,1.f),rnd.y)*glow*dusk*beat*(layer ? 1.f : .62f);
        }
    }
    float3 m = normalize(float3(.200f,-.150f,-1.f));
    float3 mx = normalize(cross(m,float3(0,1,0))), my = cross(mx,m);
    float2 d = float2(dot(ray,mx),dot(ray,my))/.043f;
    float l = length(d);
    if (dot(ray,m) > 0.f && l < 1.05f) {
        float3 q = float3(d,sqrt(max(0.f,1.f-l*l)));
        float seas = soft(q*2.0f+4.f)*.62f+soft(q*4.7f+1.f)*.28f+soft(q*11.f)*.10f;
        float3 face = mix(float3(1.f,.93f,.76f),float3(.66f,.72f,.80f),smoothstep(.47f,.60f,seas));
        for (int k = 0; k < 2; ++k) {
            float2 o = k!=0 ? float2(.30f,-.42f) : float2(.52f,.30f);
            float2 e = q.xy-o; float cr = length(e)/(k ? .10f : .065f);
            face = mix(face,float3(1.f,.97f,.88f),.55f*exp2(-1.1f*cr)*(.55f+.45f*sin(atan2(e.y,e.x)*(k ? 9.f : 7.f)))+.35f*hump((cr-1.f)/.25f));
        }
        float day = smoothstep(-.18f,.55f,dot(q,normalize(float3(.62f,.52f,.62f))));
        float3 lit = mix(c*.94f+float3(.02f,.03f,.05f),face*1.03f,day*.93f);
        c = mix(c,lit,saturate((1.f-l)*160.f));
    }
    float2 at = float2(turn*.6366198f+t*.00030f,1.f-(ray.y+.30f)/.60f);
    float2 fray = at*float2(170.f,64.f);
    float2 curl = float2(soft(fray),soft(fray+19.f))-.5f;
    curl += .5f*(float2(soft(fray*2.3f+7.f),soft(fray*2.3f+31.f))-.5f);
    at += curl*float2(.0017f,.0046f)+(float2(soft(fray*5.f+3.f),soft(fray*5.f+41.f))-.5f)*float2(.0011f,.0030f);
    if (at.y > 0.f && at.y < 1.f) {
        half4 cloud = tile.sample(tiling,float2(at.x,clamp(at.y,.004f,.996f)),level(0));
        float thin = soft(fray*1.6f+curl*2.f)*.6f+soft(fray*4.1f)*.4f;
        float cover = smoothstep(.26f+.26f*thin,.46f+.28f*thin,float(cloud.a))*(1.f-smoothstep(.925f,.99f,at.y));
        float l1 = saturate((float(cloud.r)*1.5f-.42f)/.68f);
        float3 body = mix(mix(cloudShade,cloudBody,smoothstep(.0f,.46f,l1)),cloudSun,smoothstep(.38f,.86f,l1));
        body = mix(body,skyLow*.85f,.20f*exp2(-900.f*h*h));
        c = mix(c,body,cover);
    }
    return c;
}
static float3 cloudLight(float3 p, float3 n, float open, float3 V, float range) {
    float3 g = 0.f, w = p*2.6f;
    float gain = 1.f, foot = range*.00075f;
    for (int i = 0; i < 4; ++i) {
        float keep = 1.f-smoothstep(.12f,.40f,foot*2.6f*exp2(float(i)*1.1f));
        g += gain*keep*(float3(soft(w),soft(w+9.f),soft(w+21.f))-.5f);
        w = w*2.15f+3.7f; gain *= .72f;
    }
    float3 m = normalize(n+.60f*g);
    float lit = smoothstep(-.45f,.98f,dot(m,key))*mix(.45f,1.f,open);
    float3 c = mix(mix(cloudShade,cloudBody,smoothstep(.12f,.58f,lit)),cloudSun,smoothstep(.52f,1.f,lit));
    c += .14f*pow(1.f-saturate(dot(m,V)),3.f)*skyLow*open;
    return mix(c,mix(cloudShade,cloudBody,.55f),.85f*smoothstep(20.f,36.f,range));
}
float3 orbitMood(float3 c) { return c*plantMood; }
float3 orbitSurface(uint material, float3 p, float3 n, float3 pigment, float2 uv, float tree,
                    float3 eye, float t, constant float4x4 &sunView, constant float4 *contacts,
                    texture2d<half> tile, depth2d<float> depth) {
    float3 to = eye-p;
    float range = length(to);
    float3 V = to/range;
    uint kind = uint(tree/32.f);
    float open = saturate((tree-32.f*float(kind)-2.f)/28.f);
    if (material != solid) return kind!=0 ? sky(-V,t,tile) : cloudLight(p,n,open,V,range);
    if (kind == 6) return tide(p,V,range,t,sunView,depth,contacts);
    if (kind == 5) {
        float beat = .5f+.5f*cos(.7853982f*t-uv.x);
        return pigment*mix(1.f,.55f+.75f*beat*beat*beat,saturate(uv.y));
    }
    float sun = daylight(p,n,sunView,depth);
    float foot = range*.00075f;
    if (kind == 4) {
        float index = floor(uv.x*.5f+.02f), a = (uv.x-2.f*index)*6.2831853f, r = sqrt(max(0.f,1.f-uv.y*uv.y));
        float3 q = float3(r*cos(a),uv.y,r*sin(a));
        if (index > 5.5f) {
            float3 w = q*5.f;
            float cell = soft(w+1.4f*soft(w*.8f+t*.05f))*.6f+soft(w*2.6f)*.4f;
            float nv = saturate(dot(n,V));
            return mix(float3(.96f,.40f,.05f),float3(1.20f,.90f,.38f),smoothstep(.18f,.85f,.55f*nv+.55f*cell));
        }
        float shine;
        float3 c = globe(index,q,shine,foot);
        return glazeLight(c,n,V,sun,open,shine)+.10f*skyInk*pow(1.f-saturate(dot(n,V)),2.5f);
    }
    if (kind == 2) return brassLight(pigment,p,n,V,sun,open,foot);
    if (kind == 3) return glazeLight(pigment*(.92f+.16f*soft(p*6.f)),n,V,sun,open,1.f)+pigment*uv.x;
    float contact = feet(p.xz,contacts);
    float flatFoot = foot/max(V.y,.15f);
    if (kind == 1) {
        float metal = 0.f, gloss = 0.f;
        float2 tilt;
        float3 c = deck(p.xz-pin,pigment,max(flatFoot*1.35f,.0012f),metal,gloss,tilt);
        float3 R = reflect(-V,n);
        float f = gloss*(.028f+.50f*pow(1.f-saturate(V.y),4.f));
        float3 stone = mix(matte(c,n,sun,open),heaven(R)*(.55f+.45f*sun),f);
        float3 gilt = c*(heaven(R)*.62f+sunInk*(.62f*sun)+warmInk);
        c = mix(stone,gilt,metal);
        return c*(1.f-contact*float3(.86f,.82f,.70f));
    }
    if (kind == 7) {
        float px = foot/sqrt(max(V.y,.08f)), r = uv.x;
        float broad = soft(p.xz*.8f)*.6f+soft(p.xz*2.1f+5.f)*.4f;
        float3 root = float3(.050f,.165f,.030f), tip = float3(.225f,.400f,.055f);
        float3 c = mix(root,tip,.40f+.34f*(broad-.5f));
        float seen = 1.f-smoothstep(.006f,.016f,px);
        if (seen > 0.f) {
            float2 under = sward(p.xz+3.1f,.055f,px,11.f), over = sward(p.xz,.078f,px,0.f);
            float3 d = mix(root*.72f,tip*.42f,.45f+.4f*(broad-.5f));
            d = mix(d,mix(root,tip,.02f+.66f*under.y),under.x);
            d = mix(d,mix(root,tip*1.22f,.10f+.86f*over.y),over.x);
            c = mix(c,d,seen);
        }
        c *= mix(.62f,1.f,smoothstep(4.6f,5.3f,r));
        c = matte(c,n,sun,open);
        return c*(1.f-contact*float3(.86f,.82f,.70f));
    }
    pigment *= dressed(p,foot);
    return matte(pigment,n,sun,open)*(1.f-.5f*contact);
}
