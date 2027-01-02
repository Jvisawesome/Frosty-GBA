# build.sh linux|android [opt]
cd /home/claude/swift/port; . ./env; I=/home/claude/achimala/superdream/ios; S=$I/Packages/Emerald/Sources; T=$1; O=${2:--Onone}
if [ $T = android ]; then SDK=$(ls -d /home/claude/swift/sdk/*/swift-android); NDK=/home/claude/swift/android-ndk-r27d/toolchains/llvm/prebuilt/linux-x86_64
F="-target aarch64-unknown-linux-android28 -resource-dir $SDK/swift-resources/usr/lib/swift-aarch64 -sdk $NDK/sysroot -tools-directory $NDK/bin -Xclang-linker -target -Xclang-linker aarch64-linux-android28 -Xcc -I$SDK/swift-resources/usr/lib/swift-aarch64"
M=out/$T; else F=; M=out/$T; fi
mkdir -p $M/obj
b(){ n=$1; shift; swiftc $F -O -parse-as-library -swift-version 5 -I $M -emit-module -emit-module-path $M/$n.swiftmodule -module-name $n -emit-library -static -o $M/lib$n.a "$@" 2>&1 | grep error: ; [ -f $M/$n.swiftmodule ] || { echo "no $n"; exit 1; }; }
b simd Shims/simd/simd.swift; b Metal Shims/Metal/Metal.swift; b CoreGraphics Shims/CoreGraphics/cg.swift; b Darwin Shims/Darwin/d.swift; b CryptoKit Shims/CryptoKit/c.swift
b MetalCore $I/Rendering/MetalCore/MeshSlice.swift;  b Meadow $I/Rendering/Meadow/Meadow{,Focus,Surface}.swift
cd $M/obj; swiftc $F $O -enable-batch-mode -j2   -parse-as-library -swift-version 5 -DEMERALD_PACKAGE -module-name Emerald -import-objc-header /home/claude/swift/port/Bridge/Bridge.h -Xcc -include -Xcc string.h -Xcc -I$S -Xcc -I$I/Platform/Core -I .. -emit-module -emit-module-path ../Emerald.swiftmodule -c @/home/claude/swift/port/list > ../build.log 2>&1
echo "exit $?"; grep -E "^/.*error:" ../build.log | sed 's#^/home.*/##' | sort -u | head -40
