import sys,subprocess,re,os,hashlib
sys.path.insert(0,'.');import msl
rd=lambda n:open(n+'.i').read()
ARENAS={'':(0,None),'stone':(0,1),'dojo':(-1,7),'turbine':(-2,9),'strand':(-3,12),'cavern':(-4,2),'onsen':(-5,5),'balance':(-6,8),'canopy':(-7,0),'orbit':(-8,11),'rocket':(-9,10),'ice':(-10,4),'league':(-11,13),'crown':(-12,6),'quay':(-13,3)}
UBO='''layout(std140,set=0,binding=0) uniform SceneBlock {
 mat4 uClip,uSun; vec4 uPlayer,uEye,uContacts[4],uSource,uImpulse,uTint,uTracks[8],uFronts[3],uDirection,uDojo,uTide,uBather,uSea;
} scene_;
'''
LOAD='''Frame loadFrame(){
 Frame g; Frame_m f; f.clip=scene_.uClip; f.sun=scene_.uSun; f.player=scene_.uPlayer; f.eye=vec4(scene_.uEye.xyz,2.); f.contacts=scene_.uContacts;
 f.source=scene_.uSource; f.impulse=scene_.uImpulse; f.tint=scene_.uTint; f.tracks=scene_.uTracks; f.fronts=scene_.uFronts; f.direction=scene_.uDirection;
 g.shared_=f; g.dojo=vec4(scene_.uDojo.xyz,DOJO); g.falls[0]=vec4(0.); g.falls[1]=vec4(0.); g.falls[2]=vec4(0.);
 g.tide=scene_.uTide; g.bather=scene_.uBather; g.sea=scene_.uSea; return g; }
'''
PATCH=[('else if (d.flags.y)','else if (B(d.flags.y))'),('(room&1) ?','B(room&1) ?'),('(room&2) ?','B(room&2) ?'),('(actor ?','(B(actor) ?'),('&& actor &&','&& B(actor) &&'),('(level ?','(B(level) ?'),('!actor','(!B(actor))'),('sun*=windCloud(p.xz,air,clouds);',''),('i?other.xy:player','i!=0?other.xy:player'),('(i?open:1.)','(i!=0?open:1.)'),('(k ? vec2','(k!=0 ? vec2'),('if(!k)','if(k==0)'),]
def src(files,roots,drop=()):
    # Frame of Meadow.h and Frame of Field.metal share a name once namespaces are gone
    fs=[]
    files=[(t,re.sub(r'\bmeadow::actor\(','actorLight(',re.sub(r'\bfloat3 actor\(','float3 actorLight(',s)).replace(', artwork)',')').replace(',artwork)',')')) for t,s in files]
    for t,s in files:
        if t=='f':
            i=s.index('constant Frame &sceneFrame') if 'constant Frame &sceneFrame' in s else 0
            s=re.sub(r'\bmeadow::Frame\b','Frame_m',s)
            a=s.index('struct Frame {');s=s[:a]+'struct Frame_m {'+s[a+14:]
            # inside namespace meadow plain Frame is the inner one
            b=s.index('struct Frame {');s=re.sub(r'constant Frame &f\b','constant Frame_m &f',s[:b])+re.sub(r'constant Frame &f\b','constant Frame_m &f',s[b:])
        else: s=re.sub(r'\bstruct Frame \{','struct Frame_m {',re.sub(r'\bconstant (?:meadow::)?Frame &','constant Frame_m &',s))
        fs.append((t,s))
    return msl.build(fs,roots,drop=drop)
def assemble(arena,kind,actor,textured,cuts=True,stage='frag'):
    dojo,g=ARENAS[arena]
    files=[('f',rd('field')),('m',rd('meadow')),('n',rd('nature'))]
    if arena and os.path.exists(arena.capitalize()+'.i'):files.append((arena[:3],rd(arena.capitalize())))
    files=[(a,re.sub(r'static float3\s*\nballPaint\(.*?\n\}\n','static float3 ballPaint(float3 source, float3 p, float yaw, float tilt, int kind, constant marks::Sheet *sheet) { return source; }\n',b,flags=re.S)) for a,b in files]
    root='shade' if stage=='frag' else 'fieldVertex'
    t=src(files,[root],(('Vertex','position','normal','color','uv','blend','deform','place','Skin') if stage=='frag' else ())+('suppliedInk','groups','windCloud','cloudValue','windAt'))
    for a,b in PATCH:
        t=t.replace(a,b)
    i=t.index('\n',t.index('#version'))
    const=f'''
#define is_function_constant_defined(x) false
#define DOJO {float(dojo)}
const bool cuts={'true' if cuts else 'false'};const bool suppliedInk=false;const bool dryStone=false;const uint brushMaterial=0u;const uint groups={0 if g is None else 1<<g}u;
'''
    def gone(t,name,val):
        k=t.rindex('Shaded shade(') if 'Shaded shade(' in t else 0
        while True:
            q=re.compile(r'\b'+name+r'\(').search(t,k)
            if not q:return t
            e=msl.match(t,q.end()-1,'(',')');t=t[:q.start()]+val+t[e+1:];k=q.start()
    if stage=='frag':
        for n in ('canopy','stone','cavern','quay','ice','onsen','crown','dojo','balance','turbine','rocket','orbit'):
            if n!=arena:t=gone(t,n+'Surface','vec4(0.)' if n=='canopy' else 'vec3(0.)')
        for n,f,v in(('ice','iceAside','false'),('turbine','turbineCut','false'),('orbit','orbitMood','vec3(0.)'),('stone','stoneFloor','vec3(0.)')):
            if n!=arena:t=gone(t,f,v)
    t=t[:i]+const+t[i:]
    return t
def spv(t,stage,name):
    open(name+'.'+stage,'w').write(t)
    r=subprocess.run(['glslangValidator','-C','-V','--target-env','vulkan1.0','-S',stage,name+'.'+stage,'-o',name+'.spv'],capture_output=True,text=True)
    return r.stdout if r.returncode else ''
if __name__=='__main__':
    import collections
    a=sys.argv[1]
    t=assemble(a,0,0,0)
    t+=UBO+LOAD+'void main(){}'
    e=spv(t,'frag','t_'+(a or 'meadow'))
    L=t.split('\n');seen=set();known=set(open('known').read().split('\n')) if os.path.exists('known') else set()
    for l in e.split('\n'):
        m=re.match(r"ERROR: .*?:(\d+): (.*)",l)
        if m and (m[1]) not in seen:
            seen.add(m[1]);x=m[2][:60]+' | '+L[int(m[1])-1].strip()[:150]
            if x not in known:print(x);known.add(x)

    open('known','w').write('\n'.join(known))
