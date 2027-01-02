
using namespace metal;
struct Screen {float4 clip [[position]];float2 uv;};
struct Focus {
    float4x4 back;
    float4 axis;
    float4 range;
    float4 lens;
};
half4 composite(Screen in, texture2d<half> image, texture2d<half> crisp,
                texture2d<half> far, texture2d<half> near, depth2d<float> depth,
                constant float4 &field, constant float4 &wave, constant float4 *ripple,
                constant Focus &focus, float edgeScale);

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

constexpr sampler painted(filter::linear,mip_filter::linear,address::clamp_to_edge);
vertex Screen screenVertex(uint id [[vertex_id]]){
    float2 uv=float2((id<<1)&2,id&2);
    return {float4(uv*float2(2,-2)+float2(-1,1),0,1),uv};
}
fragment half4 classic(Screen in [[stage_in]],texture2d<half> frame [[texture(0)]]){
    constexpr sampler smooth(filter::linear,address::clamp_to_edge);
    float2 size=float2(frame.get_width(),frame.get_height()),t=in.uv*size,edge=floor(t+.5f);
    t=edge+clamp((t-edge)/max(fwidth(t),1e-5f),-.5f,.5f);
    return half4(frame.sample(smooth,t/size,level(0)).rgb,1);
}
static inline float defocus(float2 uv, float depth, constant Focus &f) {
    float4 q=f.back*float4(uv.x*2-1,1-uv.y*2,depth,1);
    float along=dot(q.xz/q.w,f.axis.xy);
    float beyond=smoothstep(f.range.x,f.range.y,along-f.axis.w);
    float close=smoothstep(3.f,7.f,f.axis.z-along)*smoothstep(.22f,.52f,1-1/(q.w*f.range.w));
    return beyond-f.range.z*close;
}
fragment half4 focusHalf(Screen in [[stage_in]],
                         texture2d<half> image [[texture(0)]],
                         depth2d<float> depth [[texture(1)]],
                         constant Focus &f [[buffer(0)]],
                         device atomic_uint *rows [[buffer(1)]]) {
  uint2 top = uint2(image.get_width() - 1, image.get_height() - 1),
        base = 2 * uint2(in.clip.xy);
  half4 sum = 0, plain = 0;
  float far = 0, near = 0;
  for (uint i = 0; i < 4; i++) {
    uint2 p = min(base + uint2(i & 1, i >> 1), top);
    half4 c = image.read(p);
    float b = defocus((float2(p) + .5f) / float2(top + 1), depth.read(p), f) *
              (1 - c.a);
    plain += c;
    sum += half4(c.rgb, 1) * half(abs(b));
    far += max(b, 0.f);
    near += max(-b, 0.f);
  }
  half3 c = sum.a > .001h ? sum.rgb / sum.a : plain.rgb * .25h;
  if (max(near, far) > 0.f) {
    uint2 tile = uint2(in.clip.xy) >> uint(f.lens.w);
    uint offset = 2u * (tile.y + 1u);
    if (far > 0.f)
      atomic_fetch_or_explicit(rows + offset, 2u << tile.x,
                               memory_order_relaxed);
    if (near > 0.f)
      atomic_fetch_or_explicit(rows + offset + 1u, 2u << tile.x,
                               memory_order_relaxed);
  }
  return half4(c, half(near > far ? -near : far) * .25h);
}
static inline bool2 activeLayers(uint2 tile, const device uint2 *rows) {
  uint2 occupied = rows[tile.y] | rows[tile.y + 1] | rows[tile.y + 2];
  return (occupied & (7u << tile.x)) != 0u;
}
struct Soft { half4 far [[color(0)]], near [[color(1)]]; };
template <bool background, bool foreground>
static inline Soft aperture(float2 uv, half4 middle, texture2d<half> image,
                            constant Focus &f) {
  float2 px = 1 / float2(image.get_width(), image.get_height());
  float reach = f.lens.x * (middle.a > 0 ? float(middle.a) : 1);
  half4 far = 0, near = 0;
  float cover = 0;
  for (int i = 0; i < 19; i++) {
    float r = i == 0 ? 0 : i < 7 ? .5f : 1;
    if (!foreground && reach + 1.001f < f.lens.x * r)
      break;
    float a = i < 7 ? 1.0472f * i : .5236f * i + .2618f;
    half4 s = image.sample(
        painted, uv + px * f.lens.x * r * float2(cos(a), sin(a)), level(0));
    if (background) {
      float w = saturate(min(reach, f.lens.x * max(float(s.a), 0.f)) -
                         f.lens.x * r + 1) *
                saturate(4 * float(s.a));
      far += half4(s.rgb, 1) * half(w);
    }
    if (foreground) {
      float n = max(-float(s.a), 0.f);
      near += half4(s.rgb, 1) * half(n);
      cover += n;
    }
  }
  Soft o;
  o.far = far.a > .01h ? half4(far.rgb / far.a, 1) : half4(middle.rgb, 1);
  o.near = near.a > .01h
               ? half4(near.rgb / near.a, half(saturate(cover / 19 * 2)))
               : half4(middle.rgb, 0);
  return o;
}
fragment Soft focusBlur(Screen in [[stage_in]],
                        texture2d<half> image [[texture(0)]],
                        constant Focus &f [[buffer(0)]],
                        const device uint2 *rows [[buffer(1)]]) {
  half4 middle = image.sample(painted, in.uv, level(0));
  uint2 tile = uint2(in.clip.xy) >> uint(f.lens.w);
  bool2 active = activeLayers(tile, rows);
  if (!any(active))
    return {half4(middle.rgb, 1), half4(middle.rgb, 0)};
  if (!active.x)
    return aperture<false, true>(in.uv, middle, image, f);
  if (!active.y)
    return aperture<true, false>(in.uv, middle, image, f);
  return aperture<true, true>(in.uv, middle, image, f);
}
static inline half3 soften(half3 c, half matte, float2 uv, float glass, texture2d<half> far, texture2d<half> near,
                           depth2d<float> depth, constant Focus &f) {
    float own=1-smoothstep(.1f,.6f,glass);
    if(f.lens.y==0 || own==0) return c;
    uint2 size=uint2(depth.get_width(),depth.get_height());
    float b=defocus(uv,depth.read(min(uint2(uv*float2(size)),size-1)),f);
    c=mix(c,far.sample(painted,uv,level(0)).rgb,half(own*f.lens.z*smoothstep(0.f,.4f,b))*(1-matte));
    half4 n=near.sample(painted,uv,level(0));
    return mix(c,n.rgb,n.a*half(own*f.lens.z)*(1-matte));
}
fragment half4 directLens(Screen in [[stage_in]],
                          texture2d<half> image [[texture(0)]],
                          texture2d<half> far [[texture(2)]],
                          texture2d<half> near [[texture(3)]],
                          depth2d<float> depth [[texture(4)]],
                          constant Focus &focus [[buffer(3)]],
                          const device uint2 *rows [[buffer(4)]]) {
  half4 surface = image.sample(painted, in.uv, level(0));
  uint2 tile = uint2(in.clip.xy) >> (1u + uint(focus.lens.w));
  if (!any(activeLayers(tile, rows)))
    return half4(surface.rgb, 1);
  return half4(
      soften(surface.rgb, surface.a, in.uv, 0, far, near, depth, focus), 1);
}
half4 composite(Screen in, texture2d<half> image, texture2d<half> crisp,
                texture2d<half> far, texture2d<half> near, depth2d<float> depth,
                constant float4 &field, constant float4 &wave, constant float4 *ripple,
                constant Focus &focus, float edgeScale) {
    float2 uv=in.uv;
    if(ripple[3].w>0 && field.z==0){
        float2 metric=float2(ripple[3].z,1);
        float2 axis=ripple[3].xy;
        float2 side=float2(-axis.y,axis.x);
        for(int i=0;i<3;i++){
            float4 crest=ripple[i];
            if(crest.w<=0)continue;
            float2 relative=(uv-crest.xy)*metric/crest.z;
            float y=dot(relative,side);
            float band=(dot(relative,axis)+.36*y*y)/.16;
            float pulse=.13*crest.w*crest.z*sin(2*band)*exp2(-band*band-y*y);
            uv+=(axis+.72*y*side)*pulse/metric;
        }
    }
    if(wave.w>0 && field.z==0){
        float2 metric=float2(float(image.get_width())/image.get_height(),1);
        float2 offset=uv-wave.xy;
        float r=length(offset*metric);
        float band=(r-wave.z)/max(.006f,.19f*wave.z);
        float displacement=.062*wave.w*band*exp2(-band*band);
        uv+=offset*(displacement/max(.001f,r));
    }
    float2 factor=smoothstep(field.xy-.15,field.xy+.19,uv)*step(field.xy,float2(.999));
    float edge=max(factor.x,factor.y);
    edge*=edgeScale;
    float glass=field.z>0 ? 1 : edge;
    float lod=glass*(field.z>0 ? 5.8 : 3.8);
    float2 radius=float2(1.f/image.get_width(),1.f/image.get_height())*exp2(lod)*.46*glass;
    half4 surface=image.sample(painted,uv,level(lod));
    half3 c=glass>0 ? surface.rgb : crisp.sample(painted,uv,level(0)).rgb;
    if(glass==0) c=soften(c,surface.a,uv,0,far,near,depth,focus);
    if(field.w>0 && surface.a>.02h && glass==0){
        float2 size=float2(image.get_width(),image.get_height());
        float2 px=1.8f/1870.f*max(size.x,size.y)/size;
        half coverage=min(min(image.sample(painted,uv+px.xy,level(0)).a,
                              image.sample(painted,uv-px.xy,level(0)).a),
                          min(image.sample(painted,uv+float2(px.x,-px.y),level(0)).a,
                              image.sample(painted,uv+float2(-px.x,px.y),level(0)).a));
        coverage=max(coverage,1.h-surface.a);
        coverage=1.h-smoothstep(.5h,.94h,surface.a-coverage);
        c=mix(c*half3(.31,.34,.41),c,coverage);
    }
    if(glass>0){
        half3 spread=image.sample(painted,uv+radius,level(lod)).rgb;
        spread+=image.sample(painted,uv-radius,level(lod)).rgb;
        spread+=image.sample(painted,uv+float2(radius.x,-radius.y),level(lod)).rgb;
        spread+=image.sample(painted,uv+float2(-radius.x,radius.y),level(lod)).rgb;
        c=mix(c,spread*.25h,.74h);
        if(glass<1) c=soften(c,surface.a,uv,glass,far,near,depth,focus);
    }
    if (field.w<0 && surface.a>.001h) {
        float2 ratio=float2(float(image.get_width())/image.get_height(),1);
        float2 offset=(uv-float2(.45,.36))*ratio;
        float mask=image.sample(painted,uv+float2(.011,-.023),level(5.5)).a;
        float outer=image.sample(painted,uv+float2(.025,-.045),level(7)).a;
        float light=exp2(-4.7*dot(offset,offset));
        float3 velvet=mix(float3(.006,.011,.024),float3(.079,.107,.149),light);
        float3 bounced=float3(image.sample(painted,uv,level(7.5)).rgb);
        c+=half3(velvet*(.22+.78*mask*outer)+bounced*.11)*surface.a;
    }
    if(ripple[3].w<0.f && ripple[3].x>0.f && field.z==0) {
        float4 jet=ripple[3];
        float2 metric=float2(float(image.get_width())/image.get_height(),1);
        float2 p=(uv-float2(.5f,.58f))*metric;
        float2 flow=float2(.08f,jet.z*.67f)*jet.y;
        float2 eddy=float2(stoneGrain(p*4.f+flow*3.f),stoneGrain(p*3.f-flow*1.8f));
        float2 q=p*5.f+eddy+flow*4.3f;
        float roll=stoneGrain(q);
        float mist=stoneGrain(2.2f*q-roll*.84f-flow*2.f);
        float froth=stoneGrain(5.3f*q+mist*1.4f-flow*8.1f);
        float density=.57f*roll+.32f*mist+.11f*froth;
        float mask=length(p/metric)*.41f+.36f*density;
        float alpha=smoothstep(.04f,.49f,jet.x*1.25f-mask);
        float curl=smoothstep(.38f,.62f,density);
        float warm=saturate(uv.y+.17f-.53f*density);
        float3 haze=mix(float3(.35,.48,.6),float3(.88,.61,.39),warm);
        haze+=(1.f-curl)*float3(.25,.225,.171);
        haze+=.08f*(.5f-froth)+.075f*(1.f-abs(curl*2.f-1.f));
        c=mix(c,half3(haze),half(alpha));
    }
    half shade=field.z>0?.79h:half(.36*glass);
    return half4(mix(c,half3(.004,.022,.024),shade),1);
}
fragment half4 lens(Screen in [[stage_in]], texture2d<half> image [[texture(0)]], texture2d<half> crisp [[texture(1)]],
                    texture2d<half> far [[texture(2)]], texture2d<half> near [[texture(3)]], depth2d<float> depth [[texture(4)]],
                    constant float4 &field [[buffer(0)]],constant float4 &wave [[buffer(1)]], constant float4 *ripple [[buffer(2)]],
                    constant Focus &focus [[buffer(3)]]) {
    return composite(in,image,crisp,far,near,depth,field,wave,ripple,focus,1.f);
}
constant float3 skyHigh=float3(.115f,.285f,.640f), skyLow=float3(.520f,.755f,.930f),
    cloudLit=float3(1.f,.985f,.94f), cloudShade=float3(.500f,.610f,.830f);
struct SkyPoint { float4 clip [[position]]; float3 ray; };
vertex SkyPoint skyVertex(uint id [[vertex_id]],constant float4x4 &back [[buffer(0)]]){
    float2 p=float2(id==1 ? 3.f:-1.f,id==2 ? 3.f:-1.f);
    float4 a=back*float4(p,0,1),b=back*float4(p,.5f,1);
    return {float4(p,.999999f,1),b.xyz/b.w-a.xyz/a.w};
}
static float skyRandom(float2 p){ return fract(sin(dot(p,float2(12.9898f,78.233f)))*43758.547f); }
static float skyGrain(float2 p){
    float2 i=floor(p),f=p-i; f=f*f*(3-2*f);
    return mix(mix(skyRandom(i),skyRandom(i+float2(1,0)),f.x),
               mix(skyRandom(i+float2(0,1)),skyRandom(i+1),f.x),f.y);
}
static float3 skyHeads(float2 p){
    float2 i=floor(p); float sum=0; float3 mean=0;
    for(int y=-1;y<2;y++)for(int x=-1;x<2;x++){
        float2 c=i+float2(x,y); c+=.5f+.42f*(2*float2(skyRandom(c),skyRandom(c+19.7f))-1);
        float2 d=p-c; float r=dot(d,d); float w=exp(-9*r); sum+=w; mean+=w*float3(d,r);
    }
    mean/=sum; return float3(mean.xy,1-min(1.f,mean.z*1.25f));
}
static float4 skyBank(float2 q,float seed,float cell,float foot,float size){
    float2 p=q+(float2(skyGrain(q*16/size*.3f+seed),skyGrain(q*16/size*.3f+seed+31))-.5f)*.07f*size;
    float home=floor(p.x/cell),sum=0,body=0,low=1; float3 n=0;
    for(int k=-1;k<2;k++){
        float2 key=float2(home+k,seed);
        if(skyRandom(key+7.3f)<.2f) continue;
        float grow=.42f+.75f*skyRandom(key),lean=.7f*(skyRandom(key+5.9f)-.5f);
        float2 at=float2((home+k+.5f+.45f*(skyRandom(key+3.1f)-.5f))*cell,foot);
        for(int j=0;j<11;j++){
            float v=j/10.f,x=(fract(j*.618f+skyRandom(key))-.5f)*2*(1-.72f*v);
            float r=size*(.21f-.07f*v)*(.72f+.5f*skyRandom(key+j*3.9f))*(.6f+.45f*grow);
            float2 c=at+size*float2(x*.62f+lean*v*v,(.06f+.80f*v)*grow);
            float2 d=(p-c)/r; float s=1-dot(d,d);
            if(s<-.6f) continue;
            float w=exp(5*s); sum+=w; body=max(body,s+.6f);
            n+=w*float3(d,sqrt(max(s,.02f))); low=min(low,(p.y-foot)/(size*grow));
        }
    }
    if(sum==0) return 0;
    n/=sum;
    float3 a=skyHeads(p*8.5f/size+seed),b=skyHeads(p*21/size+seed+5);
    float edge=body-.6f+.42f*(a.z-.55f)+.20f*(b.z-.5f);
    float cover=smoothstep(-.02f,.07f,edge)*smoothstep(.0f,.17f,(p.y-foot)/size+.05f*(a.z-.5f));
    if(cover<=0) return 0;
    n=normalize(n+float3(a.xy*1.0f,0)+float3(b.xy*.36f,0)+float3(0,0,.12f));
    float lit=dot(n,normalize(float3(-.50f,.74f,.38f)))+.18f*(a.z-.5f)+.05f*(skyGrain(p*60/size)-.5f);
    float tone=.42f*smoothstep(-.20f,.02f,lit)+.36f*smoothstep(.20f,.36f,lit)+.22f*smoothstep(.52f,.66f,lit);
    tone*=mix(.62f,1.f,smoothstep(.0f,.55f,low));
    float3 c=mix(mix(cloudShade,skyLow,.45f*(1-smoothstep(0.f,.45f,low))),cloudLit,tone);
    return float4(c,cover);
}
fragment float4 skyFragment(SkyPoint in [[stage_in]],constant float2 &place [[buffer(0)]]){
    float3 r=normalize(in.ray);
    float up=asin(clamp(r.y,-1.f,1.f))+place.x,turn=atan2(r.x,-r.z);
    float3 c=mix(skyLow,skyHigh,pow(smoothstep(-.03f,.95f,up),.72f));
    float2 q=float2(turn,up)*place.y;
    float4 far=skyBank(q,3,.34f,.0f,.26f);
    c=mix(c,mix(far.rgb,skyLow,.42f),far.a*.9f);
    float4 near=skyBank(q,17,.80f,.03f,.62f);
    c=mix(c,near.rgb,near.a);
    return float4(c,0);
}
