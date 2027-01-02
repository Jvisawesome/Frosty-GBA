# Hoists a scalar part of a long formula into a constant of its own, so the type checker can keep up.
import os,re
S='/home/claude/achimala/superdream/ios/Packages/Emerald/Sources/'
H={
'MoveAvalanche':['0.23 * drive - 0.12 * load + 0.12 * chop - 0.07 * rear','0.067 * hop - 0.058 * rear + 0.076 * chop','0.21 * sweep - 0.115 * wind + 0.11 * face - 0.032 * push','0.12 * wind - 0.14 * sweep + 0.044 * push'],
'MoveBulwark':['0.24 + 1.02 * (1 - run * run)'],
'MoveDrain':['0.24 * drive - 0.12 * load - 0.21 * pull - 0.12 * catchWeight'],
'MoveFang':['-0.09 * aim - 0.10 * raise + 0.28 * jab - 0.058 * rock'],
'MoveForecast':['-0.09 * dip + 0.17 * bound + 0.12 * guide + 0.20 * chop','0.088 * dip - 0.102 * bound + 0.058 * back'],
'MoveGale':['0.18 * sweep - 0.14 * rise + 0.09 * flick + 0.39 * press'],
'MoveMagnetic':['-0.18 * wind + 0.21 * snap - 0.11 * kick + 0.085 * aim','0.059 * check - 0.13 * back + 0.047 * settle','0.13 * rise - 0.071 * breathe + 0.08 * pulse - 0.067 * answer'],
'MoveMeniscus':['0.16 * sin(.pi * u) + (0.28 - f * 0.20 + 0.052 * bob) * u'],
'MoveNightfall':['0.28 * reach - 0.16 * draw - 0.14 * tug - 0.09 * catchBack','0.35 * (u - bow) + 0.054 * sin(8 * u - beat.running * 0.09)','0.058 + 0.107 * f'],
'MovePalmTheatre':['-0.12 * coil + 0.29 * reach - 0.085 * tuck + 0.06 * wait','0.13 * coil + 0.071 * reach'],
'MovePsyche':['-0.085 * gather + 0.41 * stride + 0.06 * cast - 0.05 * release'],
'MoveStagecraft':['0.23 * cut - 0.11 * coil + 0.05 * stare + 0.065 * lock'],
'MoveStorm':['lit * (0.30 + 0.70 * (1 - high)) * (0.45 + 0.55 * f)'],
'MoveVenom':['0.40 * rim * (0.35 + 0.65 * sun) * (1 - 0.65 * max(0, n.y))'],
}
R={
'MoveForecast':[('''    p.position +=
      forward * (-0.27 * fill - 0.084 * drive - 0.041 * kick - 0.36 * skid + 0.11 * last)''','''    let scalarZ: Float = -0.27 * fill - 0.084 * drive - 0.041 * kick - 0.36 * skid + 0.11 * last
    p.position += forward * scalarZ''')],
'MoveBulwark':[('let bend = near * (0.26 * Float(n - 1)) + up * (0.20 * Float(1 - abs(n - 1)) - 0.05)','let sideways: Float = 0.26 * Float(n - 1), upward: Float = 0.20 * Float(1 - abs(n - 1)) - 0.05\n        let bend = near * sideways + up * upward'),
  ('shape.loft((0...6).map { p + axis * (long * Float($0) / 6) }, up','let spine: [V] = (0...6).map { (k: Int) -> V in let along: Float = long * Float(k) / 6; return p + axis * along }\n        shape.loft(spine, up')],
'MoveShine':[('n += (normalize(up * 0.75 + view * 0.45 + near * 0.35 * sin(0.11 * t + k)) - n) * u','let swing: Float = 0.35 * sin(0.11 * t + k)\n        let aim: V = up * 0.75 + view * 0.45 + near * swing\n        n += (normalize(aim) - n) * u')],
'MoveStrike':[('''    let face = [0, 1, 2].map { i in
      C(gloss(front, dye * (0.42 + 0.70 * Float(i)), hot * (heat * 0.20 * Float(2 - i))), alpha)
    }''','''    let face: [C] = [0, 1, 2].map { (i: Int) -> C in
      let base: Float = 0.42 + 0.70 * Float(i), glow: Float = heat * 0.20 * Float(2 - i)
      return C(gloss(front, dye * base, hot * glow), alpha)
    }''')],
'ShuppetRig':[('shut += SIMD2(repeating: 0.33 * brace + 1.1 * dent + 0.9 * whip + 0.5 * flop * alive) + SIMD2(0.85, 0.6) * fear','let squeeze: Float = 0.33 * brace + 1.1 * dent + 0.9 * whip + 0.5 * flop * alive\n      shut += SIMD2<Float>(repeating: squeeze)\n      shut += SIMD2<Float>(0.85, 0.6) * fear')],
'FieldLegend':[('m.lean = 0.29 * (1 - stand) + 0.23 * inhale - 0.28 * roar + 0.34 * wind','let sit: Float = 1 - stand\n      m.lean = 0.29 * sit + 0.23 * inhale\n      m.lean += 0.34 * wind - 0.28 * roar'),
  ('m.nod = 0.22 * (1 - stand) - 0.24 * stand - 0.06 * roar + 0.13 * wind','m.nod = 0.22 * sit - 0.24 * stand\n      m.nod += 0.13 * wind - 0.06 * roar')],
}
os.makedirs('overlay',exist_ok=True);l=open('list').read().split();k=0
for n in sorted(set(H)|set(R)):
    s=open(S+n+'.swift').read()
    for a,b in R.get(n,[]):
        assert a in s,(n,a); s=s.replace(a,b)
    for e in H.get(n,[]):
        assert '('+e+')' in s,(n,e)
        o=[]
        for line in s.split('\n'):
            if '('+e+')' in line:
                v=f'scalar{k}';k+=1; ind=re.match(r'\s*',line)[0]
                o.append(f'{ind}let {v}: Float = {e}'); line=line.replace('('+e+')',v)
            o.append(line)
        s='\n'.join(o)
    p=os.path.abspath(f'overlay/{n}.swift');open(p,'w').write(s)
    l=[p if os.path.basename(x)==n+'.swift' else x for x in l]
open('list','w').write('\n'.join(l)+'\n')
