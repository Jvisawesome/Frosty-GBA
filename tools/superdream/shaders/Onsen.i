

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
constant float3 steamTint = float3(1.10f,1.06f,1.00f);
constant float steamBody = .62f;
constant float3 lampGlow = float3(1.70f,.92f,.32f);
constant float lampPool = .55f;
constant float3 columnSun = float3(1.16f,1.04f,.86f);
constant float3 columnShade = float3(.84f,.82f,1.14f);
constant float2 heart = float2(10,15);
static inline float inkLine(float d, float w, float foot) {
    float a = max(foot,.0012f);
    return (1.f-smoothstep(w-a*.5f,w+a,abs(d)))*saturate(w*2.2f/a);
}
static inline float3 steps5(float k, float3 a, float3 b, float3 c, float3 d, float3 e) {
    float3 o = mix(a,b,smoothstep(0.f,.16f,k));
    o = mix(o,c,smoothstep(.13f,.34f,k));
    o = mix(o,d,smoothstep(.30f,.62f,k));
    return mix(o,e,smoothstep(.60f,1.25f,k));
}
static float3 bathWater(float3 p, float2 uv, float lap, float plunge, float3 eye, float t, constant float4x4 &sunView,
                        constant float4 *contacts, texture2d<half> tile, depth2d<float> shadows) {
    float3 to = eye-p;
    float range = length(to);
    float3 V = to/range;
    float depth = max(uv.x,0.f), foot = range*.00075f/max(V.y,.15f);
    float2 q = p.xz;
    float4 a = float4(tile.sample(tiling,q*.085f+t*float2(.0032f,.0046f)));
    float4 b = float4(tile.sample(tiling,q.yx*.21f+t*float2(-.0062f,.0040f)));
    float calm = smoothstep(0.f,.25f,depth)*uv.y;
    float2 chop = ((a.rg-.5f)*.75f+(b.gr-.5f)*.42f)*calm;
    float2 at = q-V.xz/max(V.y,.35f)*depth*.26f-chop*min(depth,.9f)*.55f;
    float sun = sunlight(p,float3(0,1,0),sunView,shadows);
    float wander = softNoise(at*.85f)*.62f+softNoise(at*2.3f+5.f)*.26f+softNoise(at*6.1f)*.12f-.5f;
    float k = max(depth+.20f*wander*smoothstep(0.f,.2f,depth),0.f);
    float3 bed = steps5(k,float3(.95f,.80f,.58f),float3(.95f,.63f,.29f),float3(.80f,.78f,.38f),float3(.30f,.77f,.58f),float3(.02f,.50f,.60f));
    bed *= 1.f+.16f*(softNoise(at*float2(3.1f,2.6f)+8.f)-.5f)*(1.f-smoothstep(.4f,.8f,k));
    float drift = smoothstep(.50f,.74f,softNoise(at*.95f+13.f))*smoothstep(.05f,.12f,depth)*(1.f-smoothstep(.40f,.75f,depth))*uv.y;
    float grit = 1.f;
    float4 pebbles = drift > .02f && foot < .03f ? stones(at,5.4f,drift*.62f,sun,foot,grit) : float4(0.f);
    bed = mix(bed*mix(1.f,grit,.6f),pebbles.rgb*1.35f,pebbles.a);
    float2 warp = .34f*float2(softNoise(at*1.3f+t*.05f),softNoise(at.yx*1.3f+9.f))+.12f*chop;
    float net = causticNet(at*3.2f+warp*2.4f,t*.60f+.7f), wide = causticNet(at.yx*1.45f+warp+7.f,t*.45f);
    float light = pow(saturate(net*.76f),1.7f)*(.45f+1.15f*wide);
    bed *= 1.f+sun*(1.0f*light-.10f)*smoothstep(.02f,.16f,depth)*exp2(-1.9f*depth)*(1.f-smoothstep(.03f,.11f,foot));
    float veil = 1.f-exp(-1.15f*depth);
    float3 body = mix(float3(.05f,.66f,.62f),float3(.004f,.33f,.50f),smoothstep(.55f,1.7f,depth+.25f*wander));
    float shade = mix(.62f,1.f,sun);
    float3 c = bed*mix(float3(.42f,.58f,.72f),float3(1.10f,1.02f,.88f),sun)*exp(-float3(.80f,.12f,.12f)*depth);
    c = mix(c,body*shade*(1.f+.5f*(a.a-.5f)*.35f),veil*.78f);
    float3 M = normalize(float3(-chop.x,1.f,-chop.y));
    float fresnel = .025f+.55f*pow(1.f-saturate(dot(M,V)),4.6f);
    float3 R = reflect(-V,M);
    R.y = abs(R.y);
    c = mix(c,skyGradient(R)*float3(.80f,.95f,1.f),fresnel);
    float edge = smoothstep(.80f,.93f,lap+.10f*(b.a-.5f)+.05f*(softNoise(q*9.f)-.5f));
    float ring = bump((lap-.45f-.06f*sin(t*.8f+q.x*1.7f+q.y))/.035f)*.20f*smoothstep(.35f,.7f,softNoise(q*1.9f+t*.05f));
    c = mix(c,float3(.86f,1.f,.95f)*mix(float3(.55f,.75f,.90f),float3(1.06f,1.04f,.98f),sun),saturate(edge*.42f+ring));
    if (plunge < .98f) {
        float rough = .60f*softNoise(q*9.f+float2(t*.7f,-t*.5f))+.40f*softNoise(q*23.f-t*.9f);
        float froth = smoothstep(.30f,.02f,plunge+.30f*(rough-.5f));
        float froth2 = smoothstep(.52f,.72f,rough)*smoothstep(.55f,.12f,plunge);
        float wave = sin(plunge*46.f-t*4.2f+2.6f*softNoise(q*2.1f));
        float rings = smoothstep(.72f,.96f,wave)*smoothstep(.80f,.25f,plunge)*smoothstep(.34f,.56f,softNoise(q*3.7f+4.f));
        float white = saturate(max(max(froth,froth2*.8f),rings*.55f));
        c = mix(c,mix(float3(.55f,.92f,.92f),float3(1.12f,1.16f,1.10f),smoothstep(.25f,.75f,rough+.3f*froth))*mix(float3(.62f,.80f,.94f),float3(1.04f,1.02f,.96f),sun),white*.92f);
    }
    c *= 1.f-.45f*standing(q,contacts);
    return airLight(c,-V,range,0.f);
}
static float3 fallWater(float3 p, float3 n, float2 uv, float3 data, float3 eye, float t, constant float4x4 &sunView, depth2d<float> shadows) {
    float3 to = eye-p;
    float range = length(to);
    float3 V = to/range;
    float sun = sunlight(p,n,sunView,shadows), lean = dot(n,key);
    float3 light = float3(.50f,.66f,.80f)*(.72f+.28f*n.y)+float3(.78f,.66f,.46f)*(saturate(lean)+.55f*saturate(.35f-lean))*mix(.45f,1.f,sun);
    if (uv.y < -8.f) return airLight(mix(float3(.62f,.90f,.92f),float3(1.05f,1.06f,1.02f),saturate(.35f+.75f*n.y))*light,-V,range,0.f);
    float v = -1.f-uv.y, left = data.r, x = (uv.x-.5f)*2.f*data.g, seed = data.b*37.f;
    float run = v*1.5f-t*1.9f, sway = .035f*softNoise(float2(x*5.f+seed,v*2.f-t*.8f));
    float broad = softNoise(float2((x+sway)*11.f+seed,run*.55f)), fine = softNoise(float2((x+sway)*31.f+seed,run*1.1f+3.f)), hair = softNoise(float2((x+sway)*67.f+seed,run*1.7f+9.f));
    float close = 1.f-smoothstep(.004f,.016f,range*.00075f);
    float strand = broad*.55f+fine*.32f+mix(.5f,hair,close)*.13f;
    float rim = 1.f-abs(uv.x-.5f)*2.f;
    float3 deep = float3(.09f,.56f,.60f), clear = float3(.40f,.86f,.84f), white = float3(1.06f,1.12f,1.08f);
    float3 c = mix(deep,clear,smoothstep(.28f,.60f,strand+.12f*rim));
    float torn = saturate(.10f+.50f*smoothstep(.05f,.7f,v)+.62f*smoothstep(.34f,.0f,left+.16f*(fine-.5f)));
    c = mix(c,white,smoothstep(.78f-.46f*torn,.96f-.46f*torn,strand+.10f));
    c = mix(c,white,.75f*(1.f-smoothstep(.0f,.22f,rim+.18f*(fine-.5f)))*smoothstep(.03f,.18f,v));
    c *= light;
    float3 R = reflect(-V,n);
    float curl = 1.f-smoothstep(.02f,.16f,v);
    c = mix(c,float3(.30f,.78f,.68f)*light,.72f*(1.f-smoothstep(-.03f,.06f,v)));
    c = mix(c,skyGradient(float3(R.x,abs(R.y),R.z)),curl*(.04f+.22f*pow(1.f-saturate(dot(n,V)),3.f)));
    c += float3(1.1f,1.f,.8f)*sun*pow(saturate(dot(n,normalize(V+key))),34.f)*(.35f+.55f*curl);
    return airLight(c,-V,range,0.f);
}
static float3 stageStone(float2 p, thread float3 &n, float foot, thread float &wet) {
    float r = length(p), turn = atan2(p.y,p.x)+.6435f;
    float tone = .6f*softNoise(p*.9f+4.f)+.4f*softNoise(p*2.7f), grain = softNoise(p*71.f)-.5f, pit = softNoise(p*19.f);
    float near = 1.f-smoothstep(.006f,.020f,foot);
    wet = 0.f;
    if (r < 2.655f) {
        float inner = r < .893f ? 0.f : r < 1.845f ? .893f : 1.845f, outer = r < .893f ? .893f : r < 1.845f ? 1.845f : 2.655f;
        float count = r < .893f ? 8.f : r < 1.845f ? 10.f : 16.f, offset = r < .893f || r > 1.845f ? 0.f : .5f;
        float s = turn/6.2831853f*count-offset, id = floor(s), f = s-id;
        id -= count*floor(id/count);
        float side = min(f,1.f-f)*r*6.2831853f/count, ends = min(r-inner,outer-r);
        if (inner == 0.f) ends = outer-r;
        float worn = .006f*softNoise(p*7.f)+.010f*smoothstep(.70f,.95f,softNoise(p*4.3f+9.f));
        float d = min(side,ends)-worn;
        float2 h = scatter(float2(id+3.f+count*7.f,count));
        float3 c = mix(float3(.55f,.385f,.275f),float3(.70f,.535f,.375f),saturate(.25f+.5f*tone+.35f*(h.x-.5f)));
        c = mix(c,float3(.62f,.44f,.36f),.45f*step(.62f,h.y));
        c *= 1.f+.055f*grain*near-.035f*smoothstep(.70f,.90f,pit)*near;
        float2 bed = float2(cos(h.x*6.f),sin(h.x*6.f));
        float across = dot(p,bed), band = softNoise(float2(across*26.f+2.f*softNoise(p*3.f),dot(p,float2(-bed.y,bed.x))*1.6f+h.y*9.f));
        c *= 1.f+(.13f*(band-.5f)+.05f*(softNoise(p*31.f)-.5f))*(1.f-smoothstep(.010f,.030f,foot));
        float2 lane = float2(p.x*.8f-p.y*.6f,p.x*.6f+p.y*.8f);
        c *= 1.f+.10f*exp2(-1.1f*lane.y*lane.y)*(.7f+.6f*tone);
        float bevel = 1.f-smoothstep(.002f,.034f,d);
        float2 out = side < ends ? normalize(float2(-p.y,p.x))*(f < .5f ? -1.f : 1.f) : p/max(r,1e-3f)*(r-inner < outer-r && inner > 0.f ? -1.f : 1.f);
        n = normalize(n+float3(out.x,0,out.y)*bevel*.22f*smoothstep(.40f,.42f,r)+float3(h.x-.5f,0,h.y-.5f)*.035f);
        float joint = 1.f-smoothstep(.001f,.007f+foot,d);
        c = mix(c,mix(float3(.17f,.105f,.085f),float3(.24f,.27f,.08f),smoothstep(.45f,.75f,softNoise(p*1.9f+2.f))),joint*.66f*smoothstep(.40f,.42f,r));
        if (r < .46f) {
            float2 q = lane;
            float3 clay = q.x > 0.f ? float3(.80f,.235f,.105f) : float3(.90f,.66f,.36f);
            clay *= .94f+.18f*tone;
            float3 brass = float3(.74f,.38f,.17f)*(.86f+.28f*softNoise(p*13.f));
            float bar = inkLine(q.x,.020f,foot), rim = inkLine(r-.375f,.022f,foot), hub = 1.f-smoothstep(.098f,.098f+foot,r), eye = 1.f-smoothstep(.066f,.066f+foot,r);
            float all = 1.f-smoothstep(.397f,.397f+foot,r);
            float3 e = mix(clay,brass,saturate(bar+rim));
            e = mix(mix(e,brass,hub),float3(.95f,.78f,.48f),eye);
            c = mix(c,e,all);
            c *= 1.f-.35f*inkLine(r-.402f,.005f,foot);
        }
        return c;
    }
    float3 clay = mix(float3(.52f,.205f,.125f),float3(.66f,.31f,.17f),tone);
    float s = turn/6.2831853f*36.f, id = floor(s), f = s-id;
    id -= 36.f*floor(id/36.f);
    float2 h = scatter(float2(id,5.f));
    clay *= .90f+.20f*h.x+.05f*grain*near;
    float3 pale = float3(.86f,.56f,.31f)*(.9f+.2f*tone);
    float3 c = mix(clay,pale,saturate(inkLine(r-2.69f,.030f,foot)+inkLine(r-2.925f,.022f,foot)+inkLine(r-3.325f,.026f,foot)));
    if (r > 2.752f && r < 2.878f) {
        wet = 1.f;
        return float3(.10f,.52f,.48f);
    }
    if (r > 2.955f && r < 3.295f) {
        float2 q = float2((f-.5f)*r*6.2831853f/36.f,r-2.985f);
        float l = length(q);
        float fan = 0.f;
        for (int i = 1; i < 4; ++i) fan = max(fan,inkLine(l-(.075f+.062f*i),.0085f,foot));
        c = mix(c,pale,fan*.72f*step(0.f,q.y));
        c = mix(c,pale*1.05f,(1.f-smoothstep(.040f,.040f+foot,abs(q.x)*.8f+abs(q.y-.035f)*1.3f))*.85f);
        float gap = (.5f-abs(f-.5f))*r*6.2831853f/36.f;
        c *= 1.f-.42f*(1.f-smoothstep(.002f,.006f+foot,gap));
        n = normalize(n+float3(-p.y,0,p.x)/r*(f < .5f ? -1.f : 1.f)*.25f*(1.f-smoothstep(.002f,.022f,gap)));
    }
    return c;
}
static float3 terrace(float3 p, thread float3 &n, float s, float k, float3 data, float foot, float t, float sun, thread float &film) {
    float flow = data.r, hue = data.b;
    float side = 1.f-smoothstep(.35f,.8f,n.y), fine = 1.f-smoothstep(.010f,.035f,foot);
    float3 along = normalize(float3(-n.z,0,n.x)+1e-4f);
    float bend = .20f*softNoise(float2(s*1.3f,p.y*1.7f));
    const float e = .012f;
    float2 u = float2(s*6.5f+bend*4.f,p.y*.85f);
    float fold = softNoise(u)+.45f*softNoise(u*2.3f+3.f), next = softNoise(u+float2(e*6.5f,0))+.45f*softNoise((u+float2(e*6.5f,0))*2.3f+3.f);
    n = normalize(n-along*(next-fold)/e*.082f*side);
    float gour = fract(p.y*13.f+1.6f*softNoise(p.xz*2.4f)+.5f*softNoise(p.xz*7.f));
    float some = smoothstep(.50f,.72f,softNoise(float2(s*1.9f+hue*9.f,p.y*2.6f)))*smoothstep(.55f,.95f,k);
    float rim = (1.f-smoothstep(0.f,.24f,gour))*fine;
    float blot = softNoise(float2(s*.8f,p.y*1.1f)+hue*17.f);
    float3 ivory = float3(.95f,.84f,.67f), apricot = float3(.93f,.62f,.36f), rust = float3(.62f,.30f,.17f);
    float age = saturate(1.02f-k+.55f*(blot-.5f)+.20f*(hue-.5f));
    float3 c = mix(ivory,apricot,smoothstep(.20f,.85f,age)*.80f);
    float crease = smoothstep(.78f,.30f,fold)*side;
    c = mix(c,rust,crease*.42f);
    c *= 1.f+.10f*smoothstep(.75f,1.15f,fold)*side;
    c *= 1.f+(.08f*rim-.08f*smoothstep(.72f,.98f,gour)*fine)*some;
    c *= 1.f+.05f*(softNoise(p.xz*53.f+p.y*41.f)-.5f)*fine;
    float moss = smoothstep(.48f,.74f,softNoise(float2(s*1.6f+hue*5.f,p.y*1.9f)))*smoothstep(.60f,.15f,k)*side*(1.f-flow);
    c = mix(c,float3(.30f,.40f,.12f)*(.8f+.5f*softNoise(p.xz*17.f+p.y*13.f)),moss*.62f);
    float wet = smoothstep(.10f,.55f,flow+.25f*(fold-.7f));
    c *= mix(float3(1.f),float3(.68f,.57f,.52f),wet*side);
    float strand = softNoise(float2(s*21.f+bend*9.f,p.y*2.1f+t*1.7f))*.55f+softNoise(float2(s*47.f+bend*17.f,p.y*3.9f+t*2.6f))*.45f;
    film = wet*side*smoothstep(.66f,.78f,strand)*.75f;
    return c;
}
constant float4 vents[5] = {
    float4(8.70f,1.82f,5.95f,1.10f), float4(13.55f,1.32f,7.05f,1.05f), float4(7.05f,.50f,8.35f,.80f), float4(3.90f,.30f,12.0f,.90f), float4(15.75f,.32f,16.45f,.90f) };
static float3 steamOver(float3 c, float3 p, float3 eye, float t) {
    float3 ray = p-eye;
    float2 flat = ray.xz;
    float run = dot(flat,flat), size = sqrt(run);
    for (int i = 0; i < 5; ++i) {
        float2 d = vents[i].xz-eye.xz;
        float k = dot(d,flat)/run;
        if (k <= 0.f || k > 1.f) continue;
        float h = (eye.y+ray.y*k-vents[i].y)/vents[i].w;
        if (h < 0.f || h > 1.75f) continue;
        float l = (d.x*flat.y-d.y*flat.x)/size/vents[i].w;
        if (abs(l) > .62f) continue;
        float soft = k*size*.0016f/vents[i].w, clock = t*.33f+i*2.7f, fade = smoothstep(0.f,.18f,h)*(1.f-smoothstep(.70f,1.70f,h));
        for (int j = 0; j < 2; ++j) {
            float side = j!=0 ? -1.f : 1.f, tall = j!=0 ? 1.15f : 1.70f, g = h/tall;
            if (g > 1.f) continue;
            float mid = side*(.10f+.16f*h*sin(h*3.7f-clock*1.9f+j*1.3f)+.05f*h*sin(h*8.f-clock*3.3f));
            float w = (.035f+.115f*sin(3.1416f*pow(g,.62f)))*(1.f+.22f*sin(h*6.5f-clock*2.4f+j));
            float x = (l-mid)/max(w,.004f);
            if (abs(x) > 1.4f) continue;
            float rag = .26f*(softNoise(float2(l*7.f+i*5.f,h*4.f-clock*2.4f))-.5f);
            float a = 1.f-smoothstep(1.f-.28f-soft/w,1.f,abs(x)+rag);
            float body = .34f+.66f*smoothstep(-.9f,.9f,x*side);
            c = mix(c,steamTint,a*body*fade*steamBody);
        }
    }
    return c;
}
constant float3 lamps[9] = {
    float3(6.45f,.85f,10.02f), float3(14.05f,.88f,10.05f), float3(3.25f,.95f,12.75f), float3(17.05f,.98f,15.35f), float3(3.25f,.88f,17.75f),
    float3(15.6f,.80f,19.45f), float3(7.45f,.95f,24.7f), float3(12.15f,.95f,24.55f), float3(9.65f,1.1f,26.2f) };
static float3 lampLight(float3 p, float3 n) {
    float k = 0.f;
    for (int i = 0; i < 9; ++i) {
        float3 d = lamps[i]-p;
        float r = dot(d,d);
        if (r < 4.8f) k += saturate(.35f+.65f*dot(n,d)*rsqrt(max(r,.01f)))*pow(1.f-r/4.8f,2.f);
    }
    return float3(1.f,.50f,.17f)*(k*lampPool);
}
float3 onsenSurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra,
                    float3 eye, float t, constant float4x4 &sunView, constant float4 *contacts,
                    texture2d<half> tile, depth2d<float> depth) {
    if (kind == 0) return steamOver(pigment,p,eye,t);
    float open = extra/255.f;
    if (kind == 70 && uv.y < -.5f) return steamOver(fallWater(p,n,uv,pigment,eye,t,sunView,depth),p,eye,t);
    if (kind == 70) return steamOver(bathWater(p,uv,open,pigment.r,eye,t,sunView,contacts,tile,depth),p,eye,t);
    float3 to = eye-p;
    float range = length(to);
    float3 V = to/range;
    float sun = sunlight(p,n,sunView,depth), contact = standing(p.xz,contacts);
    float foot = range*.00075f;
    float3 c = pigment;
    float gloss = 0.f, glow = 0.f, film = 0.f, power = 40.f;
    if (uv.x < -1.5f) {
        float3 q = p*float3(15.f,10.f,15.f), cell, id = 0.f;
        q.xz += .8f*float2(softNoise(p.xy*3.1f),softNoise(p.zy*3.1f+5.f));
        cell = floor(q-.5f);
        float a = 9.f;
        for (int i = 0; i < 8; ++i) {
            float3 o = cell+float3(i&1,(i>>1)&1,i>>2), d = o+.10f+.80f*scatter(o)-q;
            float e = dot(d,d);
            if (e < a) { a = e; id = o; }
        }
        float3 h = scatter(id+31.f);
        float keep = 1.f-smoothstep(.12f,.34f,foot*15.f);
        float spray = softNoise(float2(p.x*2.9f+p.y*1.3f,p.z*2.9f-p.y*2.1f)), hollow = smoothstep(.46f,.24f,softNoise(float2(p.x*4.7f-p.y*3.1f,p.z*4.7f+p.y*3.7f)));
        n = normalize(n+keep*.95f*(h-.5f)+.5f*float3(spray-.5f,0,.5f-spray));
        c *= 1.f+keep*.62f*(h.y-.5f)+.50f*(spray-.5f);
        c = mix(c,c*float3(.42f,.52f,.62f),.62f*hollow);
        c = mix(c,c*float3(1.40f,1.18f,.70f),keep*step(.82f,h.x)*.65f);
        float direct = saturate(.34f+.70f*dot(n,key));
        float3 cool = c*float3(.24f,.46f,.56f)*(.72f+.28f*n.y)+float3(.002f,.012f,.020f);
        c = (cool+c*float3(1.42f,1.16f,.50f)*direct*sun)*mix(.42f,1.f,open);
    } else if (uv.x < -.5f) {
        float2 h = scatter(floor(pigment.rg*400.f));
        float2 q = p.xz, along = float2(cos(h.x*6.f),sin(h.x*6.f));
        float near = 1.f-smoothstep(.006f,.022f,foot), tone = .6f*softNoise(q*1.7f+h.y*9.f)+.4f*softNoise(q*4.3f);
        float band = softNoise(float2(dot(q,along)*19.f+2.4f*softNoise(q*2.6f),dot(q,float2(-along.y,along.x))*1.7f+h.y*9.f));
        c *= 1.02f+.22f*tone+.15f*(band-.5f)*near+.07f*(softNoise(q*63.f)-.5f)*near;
        float pit = smoothstep(.74f,.84f,softNoise(q*17.f))*smoothstep(.45f,.7f,softNoise(q*2.9f+3.f))*near;
        c *= 1.f-.26f*pit;
        float edge = uv.y+.16f*(softNoise(q*8.f)-.5f);
        c = mix(c,c*float3(1.20f,1.15f,1.06f),smoothstep(.66f,.90f,edge)*(1.f-smoothstep(.95f,1.02f,uv.y)));
        float hem = smoothstep(-.030f,-.052f,p.y+.022f*(softNoise(q*6.f)-.5f));
        c *= mix(float3(1.f),float3(.52f,.47f,.45f),hem);
        c = mix(c,float3(.30f,.36f,.12f),.5f*smoothstep(.62f,.80f,softNoise(q*3.3f+6.f))*smoothstep(.84f,1.f,edge));
        gloss = .45f*hem;
        c = groundLight(c,n,sun,contact)*mix(.5f,1.f,open);
    } else if (uv.x < .5f) {
        float wet;
        c = stageStone(p.xz-heart,n,foot/max(V.y,.2f),wet);
        if (wet > 0.f) {
            float2 q = p.xz-heart;
            float a = atan2(q.y,q.x), run = softNoise(float2(a*13.f-t*.55f,length(q)*17.f))*.6f+softNoise(float2(a*29.f-t*.9f,length(q)*31.f))*.4f;
            c = mix(c,float3(.62f,.93f,.84f),.55f*smoothstep(.58f,.80f,run));
            c *= .72f+.28f*smoothstep(2.752f,2.80f,length(q));
            gloss = .5f;
        }
        c = groundLight(c,n,sun,contact);
    } else if (uv.x < 1.5f) {
        float2 q = p.xz, w = q+.22f*float2(softNoise(q*2.1f),softNoise(q*2.1f+7.f));
        float tuft = softNoise(w*5.5f)*.55f+softNoise(w*12.f+3.f)*.45f;
        float blades = softNoise(float2(w.x*46.f+w.y*9.f,w.y*13.f))*.5f+softNoise(float2(w.x*31.f-w.y*17.f,w.y*19.f+w.x*6.f))*.5f;
        float close = 1.f-smoothstep(.012f,.045f,foot/max(V.y,.2f)), green = uv.y;
        c *= 1.f+green*(.62f*(tuft-.5f)+.80f*(blades-.5f)*close)+(1.f-green)*.10f*(tuft-.5f);
        c = mix(c,c*float3(1.35f,1.18f,.70f),green*.7f*smoothstep(.62f,.85f,blades*close+.3f*tuft));
        c = c*lampLight(p,n)+groundLight(c,n,sun,contact)*mix(.60f,1.f,open);
    } else {
        if (uv.x > 6.5f && uv.x < 7.5f) {
            float wall = 1.f-smoothstep(.3f,.7f,n.y), a = dot(p.xz,float2(n.z,-n.x)), id = floor(uv.y*211.f);
            float broad = softNoise(float2(a*1.9f+id,p.y*.55f)), grain = softNoise(float2(a*11.f+id,p.y*.7f));
            c *= 1.f+wall*(.20f*(broad-.5f)+.07f*(grain-.5f));
            float lift = p.y*.62f+id*.37f+.10f*p.x*(scatter(float2(id,5.f)).x-.5f)+.10f*p.z*(scatter(float2(id,6.f)).x-.5f), cell = floor(lift), at = (lift-cell-.5f)/.62f;
            float crack = step(.58f,scatter(float2(id,cell)).x)*(1.f-smoothstep(.006f,.012f+foot,abs(at)))*wall;
            c *= 1.f-.45f*crack;
            c *= 1.f+.12f*step(.58f,scatter(float2(id,cell)).x)*wall*(1.f-smoothstep(.0f,.035f+foot,abs(at+.022f)))*(1.f-crack);
            float moss = smoothstep(.87f,1.f,open+.07f*(softNoise(float2(a*7.f+id,p.y*3.f))-.5f))*wall*smoothstep(.40f,.62f,softNoise(p.xz*1.1f+4.f));
            c = mix(c,float3(.30f,.42f,.12f)*(.75f+.5f*softNoise(float2(a*31.f,p.y*19.f))),moss*.75f);
            c *= mix(columnShade,columnSun,sun*smoothstep(-.05f,.45f,dot(n,key)));
        } else if (uv.x > 7.5f) {
            c = terrace(p,n,uv.x-8.f,uv.y,pigment,foot,t,sun,film);
            open *= pigment.g;
            gloss = .30f*pigment.r+.08f;
        } else if (uv.x < 2.5f) {
            float3 q = p*float3(9.f,9.f,9.f);
            float speck = softNoise(q.xz*5.f+q.y*4.f)-.5f, stain = softNoise(q.xz*.35f+q.y*.5f);
            c *= 1.f+(1.f-smoothstep(.004f,.012f,foot))*.07f*speck+.22f*(stain-.5f);
            c = mix(c,float3(.34f,.42f,.11f),.45f*smoothstep(.50f,.85f,n.y)*smoothstep(.66f,.80f,stain+.10f*speck)*uv.y);
        } else if (uv.x < 3.5f) {
            float stain = softNoise(p.xz*5.f+p.y*6.f);
            c = mix(c,float3(.16f,.42f,.36f),.55f*smoothstep(.58f,.80f,stain));
            gloss = .8f; power = 26.f;
        } else if (uv.x < 4.5f) {
            glow = 1.f;
            c *= (.90f+.14f*softNoise(p.xz*21.f+p.y*33.f))*(.62f+.55f*saturate(dot(n,V)))*mix(1.12f,.80f,uv.y);
        } else if (uv.x < 5.5f) {
            float g = softNoise(float2(uv.y*38.f,(p.x+p.y+p.z)*1.6f))*.6f+softNoise(float2(uv.y*90.f,(p.x+p.y+p.z)*3.f))*.4f;
            c *= .80f+.40f*g;
            gloss = .10f;
        } else {
            gloss = .55f;
            glow = .62f*uv.y;
        }
        float lean = dot(n,key), direct = saturate(.20f+.86f*lean);
        float through = uv.x > 7.5f ? .40f*saturate(.62f-lean) : uv.x > 6.5f ? .10f : 0.f;
        float3 sky = (uv.x > 7.5f ? float3(.56f,.53f,.55f) : float3(.40f,.50f,.70f))*(.60f+.40f*n.y);
        float3 bounce = float3(.46f,.29f,.14f)*saturate(.66f-.5f*n.y);
        c = c*((sky+bounce)*mix(.36f,1.f,open)+float3(1.40f,1.17f,.84f)*(direct*sun+through*(.45f+.55f*sun))+lampLight(p,n));
        c = mix(c,pigment*lampGlow,glow*.86f);
        c *= 1.f-.55f*contact;
    }
    if (film > 0.f) c = mix(c,mix(float3(.13f,.76f,.72f),float3(.92f,1.14f,1.03f),smoothstep(.30f,.95f,film))*mix(.80f,1.05f,sun),film*.86f);
    gloss *= 1.f-.8f*min(film,1.f);
    if (gloss > 0.f) {
        float3 R = reflect(-V,n);
        float f = .04f+.5f*pow(1.f-saturate(dot(n,V)),4.f);
        c = mix(c,skyGradient(float3(R.x,abs(R.y),R.z)),gloss*f);
        c += float3(1.1f,.92f,.62f)*gloss*sun*pow(saturate(dot(n,normalize(V+key))),power)*.55f;
    }
    return steamOver(airLight(c,-V,range,0.f),p,eye,t);
}
