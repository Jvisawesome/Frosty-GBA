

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
using namespace outdoors;
constant float3 crownSun = float3(1.06f,.86f,.60f);
constant float3 crownShade = float3(.42f,.45f,.94f);
constant float3 crownGlow = float3(.06f,.17f,.19f);
constant float3 crownGold = float3(.93f,.58f,.17f);
constant float2 crownHeart = float2(10,15);
constant int plainStone = 0;
constant int courtStone = 1;
constant int trim = 2;
constant int glaze = 3;
constant int pathStone = 4;
constant int pointStone = 5;
constant int jewel = 6;
constant int wallStone = 7;
constant int runway = 8;
constant int bloom = 9;
constant int roundel = 10;
static inline float lineAt(float d, float half_, float foot) {
    return 1.f-smoothstep(half_-foot*.7f,half_+foot*.7f,abs(d));
}
static inline float daylight(float3 p, float3 n, constant float4x4 &view, depth2d<float> map) {
    float far = smoothstep(11.f,15.f,distance(p.xz,crownHeart));
    return far > .99f ? 1.f : mix(sunlight(p,n,view,map),1.f,far);
}
static inline float inside(float d, float foot) { return 1.f-smoothstep(-foot*.7f,foot*.7f,d); }
static inline float3 limestone(float3 p, float3 c, float foot, float tone) {
    float2 a = float2(p.x+.31f*p.y,p.z-.27f*p.y);
    float cloud = .62f*softNoise(a*.85f+p.y*.7f)+.38f*softNoise(a*2.3f+p.y*1.9f+7.f);
    float warm = softNoise(a.yx*1.3f+p.y*.8f+21.f);
    float tooth = (softNoise(a*52.f+p.y*61.f)-.5f)*(1.f-smoothstep(.004f,.012f,foot));
    c *= 1.f+.20f*(cloud-.5f)+tone+.05f*tooth;
    return c*mix(float3(1.02f,1.f,.97f),float3(1.02f,.975f,.925f),warm);
}
static inline float2 joint(float d, float foot) {
    float keep = 1.f-smoothstep(.010f,.030f,foot);
    return float2(lineAt(d,.0045f,foot),lineAt(abs(d)-.012f,.007f,foot))*keep;
}
static float4 sealInlay(float2 q, float foot) {
    float r = length(q);
    float4 o = 0.f;
    if (r > 2.16f) return o;
    float side = abs(q.x);
    const float4 line[4] = { float4(.22f,2.07f,.68f,-.16f), float4(.063f,1.84f,.31f,-.12f), float4(-.097f,1.56f,-.026f,-.11f), float4(-.244f,1.16f,-.34f,-.041f) };
    const float wide[4] = { .136f,.121f,.106f,.087f };
    for (int i = 0; i < 4; ++i) {
        float t = saturate((side-.24f)/(line[i].y-.24f));
        float mid = mix(line[i].x,line[i].z,t)+line[i].w*sin(3.14159f*t);
        float w = wide[i]*(.42f+.33f*sin(3.14159f*t))*(1.f-t*t*t*t*t);
        float d = max(abs(q.y-mid)-w,max(side-line[i].y,.56f-r));
        float feather = inside(d,foot), quill = lineAt(q.y-mid+.012f,.006f,foot);
        float barb = .5f+.5f*sin((side*5.f+(q.y-mid)*9.f)*6.2832f);
        float3 c = mix(float3(.045f,.27f,.33f),float3(.24f,.54f,.52f),smoothstep(-w,w,q.y-mid));
        c *= 1.f-.10f*barb*(1.f-smoothstep(.006f,.02f,foot));
        c = mix(c,crownGold,max(quill,lineAt(d+.008f,.007f,foot)));
        o = mix(o,float4(c,1),feather);
    }
    if (r < .60f) {
        float a = atan2(q.y,q.x);
        float3 c = mix(float3(.035f,.20f,.27f),float3(.05f,.34f,.40f),smoothstep(.1f,.5f,r));
        float petal = abs(fract(a*24.f/6.2832f)-.5f);
        c = mix(c,float3(.30f,.60f,.56f),inside(max(abs(r-.415f)-.045f*(1.f-1.9f*petal),0.f)-.001f,foot));
        c = mix(c,crownGold,max(lineAt(r-.523f,.016f,foot),lineAt(r-.340f,.007f,foot)));
        float2 k = float2(q.x,q.y+.045f);
        float s = saturate((k.y+.205f)/.50f);
        float d = max((abs(k.x)-.485f*sqrt(s)*(1.f-s))*.72f,abs(k.y-.045f)-.25f);
        float3 gem = mix(float3(.015f,.26f,.36f),float3(.32f,.74f,.70f),saturate(.45f+1.6f*k.y+1.5f*k.x));
        float rim = saturate((k.y+.232f)/.572f);
        float band = max((abs(k.x)-.545f*sqrt(rim)*(1.f-rim))*.72f,abs(k.y-.054f)-.286f);
        c = mix(c,crownGold,inside(band,foot));
        c = mix(c,gem,inside(d,foot));
        o = mix(o,float4(c,1),inside(r-.539f,foot));
    }
    return o;
}
struct CrownPaint { float3 c; float gloss, metal, sunk; };
static CrownPaint courtPaint(float2 u, float3 p, float3 pigment, float foot, thread float3 &n) {
    CrownPaint o = { pigment, .30f, 0.f, 0.f };
    float r = length(u), a = atan2(u.y,u.x)/6.2832f+.5f;
    float inner = r < 1.18f ? .62f : r < 2.02f ? 1.18f : 2.02f, count = r < 1.18f ? 8.f : r < 2.02f ? 12.f : 18.f;
    float turn = r < 1.18f ? 0.f : r < 2.02f ? .5f : .25f;
    float k = a*count+turn, id = floor(k), across = (fract(k)-.5f)/count*6.2832f*r;
    float edge = min(3.14159f*r/count-abs(across),min(abs(r-1.18f),abs(r-2.02f)));
    if (r < .62f || r > 2.62f) edge = 1.f;
    float2 h = scatter(float2(id,floor(inner*9.f)));
    float2 seam = joint(edge,foot);
    o.c = limestone(p+float3(h.x*7.f,0,h.y*5.f),pigment,foot,.17f*(h.x-.5f));
    o.c *= mix(float3(1.f),float3(1.04f,.98f,.92f),h.y-.5f);
    o.c *= (1.f-.42f*seam.x)*(1.f+.07f*seam.y);
    o.sunk = seam.x;
    float band = inside(abs(r-2.72f)-.078f,foot);
    if (band > 0.f) {
        float w = a*36.f, f = fract(w)-.5f;
        float wave = (r-2.72f)/.078f-1.05f*cos(6.2832f*f)*.62f;
        float3 sea = mix(float3(.020f,.17f,.25f),float3(.045f,.34f,.38f),smoothstep(-1.f,1.f,wave));
        sea = mix(sea,float3(.52f,.72f,.64f),lineAt(wave,.13f,foot*12.f));
        sea *= .92f+.16f*scatter(float2(floor(w),4.f)).x;
        o.c = mix(o.c,sea,band);
        o.gloss = mix(o.gloss,.75f,band);
    }
    float gold = max(max(lineAt(r-2.626f,.010f,foot),lineAt(r-2.814f,.010f,foot)),lineAt(r-.60f,.006f,foot));
    float4 seal = sealInlay(float2(u.x,-u.y),foot);
    o.c = mix(o.c,seal.rgb,.80f*seal.a);
    o.gloss = mix(o.gloss,.6f,seal.a);
    o.c = mix(o.c,crownGold,gold);
    o.metal = gold;
    return o;
}
static CrownPaint pathPaint(float2 at, float3 p, float3 pigment, float foot, bool cloth, thread float3 &n) {
    CrownPaint o = { pigment, .22f, 0.f, 0.f };
    float row = floor(at.y/.92f), v = fract(at.y/.92f)-.5f;
    float split = (fmod(abs(row),2.f) < 1.f ? .34f : -.30f);
    float edge = min((.5f-abs(v))*.92f,abs(at.x-split));
    float2 h = scatter(float2(row,at.x > split ? 3.f : 8.f)), seam = joint(edge,foot);
    o.c = limestone(p+h.x*6.f,pigment,foot,.11f*(h.x-.5f))*(1.f-.42f*seam.x)*(1.f+.07f*seam.y);
    float gold = lineAt(abs(at.x)-.93f,.009f,foot), side = inside(abs(abs(at.x)-1.0f)-.030f,foot);
    if (cloth) gold = lineAt(abs(at.x)-1.42f,.009f,foot), side = inside(abs(abs(at.x)-1.50f)-.034f,foot);
    o.c = mix(o.c,mix(float3(.022f,.19f,.26f),float3(.04f,.28f,.33f),h.y),side);
    o.gloss = mix(o.gloss,.7f,side);
    if (cloth) {
        const float2 half_ = float2(.74f,2.10f);
        float2 q = at-float2(0,6.42f), g = abs(q)-half_;
        float d = max(g.x,g.y);
        float2 away = q+.045f*key.xz/key.y;
        float cast = inside(max(abs(away.x)-half_.x,abs(away.y)-half_.y),max(foot,.012f));
        o.c *= 1.f-.40f*cast*(1.f-.4f*smoothstep(0.f,.05f,d));
        float strand = abs(fract(q.x*21.f)-.5f), hang = g.y+.018f*scatter(float2(floor(q.x*21.f),step(0.f,q.y))).x;
        float tassel = inside(max(max(strand/21.f-.017f*(1.f-3.f*max(g.y,0.f)),hang-.115f),max(g.x,-g.y)),foot);
        o.c = mix(o.c,float3(.56f,.36f,.15f)*(.8f+.4f*(1.f-2.f*strand)),tassel); gold *= 1.f-tassel;
        float on = inside(d,foot);
        if (on > 0.f) {
            float fold = .55f*softNoise(q*float2(1.3f,.55f)+4.f)+.45f*softNoise(q*float2(4.2f,1.7f));
            float near = 1.f-smoothstep(.0022f,.0065f,foot);
            float rib = sin((q.x+q.y)*300.f)*(.6f+.4f*sin((q.x-q.y)*150.f));
            float2 k = q/float2(.185f,.26f); k.x += .5f*fmod(abs(floor(k.y)),2.f);
            float2 f = fract(k)-.5f;
            float drop = length(float2(f.x*(1.25f+1.5f*f.y),f.y*.95f));
            float damask = (inside(drop-.30f,foot*5.f)-inside(drop-.17f,foot*5.f))*(1.f-smoothstep(.007f,.02f,foot));
            float3 c = float3(.175f,.012f,.026f)*(1.f+.34f*(fold-.5f)+.16f*rib*near+.17f*damask);
            float3 band_ = float3(.050f,.016f,.050f)*(1.f+.16f*rib*near);
            c = mix(c,band_,inside(-d-.145f,foot));
            float line_ = max(lineAt(d+.145f,.0055f,foot),lineAt(d+.040f,.0085f,foot));
            c = mix(c,float3(.66f,.42f,.15f)*(.9f+.2f*rib*near),line_);
            float2 lean = g.x > g.y ? float2(sign(q.x),0) : float2(0,sign(q.y));
            float roll_ = smoothstep(-.035f,0.f,d);
            n = normalize(n+float3(lean.x,0,lean.y)*1.1f*roll_);
            c *= 1.f-.25f*smoothstep(-.012f,0.f,d);
            o.c = mix(o.c,c,on); o.gloss = mix(o.gloss,0.f,on); gold *= 1.f-on;
        }
    }
    o.c = mix(o.c,crownGold,gold);
    o.metal = gold;
    return o;
}
static CrownPaint roundelPaint(float3 p, float3 pigment, float foot, thread float3 &n) {
    CrownPaint o = { pigment, .24f, 0.f, 0.f };
    const float3 spots[3] = { float3(.5f,14.611f,1.45f), float3(20.1f,11.041f,1.5f), float3(10.f,26.2f,2.3f) };
    float3 at = spots[0];
    for (int i = 1; i < 3; ++i) if (distance(p.xz,spots[i].xy) < distance(p.xz,at.xy)) at = spots[i];
    float2 u = (p.xz-at.xy)/at.z;
    float r = length(u), a = atan2(u.y,u.x)/6.2832f+.5f, f = foot/at.z;
    float k = a*14.f, across = (.5f-abs(fract(k)-.5f))/14.f*6.2832f*r;
    float edge = r > .56f && r < .86f ? min(across,min(r-.56f,.86f-r)) : abs(r-.56f);
    float2 h = scatter(float2(floor(k),7.f)), seam = joint(edge*at.z,foot);
    o.c = limestone(p+h.x*5.f,pigment,foot,(r > .56f && r < .86f ? .12f : .0f)*(h.x-.5f))*(1.f-.42f*seam.x)*(1.f+.07f*seam.y);
    float gold = max(lineAt(r-.50f,.0045f,f),lineAt(r-.875f,.0045f,f)), glazed = inside(abs(r-.915f)-.026f,f);
    for (int i = 0; i < 2; ++i) {
        float m = abs(fract(a*8.f+.5f*i)-.5f)*2.f, reach = (i ? .43f : .31f)*(1.f-.62f*pow(m,1.8f));
        float d = r-reach;
        o.c *= 1.f-(i ? .07f : .05f)*inside(d,f);
        o.c *= 1.f-.30f*lineAt(d,.0035f,f)+.10f*lineAt(d+.010f,.004f,f);
    }
    gold = max(gold,inside(r-.05f,f));
    o.c = mix(o.c,float3(.035f,.26f,.32f),glazed);
    o.gloss = mix(o.gloss,.7f,glazed);
    o.c = mix(o.c,crownGold,gold);
    o.metal = gold;
    return o;
}
static float3 crownLit(CrownPaint m, float3 p, float3 n, float3 V, float sun, float open, float contact, float t) {
    float direct = saturate(.06f+1.02f*dot(n,key));
    float up = .5f+.5f*n.y;
    float low = exp2(-.55f*max(p.y+.1f,0.f))*(1.f-.55f*up);
    float3 cool = crownShade*(.70f+.42f*up)+float3(.10f,.075f,.035f)*(1.f-up)+crownGlow*low;
    cool *= mix(float3(1.22f,1.03f,.97f),float3(1.f),up*up);
    float play = low*smoothstep(1.9f,.2f,p.y)*(1.f-abs(n.y))*(1.f-sun*direct);
    if (play > .03f && open > .3f) {
        float2 wall = float2(p.x*.8f+p.z*.6f,p.y*.8f+.3f*p.z);
        float net = causticNet(wall*2.3f+float2(0,-t*.05f),t*.55f);
        cool += float3(.30f,.46f,.38f)*net*play*.26f;
    }
    float3 c = m.c*(cool*mix(.30f,1.f,open)+crownSun*direct*sun);
    float3 R = reflect(-V,n), H = normalize(V+key);
    float edge = pow(1.f-saturate(dot(n,V)),4.f);
    float3 above = skyGradient(normalize(float3(R.x,abs(R.y)+.02f,R.z)));
    c = mix(c,above,m.gloss*(.035f+.40f*edge)*open*(1.f-m.metal));
    c += m.gloss*(1.f-m.metal)*sun*float3(1.f,.93f,.78f)*.16f*pow(saturate(dot(n,H)),90.f);
    if (m.metal > 0.f) {
        float3 mirror = mix(float3(.20f,.17f,.14f),float3(.95f,.92f,.86f),smoothstep(-.35f,.75f,R.y));
        float3 g = m.c*(mirror*(.55f+.45f*open)+crownSun*direct*sun*.42f)+m.c*sun*1.1f*pow(saturate(dot(n,H)),30.f);
        c = mix(c,g,m.metal);
    }
    return c*(1.f-.78f*contact*float3(1.f,.93f,.80f));
}
static float3 bedPaint(float2 u, float foot, float tone) {
    float r = length(u), a = atan2(u.y,u.x)/6.2832f+.5f;
    float3 c = float3(.70f,.62f,.45f)*(1.f+.18f*(tone-.5f));
    float out = 1.f-smoothstep(8.6f,10.6f,r+1.6f*(tone-.5f));
    if (out > 0.f && foot < .2f) {
        float k = abs(fract(a*16.f)-.5f)*2.f, m = abs(fract(a*16.f+.5f)-.5f)*2.f;
        float one = 7.6f-2.5f*pow(k,1.7f), two = 6.1f-2.3f*pow(m,1.7f);
        float fill = inside(r-one,foot+.22f), fill2 = inside(r-two,foot+.18f);
        c = mix(c,float3(.50f,.78f,.68f)*(1.f+.12f*(tone-.5f)),fill*out*.55f);
        c = mix(c,float3(.90f,.84f,.66f),fill2*out*.55f);
    }
    return c;
}
static inline SeaPoint calmSkin(float2 q, float3 V, float range, float deep, float t, texture2d<half> tile) {
    SeaPoint k = seaSkin(q,V,range,deep,31.f,float2(0,-1),t,tile);
    k.fine.rg += 4.f;
    float2 a = float2(.84f*q.x+.54f*q.y,.84f*q.y-.54f*q.x), b = float2(.45f*q.x-.89f*q.y,.45f*q.y+.89f*q.x);
    float foot = range*.00075f/max(V.y,.05f);
    a.y *= 1.9f; b.y *= 1.7f;
    float2 roll_ = .30f*(float2(softNoise(a*.23f+t*.06f),softNoise(b*.27f-t*.05f+9.f))-.5f);
    const float size[4] = { .71f, 1.75f, 4.1f, 9.3f }, gain[4] = { .34f, .46f, .50f, .46f };
    for (int i = 0; i < 4; ++i) {
        float keep = 1.f-smoothstep(.10f,.42f,foot*size[i]);
        if (keep <= 0.f) break;
        float2 h = float2(softNoise(a*size[i]+t*(.10f+.05f*i)+5.f*i),softNoise(b*size[i]*1.13f-t*(.09f+.05f*i)+17.f*i));
        roll_ += gain[i]*keep*(abs(h*2.f-1.f)-.44f)*(i&1 ? float2(1,-1) : float2(-1,1));
    }
    float out = smoothstep(7.f,19.f,range);
    k.chop = mix(k.chop*.85f,roll_*mix(.34f,.13f,smoothstep(16.f,60.f,range)),out);
    k.slope = k.chop*.62f;
    k.broad = mix(.5f,k.broad,.45f);
    k.a.a = mix(k.a.a,.5f,out);
    return k;
}
static inline float3 landingFoam(float3 c, float2 q, float sun, float t, texture2d<half> tile) {
    float2 u = q-crownHeart;
    float r = length(u);
    if (r < 6.3f || r > 9.2f) return c;
    float a = atan2(u.x,-u.y), near = a > 0.f ? clamp(a,.405f,.935f) : clamp(a,-.925f,-.225f);
    float d = length(float2(r-8.70f,(a-near)*r));
    float lap = 1.15f*exp(-d*d*4.6f)+.50f*exp(-d*d*.9f);
    if (lap < .06f) return c;
    float boil = .5f*softNoise(q*5.2f+float2(t*.5f,-t*.7f))+.3f*softNoise(q*13.f-float2(t*.9f,t*.4f))+.2f*float(tile.sample(tiling,q*.37f+t*.02f).b);
    float froth = smoothstep(.98f-lap,1.36f-lap,boil+.16f);
    return mix(c,mix(float3(.60f,.84f,.93f),float3(1.04f,1.05f,1.f),mix(.45f,1.f,sun)),froth*.92f);
}
static float3 throughWater(float3 p, float3 V, float range, float deep, float3 under, float lap, float sun, float t,
                           texture2d<half> tile) {
    float drop = max(seaLevel-p.y,0.f);
    float2 q = p.xz+V.xz/max(V.y,.12f)*drop;
    SeaPoint k = calmSkin(q,V,range,deep,t,tile);
    return landingFoam(seaSurface(k,V,range,deep,under,lap,sun,t,tile),q,sun,t,tile);
}
static float3 lagoon(float3 p, float3 V, float range, float deep, float lap, float t, constant float4x4 &sunView,
                     depth2d<float> shadows, texture2d<half> tile) {
    float foot = range*.00075f/max(V.y,.15f);
    float2 shift = V.xz/max(V.y,.12f)*max(seaLevel-p.y,0.f);
    SeaPoint k = calmSkin(p.xz+shift,V,range,deep,t,tile);
    float2 at = p.xz-k.slope*min(deep,.8f)*.30f;
    float3 dry = float3(p.x,p.y,p.z)-.25f*float3(k.slope.x,0,k.slope.y)*min(deep,.8f)*.30f, up = float3(0,1,0);
    float sun = 1.f;
    if (deep < 3.8f && distance(p.xz,crownHeart) < 15.f) {
        float wide = .035f+.10f*min(deep,1.4f);
        sun = .28f*daylight(dry,up,sunView,shadows);
        for (int i = 0; i < 4; ++i) {
            float2 o = (i&1 ? float2(.42f,.91f) : float2(.91f,-.42f))*(i&2 ? wide : -wide);
            sun += .18f*daylight(dry+float3(o.x,0,o.y),up,sunView,shadows);
        }
    }
    float3 under = 0.f;
    float bed = 1.f-smoothstep(3.0f,3.8f,deep);
    if (bed > 0.f) {
        float tone = .6f*softNoise(at*.62f+4.f)+.4f*softNoise(at*1.9f);
        under = groundLight(bedPaint(at-crownHeart,foot,tone),float3(0,1,0),sun,0.f);
        float gather = smoothstep(.02f,.20f,deep)*exp2(-.60f*deep)*sun*(1.f-smoothstep(.06f,.2f,foot));
        if (gather > .02f) {
            float2 on = at+.10f*k.chop;
            float net = causticNet(on*1.30f,t*.7f+.7f), wide = causticNet(on.yx*.80f+7.f,t*.5f);
            under *= 1.f+gather*(.80f*net*(.45f+wide)-.16f);
        }
    }
    under *= bed;
    float3 c = seaSurface(k,V,range,deep,under,min(lap,.6f),sun,t,tile);
    return landingFoam(c,p.xz+shift,sun,t,tile);
}
static float3 fallingWater(float3 p, float3 n, float3 V, float x, float run, float height, float sun, float t, float foot,
                           texture2d<half> tile) {
    float speed = sqrt(run+.06f);
    float lane = x+.03f*sin(x*3.1f+t*.5f);
    float2 flow = float2(lane*.55f,speed*.62f-t*.42f), fine = float2(lane*1.7f,speed*.95f-t*.66f);
    float a = float(tile.sample(tiling,flow*float2(1.f,.55f)).b), b = float(tile.sample(tiling,fine*float2(1.f,.42f)+.37f).b);
    float broad = softNoise(float2(x*1.15f,3.f)), slow = softNoise(float2(x*3.4f,speed*2.2f-t*1.3f));
    float fall = saturate(run/max(height,.2f));
    float3 behind = float3(.20f,.46f,.46f)*(1.f+.12f*(slow-.5f));
    float3 body = mix(float3(.035f,.50f,.52f),float3(.012f,.31f,.42f),smoothstep(.0f,.8f,fall));
    float3 c = mix(behind,body,.62f+.22f*(slow-.5f));
    c *= .80f+.42f*broad;
    c += float3(.10f,.42f,.34f)*exp2(-7.f*run)*(.6f+.4f*sun);
    float facing = pow(1.f-saturate(dot(n,V)),3.f);
    c = mix(c,skyGradient(normalize(float3(.2f,.8f,.5f))),.03f+.10f*facing);
    float hair = .6f*softNoise(float2(lane*26.f,speed*4.2f-t*2.6f))+.4f*softNoise(float2(lane*61.f+5.f,speed*7.f-t*4.1f));
    hair = mix(hair,.5f,smoothstep(.012f,.04f,foot));
    float white = .27f+.40f*fall*fall+.26f*(broad-.5f);
    float threads = smoothstep(.98f-white,1.42f-white,.42f*a+.22f*b+.46f*hair+.12f);
    float veil = smoothstep(.25f,1.f,fall)*(.04f+.20f*slow)+.72f*smoothstep(.82f+.12f*slow,1.f,fall);
    float3 foam = mix(float3(.60f,.84f,.94f),float3(1.10f,1.10f,1.04f),.35f+.65f*sun);
    return mix(c,foam,saturate(max(threads*.72f,veil)));
}
static float3 stairStream(float3 p, float3 n, float3 V, float x, float run, float sun, float t, texture2d<half> tile) {
    float2 flow = float2(x*.62f,run*.30f-t*.16f);
    float lace = float(tile.sample(tiling,flow).b), fine = float(tile.sample(tiling,flow.yx*2.1f+.3f).b);
    float drop = 1.f-smoothstep(.25f,.8f,n.y);
    float2 bend = float2(lace-.5f,fine-.5f);
    float3 stone = float3(.58f,.60f,.48f)*(1.f+.10f*(softNoise(p.xz*5.f+bend)-.5f));
    float net = causticNet(float2(x,run-t*.35f)*4.6f+bend*.3f,t);
    float3 c = stone*mix(float3(.34f,.66f,.72f),float3(.56f,1.02f,.96f),sun)*(1.f+.55f*net*sun*(1.f-drop));
    c = mix(c,float3(.05f,.50f,.56f),.25f+.20f*drop);
    float3 R = reflect(-V,normalize(n+float3(bend.x*.25f,0,bend.y*.25f)));
    c = mix(c,skyGradient(normalize(float3(R.x,abs(R.y)+.02f,R.z))),.08f+.4f*pow(1.f-saturate(dot(n,V)),4.f));
    float foam = smoothstep(.62f,.98f,.55f*lace+.45f*fine+.46f*drop+.16f*smoothstep(.24f,.33f,abs(x)));
    return mix(c,mix(float3(.60f,.84f,.93f),float3(1.02f,1.03f,.98f),sun),foam*.80f);
}
static float3 dropWorld(float3 p, float3 d) {
    float3 sky = skyGradient(normalize(float3(d.x,max(d.y,.02f),d.z)));
    if (d.y > -.02f) return sky;
    float3 q = p-d*(p.y/min(d.y,-.02f));
    float r = distance(q.xz,crownHeart);
    float3 sea = mix(float3(.05f,.70f,.66f),float3(.006f,.25f,.55f),smoothstep(5.f,20.f,r));
    float stone = max(1.f-smoothstep(3.1f,3.6f,r),(1.f-smoothstep(1.4f,1.7f,abs(q.x-10.82f)))*step(q.z,13.f)*step(5.6f,q.z));
    float3 c = mix(sea,float3(.80f,.67f,.48f),stone);
    c = mix(c,float3(.90f,.42f,.55f),smoothstep(.45f,.85f,-d.y));
    return mix(sky,c,smoothstep(.02f,.16f,-d.y));
}
void crownVertex(thread float3 &p, uint kind, float2 uv, float t, bool casting) {
    if (casting && kind == 73) p = float3(0,-900,0);
    if (kind == 73 && uv.y < -1.5f) {
        float2 u = p.xz-crownHeart;
        float r = length(u), k = max(r-21.f,0.f);
        p.xz = crownHeart+u*((r+1.6f*k*k*k)/r);
    }
    if (kind == 72 && int(round(uv.y)) == jewel) p.y += .035f*sin(t*.7853982f);
}
float3 crownSurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra, float3 eye, float t,
                    constant float4x4 &sunView, constant float4 *contacts, texture2d<half> tile, depth2d<float> depth) {
    float3 to = eye-p;
    float range = length(to), foot = range*.00036f;
    float3 V = to/range;
    extra /= 255.f;
    if (kind == 73) {
        if (uv.y < 0.f) return airLight(lagoon(p,V,range,uv.x,extra,t,sunView,depth,tile),-V,min(range*.62f,72.f),0.f);
        float sun = daylight(p+float3(0,.03f,0),n,sunView,depth);
        if (pigment.r < .2f) return airLight(stairStream(p,n,V,uv.x,uv.y,sun,t,tile),-V,range,0.f);
        return fallingWater(p,n,V,uv.x,uv.y,pigment.r*4.f,sun,t,foot,tile);
    }
    int finish = int(round(uv.y));
    float flat_ = foot/max(abs(dot(n,V)),.16f);
    float sun = daylight(p,n,sunView,depth), contact = standing(p.xz,contacts);
    float2 u = p.xz-crownHeart;
    CrownPaint m = { pigment, .16f, 0.f, 0.f };
    if (finish == courtStone) m = courtPaint(u,p,pigment,flat_,n);
    else if (finish == pathStone || finish == runway) m = pathPaint(finish == runway ? u : float2(u.y-uv.x,u.x),p,pigment,flat_,finish == runway,n);
    else if (finish == roundel) m = roundelPaint(p,pigment,flat_,n);
    else if (finish == trim) { m.c = crownGold*(1.f+.10f*(softNoise(p.xz*4.f+p.y*5.f)-.5f)); m.gloss = .5f; m.metal = 1.f; }
    else if (finish == glaze) {
        float2 h = scatter(float2(floor(uv.x*4.f),floor(p.y*6.f)));
        m.c = pigment*(.90f+.2f*h.x)*(1.f-.35f*lineAt(fract(uv.x*4.f)-.5f,.012f,flat_*4.f)); m.gloss = .75f;
    } else if (finish == pointStone) {
        float w = abs(uv.x), lift = p.y+.05f, side = uv.x < 0.f ? -1.f : 1.f;
        float3 T = normalize(cross(float3(0,1,0),n));
        float bed = abs(fract(lift/1.15f)-.5f)*1.15f;
        float2 seam = joint((.575f-bed)*.8f,flat_)*step(w,.78f);
        m.c = limestone(p,pigment,flat_,0.f)*(1.f-.20f*seam.x);
        m.c *= mix(float3(1.04f,.95f,.88f),float3(1.f),smoothstep(-.2f,2.6f,lift));
        float k = w/.78f*3.f, flute = step(w,.78f)*smoothstep(.02f,.10f,w);
        n = normalize(n+T*side*(.26f*flute*sin(6.2832f*k)-.55f*smoothstep(.95f,1.f,w)+.40f*lineAt(w-.835f,.018f,flat_*.6f)));
        float crease = min(fract(k),1.f-fract(k));
        m.c *= 1.f-.17f*flute*(1.f-smoothstep(0.f,.16f,crease));
        float leafEdge = lineAt(w-.80f,.016f,flat_*.6f), rib = lineAt(w,.020f,flat_*.6f);
        m.c = mix(m.c,float3(.10f,.45f,.48f),inside(abs(w-.90f)-.045f,flat_*.6f)*.85f);
        m.metal = max(leafEdge,rib*.9f); m.c = mix(m.c,crownGold,m.metal);
    } else if (finish == wallStone) {
        float row = floor((p.y+.2f)/.42f), k = uv.x/.86f+.5f*fmod(abs(row),2.f);
        float edge = min(abs(fract((p.y+.2f)/.42f+.5f)-.5f)*.42f,abs(fract(k+.5f)-.5f)*.86f);
        float2 h = scatter(float2(floor(k),row)), seam = joint(edge,flat_);
        m.c = limestone(p+h.x*5.f,pigment,flat_,.12f*(h.x-.5f))*(1.f-.38f*seam.x)*(1.f+.06f*seam.y);
    } else if (finish == jewel) {
        const float3 heart = float3(10.82f,1.86f,7.25f);
        const float ball = .21f;
        float3 in_ = refract(-V,n,.752f);
        float chord = 2.f*ball*saturate(-dot(in_,n));
        float3 q = p+in_*chord, m2 = normalize((q-heart)*float3(1.f,.62f,1.f));
        float3 go = refract(in_,-m2,1.33f);
        if (dot(go,go) < .1f) go = reflect(in_,-m2);
        float3 c = dropWorld(q,go)*exp(-float3(2.4f,.40f,.24f)*(chord*2.1f+.03f));
        float gathered = pow(saturate(dot(go,key)),14.f)+.8f*smoothstep(.30f,.95f,dot(m2,-key))*sun;
        c += float3(1.05f,1.05f,.80f)*gathered*.42f;
        c *= mix(float3(1.f),float3(.42f,.66f,.78f),smoothstep(.45f,.92f,1.f-saturate(dot(n,V))));
        float rim = pow(1.f-saturate(dot(n,V)),4.f);
        float3 M = reflect(-V,n);
        c = mix(c,dropWorld(p,M)*1.05f,.025f+.80f*rim);
        c += float3(1.5f,1.4f,1.2f)*(pow(saturate(dot(n,normalize(V+key))),240.f)+.5f*pow(saturate(dot(n,normalize(V+normalize(float3(.45f,.8f,.35f))))),200.f));
        return airLight(c,-V,range,0.f);
    } else if (finish == bloom) {
        float3 N = dot(n,V) < 0.f ? -n : n;
        float direct = saturate(.34f+.66f*dot(N,key)), through = saturate(dot(-N,key));
        sun = daylight(p+key*.075f+N*.03f,N,sunView,depth);
        float vein = softNoise(float2(uv.x*7.f,3.f+pigment.g*9.f))-.5f;
        float3 deep = pigment*pigment*float3(1.05f,.75f,.85f)+pigment*.18f;
        float3 c = pigment*(1.f+.07f*vein);
        c = c*(crownShade*float3(1.28f,1.06f,1.12f)*(.75f+.25f*N.y)*mix(.45f,1.f,extra)+crownSun*direct*sun*.92f)+deep*crownSun*through*sun*.62f;
        return airLight(c,-V,range,0.f);
    } else m.c = limestone(p,pigment,flat_,0.f);
    float3 c = crownLit(m,p,n,V,sun,extra,contact,t);
    if (p.y < seaLevel) {
        float drop = seaLevel-p.y;
        float net = causticNet(p.xz*1.3f+p.y,t*.7f+.7f)*exp2(-1.2f*drop)*sun*smoothstep(.02f,.2f,drop);
        c = mix(c*.75f,throughWater(p,V,range,drop*1.5f,c*(1.f+.9f*net),(range > 17.f ? .5f : 0.f)*bump(drop/.035f),sun,t,tile),smoothstep(0.f,.012f,drop));
    } else c *= 1.f-.22f*(1.f-smoothstep(0.f,.05f,p.y-seaLevel));
    return airLight(c,-V,range,0.f);
}
