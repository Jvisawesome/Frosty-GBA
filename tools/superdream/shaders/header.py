import json
d=json.load(open('/home/claude/work/conv/shaders.json'));T=d['texts']
o=['// Generated from superdream\'s Metal shaders (github.com/achimala/superdream, PolyForm Noncommercial 1.0.0).',
'// Do not edit by hand.','#pragma once','namespace e3d { namespace {']
for i,t in enumerate(T):
    t=t.replace('#version 300 es\n','#version 300 es\nprecision highp float;\nprecision highp int;\nprecision highp sampler2D;\nprecision highp sampler2DShadow;\nprecision highp sampler3D;\n',1)
    parts=[];s=t
    while s:
        k=s.rfind('\n',0,15000)+1 if len(s)>15000 else len(s)
        parts.append(s[:k]);s=s[k:]
    o.append(f'const char kB{i}[] ='+''.join(f' R"G({p})G"' for p in parts)+';')
o.append('struct BattleShader { const char *name, *text; };\nconst BattleShader kBattleShaders[] = {')
o+=[f'{{"{n}", kB{i}}},' for n,i in sorted(d['rows'])]
o.append('};\n}}')
open('/home/claude/frosty-gba/app/src/main/cpp/enhanced/battle_shaders.h','w').write('\n'.join(o)+'\n')
