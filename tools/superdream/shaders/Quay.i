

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
constant float3 sunColour = float3(1.34f, 1.12f, .80f), skyColour = float3(.44f, .50f, .72f);
constant float3 waterBounce = float3(.20f, .34f, .33f);
constant float chop = .46f, netting = 1.15f;
constant float3 backdropKey = float3(.7404f,.6203f,.2601f);
constant float3 cliffSun = float3(1.34f,1.12f,.80f), cliffSky = float3(.34f,.50f,.80f), cliffBounce = float3(.10f,.16f,.15f);
constant float3 wallBounce = float3(.30f,.25f,.17f);
constant float3 poolTint = float3(.62f,.86f,.70f);
static inline float chance(float2 q) { return fract(sin(dot(q,float2(12.9898f,78.233f)))*43758.547f); }
static inline float line(float d, float w, float foot) {
    float e = max(foot,.0012f);
    return (1.f-smoothstep(w,w+e*1.5f,abs(d)))*min(1.f,(w+e*.6f)/(e*1.1f));
}
static float3 crag(float3 p, thread float3 &n, float scale, float foot) {
    float3 base = n, tone = 1.f, joint = 0.f;
    for (int level = 0; level < 2; ++level) {
        float size = scale*(level ? 2.6f : .80f), keep = 1.f-smoothstep(.12f,.36f,foot*size);
        if (keep <= 0.f) break;
        float3 q = p*size*float3(1.f,1.25f,1.f);
        q += .30f*float3(softNoise(q.yz*1.1f),softNoise(q.zx*1.1f+4.f),softNoise(q.xy*1.1f+8.f));
        float3 cell = floor(q-.5f), id = 0.f, next = 0.f;
        float a = 9.f, b = 9.f;
        for (int i = 0; i < 8; ++i) {
            float3 o = cell+float3(i&1,(i>>1)&1,i>>2), d = o+.16f+.68f*scatter(o)-q;
            float e = dot(d,d);
            if (e < a) { b = a; next = id; a = e; id = o; } else if (e < b) { b = e; next = o; }
        }
        float seam = sqrt(b)-sqrt(a), wide = max(.035f,1.6f*foot*size);
        float3 own = scatter(id+31.f), h = mix(scatter(next+31.f),own,.5f+.5f*saturate(seam/max(.10f,2.4f*foot*size)));
        float3 tilt = h*2.f-1.f;
        tilt -= base*dot(tilt,base);
        n += tilt*(level ? .15f : .40f)*keep;
        float split = (1.f-smoothstep(.2f*wide,wide,seam))*step(.62f,scatter(id+next).x);
        tone *= 1.f+keep*((level ? .06f : .17f)*(h.y-.5f)*2.f-split*(level ? .08f : .24f));
        if (level == 0) joint = own;
    }
    float along = p.x*.8f+p.z*.7f, tip = (softNoise(p.xz*.23f+3.f)-.5f)*.8f;
    float lift = (p.y+tip*along*.12f+.22f*softNoise(p.xz*.9f)+.30f*joint.y)*scale;
    lift = lift*.62f+1.1f*softNoise(float2(lift*.9f,2.f));
    float f = fract(lift), id = floor(lift), e = max(.030f,2.f*foot*scale);
    float run = smoothstep(.55f,.72f,softNoise(float2(along*1.1f*scale*.6f+id*5.3f+joint.x*3.f,id*1.7f)));
    float shelf = run*(1.f-smoothstep(.10f,.35f,foot*scale))*(1.f-smoothstep(.5f,.85f,abs(base.y)));
    n.y += shelf*(.45f*(1.f-smoothstep(0.f,.20f,f))-.30f*smoothstep(.80f,.95f,f));
    tone *= 1.f-.26f*shelf*smoothstep(1.f-3.f*e,1.f-e,f);
    float2 g = abs(base.y) > .6f ? p.xz : float2(p.x+p.z,p.y);
    tone *= 1.f+.10f*(softNoise(g*19.f)-.5f)*(1.f-smoothstep(.010f,.03f,foot))+.16f*(softNoise(g*1.9f+7.f)-.5f);
    n = normalize(n);
    return tone*mix(float3(.97f,.98f,1.03f),float3(1.03f,1.f,.95f),joint.z);
}
constant float3 plunges[3] = { float3(3.73f,3.19f,1.75f), float3(19.40f,4.52f,1.30f), float3(1.27f,27.76f,1.45f) };
static inline float skirt(float2 q, float cover, float t) {
    float a = softNoise(q*2.1f+float2(.10f,.07f)*t), b = softNoise(q.yx*5.3f-float2(.08f,.13f)*t+3.f), c = softNoise(q*12.f+t*.1f);
    float k = cover+(.46f*(a-.5f)+.30f*(b-.5f)+.13f*(c-.5f))*smoothstep(0.f,.25f,cover);
    return .88f*smoothstep(.46f,.66f,k)+.20f*smoothstep(.18f,.46f,k)*(1.f-smoothstep(.46f,.66f,k));
}
static inline float fallFoam(float2 q, float t) {
    float k = 0.f;
    for (int i = 0; i < 3; ++i) {
        float d = length(q-plunges[i].xy)/plunges[i].z;
        k = max(k,.80f*exp2(-1.6f*d*d));
    }
    return k > .02f ? skirt(q,k,t) : 0.f;
}
static inline float cling(float3 p, float t) {
    float drop = seaLevel-p.y+.010f, n = .6f*softNoise(p.xz*3.1f+float2(.12f,.08f)*t)+.4f*softNoise(p.zx*9.f-.2f*t);
    float w = .075f*smoothstep(.38f,.72f,n)+.004f;
    return (1.f-smoothstep(w*.45f,w,drop))*smoothstep(-.004f,.006f,drop)*.8f;
}
constant float3 foamWhite = float3(1.00f,1.05f,1.03f);
static inline float3 boards(float3 c, float along, float across, float2 id, float foot) {
    float tone = chance(id), warm = chance(id+7.f);
    float figure = softNoise(float2(along*1.5f+tone*31.f,across*17.f+warm*9.f));
    float fine = softNoise(float2(along*5.f+warm*17.f,across*88.f));
    c *= mix(float3(.90f,.87f,.84f),float3(1.07f,1.07f,1.06f),tone)*mix(float3(1.03f,.99f,.93f),float3(1),warm);
    c *= 1.f+.13f*(figure-.5f)*(1.f-smoothstep(.02f,.07f,foot));
    return c*(1.f+.07f*(fine-.5f)*(1.f-smoothstep(.003f,.011f,foot)));
}
static float3 liftDeck(float2 u, float3 honey, float foot, thread float &shine) {
    const float3 walnut = float3(.33f,.150f,.072f), navy = float3(.018f,.082f,.21f), brass = float3(.80f,.47f,.12f), cream = float3(.92f,.83f,.63f);
    float r = length(u), a = atan2(u.y,u.x);
    float3 c;
    const float w = .1625f;
    if (r < 1.95f) {
        float i = floor(r/w), n = max(5.f,floor(i*w*6.2832f/1.35f)), t = a/6.2832f*n+chance(float2(i,3.f)), k = floor(t);
        float mid = (i+.5f)*w;
        c = boards(honey,a*mid,r,float2(i,fmod(k+n,n)),foot);
        float seam = min(r-i*w,(i+1.f)*w-r), butt = min(t-k,k+1.f-t)*mid*6.2832f/n;
        c *= 1.f-.40f*max(line(seam,.0045f,foot),.85f*line(butt,.0040f,foot));
        c *= 1.f+.09f*line(r-i*w-.013f,.004f,foot);
    } else {
        float t = a*96.f/6.2832f, k = floor(t);
        c = boards(walnut,r,(t-k)*.14f,float2(k,41.f),foot);
        c *= 1.f-.42f*line(min(t-k,k+1.f-t)*r*6.2832f/96.f,.0035f,foot);
    }
    shine = .10f;
    float e = max(foot,.0015f);
    float blue = smoothstep(2.262f-e,2.262f+e,r);
    c = mix(c,navy*(1.f+.25f*(softNoise(u*2.3f)-.5f)),blue);
    shine = mix(shine,.75f,blue);
    float swell = r-2.372f-.030f*sin(a*24.f);
    c = mix(c,cream,line(swell,.0085f,foot)*blue);
    float dots = length(float2((fract(a*24.f/6.2832f-.25f+.5f)-.5f)*6.2832f*2.416f/24.f,r-2.416f));
    c = mix(c,brass,(1.f-smoothstep(.013f,.013f+e*1.5f,dots))*blue);
    float metal = max(max(line(r-1.95f,.014f,foot),line(r-2.262f,.012f,foot)),max(line(r-.352f,.012f,foot),smoothstep(2.478f-e,2.478f+e,r)));
    if (r < .36f) {
        float hub = 1.f-smoothstep(.34f-e,.34f+e,r);
        float3 h = navy*1.15f;
        float q = fract(a/1.5708f+.5f)-.5f, long4 = r*(abs(cos(q*1.5708f))*.16f+abs(sin(q*1.5708f))*1.f);
        float star = 1.f-smoothstep(.042f-e,.042f+e,long4);
        float b2 = a+.7854f, q2 = fract(b2/1.5708f+.5f)-.5f, short4 = r*(abs(cos(q2*1.5708f))*.27f+abs(sin(q2*1.5708f))*1.f);
        h = mix(h,brass*.85f,1.f-smoothstep(.040f-e,.040f+e,short4));
        h = mix(h,cream*.92f,star);
        h = mix(h,brass,1.f-smoothstep(.038f-e,.038f+e,r));
        c = mix(c,h,hub);
        shine = mix(shine,.6f,hub);
    }
    c = mix(c,brass,metal);
    shine = mix(shine,1.6f,metal);
    return c;
}
static SeaPoint lagoonSkin(float2 q, float3 V, float range, float d, float t, texture2d<half> tile) {
    SeaPoint k = seaSkin(q,V,range,d,20.f,float2(0,-1),t,tile);
    k.chop *= chop;
    k.slope *= chop;
    k.s = .5f;
    return k;
}
static float3 lagoon(float3 p, float3 pigment, float2 uv, float3 V, float range, float t,
                     constant float4x4 &sunView, depth2d<float> depth, texture2d<half> tile) {
    float d = uv.y, foot = range*.00075f/max(V.y,.15f);
    SeaPoint k = lagoonSkin(p.xz+V.xz/max(V.y,.12f)*max(seaLevel-p.y,0.f),V,range,d,t,tile);
    float2 at = p.xz-k.slope*min(d,.8f)*.42f;
    float sun = sunlight(float3(at.x,p.y,at.y),float3(0,1,0),sunView,depth);
    float3 c = 0.f;
    if (d < 3.4f) {
        float tone = .6f*softNoise(at*float2(.42f,.55f)+4.f)+.4f*softNoise(at*float2(1.3f,1.6f));
        float3 sand = pigment*(1.f+.26f*(tone-.5f));
        float crowd = smoothstep(.50f,.80f,.7f*softNoise(at*.62f+13.f)+.3f*softNoise(at*2.1f))*.55f+.03f, grit = 1.f;
        float4 big = stones(at,1.9f,crowd*.8f,sun,foot,grit), small = stones(at+3.7f,4.6f,crowd,sun,foot,grit);
        c = groundLight(sand*grit,float3(0,1,0),sun,0.f);
        c = mix(mix(c,small.rgb,small.a*.85f),big.rgb,big.a*.9f);
        float2 h = at-float2(10,15);
        if (h.y < 0.f) h = -h;
        float side = smoothstep(.75f,1.35f,abs(h.x+.45f)), bed = smoothstep(.40f,.56f,softNoise(at*.95f+21.f)+.10f*softNoise(at*5.f))*side*smoothstep(2.6f,3.1f,length(h));
        if (bed > 0.f && foot < .08f) {
            float sway = .10f*sin(t*.7f+at.y*1.3f);
            float2 w = float2(at.x*.94f+at.y*.34f+sway,at.y*.94f-at.x*.34f);
            float blade = softNoise(float2(w.x*24.f,w.y*2.6f)), tuft = softNoise(at*4.2f+9.f);
            float grow = bed*smoothstep(.42f,.62f,.55f*blade+.45f*tuft+.20f*(bed-.5f));
            c = mix(c,mix(float3(.035f,.13f,.075f),float3(.16f,.36f,.12f),blade*blade)*mix(.6f,1.35f,sun),.85f*grow);
        }
        if (h.y > 2.6f && h.y < 8.f && foot < .06f) {
            float shade = 0.f;
            for (int i = 0; i < 5; ++i) {
                float2 o = float2(.22f,3.72f)+float2((i%3)*.42f-.2f*(i/3),(i/3)*.40f+.13f*(i%3))+float2(.35f*sin(t*.23f),.10f*sin(t*.4f+i));
                float2 v = h-o;
                v = float2(v.x*.93f+v.y*.36f,v.y*.93f-v.x*.36f);
                v.y += .02f*sin(v.x*14.f-t*4.f+i);
                float body = length(float2(v.x/.155f,v.y/.052f)), tail = max(abs(v.x+.175f)/.05f,abs(v.y)/(.007f+.42f*max(-v.x-.135f,0.f)));
                shade = max(shade,1.f-smoothstep(.75f,1.15f,min(body,tail)));
            }
            c *= 1.f-.80f*shade;
        }
        float gather = smoothstep(.02f,.20f,d)*exp2(-.50f*d)*sun*(1.f-smoothstep(.06f,.2f,foot));
        if (gather > .02f) {
            float2 q = at+.10f*k.chop;
            float net = causticNet(q*1.75f,t*.8f+.7f), wide = causticNet(q.yx*.95f+7.f,t*.6f);
            c *= 1.f+gather*(netting*net*(.45f+wide)-.18f);
        }
    }
    c = seaSurface(k,V,range,d,c,0.f,sun,t,tile);
    float pool = smoothstep(.80f,.35f,V.y)*smoothstep(-19.f,-11.f,p.z-15.f);
    c *= mix(float3(1.f),poolTint,pool);
    float foam = fallFoam(p.xz+V.xz/max(V.y,.12f)*max(seaLevel-p.y,0.f)+.4f*k.chop,t);
    c = mix(c,foamWhite*mix(float3(.50f,.70f,.86f),float3(1.f),sun),foam);
    return airLight(c,-V,range,0.f);
}
void quayVertex(thread float3 &p, uint kind, float2 uv, float wind, float t, bool casting) {
    if (casting && (kind == 67 || uv.x > 6.9f && uv.x < 8.9f)) p = float3(0,-900,0);
}
float3 quaySurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra,
                   float3 eye, float t, constant float4x4 &sunView, constant float4 *contacts,
                   texture2d<half> tile, depth2d<float> depth) {
    float3 to = eye-p;
    float range = length(to), foot = range*.00075f;
    float3 V = to/range;
    if (kind == 67) return lagoon(p,pigment,uv,V,range,t,sunView,depth,tile);
    int finish = int(uv.x);
    float worn = saturate((uv.x-float(finish)-.2f)*2.222f);
    if (finish == 10) {
        float3 from = normalize(mix(backdropKey,float3(key.x,.62f,key.z*1.6f),smoothstep(1.f,8.f,p.z-15.f))), m = n, c = pigment;
        float green = saturate((pigment.g-pigment.r*1.04f)*9.f);
        float leaves = .55f*softNoise(float2(p.x-.3f*p.z,p.y*1.1f-.5f*p.z)*4.3f)+.45f*softNoise(float2(p.y-.6f*p.z,p.x+.4f*p.z)*10.f)-.5f;
        c *= 1.f+green*.62f*leaves;
        if (green < .95f) c *= mix(crag(p,m,.95f,foot),float3(1.f),green);
        m = normalize(mix(m,n,green));
        float lit = smoothstep(-.08f,.80f,dot(m,from));
        c *= cliffSun*lit*mix(1.f,.84f,smoothstep(1.f,8.f,p.z-15.f))+cliffSky*(.62f+.38f*m.y)+cliffBounce*(.5f-.5f*m.y);
        float drop = seaLevel-p.y;
        if (drop > 0.f) {
            SeaPoint k = lagoonSkin(p.xz+V.xz/max(V.y,.12f)*drop,V,range,drop,t,tile);
            c = mix(c*.6f,seaSurface(k,V,range,min(drop*(1.6f+5.f*drop),1.1f),c,0.f,1.f,t,tile)*mix(float3(1.f),poolTint,smoothstep(.80f,.35f,V.y)),smoothstep(0.f,.02f,drop));
            c = mix(c,foamWhite,extra > 0.f ? 0.f : max(cling(p,t),fallFoam(p.xz+V.xz/max(V.y,.12f)*drop,t)));
        }
        return airLight(c,-V,range,extra/255.f);
    }
    if (finish >= 7 && finish <= 8 && dot(n,V) < 0.f) n = -n;
    float ao = finish == 7 || finish == 8 ? 1.f : extra/255.f;
    float sun = sunlight(p,n,sunView,depth);
    if (finish == 7) {
        float x = extra/255.f, y = uv.y, across = 2.f*x-1.f, fall = sqrt(y+.05f)*3.1f-t*1.5f;
        float3 day = mix(float3(.60f,.74f,.92f),float3(1.12f,1.06f,.98f),.35f+.65f*sun);
        float a = softNoise(float2(x*5.f+p.x*3.f+p.z*3.f,fall*1.3f)), b = softNoise(float2(x*13.f+p.x*9.f+p.z*9.f,fall*2.1f+7.f));
        if (worn > .5f) {
            float side = 1.f-abs(across), wet = smoothstep(-.02f,.14f,side+.16f*(b-.5f));
            float3 c = mix(float3(.24f,.21f,.18f),float3(.15f,.18f,.17f),wet);
            c = mix(c,float3(.20f,.55f,.60f),smoothstep(.16f,.62f,side+.35f*(a-.5f))*(.40f+.45f*a));
            c = mix(c,float3(.80f,.94f,.96f),.55f*smoothstep(.60f,.80f,.55f*a+.45f*b)*smoothstep(.2f,.5f,side));
            return airLight(mix(c,float3(.84f,.95f,.96f),.75f*smoothstep(.84f,1.f,y+.10f*(b-.5f))*wet)*day,-V,range,0.f);
        }
        float body = smoothstep(1.05f,.15f,abs(across)+.5f*(a-.5f));
        float3 c = mix(float3(.24f,.62f,.68f),float3(.93f,1.00f,1.00f),saturate(.25f+.62f*body+.40f*(b-.5f)));
        c = mix(c,float3(1.f,1.03f,1.02f),smoothstep(.70f,.98f,y+.2f*(b-.5f)));
        return airLight(c*day,-V,range,0.f);
    }
    if (finish == 8) {
        float up = saturate((p.y-seaLevel)/.13f), churn = softNoise(p.xz*9.f+float2(0,p.y*7.f-t*1.1f)+uv.y);
        float3 c = mix(float3(.58f,.86f,.88f),float3(1.04f,1.06f,1.04f),saturate(.30f+.55f*up+.5f*(churn-.5f)+.20f*n.y));
        return airLight(c*mix(float3(.68f,.82f,.95f),float3(1.f),.4f+.6f*sun),-V,range,0.f);
    }
    float3 c = pigment;
    float shine = .5f, contact = 0.f;
    float flat_ = foot/max(V.y,.15f);
    if (finish == 2) {
        c = liftDeck(p.xz-float2(10,15),pigment,flat_,shine);
        contact = extra > 0.f ? 1.f : 0.f;
    } else if (finish == 3) {
        float2 q = p.xz-float2(10,15);
        q = float2(q.x*.93937f-q.y*.34290f,q.x*.34290f+q.y*.93937f);
        float x = q.x/.232f, i = floor(x);
        c = boards(pigment,q.y,q.x,float2(i,17.f),flat_);
        c *= 1.f-.45f*line(min(x-i,i+1.f-x)*.232f,.006f,flat_);
        shine = .08f; contact = 1.f;
    } else if (finish == 4) {
        float long_ = abs(n.y) > .7f ? p.x : p.y, side = p.x+p.z;
        c = boards(c,long_,side*.8f,float2(uv.y*37.f,5.f),foot);
        shine = .08f;
    } else if (finish == 5) {
        shine = 0.f;
    } else if (finish == 6) {
        c *= 1.f+.22f*(softNoise(float2(p.x+p.z,p.y)*1.7f+floor(uv.y)*13.f)-.5f)+.10f*(softNoise(float2(p.x-p.z,p.y*1.3f)*7.f)-.5f);
        shine = .04f;
    } else if (finish == 9) {
        float s = fract(uv.y*8.f+(n.x+n.y)*.35f);
        c *= mix(1.f,.70f+.42f*smoothstep(0.f,.35f,s)*(1.f-smoothstep(.75f,1.f,s)),1.f-smoothstep(.02f,.06f,foot*4.f));
        shine = 0.f;
    } else if (finish == 1) {
        shine = 1.7f;
    } else if (finish == 11) {
        c *= crag(p,n,2.3f,foot);
        shine = 0.f;
    } else if (finish == 12) {
        shine = 2.2f;
    }
    float2 g = float2(p.x+.7f*p.z,p.y*1.1f+.3f*p.z);
    float broad = .62f*softNoise(g*1.7f+3.f)+.38f*softNoise(g*5.3f), close = softNoise(g*float2(21.f,8.f));
    float hold = 1.f-smoothstep(.012f,.035f,foot);
    if (finish == 0 || finish == 1 || finish == 9) {
        c *= 1.f+.24f*(broad-.5f)+.07f*(close-.5f)*hold;
        float rub = worn*smoothstep(.30f,.62f,.7f*broad+.3f*close);
        if (finish == 0) c = mix(c,c*1.30f+float3(.075f,.065f,.050f),.60f*rub);
        else { c = mix(c,c*float3(.70f,.62f,.55f),.45f*smoothstep(.50f,.78f,broad)*(1.f-worn)); c *= 1.f+.30f*rub; }
        shine *= 1.f-.35f*smoothstep(.45f,.75f,broad);
    } else if (finish == 6) {
        float gap = (.5f-abs(fract(uv.y)-.5f))*.30f;
        c *= mix(1.f,.92f+.16f*chance(float2(floor(uv.y),3.f)),1.f)*(1.f-.45f*line(gap,.007f,foot));
        c *= 1.f+.09f*(softNoise(g*17.f)-.5f)*hold;
        c = mix(c,c*1.18f+.03f,.6f*worn);
    }
    if (finish != 2 && finish != 3 && finish != 11 && finish != 12) {
        float tide = p.y-seaLevel+.045f*(softNoise(float2((p.x-p.z)*6.f,p.y*3.f))-.5f);
        c = mix(c,c*.75f+float3(.16f,.15f,.12f),.38f*bump((tide-.115f)/.030f));
        c = mix(c,float3(.075f,.105f,.060f),.80f*smoothstep(.085f,.025f,tide));
    }
    if (contact > 0.f) {
        contact = 0.f;
        for (int i = 0; i < 4; ++i) {
            float2 d = p.xz-contacts[i].xy;
            contact = max(contact,contacts[i].w*exp(-dot(d,d)*contacts[i].z));
        }
    }
    float direct = saturate(.08f+1.0f*dot(n,key));
    float3 fill = skyColour*(.64f+.36f*n.y)+waterBounce*saturate(.45f-.65f*n.y);
    fill += wallBounce*saturate(dot(n,normalize(float3(-.34f,.22f,.91f*(p.z < 15.f ? 1.f : -1.f)))));
    if (finish == 11) fill += float3(.04f,.03f,.02f);
    float3 lit = c*(fill*1.18f*mix(.45f,1.f,ao)+sunColour*direct*sun);
    lit += c*c*float3(.55f,.30f,.03f)*saturate((c.r-c.b)*2.f)*(1.f-direct*sun)*ao*float(finish <= 1);
    if (n.y > .9f && finish != 11) lit = mix(lit,c*mix(float3(.42f,.47f,.55f),float3(1.13f,1.03f,.83f),sun),.8f);
    lit *= 1.f-contact*float3(.86f,.80f,.66f);
    float3 R = reflect(-V,n);
    float rim = pow(1.f-saturate(dot(n,V)),4.f);
    float band = smoothstep(.12f,.42f,R.y)*(1.f-smoothstep(.55f,.95f,R.y));
    float3 mirror = mix(float3(.10f,.44f,.52f),float3(.62f,.84f,1.f),smoothstep(-.10f,.25f,R.y))*(.35f+.65f*band);
    float amount = finish == 1 ? .30f : .055f*shine+.20f*shine*rim;
    lit = finish == 1 ? lit*.85f+c*mix(mirror,float3(.80f,.80f,.76f),.55f)*.95f : mix(lit,mirror,saturate(amount)*mix(.55f,1.f,ao));
    if (finish == 12) lit = mix(lit,float3(.55f,.80f,.86f),.55f*smoothstep(.02f,.05f,fract((p.x+p.z)*.8f+p.y*1.1f)-.52f)*smoothstep(.80f,.76f,fract((p.x+p.z)*.8f+p.y*1.1f))+.12f);
    float spec = pow(saturate(dot(n,normalize(V+key))),finish == 1 ? 46.f : 70.f);
    lit += float3(1.f,.92f,.74f)*spec*sun*min(shine,1.2f)*.42f;
    if (finish == 5) lit = mix(pigment*1.35f,float3(1.15f,1.08f,.95f),.45f*pow(saturate(dot(n,V)),2.f));
    if (p.y < seaLevel) {
        float drop = seaLevel-p.y;
        SeaPoint k = lagoonSkin(p.xz+V.xz/max(V.y,.12f)*drop,V,range,drop,t,tile);
        float d = drop*(2.2f+5.5f*drop);
        lit = mix(lit,float3(.05f,.12f,.09f),.55f*smoothstep(0.f,.25f,drop));
        lit *= 1.f+1.1f*causticNet(p.xz*1.15f+p.y,t*.8f+.7f)*exp2(-1.2f*drop)*sun*smoothstep(.02f,.2f,drop);
        lit = mix(lit*.7f,seaSurface(k,V,range,min(d,1.0f),lit,0.f,sun,t,tile)*mix(float3(1.f),poolTint,smoothstep(.80f,.35f,V.y)*smoothstep(-19.f,-11.f,p.z-15.f)),smoothstep(0.f,.012f,drop));
        lit = mix(lit,foamWhite*mix(float3(.50f,.70f,.86f),float3(1.f),sun),max(cling(p,t),fallFoam(p.xz+V.xz/max(V.y,.12f)*drop,t)));
    }
    return airLight(lit,-V,range,0.f);
}
