# Metal shading language -> GLSL 450 (for glslang), enough of it for superdream's shaders.
import re,sys
VT={'float2':'vec2','float3':'vec3','float4':'vec4','half2':'vec2','half3':'vec3','half4':'vec4','half':'float','uint2':'uvec2','uint3':'uvec3','uint4':'uvec4','int2':'ivec2','int3':'ivec3','int4':'ivec4','bool2':'bvec2','bool3':'bvec3','bool4':'bvec4','float2x2':'mat2','float3x3':'mat3','float4x4':'mat4','uchar':'uint','ushort':'uint','short2':'ivec2','short3':'ivec3','uchar4':'uvec4','packed_float3':'vec3'}
RES={'sample':'sample_','out':'out_','patch':'patch_','shared':'shared_','input':'input_','output':'output_','active':'active_','filter':'filter_','common':'common_','partition':'partition_','buffer':'buffer_','flat':'flat_','smooth':'smooth_','half_':'half__','union':'union_','in':'in_','image':'image_','texture':'texture_x','sampler':'sampler_','cast':'cast_','common':'common_','main':'main_','packed':'packed_','precise':'precise_','resource':'resource_','coherent':'coherent_','centroid':'centroid_','superp':'superp_','noise1':'noise1_','fixed':'fixed_','using':'using_','distance_':'distance__'}
def match(s,i,a,b):
    d=0
    while True:
        if s[i]==a:d+=1
        elif s[i]==b:
            d-=1
            if d==0:return i
        i+=1
def split_args(s):
    o=[];d=0;c=''
    for ch in s:
        if ch in '([{<' and not(ch=='<' ):d+=1
        if ch in ')]}' :d-=1
        if ch==',' and d==0:o.append(c);c=''
        else:c+=ch
    if c.strip():o.append(c)
    return [x.strip() for x in o]
class Item: pass
def items(src,tag):
    """Top-level declarations, with namespaces opened up."""
    s=re.sub(r'//[^\n]*','',src);s=re.sub(r'/\*.*?\*/','',s,flags=re.S)
    s=re.sub(r'^#.*$','',s,flags=re.M)
    s=re.sub(r'\[\[.*?\]\]','',s,flags=re.S)
    s=re.sub(r'\busing namespace \w+;','',s);s=re.sub(r'\busing \w+::\w+;','',s)
    s=re.sub(r'__attribute__\s*\(\(.*?\)\)','',s)
    # namespaces
    while True:
        m=re.search(r'\bnamespace\s+\w*\s*\{',s)
        if not m:break
        e=match(s,m.end()-1,'{','}');s=s[:m.start()]+s[m.end():e]+s[e+1:]
    s=re.sub(r'\b(?:geometry|meadow|outdoors|marks|metal|fast|precise)::','',s)
    out=[];i=0;n=len(s)
    while i<n:
        while i<n and s[i] in ' \n\t;\r':i+=1
        if i>=n:break
        j=i
        while s[j] not in ';{(=':j+=1
        it=Item();it.tag=tag
        if s[j]=='(' :
            e=match(s,j,'(',')');k=e+1
            while s[k] in ' \n\t':k+=1
            head=s[i:j].split()
            if s[k]=='{':
                z=match(s,k,'{','}');it.kind='fn';it.name=head[-1];it.tpl='template' in s[i:j];it.ret=' '.join(h for h in head[:-1] if h not in('static','inline','const','constexpr'))
                it.params=split_args(s[j+1:e]);it.body=s[k:z+1];i=z+1
                if not it.tpl:out.append(it)
                continue
            i=s.index(';',e)+1;continue
        if s[j]=='{':
            z=match(s,j,'{','}');e=s.index(';',z);h=s[i:j]
            if h.startswith('struct'):
                it.kind='struct';it.name=h.split()[1];it.body=s[j:z+1];out.append(it)
            elif h.startswith('enum'):
                it.kind='enum';it.name='enum'+str(len(out));it.body=s[j+1:z];out.append(it)
            i=e+1;continue
        if s[j]=='=':
            e=j;d=0
            while True:
                if s[e] in '({[':d+=1
                if s[e] in ')}]':d-=1
                if s[e]==';' and d==0:break
                e+=1
            t=s[i:e];i=e+1
            if 'sampler' in t.split('=')[0]:continue
            
            dm=re.match(r'((?:static|constant|constexpr|const|inline|\s)*)(uint|int|float)\s+(\w+ ?= ?[^,(]+(?:,\s*\w+ ?= ?[^,(]+)+)$',t)
            if dm:
                for q in dm[3].split(','):
                    c=Item();c.tag=tag;c.kind='const';c.text=f'constant {dm[2]} {q.strip()}';c.name=q.split('=')[0].strip();out.append(c)
                continue
            dm=re.match(r'((?:static|constant|constexpr|const|inline|\s)*)((?:float|half)[234]?)\s+(.*)$',t,re.S)
            qs=split_args(dm[3]) if dm and '{' not in t else []
            if len(qs)>1 and all('=' in q for q in qs):
                for q in qs:
                    c=Item();c.tag=tag;c.kind='const';c.text=f'constant {dm[2]} {q}';c.name=q.split('=')[0].strip();out.append(c)
                continue
            it.kind='const';it.text=t;it.name=re.sub(r'\[.*','',t.split('=')[0].split('[')[0].split()[-1]);out.append(it);continue
        i=j+1   # a bare declaration (static_assert, sampler, function constant)
    return out
def words(t):return set(re.findall(r'[A-Za-z_]\w*',t))
def body(t,ret=''):
    t=re.sub(r'constant (?:marks::)?Sheet \*\s*artwork = [^;]*;','',t)
    t=re.sub(r'\bconstexpr sampler [^;]*;','',t)
    t=re.sub(r'\b(?:metal|fast|precise|meadow|geometry|outdoors|marks)::','',t)
    t=re.sub(r'(?<![\w.])(\d+)h\b',r'\1.',t);t=re.sub(r'((?<![\w])\d*\.\d*)h\b',r'\1',t)
    t=re.sub(r'(?<![\w.])(\d+\.\d*|\.\d+)[fF]\b',r'\1',t);t=re.sub(r'(\d\.?\d*[eE][-+]?\d+)f\b',r'\1',t);t=re.sub(r'(?<![\w.])(\d+)f\b',r'\1.',t)
    t=re.sub(r'\bthread\s+const\s+(\w+)\s*&\s*',r'\1 ',t);t=re.sub(r'\bthread\s+(\w+)\s*&\s*',r'inout \1 ',t)
    t=re.sub(r'\bconstant\s+(\w+)\s*&\s*(\w+)\s*=',r'\1 \2=',t)
    t=re.sub(r'\bconstant\s+|\bconstexpr\s+|\bstatic\s+|\binline\s+','',t)
    # textures
    t=re.sub(r'(\w+)\.sample_compare\(\s*\w+\s*,',r'shadowAt(\1,',t)
    t=re.sub(r'\b(\w+)\.sample\(\s*\w+\s*,',r'texture@(\1,',t)
    t=re.sub(r'(\w+)\.get_width\(\)',r'float(textureSize@(\1,0).x)',t)
    t=re.sub(r'\bartwork->|\bpaper->','artSheet.',t)
    t=re.sub(r'\bconstant Sheet \*artwork = [^;]*;','',t)
    for k,v in RES.items():t=re.sub(r'(?<![\w])'+k+r'(?![\w@])',v,t)
    t=t.replace('inout_','inout')
    t=re.sub(r'\bin_ (?=\w+ \w)','in ',t)
    t=t.replace('texture@','texture').replace('textureSize@','textureSize')
    for k,v in VT.items():t=re.sub(r'\b'+k+r'\b',v,t)
    t=re.sub(r'\bas_type<uint>','floatBitsToUint',t);t=re.sub(r'\bas_type<float>','uintBitsToFloat',t)
    t=compare(t)
    t=re.sub(r'(?<![\w.&|=<>!] )(?<![\w.])\(?\b(i|j|k|kind|layer|level|far_|i&1|i&2)\)? \?',lambda m:('(' if m[0][0]=='(' and ')' in m[0] else m[0][0] if m[0][0]=='(' else '')+f'B({m[1]})'+(')' if m[0][0]=='(' and ')' in m[0] else '')+' ?',t) # TERN
    t=re.sub(r'\bi\?','B(i)?',t);t=re.sub(r', level\(0\)\)|,level\(0\)\)',',0.)',t)
    t=re.sub(r'\btexture\((\w+),([^;]*?),0\.\);',r'textureLod(\1,\2,0.);',t)
    t=t.replace('!artwork ||','true ||').replace('artwork &&','false &&');t=re.sub(r'vec4 \*\s*v = artSheet',r'vec4 v[8] = artSheet',t)
    def decl(m):
        v=m[1];parts=split_args(m[2]);q=[]
        for p in parts:
            x=re.match(r'(\w+)\s*=\s*(-?[\d.]+)$',p)
            q.append(f'{x[1]} = {v}({x[2]})' if x else p)
        return v+' '+', '.join(q)+';'
    t=re.sub(r'(?<=[\s;{}])(vec[234])\s+(\w+\s*[=,;][^;{}]*);',decl,t)
    # scalar into vector
    t=re.sub(r'\b(vec[234]) (\w+) = (-?[\d.]+);',r'\1 \2 = \1(\3);',t)
    t=re.sub(r'\b(vec[234]) (\w+) = ([\d.]+),',r'\1 \2 = \1(\3),',t)
    t=re.sub(r'\b(vec[234]) (\w+)=([\d.]+)([;,])',r'\1 \2=\1(\3)\4',t)
    if re.match(r'vec[234]$',ret):t=re.sub(r'return (-?[\d.]+);',lambda m:f'return {ret}({m[1]});',t)
    return t
def compare(t):
    o='';i=0;rx=re.compile(r'\b(any|all)\(')
    while True:
        m=rx.search(t,i)
        if not m:return o+t[i:]
        e=match(t,m.end()-1,'(',')');inner=compare(t[m.end():e]);o+=t[i:m.start()]
        d=0;hit=None
        for q in range(len(inner)):
            ch=inner[q]
            if ch in '([':d+=1
            if ch in ')]':d-=1
            if d==0 and ch in '<>' and inner[max(0,q-1)] not in '<>' and inner[q+1:q+2] not in '<>':
                hit=q;break
            if d==0 and inner[q:q+2] in('==','!='):hit=q;break
        if hit is not None:
            op=inner[hit];w=1
            if inner[hit+1]=='=':op+='=';w=2
            f={'<':'LT','>':'GT','<=':'LE','>=':'GE','==':'EQ','!=':'NE'}[op]
            inner=f'{f}({inner[:hit]},{inner[hit+w:]})'
        o+=f'{m[1]}({inner})';i=e+1
def param(p):
    p=re.sub(r'=.*','',p).strip()
    if 'texture2d_array<' in p:return None
    if 'Sheet' in p:return None
    if re.search(r'texture2d<|depth2d<|texture3d<|texture2d_array<',p):
        n=p.split()[-1];t='sampler2DShadow' if 'depth2d' in p else 'sampler3D' if '3d' in p else 'sampler2DArray' if 'array' in p else 'sampler2D'
        return f'{t} {RES.get(n,n)}'
    m=re.match(r'(?:const device|constant) float4 \*\s*(\w+)$',p)
    if m:return f'vec4 {m[1]}[4]' if m[1]=='contacts' else f'vec4 {m[1]}[3]' if m[1]=='falls' else None
    m=re.match(r'(?:const device|constant) (\w+)\s*\*\s*(\w+)$',p)
    if m:return 'DROP:'+m[2]
    p=re.sub(r'constant (\w+)\s*&\s*(\w+)',r'\1 \2',p);p=re.sub(r'^const ','',p)
    m=re.match(r'(.*?)(\w+)$',p)
    return body(p)
PRO='''#version 450
#define saturate(x) clamp(x,0.,1.)
#define rsqrt inversesqrt
#define dfdx dFdx
#define dfdy dFdy
#define M_PI_F 3.14159265
#define discard_fragment() discard
float atan2(float a,float b){return atan(a,b);} vec2 atan2(vec2 a,vec2 b){return atan(a,b);}
float fmod(float a,float b){return a-b*trunc(a/b);} vec2 fmod(vec2 a,float b){return a-b*trunc(a/b);} vec3 fmod(vec3 a,float b){return a-b*trunc(a/b);} vec2 fmod(vec2 a,vec2 b){return a-b*trunc(a/b);} vec4 fmod(vec4 a,float b){return a-b*trunc(a/b);}
float powr(float a,float b){return pow(a,b);} vec2 powr(vec2 a,vec2 b){return pow(a,b);} vec3 powr(vec3 a,vec3 b){return pow(a,b);}
#define max3 mx3
#define min3 mn3
float mx3(float a,float b,float c){return max(a,max(b,c));} float mn3(float a,float b,float c){return min(a,min(b,c));}
float distance_squared(vec3 a,vec3 b){vec3 d=a-b;return dot(d,d);} float distance_squared(vec2 a,vec2 b){vec2 d=a-b;return dot(d,d);} float length_squared(vec2 a){return dot(a,a);} float length_squared(vec3 a){return dot(a,a);}
float select(float a,float b,bool c){return c?b:a;} vec2 select(vec2 a,vec2 b,bool c){return c?b:a;} vec3 select(vec3 a,vec3 b,bool c){return c?b:a;} vec2 select(vec2 a,vec2 b,bvec2 c){return mix(a,b,c);} vec3 select(vec3 a,vec3 b,bvec3 c){return mix(a,b,c);}
'''
for f,g in(('LT','lessThan'),('GT','greaterThan'),('LE','lessThanEqual'),('GE','greaterThanEqual'),('EQ','equal'),('NE','notEqual')):
    for n in(2,3,4):PRO+=f'bvec{n} {f}(vec{n} a,vec{n} b){{return {g}(a,b);}} bvec{n} {f}(vec{n} a,float b){{return {g}(a,vec{n}(b));}}\n'
PRO+='bool B(uint a){return a!=0u;} bool B(int a){return a!=0;} bool B(bool a){return a;}\n'
PRO+='vec2 mix(float a,float b,vec2 t){return a+(b-a)*t;} vec3 mix(float a,float b,vec3 t){return a+(b-a)*t;}\n'
PRO+='''float shadowAt(sampler2DShadow s,vec2 st,float z){return textureLod(s,vec3(st.x,1.-st.y,z),0.);}
'''
def fix(t,patches=()):
    for a,b in patches:t=t.replace(a,b)
    return t
def build(files,roots,patches=(),drop=()):
    """files: (tag,text). Returns GLSL for everything reachable from the root names."""
    al=[];byname={}
    for tag,src in files:
        for it in items(src,tag):
            if it.kind=='fn' and it.ret.split()[:1] and it.ret.split()[0] in('vertex','kernel','fragment') and it.name not in roots:continue
            if it.name in drop:continue
            al.append(it)
    # merge identical ones, tell apart different ones of one name
    keep=[];seen={}
    for it in al:
        key=(it.kind,it.name,tuple(re.sub(r'\s+','',p) for p in it.params) if it.kind=='fn' else '')
        txt=re.sub(r'\s+','',it.body if hasattr(it,'body') else it.text)
        if key in seen:
            if seen[key][0]!=txt:
                new=it.name+'_'+it.tag
                for o in al:
                    if o.tag==it.tag:
                        if o.kind=='fn':o.body=re.sub(r'\b'+it.name+r'\b',new,o.body)
                        elif o.kind=='const':o.text=re.sub(r'\b'+it.name+r'\b',new,o.text)
                        if o is not it and o.name==it.name:o.name=new
                it.name=new;keep.append(it)
            continue
        seen[key]=(txt,);keep.append(it)
    for it in keep:byname.setdefault(it.name,[]).append(it)
    need=set();todo=list(roots)+['Sheet']
    enums=[it for it in keep if it.kind=='enum']
    while todo:
        n=todo.pop()
        if n in need:continue
        need.add(n)
        for it in byname.get(n,[]):
            t=(it.body+' '+' '.join(it.params)+' '+it.ret) if it.kind=='fn' else it.body if it.kind=='struct' else it.text
            todo+=[w for w in words(t) if w in byname and w not in need]
    o=[PRO]
    for it in enums:
        for i,nm in enumerate(x.strip() for x in it.body.split(',')):
            if nm and '=' not in nm:o.append(f'const int {nm} = {i};')
    vals=[it for it in keep if it.name in need]
    for it in vals:
        if it.kind=='struct':
            b=body(it.body);b=re.sub(r'\bFrame shared_;','Frame shared_;',b);o.append(f'struct {it.name} {b};')
        if it.kind=='const':
            t=body(it.text);t=re.sub(r'^\s*const\s+','',t);m=re.match(r'\s*(\w+)\s+(\w+)\s*(\[[^\]]*\])?\s*=\s*(.*)$',t,re.S)
            ty,nm,ar,ex=m[1],m[2],m[3] or '',m[4]
            if re.match(r'^-?[\d.]+$',ex) and ty.startswith('vec'):ex=f'{ty}({ex})'
            o.append(f'const {ty} {nm}{ar} = {ex};')
    fns=[it for it in vals if it.kind=='fn']
    drops={}
    bodies=[]
    for it in fns:
        ps=[param(p) for p in it.params];dr=[i for i,p in enumerate(ps) if p is None or p.startswith('DROP:')]
        if dr:drops[it.name]=dr
        r=body(it.ret).replace('fragment','').replace('vertex','').strip();it.r=r;it.ps=[p for p in ps if p is not None and not p.startswith('DROP:')]
    def call(t):   # leave out arguments of parameters that are gone
        for n,dr in drops.items():
            i=0
            while True:
                m=re.compile(r'\b'+n+r'\s*\(').search(t,i)
                if not m:break
                e=match(t,m.end()-1,'(',')');a=split_args(t[m.end():e]);a=[x for k,x in enumerate(a) if k not in dr]
                t=t[:m.end()]+', '.join(a)+t[e:];i=m.end()
        return t
    if 'Sheet' in byname:o.append('Sheet artSheet;')
    for it in fns:o.append(f'{it.r} {it.name}({", ".join(it.ps)});')
    for it in fns:o.append(f'{it.r} {it.name}({", ".join(it.ps)}) '+call(body(it.body,it.r)))
    return fix('\n'.join(o),patches)
