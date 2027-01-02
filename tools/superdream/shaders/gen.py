import sys,subprocess,re,os,json
import make,msl
from make import *
make_patch_v=[('frameA[id]','gA'),('frameB[id]','gB'),('skin[id]','gSkin'),('in short','int')]
VS_IN='''layout(location=0) in vec3 aPosition; layout(location=1) in vec2 aUv; layout(location=2) in vec4 aNormal; layout(location=3) in vec4 aColor; layout(location=4) in float aBase;
layout(location=5) in vec3 bPosition; layout(location=6) in vec4 bNormal; layout(location=7) in vec4 aBones; layout(location=8) in vec4 aWeights;
layout(std140,set=0,binding=1) uniform BoneBlock { mat4 uBones[64]; } bones_;
'''
DRAW='layout(push_constant) uniform DrawBlock { vec4 uPose,uMotion,uAction,uExpression; float uTextured; } draw_;\n'
VARY=[('vec3','vWorld',''),('vec3','vNormal','centroid '),('vec3','vColor','centroid '),('vec2','vUv',''),('float','vTree','')]
def flags(kind,actor,cast):return f'uvec4({kind}u,draw_.uTextured>0.5?1u:0u,{actor}u,{cast}u)'
def frag(arena,kind,actor,whole):
    t=assemble(arena,kind,actor,0,cuts=not whole)
    t=t.replace('float effect = scenery ? 0. : f.direction.z;','float effect = 0.;').replace('uint kind = fixedBrush ? brushMaterial : d.flags.x;',f'uint kind = {kind}u;').replace('uint actor = scenery ? 0u : d.flags.z;',f'uint actor = {actor}u;')
    t+=UBO+DRAW+LOAD
    for i,(ty,n,q) in enumerate(VARY):t+=f'{q}layout(location={i}) in {ty} {n};\n' if not q else f'layout(location={i}) centroid in {ty} {n};\n'
    t+='''layout(location=0) out vec4 oColor;
layout(set=0,binding=2) uniform sampler2D uPaint; layout(set=0,binding=3) uniform sampler2DShadow uShadow; layout(set=0,binding=4) uniform sampler3D uProbes;
void main(){ Varyings v; v.clip=gl_FragCoord; v.world=vWorld; v.n=vNormal; v.color=vColor; v.uv=vUv; v.tree=vTree;
 Draw d; d.pose=draw_.uPose; d.motion=draw_.uMotion; d.action=draw_.uAction; d.expression=draw_.uExpression; d.flags='''+flags(kind,actor,0)+f''';
 {'d.action.z=0.;d.expression=vec4(0.);' if actor==0 else ''}
 Air air; Shaded s=shade(v,loadFrame(),d,uPaint,uPaint,uShadow,uProbes,uPaint,air); oColor=s.color; }}
'''
    return t
def vert(arena,kind,actor,cast):
    t=assemble(arena,kind,actor,0,stage='vert')
    t=re.sub(r'(?<!\w)frameA\s*\[\s*id\s*\]','gA',t)
    for a,b in (('frameA[id]','gA'),('frameB[id]','gB'),('skin[id]','gSkin')):t=t.replace(a,b)
    t=t.replace('packed_short3 position;','vec3 position;').replace('packed_short2 uv;','vec2 uv;')
    t=t.replace('ashBlade(frameA, id, a, p, d.action, d.expression);',';')
    t=re.sub(r'if\(air\.at\.w>0 && d\.flags\.x==8\)\{.*?\n            \}','',t,count=1,flags=re.S)
    k=t.index('Varyings fieldVertex(',t.index('Varyings fieldVertex(')+5);h,b=t[:k],t[k:]
    b=re.sub(r'!(d\.flags\.[zw]|a\.(?:wind|tree))\b',r'\1==0u',b)
    b=re.sub(r'(&& ?|\|\| ?|if ?\()(d\.flags\.[zw]|a\.(?:wind|tree))(?= *(?:&&|\|\||\)))',r'\1\2!=0u',b)
    b=re.sub(r'(\(| )(d\.flags\.[zw]) ?\?',r'\1\2!=0u ?',b)
    b=re.sub(r'(o\.tree = )(d\.flags\.z) &&',r'\1\2!=0u &&',b)
    for n in ('cavern','quay','crown','dojo','turbine','rocket','orbit'):
        if n!=arena:
            while True:
                q=re.search(r'\b'+n+r'Vertex\(',b)
                if not q:break
                e=msl.match(b,q.end()-1,'(',')');b=b[:q.start()]+'{}'+b[e+1:]
    t=h+b
    i=t.index('struct Vertex');j=t.index('};',i)+2
    t=t[:i]+'struct Vertex { vec3 position; vec2 uv; uint nx,ny,nz,wind,r,g,b,tree; float base; };'+t[j:]
    i=t.index('struct Skin');j=t.index('};',i)+2;t=t[:i]+'struct Skin { uvec4 indices; vec4 weights; };'+t[j:]
    k=t.index('\n',t.index('#version'));t=t[:k]+'\n'+VS_IN+t[k:]
    k=t.index('struct Skin');k=t.index('};',k)+2;t=t[:k]+'\nVertex gA,gB; Skin gSkin;\n'+t[k:]
    t=t.replace('palette[','bones_.uBones[')
    t+=UBO+DRAW+LOAD
    for i,(ty,n,q) in enumerate(VARY):t+=f'layout(location={i}) {q}out {ty} {n};\n'
    t+=f'''void main(){{
 gA.position=aPosition; gA.uv=aUv; uvec4 m1=uvec4(aNormal+0.5),m2=uvec4(aColor+0.5); gA.nx=m1.x; gA.ny=m1.y; gA.nz=m1.z; gA.wind=m1.w; gA.r=m2.x; gA.g=m2.y; gA.b=m2.z; gA.tree=m2.w; gA.base=aBase;
 gB=gA; gB.position=bPosition; uvec4 m3=uvec4(bNormal+0.5); gB.nx=m3.x; gB.ny=m3.y; gB.nz=m3.z; gSkin.indices=uvec4(aBones+0.5); gSkin.weights=aWeights;
 Draw d; d.pose=draw_.uPose; d.motion=draw_.uMotion; d.action=draw_.uAction; d.expression=draw_.uExpression; d.flags={flags(kind,actor,cast)};
 {'d.pose=vec4(0.);d.motion=vec4(0.,1.,0.,0.);d.action=vec4(0.);d.expression=vec4(0.);' if actor==0 else ''}
 Air air; Varyings o=fieldVertex(loadFrame(),d,air,0u);
 gl_Position=vec4(o.clip.xy,2.*o.clip.z-o.clip.w,o.clip.w); vWorld=o.world; vNormal=o.n; vColor=o.color; vUv=o.uv; vTree=o.tree; }}
'''
    return t
import struct
def short(m):
    v=float(m[0]);w=struct.pack('f',v)
    for d in range(1,10):
        s='%.*g'%(d,v)
        if struct.pack('f',float(s))==w:break
    return s if ('.' in s or 'e' in s) else s+'.0'
def tidy(t):
    t=re.sub(r'(?<![\w.])\d+\.\d+(?:e[-+]?\d+)?(?![\w.])',short,t)
    t=t.replace('precision mediump float;','precision highp float;').replace('highp ','').replace('precision float;','precision highp float;').replace('precision int;','precision highp int;')
    t=re.sub(r'\n\s+','\n',t);t=re.sub(r'\b_(\d+)\b',lambda m:'_'+base36(int(m[1])),t)
    return t
def base36(n):
    s=''
    while True:
        s='0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ'[n%62]+s;n//=62
        if not n:return s
def still(t):
    t=re.sub(r'\b(?:f|sceneFrame\.shared_)\.direction\.z ?(==|>|<) ?-',r'0. \1 -',t)
    return re.sub(r'd\.action\.w ?== ?-\d+\.','false',t)
def compile(t,stage,name,es=True):
    t=still(t)
    open(f'o/{name}.{stage}','w').write(t)
    r=subprocess.run(['glslangValidator','-C','-V','--target-env','vulkan1.0','-S',stage,f'o/{name}.{stage}','-o',f'o/{name}.spv'],capture_output=True,text=True)
    if r.returncode:
        L=t.split('\n')
        for l in r.stdout.split('\n')[:30]:
            m=re.match(r"ERROR: .*?:(\d+): (.*)",l)
            if m:print(name,m[2][:90],'|',L[int(m[1])-1].strip()[:140])
        return None
    r=subprocess.run(['spirv-opt','-O','--skip-validation',f'o/{name}.spv','-o',f'o/{name}.o.spv'],capture_output=True,text=True)
    if r.returncode:print(name,'opt',r.stderr[:300]);return None
    for _ in range(3):
        r=subprocess.run(['spirv-opt','--ccp','--eliminate-dead-branches','--merge-blocks','--eliminate-dead-code-aggressive','-O','--skip-validation',f'o/{name}.o.spv','-o',f'o/{name}.o.spv'],capture_output=True,text=True)
        if r.returncode:print(name,'opt2',r.stderr[:300]);return None
    r=subprocess.run(['spirv-cross',f'o/{name}.o.spv','--es','--version','300','--no-420pack-extension','--glsl-emit-push-constant-as-ubo' if 0 else '--no-support-nonzero-baseinstance'],capture_output=True,text=True)
    if r.returncode:print(name,'cross',r.stderr[:300]);return None
    return tidy(r.stdout)

def _go(j):return run(j)
SCENERY={'':[1,0,10,11],'balance':[41,42,44,45,46,47,76,77],'canopy':[41,45,60,61],'cavern':[64,65],'crown':[41,42,72,73],'dojo':[41,42,43,74,75],'ice':[41,68,69],'league':[6,13,14],'onsen':[41,70,71],'orbit':[82,83],'quay':[41,66,67],'rocket':[41,43,80,81],'stone':[41,62,63],'strand':[41,42,43,44,45,46,47],'turbine':[41,43,78,79]}
ACTORS=[(8,256),(8,410),(12,401)]
def ink():
    f=rd('field');m=rd('meadow')
    f=re.sub(r'\bmeadow::inkPaint\(','inkBase(',f);m=re.sub(r'\bhalf4 inkPaint\(','half4 inkBase(',m);f=re.sub(r'\bhalf4 inkPaint\(InkOut in\);','',f)
    t=src([('f',f),('m',m)],['inkPaint'],('suppliedInk','groups','Vertex','position','normal','color','uv','blend','deform','place','Skin','windAt','windCloud','cloudValue'))
    k=t.index('\n',t.index('#version'))
    t=t[:k]+'\n#define is_function_constant_defined(x) false\n'+t[k:]
    return t+'''layout(location=0) in vec4 vColor; layout(location=1) in vec4 vBrush; layout(location=0) out vec4 oColor;
void main(){ InkOut i; i.position=gl_FragCoord; i.color=vColor; i.brush=vBrush; oColor=inkPaint(i); }'''
def sky():
    t=src([('p',rd('post'))],['skyFragment'],('painted',))
    t=t.replace('vec2 place','vec2 place')
    return t+'''layout(location=0) in vec3 vRay; layout(location=0) out vec4 oColor;
void main(){ SkyPoint s; s.clip=gl_FragCoord; s.ray=vRay; oColor=skyFragment(s,vec2(.36,2.)); }'''
if __name__=='__main__':
    os.makedirs('o',exist_ok=True)
    from concurrent.futures import ProcessPoolExecutor
    only=sys.argv[1:]
    jobs=[]
    for a,ks in SCENERY.items():
        if only and (a or 'meadow') not in only:continue
        for k,ac in [(k,0) for k in ks]+ACTORS:
            n=f"{a or 'meadow'}_{k}_{ac}"
            jobs+=[(n,'f',a,k,ac),(n,'v',a,k,ac),(n,'c',a,k,ac)]
    jobs+=[('ink','i','',0,0),('sky','s','',0,0)]
    def run(j):
        n,w,a,k,ac=j
        if w=='f':return j,compile(frag(a,k,ac,False),'frag','f_'+n)
        if w=='v':return j,compile(vert(a,k,ac,0),'vert','v_'+n)
        if w=='c':return j,compile(vert(a,k,ac,1),'vert','c_'+n)
        return j,compile(ink() if w=='i' else sky(),'frag',n)
    globals()['run']=run
    import multiprocessing as mp
    with mp.get_context('fork').Pool(4) as p:res=p.map(_go,jobs)
    texts={};rows=[];bad=0
    for j,t in res:
        if t is None:bad+=1;print('FAILED',j);continue
        rows.append((j[1]+'_'+j[0],texts.setdefault(t,len(texts))))
    print(len(rows),'programs',len(texts),'texts',sum(map(len,texts)),'bytes',bad,'bad')
    json.dump({'texts':list(texts),'rows':rows},open('shaders.json','w'))
