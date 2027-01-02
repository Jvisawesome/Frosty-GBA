using namespace metal;
constant float3 sunTint = float3(1.12f,1.03f,.82f);
constant float3 shadeTint = float3(.500f,.415f,.475f);
constant float3 solidSun = float3(1.36f,1.15f,.84f);
constant float3 solidSky = float3(.38f,.43f,.68f);
constant float3 deckBounce = float3(.80f,.50f,.26f), seaBounce = float3(.10f,.24f,.26f);
constant float3 lampTint = float3(1.f,.74f,.36f);
constant float3 key = float3(.38630f,.81552f,-.42922f);
constant float3 farKey = float3(.7404f,.6203f,.2601f);
constant float2 stage = float2(10.f,15.f), hall = float2(10.6f,16.6f);
constant float tau = 6.2831853f;
static inline float softNoise(float2 xy) {
    float2 cell = floor(xy), f = xy-cell;
    float4 x = cell.x+float4(0,1,0,1), y = cell.y+float4(0,0,1,1);
    float4 h = fract(x*.03773f+y*.1171f);
    h = fract((h*17.334f+2.121f)*h*(h+17.61f));
    f = f*f*(3.f-2.f*f);
    float2 row = mix(h.xz,h.yw,f.x);
    return mix(row.x,row.y,f.y);
}
static inline float hash1(float2 c) {
    uint2 u = uint2(int2(c)+65536)*1664525u+1013904223u;
    u.x += u.y*1664525u; u.y += u.x*1664525u; u ^= u>>16; u.x += u.y*1664525u;
    return float((u.x^(u.x>>16))&0xffffffu)/16777216.f;
}
static inline float sunlight(float3 p, float3 n, constant float4x4 &sun, depth2d<float> depth) {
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
    return s*.2f;
}
static inline float standing(float2 p, constant float4 *contacts) {
    float o = 0.f;
    for (int i = 0; i < 4; ++i) {
        float2 d = p-contacts[i].xy;
        o = max(o,contacts[i].w*exp(-dot(d,d)*contacts[i].z));
    }
    return o;
}
static inline float3 skyColour(float3 ray) {
    float h = max(ray.y,0.f);
    float3 c = mix(float3(.52f,.78f,.93f),float3(.16f,.49f,.92f),smoothstep(0.f,.24f,h));
    return mix(c,float3(.07f,.29f,.78f),smoothstep(.18f,.85f,h));
}
static inline float stroke(float d, float w, float px) {
    return saturate((w-abs(d))/px+.5f)*saturate(w/px*2.f);
}
static inline float inside(float d, float px) { return saturate(.5f-d/px); }
struct RockInlay { float3 c; float2 tilt; float brass, polish, hollow; };
constant float4 pits[14] = {
    float4(-.12f,.30f,.60f,.62f), float4(1.86f,1.16f,.46f,1.f), float4(-1.92f,-1.10f,.50f,.90f), float4(.20f,-2.02f,.40f,.75f), float4(-2.30f,.84f,.24f,1.1f),
    float4(2.52f,-.40f,.22f,1.f), float4(.62f,2.30f,.34f,1.1f), float4(-1.12f,2.12f,.19f,.9f), float4(1.42f,-1.92f,.17f,1.f),
    float4(2.33f,.62f,.085f,1.f), float4(1.18f,2.62f,.095f,1.f), float4(-2.62f,-.20f,.080f,.9f), float4(-.62f,2.66f,.070f,.9f), float4(-.86f,-2.44f,.100f,.9f)};
static inline float chips(float2 u, float scale, float px) {
    float2 q = u*scale, cell = floor(q), f = q-cell-.5f;
    float a = hash1(cell)*tau, k = hash1(cell+53.f), w = px*scale;
    f -= .22f*float2(cos(a*3.f),sin(a*5.f));
    f = float2(f.x*cos(a)-f.y*sin(a),f.x*sin(a)+f.y*cos(a));
    float d = max(abs(f.x)*1.5f+abs(f.y)*.5f,abs(f.y)*1.15f)-(.07f+.16f*k);
    return inside(d,w)*(step(.5f,hash1(cell+17.f))*2.f-1.f)*(.4f+.6f*k)*smoothstep(.50f,.18f,w);
}
static RockInlay moonStone(float2 u, float px) {
    RockInlay k;
    k.tilt = float2(0.f); k.brass = 0.f; k.polish = .55f; k.hollow = 0.f;
    float2 w = u+.30f*float2(softNoise(u*1.7f+4.f),softNoise(u*1.7f+17.f));
    float sea = .74f*softNoise(w*.60f+float2(3.1f,7.4f))+.26f*softNoise(w*1.5f+1.7f)-.545f;
    float steep = max(length(float2(dfdx(sea),dfdy(sea)))/(px*1.15f),.22f), shore = sea/steep;
    float shoal = inside(-shore,px);
    for (int i = 0; i < 9; ++i) shoal = mix(shoal,.5f,inside(length(u-pits[i].xy)-pits[i].z,px));
    k.c = mix(float3(.830f,.715f,.512f),float3(.765f,.636f,.446f),shoal);
    float bed = softNoise(float2(u.x*.9f+u.y*.5f,(u.y-u.x*.45f)*5.f+1.6f*softNoise(u*1.4f)));
    k.c *= 1.f+mix(.050f,.030f,shoal)*(bed-.5f)*2.f;
    k.c *= 1.f+.055f*chips(u,7.f,px)+.045f*chips(u+3.3f,17.f,px);
    k.c *= 1.f+.05f*(softNoise(u*float2(71.f,83.f))-.5f)*smoothstep(.011f,.004f,px);
    float joint = stroke(shore,.0065f,px);
    for (int i = 0; i < 14; ++i) {
        float2 q = u-pits[i].xy;
        float r = pits[i].z, l = length(q), deep = pits[i].w;
        if (l > r*1.5f) continue;
        float2 out = q/max(l,1e-4f), sunward = normalize(key.xz);
        float in = inside(l-r,px), e = l/r;
        float wall = smoothstep(.56f,.86f,e)*in;
        float rim = (1.f-in)*smoothstep(1.26f,1.03f,e);
        k.tilt += out*deep*(-.215f*wall+.150f*rim);
        k.c *= mix(1.f,.92f,in*(1.f-.45f*wall));
        joint *= 1.f-in;
        float over = length(q+sunward*r*.17f*deep)-r;
        k.hollow = max(k.hollow,in*smoothstep(-.010f,.045f*r+px,over));
        k.c *= 1.f+.13f*stroke(l-r*1.012f,.011f*min(1.f,r*4.f),px);
    }
    k.c *= 1.f-.30f*joint;
    return k;
}
static RockInlay deckInlay(float2 p, float px) {
    float2 u = p-stage;
    float r = length(u), a = atan2(u.y,u.x);
    RockInlay k;
    k.hollow = 0.f;
    if (r < 3.22f) k = moonStone(u,px);
    else if (r < 4.30f) {
        k.tilt = float2(0.f); k.brass = 0.f; k.polish = .26f;
        k.c = mix(float3(.006f,.034f,.150f),float3(.004f,.070f,.205f),softNoise(u*1.1f+2.f));
        float turn = a/tau*12.f, id = floor(turn), f = (turn-id-.5f)*tau/12.f;
        float2 q = float2(3.74f*sin(f)+(r-3.74f)*sin(f),r*cos(f)-3.74f);
        float R = .255f, l = length(q), ph = (id+6.5f)/12.f;
        float face = cos(ph*tau)*sqrt(max(R*R-q.y*q.y,0.f));
        float light = ph < .5f ? inside(face-q.x,px) : inside(q.x+face,px);
        float disc = inside(l-R,px);
        float3 dark = float3(.018f,.088f,.270f), pale = float3(.80f,.70f,.50f)*(1.f-.13f*smoothstep(.35f,.65f,softNoise(q*9.f+id*3.f)));
        k.c = mix(k.c,mix(dark,pale,light),disc);
        k.brass = max(k.brass,stroke(l-R-.034f,.0085f,px));
        float g = (turn-floor(turn+.5f))*tau/12.f;
        float2 s = abs(float2(r*sin(g),r*cos(g)-3.74f));
        float star = min(s.x+s.y*4.2f,s.y+s.x*4.2f)-.088f;
        k.brass = max(k.brass,inside(star*.24f,px));
        float2 cell = floor(float2(a*14.f,r*5.2f)), h = float2(hash1(cell),hash1(cell+91.f));
        float2 c = (cell+.25f+.5f*h);
        float2 at = float2((a*14.f-c.x)/14.f*r,(r*5.2f-c.y)/5.2f);
        float speck = inside(length(at)-.0085f*(.6f+h.x),px)*step(.62f,hash1(cell+37.f));
        k.c += float3(.42f,.48f,.52f)*speck*(1.f-disc)*step(R+.09f,l);
    } else {
        float across = (r-4.30f)/.205f, board = floor(across), v = across-board;
        float run = a*(4.30f+.205f*(board+.5f)), length_ = 1.9f;
        float along = run/length_+hash1(float2(board,3.f))*7.f, piece = floor(along), e = along-piece;
        float tone = hash1(float2(piece,board));
        float3 c = mix(float3(.475f,.215f,.080f),float3(.700f,.385f,.165f),tone);
        float fine = smoothstep(.030f,.010f,px);
        float2 g = float2(run*1.7f+tone*40.f,v*4.2f+tone*19.f);
        float wave = softNoise(g*float2(.8f,.9f));
        float grain = softNoise(float2(g.x*1.2f,g.y*3.2f+wave*4.f));
        c *= 1.f+.26f*(grain-.5f)+fine*.16f*(softNoise(float2(run*5.f,v*34.f+wave*9.f+tone*50.f))-.5f);
        float gap = min(min(v,1.f-v)*.205f,min(e,1.f-e)*length_);
        k.tilt = u/r*(smoothstep(.022f,.0f,v*.205f)-smoothstep(.022f,.0f,(1.f-v)*.205f))*-.22f*fine;
        c *= mix(1.f,.30f,stroke(gap,.0075f,px));
        float2 peg = float2(min(e,1.f-e)*length_-.065f,abs(v-.5f)*.205f-.052f);
        float pin = inside(length(peg)-.0105f,px);
        k.c = c; k.brass = pin*.7f; k.polish = .32f;
    }
    k.brass = max(k.brass,max(stroke(r-3.22f,.030f,px),stroke(r-4.30f,.026f,px)));
    k.brass = max(k.brass,max(stroke(r-3.315f,.007f,px),stroke(r-4.205f,.007f,px)));
    return k;
}
static float3 deckSurface(float3 p, float3 n, float3 pigment, float2 uv, float ao, float3 V, float range,
                          float sun, float contact) {
    float px = max(length(fwidth(p.xz))*.62f,1e-4f);
    RockInlay k = deckInlay(p.xz,px);
    float3 m = normalize(n+float3(k.tilt.x,0,k.tilt.y));
    float slant = clamp(1.f+2.1f*(m.x*key.x+m.z*key.z)/(max(m.y,.3f)*key.y),.42f,1.42f);
    float3 c = k.c*pigment;
    float3 cool = c*shadeTint+c*c*float3(.05f,.04f,.02f), gold = c*sunTint+float3(.022f,.017f,.010f)*k.polish;
    sun *= 1.f-.72f*k.hollow;
    float3 o = mix(cool*mix(1.f,slant,.35f),gold*slant,sun);
    float3 R = reflect(-V,m);
    float graze = pow(1.f-saturate(dot(m,V)),4.f);
    float3 sky = skyColour(R);
    o = mix(o,sky,k.polish*(.022f+.42f*graze)*mix(.6f,1.f,sun));
    float sheen = pow(saturate(dot(normalize(V+key),m)),90.f);
    o += sunTint*sheen*.34f*k.polish*sun;
    if (k.brass > 0.f) {
        float bend = .5f+.5f*sin(5.f*(R.x-.6f*R.z)+3.f*atan2(p.z-stage.y,p.x-stage.x));
        float3 metal = mix(float3(.44f,.215f,.048f),float3(1.02f,.68f,.27f),bend*bend)*mix(float3(.50f,.55f,.68f),float3(1.f),sun);
        o = mix(o,metal,k.brass);
    }
    return o*mix(.50f,1.f,ao)*(1.f-contact*float3(.80f,.85f,.80f));
}
static float3 dial(float2 q, float which, float t, float px) {
    float l = length(q);
    float3 c = mix(float3(.006f,.070f,.120f),float3(.003f,.022f,.062f),saturate(l));
    float3 mint = float3(.20f,.92f,.78f), honey = float3(1.f,.66f,.22f);
    if (which < .5f) {
        float2 e = q-float2(-.42f,-.36f), m = q-float2(.46f,.40f);
        c += mint*(.20f*inside(length(e)-.24f,px)+.85f*stroke(length(e)-.24f,.012f,px));
        c += float3(.95f,.86f,.66f)*.85f*inside(length(m)-.12f,px);
        float s = clamp(dot(q-float2(-.42f,-.36f),normalize(float2(.88f,.76f)))/1.163f,0.f,1.f);
        float2 path = mix(float2(-.42f,-.36f),float2(.46f,.40f),s)+float2(-.65f,.76f)*.30f*sin(tau*s);
        float d = length(q-path)*.72f;
        c += honey*stroke(d,.012f,px)*step(.18f,s)*step(s,.90f)*(.35f+.65f*step(.4f,fract(s*15.f-t*.5f)));
        c += mint*.20f*stroke(fract((q.x+1.f)*3.5f)-.5f,.018f,px*3.5f)+mint*.20f*stroke(fract((q.y+1.f)*3.5f)-.5f,.018f,px*3.5f);
    } else {
        for (int i = 1; i < 4; ++i) c += mint*.50f*stroke(l-.27f*float(i),.009f,px);
        c += mint*.30f*(stroke(q.x,.006f,px)+stroke(q.y,.006f,px));
        float a = fract((atan2(q.y,q.x)-t*.7f)/tau);
        c += mint*.42f*pow(a,7.f)*inside(l-.84f,px);
        c += honey*(inside(length(q-float2(.30f,.26f))-.052f,px)+inside(length(q-float2(-.44f,.12f))-.036f,px)+inside(length(q-float2(.10f,-.52f))-.042f,px));
    }
    return c;
}
void rocketVertex(thread float3 &p, uint kind, float wind, float3 eye, bool casting) {
    if (kind == 81 && wind > 0.f) {
        float a = (wind-1.f)/254.f*tau;
        float2 e = eye.xz-hall;
        if (!casting && wind < 254.5f && length(e) > 5.4f && dot(normalize(e),float2(sin(a),-cos(a))) > .42f) p = float3(0,-900,0);
        if (casting) p = float3(0,-900,0);
    }
    if (casting && kind == 80) p = float3(0,-900,0);
}
float3 rocketSurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra,
                     float3 eye, float t, constant float4x4 &sunView, constant float4 *contacts,
                     depth2d<float> depth) {
    float3 to = eye-p;
    float range = length(to);
    float3 V = to/range;
    float ao = extra/255.f;
    float sun = sunlight(p,n,sunView,depth), contact = standing(p.xz,contacts);
    if (kind == 80) return deckSurface(p,n,pigment,uv,ao,V,range,sun,contact);
    float finish = floor(uv.x+.0005f), part = uv.x-finish;
    float px = range*.00042f;
    float out = smoothstep(7.6f,9.f,distance(p.xz,hall));
    float3 K = normalize(mix(key,farKey,out)), c = pigment;
    float gloss = .30f, metal = 0.f;
    if (finish == 1.f) metal = 1.f;
    else if (finish == 2.f) {
        float g = softNoise(float2(uv.y*2.3f,part*22.f)), fine = softNoise(float2(uv.y*6.f,part*90.f+g*5.f));
        c *= 1.f+.30f*(g-.5f)+.16f*(fine-.5f)*smoothstep(.02f,.006f,px);
        gloss = .16f;
    } else if (finish == 3.f) {
        c *= 1.f+.09f*(softNoise(p.xz*3.f+p.y*5.f)-.5f)+.05f*(softNoise((p.xz+p.y)*31.f)-.5f)*smoothstep(.012f,.004f,px);
        gloss = .10f;
    } else if (finish == 4.f) {
        float seen = smoothstep(.022f,.006f,px);
        float row = uv.y*3.2f, ring = abs(fract(row)-.5f)/3.2f;
        float col = part/.98f*12.f+.5f*fmod(floor(row+.5f),2.f), rib = abs(fract(col)-.5f)*.22f;
        c *= 1.f-seen*(.26f*stroke(ring,.0045f,px)+.17f*stroke(rib,.0035f,px));
        c *= 1.f+.045f*(hash1(float2(floor(col),floor(row+.5f)))-.5f);
        gloss = .50f;
    } else if (finish == 10.f) {
        float2 q = float2(part*8.f-4.f,uv.y);
        float l = length(q), w = max(px,.004f);
        c *= 1.f+.12f*(softNoise(q*2.4f)-.5f);
        c = mix(c,float3(.80f,.72f,.56f),max(stroke(l-1.52f,.035f,w),.9f*stroke(l-1.05f,.020f,w)));
        c = mix(c,float3(.80f,.13f,.04f),stroke(l-1.66f,.055f,w)*step(.5f,fract(atan2(q.y,q.x)/tau*24.f)));
        c *= mix(.70f,1.f,smoothstep(.45f,1.0f,l));
        gloss = .04f;
    }
    if (finish == 7.f || finish == 8.f) {
        float2 q = float2(part*2.f-1.f,uv.y);
        float3 o = dial(q,finish-7.f,t,max(px*4.6f,.006f));
        float3 R = reflect(-V,n);
        float f = .04f+.5f*pow(1.f-saturate(dot(n,V)),4.f);
        float bar = smoothstep(.10f,.0f,abs(q.x+.55f*q.y-.42f)-.10f);
        return mix(o,skyColour(R),f)+.030f*bar;
    }
    if (finish == 6.f) {
        float rim = saturate(dot(n,V));
        return c*mix(lampTint,float3(1.f,.95f,.82f),.35f+.65f*rim)*(.80f+.16f*n.y+.25f*sun*saturate(dot(n,K)));
    }
    float wrap = finish == 4.f || finish == 0.f ? .16f : .08f;
    float direct = saturate((dot(n,K)+wrap)/(1.f+wrap));
    float3 bounce = mix(deckBounce,seaBounce,out)*saturate(.62f-.52f*n.y);
    float3 fill = solidSky*(.64f+.36f*n.y)+bounce;
    float3 R = reflect(-V,n);
    float spec = pow(saturate(dot(R,K)),mix(18.f,70.f,gloss));
    float3 o;
    if (metal > .5f) {
        float3 room = mix(float3(.72f,.40f,.20f),float3(.20f,.13f,.12f),smoothstep(-.7f,-.02f,R.y));
        room = mix(room,float3(.95f,.98f,1.02f),smoothstep(-.02f,.30f,R.y));
        room = mix(room,float3(.42f,.58f,.86f),smoothstep(.45f,1.f,R.y));
        o = c*room*mix(.62f,1.f,ao)*(.62f+.55f*direct*sun)+c*solidSun*spec*1.5f*sun;
    } else {
        o = c*(fill*mix(.40f,1.f,ao)+solidSun*direct*sun);
        float f = gloss*(.05f+.62f*pow(1.f-saturate(dot(n,V)),4.f));
        o = mix(o,skyColour(R)*mix(.55f,1.f,ao),f)+solidSun*spec*gloss*.55f*sun;
    }
    o *= 1.f-.6f*contact;
    float air = .34f*(1.f-exp2(-.010f*max(range-20.f,0.f)));
    return mix(o,float3(.20f,.50f,.86f),air*out);
}
