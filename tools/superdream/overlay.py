# Small edits to superdream's files where Linux/Android differs. Everything else is used as it is.
import os,re
E='/home/claude/achimala/superdream/ios/Packages/Emerald/';S=E+'Sources/'
os.makedirs('overlay',exist_ok=True)
def patch(f,*subs):
    s=open(f).read()
    for a,b in subs:
        assert a in s,(f,a); s=s.replace(a,b)
    o='overlay/'+os.path.basename(f);open(o,'w').write(s);return f,os.path.abspath(o)
m=dict([
 patch(S+'Region.swift',('    var ahead = radvisory(ra_offset: 0, ra_count: Int32(clamping: bytes))\n    _ = fcntl(fd, F_RDADVISE, &ahead)','    posix_fadvise(fd, 0, off_t(bytes), POSIX_FADV_WILLNEED)')),
 patch(S+'MoveCadence.swift',('''        p.position +=
          forward * ((0.19 * voice - 0.16 * arch - 0.07 * load) * release - 0.17 * recoil)
''','''        let push: Float = (0.19 * voice - 0.16 * arch - 0.07 * load) * release - 0.17 * recoil
        p.position += forward * push
''')),
 patch(S+'MoveCinder.swift',('        let b = (p * 2 - q * 5 + r * 4 - s) * t2 + (q * 3 - p - r * 3 + s) * t3','        let b2 = (p * 2 - q * 5 + r * 4 - s) * t2\n        let b3 = (q * 3 - p - r * 3 + s) * t3\n        let b = b2 + b3')),
 patch(S+'Packs.swift',('  import CartridgeUI\n','  import Foundation\n'),('if let asset = try CompactAsset(data) { return try asset.expanded() }',''),('if let asset = try? CompactAsset(data) { return asset.count }',''),('''      if let asset = try? CompactAsset(pack) {
        do {
          try asset.write(into: .init(start: room, count: asset.count))
          return true
        } catch { return false }
      }
''','')),
 patch(E+'Generation.swift',('    Grove.resetSession()\n','')),
])
l=[m.get(x,x) for x in open('list').read().split()]
for x in ['Glue/StageCard.swift']: l.append(os.path.abspath(x))
for x in ['Generation','LiveTerrain','Terrain','Rules','RoomMesh','Cartridge','Forest']: l.append(m.get(E+x+'.swift',E+x+'.swift'))
l.append(m[S+'Packs.swift'])
seen=[];[seen.append(x) for x in l if x not in seen];open('list','w').write('\n'.join(seen)+'\n');print(len(seen))
