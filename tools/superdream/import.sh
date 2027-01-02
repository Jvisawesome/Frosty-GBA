# import.sh linux|android: the C++ behind Bridge/Import.h, with Draco 1.5.9 and libwebp 1.5.0 from ../../deps
cd /home/claude/swift/port; D=/home/claude/deps; T=$1; X=out/$T/x; mkdir -p $X $D/draco $D/webp
[ -d $D/draco/draco-1.5.9 ] || tar xzf $D/draco.tgz -C $D/draco; [ -d $D/webp/libwebp-1.5.0 ] || tar xzf $D/webp.tgz -C $D/webp
python3 - <<'P'
import re
s=open('/home/claude/achimala/superdream/ios/Tools/draco.py').read();ns={}
exec(s[s.index('FEATURES ='):s.index('def digest')],ns)
b='/home/claude/deps/draco/draco-1.5.9/src/draco/'
open(b+'draco_features.h','w').write(ns['FEATURES'])
f=b+'compression/attributes/attributes_decoder.cc';t=open(f).read()
t=t.replace("if (num_attributes == 0)","if (num_attributes == 0 || num_attributes > 16 || point_cloud_->num_attributes() + num_attributes > 16)",1) if '> 16 ||' not in t else t
t=t.replace("if (num_components == 0)","if (num_components == 0 || num_components > 4)",1)
open(f,'w').write(t)
open('/tmp/units','w').write('\n'.join(b+u+'.cc' for u in ns['UNITS']))
P
if [ $T = android ]; then B=$PWD/../android-ndk-r27d/toolchains/llvm/prebuilt/linux-x86_64/bin; CC="$B/clang --target=aarch64-linux-android28"; CXX="$B/clang++ --target=aarch64-linux-android28"; else CC="gcc"; CXX="g++"; fi
W=$D/webp/libwebp-1.5.0
I="-IBridge -I$D/draco/draco-1.5.9/src -I$D/stb -I$W/src -I$W -I/home/claude/achimala/superdream/ios/Import/GLB"
F="-Os -DNDEBUG -fPIC -ffunction-sections -fdata-sections -w"
for f in $(cat /tmp/units) /home/claude/achimala/superdream/ios/Import/GLB/DracoBridge.cpp $PWD/Bridge/Import.cpp; do echo "$CXX -std=c++17 $F $I -c $f -o $X/$(echo $f | tr / _ | tail -c 90).o"; done > /tmp/jobs
for f in $W/src/dec/*.c $W/src/dsp/*.c $W/src/utils/*.c; do case $f in *enc.c|*enc_*|*mips*|*msa*|*avx*) continue;; esac; echo "$CC $F $I -DWEBP_HAVE_X=0 -c $f -o $X/w_$(basename $f).o"; done >> /tmp/jobs
xargs -P4 -I{} sh -c "{}" < /tmp/jobs; ls $X | wc -l
