// A stand-in for Apple's simd module: the part of it that superdream's Swift code uses.
// Matrices are column-major, quaternions are (ix, iy, iz, r), as in the original.
@_exported import Foundation
#if canImport(Android)
@_exported import Android
#endif

public typealias simd_float2 = SIMD2<Float>
public typealias simd_float3 = SIMD3<Float>
public typealias simd_float4 = SIMD4<Float>
public typealias float2 = SIMD2<Float>
public typealias float3 = SIMD3<Float>
public typealias float4 = SIMD4<Float>
public typealias simd_double2 = SIMD2<Double>
public typealias simd_double3 = SIMD3<Double>
public typealias simd_int2 = SIMD2<Int32>
public typealias simd_int4 = SIMD4<Int32>
public typealias simd_uint2 = SIMD2<UInt32>
public typealias simd_uint4 = SIMD4<UInt32>
public typealias simd_uchar4 = SIMD4<UInt8>
public typealias simd_ushort4 = SIMD4<UInt16>

@inlinable @inline(__always) public func dot(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { a.x*b.x+a.y*b.y }
@inlinable @inline(__always) public func length_squared(_ a: SIMD2<Float>) -> Float { dot(a, a) }
@inlinable @inline(__always) public func length(_ a: SIMD2<Float>) -> Float { dot(a, a).squareRoot() }
@inlinable @inline(__always) public func distance(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { length(a - b) }
@inlinable @inline(__always) public func distance_squared(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { length_squared(a - b) }
@inlinable @inline(__always) public func normalize(_ a: SIMD2<Float>) -> SIMD2<Float> { a * (1 / length(a)) }
@inlinable @inline(__always) public func min(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> SIMD2<Float> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func max(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> SIMD2<Float> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func clamp(_ v: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>) -> SIMD2<Float> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func abs(_ a: SIMD2<Float>) -> SIMD2<Float> { SIMD2<Float>(Swift.abs(a.x), Swift.abs(a.y)) }
@inlinable @inline(__always) public func mix(_ a: SIMD2<Float>, _ b: SIMD2<Float>, t t: SIMD2<Float>) -> SIMD2<Float> { a + (b - a) * t }
@inlinable @inline(__always) public func mix(_ a: SIMD2<Float>, _ b: SIMD2<Float>, t t: Float) -> SIMD2<Float> { a + (b - a) * t }
@inlinable @inline(__always) public func fract(_ a: SIMD2<Float>) -> SIMD2<Float> { a - a.rounded(.down) }
@inlinable @inline(__always) public func reflect(_ a: SIMD2<Float>, n n: SIMD2<Float>) -> SIMD2<Float> { a - 2 * dot(a, n) * n }
@inlinable @inline(__always) public func smoothstep(_ x: SIMD2<Float>, edge0 a: SIMD2<Float>, edge1 b: SIMD2<Float>) -> SIMD2<Float> { let t = ((x - a) / (b - a)).clamped(lowerBound: .zero, upperBound: .one); return t * t * (SIMD2<Float>(repeating: 3) - 2 * t) }
@inlinable @inline(__always) public func simd_dot(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { a.x*b.x+a.y*b.y }
@inlinable @inline(__always) public func simd_length_squared(_ a: SIMD2<Float>) -> Float { simd_dot(a, a) }
@inlinable @inline(__always) public func simd_length(_ a: SIMD2<Float>) -> Float { simd_dot(a, a).squareRoot() }
@inlinable @inline(__always) public func simd_distance(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { simd_length(a - b) }
@inlinable @inline(__always) public func simd_distance_squared(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { simd_length_squared(a - b) }
@inlinable @inline(__always) public func simd_normalize(_ a: SIMD2<Float>) -> SIMD2<Float> { a * (1 / simd_length(a)) }
@inlinable @inline(__always) public func simd_min(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> SIMD2<Float> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func simd_max(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> SIMD2<Float> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func simd_clamp(_ v: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>) -> SIMD2<Float> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func simd_abs(_ a: SIMD2<Float>) -> SIMD2<Float> { SIMD2<Float>(Swift.abs(a.x), Swift.abs(a.y)) }
@inlinable @inline(__always) public func simd_mix(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ t: SIMD2<Float>) -> SIMD2<Float> { a + (b - a) * t }
@inlinable @inline(__always) public func simd_mix(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ t: Float) -> SIMD2<Float> { a + (b - a) * t }
@inlinable @inline(__always) public func simd_fract(_ a: SIMD2<Float>) -> SIMD2<Float> { a - a.rounded(.down) }
@inlinable @inline(__always) public func simd_reflect(_ a: SIMD2<Float>, _ n: SIMD2<Float>) -> SIMD2<Float> { a - 2 * simd_dot(a, n) * n }
@inlinable @inline(__always) public func simd_smoothstep(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ x: SIMD2<Float>) -> SIMD2<Float> { let t = ((x - a) / (b - a)).clamped(lowerBound: .zero, upperBound: .one); return t * t * (SIMD2<Float>(repeating: 3) - 2 * t) }
@inlinable @inline(__always) public func clamp(_ v: SIMD2<Float>, min a: Float, max b: Float) -> SIMD2<Float> { pointwiseMin(pointwiseMax(v, SIMD2<Float>(repeating: a)), SIMD2<Float>(repeating: b)) }
@inlinable @inline(__always) public func clamp(_ v: SIMD2<Float>, min a: SIMD2<Float>, max b: SIMD2<Float>) -> SIMD2<Float> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func max(_ a: SIMD2<Float>, _ b: Float) -> SIMD2<Float> { pointwiseMax(a, SIMD2<Float>(repeating: b)) }
@inlinable @inline(__always) public func min(_ a: SIMD2<Float>, _ b: Float) -> SIMD2<Float> { pointwiseMin(a, SIMD2<Float>(repeating: b)) }
@inlinable @inline(__always) public func step(_ x: SIMD2<Float>, edge: SIMD2<Float>) -> SIMD2<Float> { SIMD2<Float>(x.x < edge.x ? 0 : 1, x.y < edge.y ? 0 : 1) }
@inlinable @inline(__always) public func floor(_ a: SIMD2<Float>) -> SIMD2<Float> { a.rounded(.down) }
@inlinable @inline(__always) public func ceil(_ a: SIMD2<Float>) -> SIMD2<Float> { a.rounded(.up) }
@inlinable @inline(__always) public func reduce_max(_ a: SIMD2<Float>) -> Float { a.max() }
@inlinable @inline(__always) public func simd_reduce_max(_ a: SIMD2<Float>) -> Float { a.max() }
@inlinable @inline(__always) public func simd_reduce_min(_ a: SIMD2<Float>) -> Float { a.min() }
@inlinable @inline(__always) public func simd_reduce_add(_ a: SIMD2<Float>) -> Float { a.sum() }
@inlinable @inline(__always) public func sin(_ a: SIMD2<Float>) -> SIMD2<Float> { SIMD2<Float>(sinf(a.x), sinf(a.y)) }
@inlinable @inline(__always) public func cos(_ a: SIMD2<Float>) -> SIMD2<Float> { SIMD2<Float>(cosf(a.x), cosf(a.y)) }
@inlinable @inline(__always) public func exp(_ a: SIMD2<Float>) -> SIMD2<Float> { SIMD2<Float>(expf(a.x), expf(a.y)) }
@inlinable @inline(__always) public func sqrt(_ a: SIMD2<Float>) -> SIMD2<Float> { SIMD2<Float>(sqrtf(a.x), sqrtf(a.y)) }
@inlinable @inline(__always) public func pow(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> SIMD2<Float> { SIMD2<Float>(powf(a.x, b.x), powf(a.y, b.y)) }
@inlinable @inline(__always) public func dot(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { a.x*b.x+a.y*b.y+a.z*b.z }
@inlinable @inline(__always) public func length_squared(_ a: SIMD3<Float>) -> Float { dot(a, a) }
@inlinable @inline(__always) public func length(_ a: SIMD3<Float>) -> Float { dot(a, a).squareRoot() }
@inlinable @inline(__always) public func distance(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { length(a - b) }
@inlinable @inline(__always) public func distance_squared(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { length_squared(a - b) }
@inlinable @inline(__always) public func normalize(_ a: SIMD3<Float>) -> SIMD3<Float> { a * (1 / length(a)) }
@inlinable @inline(__always) public func min(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func max(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func clamp(_ v: SIMD3<Float>, _ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func abs(_ a: SIMD3<Float>) -> SIMD3<Float> { SIMD3<Float>(Swift.abs(a.x), Swift.abs(a.y), Swift.abs(a.z)) }
@inlinable @inline(__always) public func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, t t: SIMD3<Float>) -> SIMD3<Float> { a + (b - a) * t }
@inlinable @inline(__always) public func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, t t: Float) -> SIMD3<Float> { a + (b - a) * t }
@inlinable @inline(__always) public func fract(_ a: SIMD3<Float>) -> SIMD3<Float> { a - a.rounded(.down) }
@inlinable @inline(__always) public func reflect(_ a: SIMD3<Float>, n n: SIMD3<Float>) -> SIMD3<Float> { a - 2 * dot(a, n) * n }
@inlinable @inline(__always) public func smoothstep(_ x: SIMD3<Float>, edge0 a: SIMD3<Float>, edge1 b: SIMD3<Float>) -> SIMD3<Float> { let t = ((x - a) / (b - a)).clamped(lowerBound: .zero, upperBound: .one); return t * t * (SIMD3<Float>(repeating: 3) - 2 * t) }
@inlinable @inline(__always) public func simd_dot(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { a.x*b.x+a.y*b.y+a.z*b.z }
@inlinable @inline(__always) public func simd_length_squared(_ a: SIMD3<Float>) -> Float { simd_dot(a, a) }
@inlinable @inline(__always) public func simd_length(_ a: SIMD3<Float>) -> Float { simd_dot(a, a).squareRoot() }
@inlinable @inline(__always) public func simd_distance(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { simd_length(a - b) }
@inlinable @inline(__always) public func simd_distance_squared(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { simd_length_squared(a - b) }
@inlinable @inline(__always) public func simd_normalize(_ a: SIMD3<Float>) -> SIMD3<Float> { a * (1 / simd_length(a)) }
@inlinable @inline(__always) public func simd_min(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func simd_max(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func simd_clamp(_ v: SIMD3<Float>, _ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func simd_abs(_ a: SIMD3<Float>) -> SIMD3<Float> { SIMD3<Float>(Swift.abs(a.x), Swift.abs(a.y), Swift.abs(a.z)) }
@inlinable @inline(__always) public func simd_mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: SIMD3<Float>) -> SIMD3<Float> { a + (b - a) * t }
@inlinable @inline(__always) public func simd_mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> { a + (b - a) * t }
@inlinable @inline(__always) public func simd_fract(_ a: SIMD3<Float>) -> SIMD3<Float> { a - a.rounded(.down) }
@inlinable @inline(__always) public func simd_reflect(_ a: SIMD3<Float>, _ n: SIMD3<Float>) -> SIMD3<Float> { a - 2 * simd_dot(a, n) * n }
@inlinable @inline(__always) public func simd_smoothstep(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ x: SIMD3<Float>) -> SIMD3<Float> { let t = ((x - a) / (b - a)).clamped(lowerBound: .zero, upperBound: .one); return t * t * (SIMD3<Float>(repeating: 3) - 2 * t) }
@inlinable @inline(__always) public func clamp(_ v: SIMD3<Float>, min a: Float, max b: Float) -> SIMD3<Float> { pointwiseMin(pointwiseMax(v, SIMD3<Float>(repeating: a)), SIMD3<Float>(repeating: b)) }
@inlinable @inline(__always) public func clamp(_ v: SIMD3<Float>, min a: SIMD3<Float>, max b: SIMD3<Float>) -> SIMD3<Float> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func max(_ a: SIMD3<Float>, _ b: Float) -> SIMD3<Float> { pointwiseMax(a, SIMD3<Float>(repeating: b)) }
@inlinable @inline(__always) public func min(_ a: SIMD3<Float>, _ b: Float) -> SIMD3<Float> { pointwiseMin(a, SIMD3<Float>(repeating: b)) }
@inlinable @inline(__always) public func step(_ x: SIMD3<Float>, edge: SIMD3<Float>) -> SIMD3<Float> { SIMD3<Float>(x.x < edge.x ? 0 : 1, x.y < edge.y ? 0 : 1, x.z < edge.z ? 0 : 1) }
@inlinable @inline(__always) public func floor(_ a: SIMD3<Float>) -> SIMD3<Float> { a.rounded(.down) }
@inlinable @inline(__always) public func ceil(_ a: SIMD3<Float>) -> SIMD3<Float> { a.rounded(.up) }
@inlinable @inline(__always) public func reduce_max(_ a: SIMD3<Float>) -> Float { a.max() }
@inlinable @inline(__always) public func simd_reduce_max(_ a: SIMD3<Float>) -> Float { a.max() }
@inlinable @inline(__always) public func simd_reduce_min(_ a: SIMD3<Float>) -> Float { a.min() }
@inlinable @inline(__always) public func simd_reduce_add(_ a: SIMD3<Float>) -> Float { a.sum() }
@inlinable @inline(__always) public func sin(_ a: SIMD3<Float>) -> SIMD3<Float> { SIMD3<Float>(sinf(a.x), sinf(a.y), sinf(a.z)) }
@inlinable @inline(__always) public func cos(_ a: SIMD3<Float>) -> SIMD3<Float> { SIMD3<Float>(cosf(a.x), cosf(a.y), cosf(a.z)) }
@inlinable @inline(__always) public func exp(_ a: SIMD3<Float>) -> SIMD3<Float> { SIMD3<Float>(expf(a.x), expf(a.y), expf(a.z)) }
@inlinable @inline(__always) public func sqrt(_ a: SIMD3<Float>) -> SIMD3<Float> { SIMD3<Float>(sqrtf(a.x), sqrtf(a.y), sqrtf(a.z)) }
@inlinable @inline(__always) public func pow(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> { SIMD3<Float>(powf(a.x, b.x), powf(a.y, b.y), powf(a.z, b.z)) }
@inlinable @inline(__always) public func dot(_ a: SIMD4<Float>, _ b: SIMD4<Float>) -> Float { a.x*b.x+a.y*b.y+a.z*b.z+a.w*b.w }
@inlinable @inline(__always) public func length_squared(_ a: SIMD4<Float>) -> Float { dot(a, a) }
@inlinable @inline(__always) public func length(_ a: SIMD4<Float>) -> Float { dot(a, a).squareRoot() }
@inlinable @inline(__always) public func distance(_ a: SIMD4<Float>, _ b: SIMD4<Float>) -> Float { length(a - b) }
@inlinable @inline(__always) public func distance_squared(_ a: SIMD4<Float>, _ b: SIMD4<Float>) -> Float { length_squared(a - b) }
@inlinable @inline(__always) public func normalize(_ a: SIMD4<Float>) -> SIMD4<Float> { a * (1 / length(a)) }
@inlinable @inline(__always) public func min(_ a: SIMD4<Float>, _ b: SIMD4<Float>) -> SIMD4<Float> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func max(_ a: SIMD4<Float>, _ b: SIMD4<Float>) -> SIMD4<Float> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func clamp(_ v: SIMD4<Float>, _ a: SIMD4<Float>, _ b: SIMD4<Float>) -> SIMD4<Float> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func abs(_ a: SIMD4<Float>) -> SIMD4<Float> { SIMD4<Float>(Swift.abs(a.x), Swift.abs(a.y), Swift.abs(a.z), Swift.abs(a.w)) }
@inlinable @inline(__always) public func mix(_ a: SIMD4<Float>, _ b: SIMD4<Float>, t t: SIMD4<Float>) -> SIMD4<Float> { a + (b - a) * t }
@inlinable @inline(__always) public func mix(_ a: SIMD4<Float>, _ b: SIMD4<Float>, t t: Float) -> SIMD4<Float> { a + (b - a) * t }
@inlinable @inline(__always) public func fract(_ a: SIMD4<Float>) -> SIMD4<Float> { a - a.rounded(.down) }
@inlinable @inline(__always) public func reflect(_ a: SIMD4<Float>, n n: SIMD4<Float>) -> SIMD4<Float> { a - 2 * dot(a, n) * n }
@inlinable @inline(__always) public func smoothstep(_ x: SIMD4<Float>, edge0 a: SIMD4<Float>, edge1 b: SIMD4<Float>) -> SIMD4<Float> { let t = ((x - a) / (b - a)).clamped(lowerBound: .zero, upperBound: .one); return t * t * (SIMD4<Float>(repeating: 3) - 2 * t) }
@inlinable @inline(__always) public func simd_dot(_ a: SIMD4<Float>, _ b: SIMD4<Float>) -> Float { a.x*b.x+a.y*b.y+a.z*b.z+a.w*b.w }
@inlinable @inline(__always) public func simd_length_squared(_ a: SIMD4<Float>) -> Float { simd_dot(a, a) }
@inlinable @inline(__always) public func simd_length(_ a: SIMD4<Float>) -> Float { simd_dot(a, a).squareRoot() }
@inlinable @inline(__always) public func simd_distance(_ a: SIMD4<Float>, _ b: SIMD4<Float>) -> Float { simd_length(a - b) }
@inlinable @inline(__always) public func simd_distance_squared(_ a: SIMD4<Float>, _ b: SIMD4<Float>) -> Float { simd_length_squared(a - b) }
@inlinable @inline(__always) public func simd_normalize(_ a: SIMD4<Float>) -> SIMD4<Float> { a * (1 / simd_length(a)) }
@inlinable @inline(__always) public func simd_min(_ a: SIMD4<Float>, _ b: SIMD4<Float>) -> SIMD4<Float> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func simd_max(_ a: SIMD4<Float>, _ b: SIMD4<Float>) -> SIMD4<Float> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func simd_clamp(_ v: SIMD4<Float>, _ a: SIMD4<Float>, _ b: SIMD4<Float>) -> SIMD4<Float> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func simd_abs(_ a: SIMD4<Float>) -> SIMD4<Float> { SIMD4<Float>(Swift.abs(a.x), Swift.abs(a.y), Swift.abs(a.z), Swift.abs(a.w)) }
@inlinable @inline(__always) public func simd_mix(_ a: SIMD4<Float>, _ b: SIMD4<Float>, _ t: SIMD4<Float>) -> SIMD4<Float> { a + (b - a) * t }
@inlinable @inline(__always) public func simd_mix(_ a: SIMD4<Float>, _ b: SIMD4<Float>, _ t: Float) -> SIMD4<Float> { a + (b - a) * t }
@inlinable @inline(__always) public func simd_fract(_ a: SIMD4<Float>) -> SIMD4<Float> { a - a.rounded(.down) }
@inlinable @inline(__always) public func simd_reflect(_ a: SIMD4<Float>, _ n: SIMD4<Float>) -> SIMD4<Float> { a - 2 * simd_dot(a, n) * n }
@inlinable @inline(__always) public func simd_smoothstep(_ a: SIMD4<Float>, _ b: SIMD4<Float>, _ x: SIMD4<Float>) -> SIMD4<Float> { let t = ((x - a) / (b - a)).clamped(lowerBound: .zero, upperBound: .one); return t * t * (SIMD4<Float>(repeating: 3) - 2 * t) }
@inlinable @inline(__always) public func clamp(_ v: SIMD4<Float>, min a: Float, max b: Float) -> SIMD4<Float> { pointwiseMin(pointwiseMax(v, SIMD4<Float>(repeating: a)), SIMD4<Float>(repeating: b)) }
@inlinable @inline(__always) public func clamp(_ v: SIMD4<Float>, min a: SIMD4<Float>, max b: SIMD4<Float>) -> SIMD4<Float> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func max(_ a: SIMD4<Float>, _ b: Float) -> SIMD4<Float> { pointwiseMax(a, SIMD4<Float>(repeating: b)) }
@inlinable @inline(__always) public func min(_ a: SIMD4<Float>, _ b: Float) -> SIMD4<Float> { pointwiseMin(a, SIMD4<Float>(repeating: b)) }
@inlinable @inline(__always) public func step(_ x: SIMD4<Float>, edge: SIMD4<Float>) -> SIMD4<Float> { SIMD4<Float>(x.x < edge.x ? 0 : 1, x.y < edge.y ? 0 : 1, x.z < edge.z ? 0 : 1, x.w < edge.w ? 0 : 1) }
@inlinable @inline(__always) public func floor(_ a: SIMD4<Float>) -> SIMD4<Float> { a.rounded(.down) }
@inlinable @inline(__always) public func ceil(_ a: SIMD4<Float>) -> SIMD4<Float> { a.rounded(.up) }
@inlinable @inline(__always) public func reduce_max(_ a: SIMD4<Float>) -> Float { a.max() }
@inlinable @inline(__always) public func simd_reduce_max(_ a: SIMD4<Float>) -> Float { a.max() }
@inlinable @inline(__always) public func simd_reduce_min(_ a: SIMD4<Float>) -> Float { a.min() }
@inlinable @inline(__always) public func simd_reduce_add(_ a: SIMD4<Float>) -> Float { a.sum() }
@inlinable @inline(__always) public func sin(_ a: SIMD4<Float>) -> SIMD4<Float> { SIMD4<Float>(sinf(a.x), sinf(a.y), sinf(a.z), sinf(a.w)) }
@inlinable @inline(__always) public func cos(_ a: SIMD4<Float>) -> SIMD4<Float> { SIMD4<Float>(cosf(a.x), cosf(a.y), cosf(a.z), cosf(a.w)) }
@inlinable @inline(__always) public func exp(_ a: SIMD4<Float>) -> SIMD4<Float> { SIMD4<Float>(expf(a.x), expf(a.y), expf(a.z), expf(a.w)) }
@inlinable @inline(__always) public func sqrt(_ a: SIMD4<Float>) -> SIMD4<Float> { SIMD4<Float>(sqrtf(a.x), sqrtf(a.y), sqrtf(a.z), sqrtf(a.w)) }
@inlinable @inline(__always) public func pow(_ a: SIMD4<Float>, _ b: SIMD4<Float>) -> SIMD4<Float> { SIMD4<Float>(powf(a.x, b.x), powf(a.y, b.y), powf(a.z, b.z), powf(a.w, b.w)) }
@inlinable @inline(__always) public func cross(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> { SIMD3<Float>(a.y*b.z - a.z*b.y, a.z*b.x - a.x*b.z, a.x*b.y - a.y*b.x) }
@inlinable @inline(__always) public func cross(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> SIMD3<Float> { SIMD3<Float>(0, 0, a.x*b.y - a.y*b.x) }
@inlinable @inline(__always) public func simd_cross(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> { SIMD3<Float>(a.y*b.z - a.z*b.y, a.z*b.x - a.x*b.z, a.x*b.y - a.y*b.x) }
@inlinable @inline(__always) public func simd_cross(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> SIMD3<Float> { SIMD3<Float>(0, 0, a.x*b.y - a.y*b.x) }
@inlinable @inline(__always) public func simd_clamp(_ v: Float, _ a: Float, _ b: Float) -> Float { Swift.min(Swift.max(v, a), b) }
@inlinable @inline(__always) public func clamp(_ v: Float, min a: Float, max b: Float) -> Float { Swift.min(Swift.max(v, a), b) }
@inlinable @inline(__always) public func simd_mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
@inlinable @inline(__always) public func simd_smoothstep(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = Swift.min(Swift.max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t) }
@inlinable @inline(__always) public func smoothstep(_ x: Float, edge0 a: Float, edge1 b: Float) -> Float { simd_smoothstep(a, b, x) }
@inlinable @inline(__always) public func step(_ x: Float, edge: Float) -> Float { x < edge ? 0 : 1 }
@inlinable @inline(__always) public func mix(_ a: Float, _ b: Float, t: Float) -> Float { a + (b - a) * t }
@inlinable @inline(__always) public func sign(_ a: Float) -> Float { a > 0 ? 1 : a < 0 ? -1 : 0 }
@inlinable @inline(__always) public func fract(_ a: Float) -> Float { a - a.rounded(.down) }
@_disfavoredOverload @inlinable @inline(__always) public func dot(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { a.x*b.x+a.y*b.y }
@_disfavoredOverload @inlinable @inline(__always) public func length_squared(_ a: SIMD2<Double>) -> Double { dot(a, a) }
@_disfavoredOverload @inlinable @inline(__always) public func length(_ a: SIMD2<Double>) -> Double { dot(a, a).squareRoot() }
@_disfavoredOverload @inlinable @inline(__always) public func distance(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { length(a - b) }
@_disfavoredOverload @inlinable @inline(__always) public func distance_squared(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { length_squared(a - b) }
@_disfavoredOverload @inlinable @inline(__always) public func normalize(_ a: SIMD2<Double>) -> SIMD2<Double> { a * (1 / length(a)) }
@_disfavoredOverload @inlinable @inline(__always) public func min(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> SIMD2<Double> { pointwiseMin(a, b) }
@_disfavoredOverload @inlinable @inline(__always) public func max(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> SIMD2<Double> { pointwiseMax(a, b) }
@_disfavoredOverload @inlinable @inline(__always) public func clamp(_ v: SIMD2<Double>, _ a: SIMD2<Double>, _ b: SIMD2<Double>) -> SIMD2<Double> { pointwiseMin(pointwiseMax(v, a), b) }
@_disfavoredOverload @inlinable @inline(__always) public func abs(_ a: SIMD2<Double>) -> SIMD2<Double> { SIMD2<Double>(Swift.abs(a.x), Swift.abs(a.y)) }
@_disfavoredOverload @inlinable @inline(__always) public func mix(_ a: SIMD2<Double>, _ b: SIMD2<Double>, t t: SIMD2<Double>) -> SIMD2<Double> { a + (b - a) * t }
@_disfavoredOverload @inlinable @inline(__always) public func mix(_ a: SIMD2<Double>, _ b: SIMD2<Double>, t t: Double) -> SIMD2<Double> { a + (b - a) * t }
@_disfavoredOverload @inlinable @inline(__always) public func fract(_ a: SIMD2<Double>) -> SIMD2<Double> { a - a.rounded(.down) }
@_disfavoredOverload @inlinable @inline(__always) public func reflect(_ a: SIMD2<Double>, n n: SIMD2<Double>) -> SIMD2<Double> { a - 2 * dot(a, n) * n }
@_disfavoredOverload @inlinable @inline(__always) public func smoothstep(_ x: SIMD2<Double>, edge0 a: SIMD2<Double>, edge1 b: SIMD2<Double>) -> SIMD2<Double> { let t = ((x - a) / (b - a)).clamped(lowerBound: .zero, upperBound: .one); return t * t * (SIMD2<Double>(repeating: 3) - 2 * t) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_dot(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { a.x*b.x+a.y*b.y }
@_disfavoredOverload @inlinable @inline(__always) public func simd_length_squared(_ a: SIMD2<Double>) -> Double { simd_dot(a, a) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_length(_ a: SIMD2<Double>) -> Double { simd_dot(a, a).squareRoot() }
@_disfavoredOverload @inlinable @inline(__always) public func simd_distance(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { simd_length(a - b) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_distance_squared(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { simd_length_squared(a - b) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_normalize(_ a: SIMD2<Double>) -> SIMD2<Double> { a * (1 / simd_length(a)) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_min(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> SIMD2<Double> { pointwiseMin(a, b) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_max(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> SIMD2<Double> { pointwiseMax(a, b) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_clamp(_ v: SIMD2<Double>, _ a: SIMD2<Double>, _ b: SIMD2<Double>) -> SIMD2<Double> { pointwiseMin(pointwiseMax(v, a), b) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_abs(_ a: SIMD2<Double>) -> SIMD2<Double> { SIMD2<Double>(Swift.abs(a.x), Swift.abs(a.y)) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_mix(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ t: SIMD2<Double>) -> SIMD2<Double> { a + (b - a) * t }
@_disfavoredOverload @inlinable @inline(__always) public func simd_mix(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ t: Double) -> SIMD2<Double> { a + (b - a) * t }
@_disfavoredOverload @inlinable @inline(__always) public func simd_fract(_ a: SIMD2<Double>) -> SIMD2<Double> { a - a.rounded(.down) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_reflect(_ a: SIMD2<Double>, _ n: SIMD2<Double>) -> SIMD2<Double> { a - 2 * simd_dot(a, n) * n }
@_disfavoredOverload @inlinable @inline(__always) public func simd_smoothstep(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ x: SIMD2<Double>) -> SIMD2<Double> { let t = ((x - a) / (b - a)).clamped(lowerBound: .zero, upperBound: .one); return t * t * (SIMD2<Double>(repeating: 3) - 2 * t) }
@_disfavoredOverload @inlinable @inline(__always) public func clamp(_ v: SIMD2<Double>, min a: Double, max b: Double) -> SIMD2<Double> { pointwiseMin(pointwiseMax(v, SIMD2<Double>(repeating: a)), SIMD2<Double>(repeating: b)) }
@_disfavoredOverload @inlinable @inline(__always) public func clamp(_ v: SIMD2<Double>, min a: SIMD2<Double>, max b: SIMD2<Double>) -> SIMD2<Double> { pointwiseMin(pointwiseMax(v, a), b) }
@_disfavoredOverload @inlinable @inline(__always) public func max(_ a: SIMD2<Double>, _ b: Double) -> SIMD2<Double> { pointwiseMax(a, SIMD2<Double>(repeating: b)) }
@_disfavoredOverload @inlinable @inline(__always) public func min(_ a: SIMD2<Double>, _ b: Double) -> SIMD2<Double> { pointwiseMin(a, SIMD2<Double>(repeating: b)) }
@_disfavoredOverload @inlinable @inline(__always) public func step(_ x: SIMD2<Double>, edge: SIMD2<Double>) -> SIMD2<Double> { SIMD2<Double>(x.x < edge.x ? 0 : 1, x.y < edge.y ? 0 : 1) }
@_disfavoredOverload @inlinable @inline(__always) public func floor(_ a: SIMD2<Double>) -> SIMD2<Double> { a.rounded(.down) }
@_disfavoredOverload @inlinable @inline(__always) public func ceil(_ a: SIMD2<Double>) -> SIMD2<Double> { a.rounded(.up) }
@_disfavoredOverload @inlinable @inline(__always) public func reduce_max(_ a: SIMD2<Double>) -> Double { a.max() }
@_disfavoredOverload @inlinable @inline(__always) public func simd_reduce_max(_ a: SIMD2<Double>) -> Double { a.max() }
@_disfavoredOverload @inlinable @inline(__always) public func simd_reduce_min(_ a: SIMD2<Double>) -> Double { a.min() }
@_disfavoredOverload @inlinable @inline(__always) public func simd_reduce_add(_ a: SIMD2<Double>) -> Double { a.sum() }
@_disfavoredOverload @inlinable @inline(__always) public func dot(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { a.x*b.x+a.y*b.y+a.z*b.z }
@_disfavoredOverload @inlinable @inline(__always) public func length_squared(_ a: SIMD3<Double>) -> Double { dot(a, a) }
@_disfavoredOverload @inlinable @inline(__always) public func length(_ a: SIMD3<Double>) -> Double { dot(a, a).squareRoot() }
@_disfavoredOverload @inlinable @inline(__always) public func distance(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { length(a - b) }
@_disfavoredOverload @inlinable @inline(__always) public func distance_squared(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { length_squared(a - b) }
@_disfavoredOverload @inlinable @inline(__always) public func normalize(_ a: SIMD3<Double>) -> SIMD3<Double> { a * (1 / length(a)) }
@_disfavoredOverload @inlinable @inline(__always) public func min(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> { pointwiseMin(a, b) }
@_disfavoredOverload @inlinable @inline(__always) public func max(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> { pointwiseMax(a, b) }
@_disfavoredOverload @inlinable @inline(__always) public func clamp(_ v: SIMD3<Double>, _ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> { pointwiseMin(pointwiseMax(v, a), b) }
@_disfavoredOverload @inlinable @inline(__always) public func abs(_ a: SIMD3<Double>) -> SIMD3<Double> { SIMD3<Double>(Swift.abs(a.x), Swift.abs(a.y), Swift.abs(a.z)) }
@_disfavoredOverload @inlinable @inline(__always) public func mix(_ a: SIMD3<Double>, _ b: SIMD3<Double>, t t: SIMD3<Double>) -> SIMD3<Double> { a + (b - a) * t }
@_disfavoredOverload @inlinable @inline(__always) public func mix(_ a: SIMD3<Double>, _ b: SIMD3<Double>, t t: Double) -> SIMD3<Double> { a + (b - a) * t }
@_disfavoredOverload @inlinable @inline(__always) public func fract(_ a: SIMD3<Double>) -> SIMD3<Double> { a - a.rounded(.down) }
@_disfavoredOverload @inlinable @inline(__always) public func reflect(_ a: SIMD3<Double>, n n: SIMD3<Double>) -> SIMD3<Double> { a - 2 * dot(a, n) * n }
@_disfavoredOverload @inlinable @inline(__always) public func smoothstep(_ x: SIMD3<Double>, edge0 a: SIMD3<Double>, edge1 b: SIMD3<Double>) -> SIMD3<Double> { let t = ((x - a) / (b - a)).clamped(lowerBound: .zero, upperBound: .one); return t * t * (SIMD3<Double>(repeating: 3) - 2 * t) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_dot(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { a.x*b.x+a.y*b.y+a.z*b.z }
@_disfavoredOverload @inlinable @inline(__always) public func simd_length_squared(_ a: SIMD3<Double>) -> Double { simd_dot(a, a) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_length(_ a: SIMD3<Double>) -> Double { simd_dot(a, a).squareRoot() }
@_disfavoredOverload @inlinable @inline(__always) public func simd_distance(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { simd_length(a - b) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_distance_squared(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { simd_length_squared(a - b) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_normalize(_ a: SIMD3<Double>) -> SIMD3<Double> { a * (1 / simd_length(a)) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_min(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> { pointwiseMin(a, b) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_max(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> { pointwiseMax(a, b) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_clamp(_ v: SIMD3<Double>, _ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> { pointwiseMin(pointwiseMax(v, a), b) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_abs(_ a: SIMD3<Double>) -> SIMD3<Double> { SIMD3<Double>(Swift.abs(a.x), Swift.abs(a.y), Swift.abs(a.z)) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_mix(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ t: SIMD3<Double>) -> SIMD3<Double> { a + (b - a) * t }
@_disfavoredOverload @inlinable @inline(__always) public func simd_mix(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ t: Double) -> SIMD3<Double> { a + (b - a) * t }
@_disfavoredOverload @inlinable @inline(__always) public func simd_fract(_ a: SIMD3<Double>) -> SIMD3<Double> { a - a.rounded(.down) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_reflect(_ a: SIMD3<Double>, _ n: SIMD3<Double>) -> SIMD3<Double> { a - 2 * simd_dot(a, n) * n }
@_disfavoredOverload @inlinable @inline(__always) public func simd_smoothstep(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ x: SIMD3<Double>) -> SIMD3<Double> { let t = ((x - a) / (b - a)).clamped(lowerBound: .zero, upperBound: .one); return t * t * (SIMD3<Double>(repeating: 3) - 2 * t) }
@_disfavoredOverload @inlinable @inline(__always) public func clamp(_ v: SIMD3<Double>, min a: Double, max b: Double) -> SIMD3<Double> { pointwiseMin(pointwiseMax(v, SIMD3<Double>(repeating: a)), SIMD3<Double>(repeating: b)) }
@_disfavoredOverload @inlinable @inline(__always) public func clamp(_ v: SIMD3<Double>, min a: SIMD3<Double>, max b: SIMD3<Double>) -> SIMD3<Double> { pointwiseMin(pointwiseMax(v, a), b) }
@_disfavoredOverload @inlinable @inline(__always) public func max(_ a: SIMD3<Double>, _ b: Double) -> SIMD3<Double> { pointwiseMax(a, SIMD3<Double>(repeating: b)) }
@_disfavoredOverload @inlinable @inline(__always) public func min(_ a: SIMD3<Double>, _ b: Double) -> SIMD3<Double> { pointwiseMin(a, SIMD3<Double>(repeating: b)) }
@_disfavoredOverload @inlinable @inline(__always) public func step(_ x: SIMD3<Double>, edge: SIMD3<Double>) -> SIMD3<Double> { SIMD3<Double>(x.x < edge.x ? 0 : 1, x.y < edge.y ? 0 : 1, x.z < edge.z ? 0 : 1) }
@_disfavoredOverload @inlinable @inline(__always) public func floor(_ a: SIMD3<Double>) -> SIMD3<Double> { a.rounded(.down) }
@_disfavoredOverload @inlinable @inline(__always) public func ceil(_ a: SIMD3<Double>) -> SIMD3<Double> { a.rounded(.up) }
@_disfavoredOverload @inlinable @inline(__always) public func reduce_max(_ a: SIMD3<Double>) -> Double { a.max() }
@_disfavoredOverload @inlinable @inline(__always) public func simd_reduce_max(_ a: SIMD3<Double>) -> Double { a.max() }
@_disfavoredOverload @inlinable @inline(__always) public func simd_reduce_min(_ a: SIMD3<Double>) -> Double { a.min() }
@_disfavoredOverload @inlinable @inline(__always) public func simd_reduce_add(_ a: SIMD3<Double>) -> Double { a.sum() }
@_disfavoredOverload @inlinable @inline(__always) public func dot(_ a: SIMD4<Double>, _ b: SIMD4<Double>) -> Double { a.x*b.x+a.y*b.y+a.z*b.z+a.w*b.w }
@_disfavoredOverload @inlinable @inline(__always) public func length_squared(_ a: SIMD4<Double>) -> Double { dot(a, a) }
@_disfavoredOverload @inlinable @inline(__always) public func length(_ a: SIMD4<Double>) -> Double { dot(a, a).squareRoot() }
@_disfavoredOverload @inlinable @inline(__always) public func distance(_ a: SIMD4<Double>, _ b: SIMD4<Double>) -> Double { length(a - b) }
@_disfavoredOverload @inlinable @inline(__always) public func distance_squared(_ a: SIMD4<Double>, _ b: SIMD4<Double>) -> Double { length_squared(a - b) }
@_disfavoredOverload @inlinable @inline(__always) public func normalize(_ a: SIMD4<Double>) -> SIMD4<Double> { a * (1 / length(a)) }
@_disfavoredOverload @inlinable @inline(__always) public func min(_ a: SIMD4<Double>, _ b: SIMD4<Double>) -> SIMD4<Double> { pointwiseMin(a, b) }
@_disfavoredOverload @inlinable @inline(__always) public func max(_ a: SIMD4<Double>, _ b: SIMD4<Double>) -> SIMD4<Double> { pointwiseMax(a, b) }
@_disfavoredOverload @inlinable @inline(__always) public func clamp(_ v: SIMD4<Double>, _ a: SIMD4<Double>, _ b: SIMD4<Double>) -> SIMD4<Double> { pointwiseMin(pointwiseMax(v, a), b) }
@_disfavoredOverload @inlinable @inline(__always) public func abs(_ a: SIMD4<Double>) -> SIMD4<Double> { SIMD4<Double>(Swift.abs(a.x), Swift.abs(a.y), Swift.abs(a.z), Swift.abs(a.w)) }
@_disfavoredOverload @inlinable @inline(__always) public func mix(_ a: SIMD4<Double>, _ b: SIMD4<Double>, t t: SIMD4<Double>) -> SIMD4<Double> { a + (b - a) * t }
@_disfavoredOverload @inlinable @inline(__always) public func mix(_ a: SIMD4<Double>, _ b: SIMD4<Double>, t t: Double) -> SIMD4<Double> { a + (b - a) * t }
@_disfavoredOverload @inlinable @inline(__always) public func fract(_ a: SIMD4<Double>) -> SIMD4<Double> { a - a.rounded(.down) }
@_disfavoredOverload @inlinable @inline(__always) public func reflect(_ a: SIMD4<Double>, n n: SIMD4<Double>) -> SIMD4<Double> { a - 2 * dot(a, n) * n }
@_disfavoredOverload @inlinable @inline(__always) public func smoothstep(_ x: SIMD4<Double>, edge0 a: SIMD4<Double>, edge1 b: SIMD4<Double>) -> SIMD4<Double> { let t = ((x - a) / (b - a)).clamped(lowerBound: .zero, upperBound: .one); return t * t * (SIMD4<Double>(repeating: 3) - 2 * t) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_dot(_ a: SIMD4<Double>, _ b: SIMD4<Double>) -> Double { a.x*b.x+a.y*b.y+a.z*b.z+a.w*b.w }
@_disfavoredOverload @inlinable @inline(__always) public func simd_length_squared(_ a: SIMD4<Double>) -> Double { simd_dot(a, a) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_length(_ a: SIMD4<Double>) -> Double { simd_dot(a, a).squareRoot() }
@_disfavoredOverload @inlinable @inline(__always) public func simd_distance(_ a: SIMD4<Double>, _ b: SIMD4<Double>) -> Double { simd_length(a - b) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_distance_squared(_ a: SIMD4<Double>, _ b: SIMD4<Double>) -> Double { simd_length_squared(a - b) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_normalize(_ a: SIMD4<Double>) -> SIMD4<Double> { a * (1 / simd_length(a)) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_min(_ a: SIMD4<Double>, _ b: SIMD4<Double>) -> SIMD4<Double> { pointwiseMin(a, b) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_max(_ a: SIMD4<Double>, _ b: SIMD4<Double>) -> SIMD4<Double> { pointwiseMax(a, b) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_clamp(_ v: SIMD4<Double>, _ a: SIMD4<Double>, _ b: SIMD4<Double>) -> SIMD4<Double> { pointwiseMin(pointwiseMax(v, a), b) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_abs(_ a: SIMD4<Double>) -> SIMD4<Double> { SIMD4<Double>(Swift.abs(a.x), Swift.abs(a.y), Swift.abs(a.z), Swift.abs(a.w)) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_mix(_ a: SIMD4<Double>, _ b: SIMD4<Double>, _ t: SIMD4<Double>) -> SIMD4<Double> { a + (b - a) * t }
@_disfavoredOverload @inlinable @inline(__always) public func simd_mix(_ a: SIMD4<Double>, _ b: SIMD4<Double>, _ t: Double) -> SIMD4<Double> { a + (b - a) * t }
@_disfavoredOverload @inlinable @inline(__always) public func simd_fract(_ a: SIMD4<Double>) -> SIMD4<Double> { a - a.rounded(.down) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_reflect(_ a: SIMD4<Double>, _ n: SIMD4<Double>) -> SIMD4<Double> { a - 2 * simd_dot(a, n) * n }
@_disfavoredOverload @inlinable @inline(__always) public func simd_smoothstep(_ a: SIMD4<Double>, _ b: SIMD4<Double>, _ x: SIMD4<Double>) -> SIMD4<Double> { let t = ((x - a) / (b - a)).clamped(lowerBound: .zero, upperBound: .one); return t * t * (SIMD4<Double>(repeating: 3) - 2 * t) }
@_disfavoredOverload @inlinable @inline(__always) public func clamp(_ v: SIMD4<Double>, min a: Double, max b: Double) -> SIMD4<Double> { pointwiseMin(pointwiseMax(v, SIMD4<Double>(repeating: a)), SIMD4<Double>(repeating: b)) }
@_disfavoredOverload @inlinable @inline(__always) public func clamp(_ v: SIMD4<Double>, min a: SIMD4<Double>, max b: SIMD4<Double>) -> SIMD4<Double> { pointwiseMin(pointwiseMax(v, a), b) }
@_disfavoredOverload @inlinable @inline(__always) public func max(_ a: SIMD4<Double>, _ b: Double) -> SIMD4<Double> { pointwiseMax(a, SIMD4<Double>(repeating: b)) }
@_disfavoredOverload @inlinable @inline(__always) public func min(_ a: SIMD4<Double>, _ b: Double) -> SIMD4<Double> { pointwiseMin(a, SIMD4<Double>(repeating: b)) }
@_disfavoredOverload @inlinable @inline(__always) public func step(_ x: SIMD4<Double>, edge: SIMD4<Double>) -> SIMD4<Double> { SIMD4<Double>(x.x < edge.x ? 0 : 1, x.y < edge.y ? 0 : 1, x.z < edge.z ? 0 : 1, x.w < edge.w ? 0 : 1) }
@_disfavoredOverload @inlinable @inline(__always) public func floor(_ a: SIMD4<Double>) -> SIMD4<Double> { a.rounded(.down) }
@_disfavoredOverload @inlinable @inline(__always) public func ceil(_ a: SIMD4<Double>) -> SIMD4<Double> { a.rounded(.up) }
@_disfavoredOverload @inlinable @inline(__always) public func reduce_max(_ a: SIMD4<Double>) -> Double { a.max() }
@_disfavoredOverload @inlinable @inline(__always) public func simd_reduce_max(_ a: SIMD4<Double>) -> Double { a.max() }
@_disfavoredOverload @inlinable @inline(__always) public func simd_reduce_min(_ a: SIMD4<Double>) -> Double { a.min() }
@_disfavoredOverload @inlinable @inline(__always) public func simd_reduce_add(_ a: SIMD4<Double>) -> Double { a.sum() }
@_disfavoredOverload @inlinable @inline(__always) public func cross(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> { SIMD3<Double>(a.y*b.z - a.z*b.y, a.z*b.x - a.x*b.z, a.x*b.y - a.y*b.x) }
@_disfavoredOverload @inlinable @inline(__always) public func cross(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> SIMD3<Double> { SIMD3<Double>(0, 0, a.x*b.y - a.y*b.x) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_cross(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> { SIMD3<Double>(a.y*b.z - a.z*b.y, a.z*b.x - a.x*b.z, a.x*b.y - a.y*b.x) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_cross(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> SIMD3<Double> { SIMD3<Double>(0, 0, a.x*b.y - a.y*b.x) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_clamp(_ v: Double, _ a: Double, _ b: Double) -> Double { Swift.min(Swift.max(v, a), b) }
@_disfavoredOverload @inlinable @inline(__always) public func clamp(_ v: Double, min a: Double, max b: Double) -> Double { Swift.min(Swift.max(v, a), b) }
@_disfavoredOverload @inlinable @inline(__always) public func simd_mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
@_disfavoredOverload @inlinable @inline(__always) public func simd_smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = Swift.min(Swift.max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t) }
@_disfavoredOverload @inlinable @inline(__always) public func smoothstep(_ x: Double, edge0 a: Double, edge1 b: Double) -> Double { simd_smoothstep(a, b, x) }
@_disfavoredOverload @inlinable @inline(__always) public func step(_ x: Double, edge: Double) -> Double { x < edge ? 0 : 1 }
@_disfavoredOverload @inlinable @inline(__always) public func mix(_ a: Double, _ b: Double, t: Double) -> Double { a + (b - a) * t }
@_disfavoredOverload @inlinable @inline(__always) public func sign(_ a: Double) -> Double { a > 0 ? 1 : a < 0 ? -1 : 0 }
@_disfavoredOverload @inlinable @inline(__always) public func fract(_ a: Double) -> Double { a - a.rounded(.down) }
@inlinable @inline(__always) public func min(_ a: SIMD2<Int32>, _ b: SIMD2<Int32>) -> SIMD2<Int32> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func max(_ a: SIMD2<Int32>, _ b: SIMD2<Int32>) -> SIMD2<Int32> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func clamp(_ v: SIMD2<Int32>, _ a: SIMD2<Int32>, _ b: SIMD2<Int32>) -> SIMD2<Int32> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func simd_min(_ a: SIMD2<Int32>, _ b: SIMD2<Int32>) -> SIMD2<Int32> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func simd_max(_ a: SIMD2<Int32>, _ b: SIMD2<Int32>) -> SIMD2<Int32> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func simd_clamp(_ v: SIMD2<Int32>, _ a: SIMD2<Int32>, _ b: SIMD2<Int32>) -> SIMD2<Int32> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func min(_ a: SIMD3<Int32>, _ b: SIMD3<Int32>) -> SIMD3<Int32> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func max(_ a: SIMD3<Int32>, _ b: SIMD3<Int32>) -> SIMD3<Int32> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func clamp(_ v: SIMD3<Int32>, _ a: SIMD3<Int32>, _ b: SIMD3<Int32>) -> SIMD3<Int32> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func simd_min(_ a: SIMD3<Int32>, _ b: SIMD3<Int32>) -> SIMD3<Int32> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func simd_max(_ a: SIMD3<Int32>, _ b: SIMD3<Int32>) -> SIMD3<Int32> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func simd_clamp(_ v: SIMD3<Int32>, _ a: SIMD3<Int32>, _ b: SIMD3<Int32>) -> SIMD3<Int32> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func min(_ a: SIMD4<Int32>, _ b: SIMD4<Int32>) -> SIMD4<Int32> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func max(_ a: SIMD4<Int32>, _ b: SIMD4<Int32>) -> SIMD4<Int32> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func clamp(_ v: SIMD4<Int32>, _ a: SIMD4<Int32>, _ b: SIMD4<Int32>) -> SIMD4<Int32> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func simd_min(_ a: SIMD4<Int32>, _ b: SIMD4<Int32>) -> SIMD4<Int32> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func simd_max(_ a: SIMD4<Int32>, _ b: SIMD4<Int32>) -> SIMD4<Int32> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func simd_clamp(_ v: SIMD4<Int32>, _ a: SIMD4<Int32>, _ b: SIMD4<Int32>) -> SIMD4<Int32> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func min(_ a: SIMD2<UInt32>, _ b: SIMD2<UInt32>) -> SIMD2<UInt32> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func max(_ a: SIMD2<UInt32>, _ b: SIMD2<UInt32>) -> SIMD2<UInt32> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func clamp(_ v: SIMD2<UInt32>, _ a: SIMD2<UInt32>, _ b: SIMD2<UInt32>) -> SIMD2<UInt32> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func simd_min(_ a: SIMD2<UInt32>, _ b: SIMD2<UInt32>) -> SIMD2<UInt32> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func simd_max(_ a: SIMD2<UInt32>, _ b: SIMD2<UInt32>) -> SIMD2<UInt32> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func simd_clamp(_ v: SIMD2<UInt32>, _ a: SIMD2<UInt32>, _ b: SIMD2<UInt32>) -> SIMD2<UInt32> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func min(_ a: SIMD3<UInt32>, _ b: SIMD3<UInt32>) -> SIMD3<UInt32> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func max(_ a: SIMD3<UInt32>, _ b: SIMD3<UInt32>) -> SIMD3<UInt32> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func clamp(_ v: SIMD3<UInt32>, _ a: SIMD3<UInt32>, _ b: SIMD3<UInt32>) -> SIMD3<UInt32> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func simd_min(_ a: SIMD3<UInt32>, _ b: SIMD3<UInt32>) -> SIMD3<UInt32> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func simd_max(_ a: SIMD3<UInt32>, _ b: SIMD3<UInt32>) -> SIMD3<UInt32> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func simd_clamp(_ v: SIMD3<UInt32>, _ a: SIMD3<UInt32>, _ b: SIMD3<UInt32>) -> SIMD3<UInt32> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func min(_ a: SIMD4<UInt32>, _ b: SIMD4<UInt32>) -> SIMD4<UInt32> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func max(_ a: SIMD4<UInt32>, _ b: SIMD4<UInt32>) -> SIMD4<UInt32> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func clamp(_ v: SIMD4<UInt32>, _ a: SIMD4<UInt32>, _ b: SIMD4<UInt32>) -> SIMD4<UInt32> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func simd_min(_ a: SIMD4<UInt32>, _ b: SIMD4<UInt32>) -> SIMD4<UInt32> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func simd_max(_ a: SIMD4<UInt32>, _ b: SIMD4<UInt32>) -> SIMD4<UInt32> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func simd_clamp(_ v: SIMD4<UInt32>, _ a: SIMD4<UInt32>, _ b: SIMD4<UInt32>) -> SIMD4<UInt32> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func min(_ a: SIMD2<Int>, _ b: SIMD2<Int>) -> SIMD2<Int> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func max(_ a: SIMD2<Int>, _ b: SIMD2<Int>) -> SIMD2<Int> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func clamp(_ v: SIMD2<Int>, _ a: SIMD2<Int>, _ b: SIMD2<Int>) -> SIMD2<Int> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func simd_min(_ a: SIMD2<Int>, _ b: SIMD2<Int>) -> SIMD2<Int> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func simd_max(_ a: SIMD2<Int>, _ b: SIMD2<Int>) -> SIMD2<Int> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func simd_clamp(_ v: SIMD2<Int>, _ a: SIMD2<Int>, _ b: SIMD2<Int>) -> SIMD2<Int> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func min(_ a: SIMD3<Int>, _ b: SIMD3<Int>) -> SIMD3<Int> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func max(_ a: SIMD3<Int>, _ b: SIMD3<Int>) -> SIMD3<Int> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func clamp(_ v: SIMD3<Int>, _ a: SIMD3<Int>, _ b: SIMD3<Int>) -> SIMD3<Int> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func simd_min(_ a: SIMD3<Int>, _ b: SIMD3<Int>) -> SIMD3<Int> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func simd_max(_ a: SIMD3<Int>, _ b: SIMD3<Int>) -> SIMD3<Int> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func simd_clamp(_ v: SIMD3<Int>, _ a: SIMD3<Int>, _ b: SIMD3<Int>) -> SIMD3<Int> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func min(_ a: SIMD4<Int>, _ b: SIMD4<Int>) -> SIMD4<Int> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func max(_ a: SIMD4<Int>, _ b: SIMD4<Int>) -> SIMD4<Int> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func clamp(_ v: SIMD4<Int>, _ a: SIMD4<Int>, _ b: SIMD4<Int>) -> SIMD4<Int> { pointwiseMin(pointwiseMax(v, a), b) }
@inlinable @inline(__always) public func simd_min(_ a: SIMD4<Int>, _ b: SIMD4<Int>) -> SIMD4<Int> { pointwiseMin(a, b) }
@inlinable @inline(__always) public func simd_max(_ a: SIMD4<Int>, _ b: SIMD4<Int>) -> SIMD4<Int> { pointwiseMax(a, b) }
@inlinable @inline(__always) public func simd_clamp(_ v: SIMD4<Int>, _ a: SIMD4<Int>, _ b: SIMD4<Int>) -> SIMD4<Int> { pointwiseMin(pointwiseMax(v, a), b) }
public struct simd_float2x2: Equatable, Sendable {
  public var columns: (SIMD2<Float>, SIMD2<Float>)
  @inlinable public init() { columns = (.zero, .zero) }
  @inlinable public init(columns: (SIMD2<Float>, SIMD2<Float>)) { self.columns = columns }
  @inlinable public init(_ c0: SIMD2<Float>, _ c1: SIMD2<Float>) { columns = (c0, c1) }
  @inlinable public init(_ c: [SIMD2<Float>]) { precondition(c.count == 2); columns = (c[0], c[1]) }
  @inlinable public init(rows r: [SIMD2<Float>]) { precondition(r.count == 2); columns = (SIMD2<Float>(r[0].x, r[1].x), SIMD2<Float>(r[0].y, r[1].y)) }
  @inlinable public init(diagonal d: SIMD2<Float>) { columns = (SIMD2<Float>(d.x, 0), SIMD2<Float>(0, d.y)) }
  @inlinable public init(_ s: Float) { self.init(diagonal: SIMD2<Float>(repeating: s)) }
  @inlinable public subscript(c: Int) -> SIMD2<Float> { get { switch c { case 0: return columns.0; default: return columns.1 } } set { switch c { case 0: columns.0 = newValue; default: columns.1 = newValue } } }
  @inlinable public subscript(c: Int, r: Int) -> Float { get { self[c][r] } set { self[c][r] = newValue } }
  @inlinable public var transpose: simd_float2x2 { simd_float2x2(SIMD2<Float>(columns.0.x, columns.1.x), SIMD2<Float>(columns.0.y, columns.1.y)) }
  @inlinable public static func == (a: simd_float2x2, b: simd_float2x2) -> Bool { a.columns.0 == b.columns.0 && a.columns.1 == b.columns.1 }
  @inlinable @inline(__always) public static func * (m: simd_float2x2, v: SIMD2<Float>) -> SIMD2<Float> { var r = m.columns.0 * v.x; r += m.columns.1 * v.y; return r }
  @inlinable public static func * (v: SIMD2<Float>, m: simd_float2x2) -> SIMD2<Float> { SIMD2<Float>(dot(v, m.columns.0), dot(v, m.columns.1)) }
  @inlinable @inline(__always) public static func * (a: simd_float2x2, b: simd_float2x2) -> simd_float2x2 { simd_float2x2(a * b.columns.0, a * b.columns.1) }
  @inlinable public static func *= (a: inout simd_float2x2, b: simd_float2x2) { a = a * b }
  @inlinable public static func += (a: inout simd_float2x2, b: simd_float2x2) { a = a + b }
  @inlinable public static func -= (a: inout simd_float2x2, b: simd_float2x2) { a = a - b }
  @inlinable public static func * (s: Float, m: simd_float2x2) -> simd_float2x2 { simd_float2x2(m.columns.0 * s, m.columns.1 * s) }
  @inlinable public static func * (m: simd_float2x2, s: Float) -> simd_float2x2 { s * m }
  @inlinable public static func + (a: simd_float2x2, b: simd_float2x2) -> simd_float2x2 { simd_float2x2(a.columns.0 + b.columns.0, a.columns.1 + b.columns.1) }
  @inlinable public static func - (a: simd_float2x2, b: simd_float2x2) -> simd_float2x2 { simd_float2x2(a.columns.0 - b.columns.0, a.columns.1 - b.columns.1) }
  @inlinable public var determinant: Float { columns.0.x*columns.1.y - columns.1.x*columns.0.y }
  @inlinable public var inverse: simd_float2x2 { let k = 1/determinant; return simd_float2x2(SIMD2<Float>(columns.1.y, -columns.0.y)*k, SIMD2<Float>(-columns.1.x, columns.0.x)*k) }
}
public let matrix_identity_float2x2 = simd_float2x2(1)
public typealias float2x2 = simd_float2x2
public typealias matrix_float2x2 = simd_float2x2
public func simd_inverse(_ m: simd_float2x2) -> simd_float2x2 { m.inverse }
public func simd_transpose(_ m: simd_float2x2) -> simd_float2x2 { m.transpose }
public func simd_determinant(_ m: simd_float2x2) -> Float { m.determinant }
@inlinable public func simd_mul(_ a: simd_float2x2, _ b: simd_float2x2) -> simd_float2x2 { a * b }
@inlinable public func simd_mul(_ a: simd_float2x2, _ b: SIMD2<Float>) -> SIMD2<Float> { a * b }
public struct simd_double2x2: Equatable, Sendable {
  public var columns: (SIMD2<Double>, SIMD2<Double>)
  @inlinable public init() { columns = (.zero, .zero) }
  @inlinable public init(columns: (SIMD2<Double>, SIMD2<Double>)) { self.columns = columns }
  @inlinable public init(_ c0: SIMD2<Double>, _ c1: SIMD2<Double>) { columns = (c0, c1) }
  @inlinable public init(_ c: [SIMD2<Double>]) { precondition(c.count == 2); columns = (c[0], c[1]) }
  @inlinable public init(rows r: [SIMD2<Double>]) { precondition(r.count == 2); columns = (SIMD2<Double>(r[0].x, r[1].x), SIMD2<Double>(r[0].y, r[1].y)) }
  @inlinable public init(diagonal d: SIMD2<Double>) { columns = (SIMD2<Double>(d.x, 0), SIMD2<Double>(0, d.y)) }
  @inlinable public init(_ s: Double) { self.init(diagonal: SIMD2<Double>(repeating: s)) }
  @inlinable public subscript(c: Int) -> SIMD2<Double> { get { switch c { case 0: return columns.0; default: return columns.1 } } set { switch c { case 0: columns.0 = newValue; default: columns.1 = newValue } } }
  @inlinable public subscript(c: Int, r: Int) -> Double { get { self[c][r] } set { self[c][r] = newValue } }
  @inlinable public var transpose: simd_double2x2 { simd_double2x2(SIMD2<Double>(columns.0.x, columns.1.x), SIMD2<Double>(columns.0.y, columns.1.y)) }
  @inlinable public static func == (a: simd_double2x2, b: simd_double2x2) -> Bool { a.columns.0 == b.columns.0 && a.columns.1 == b.columns.1 }
  @inlinable @inline(__always) public static func * (m: simd_double2x2, v: SIMD2<Double>) -> SIMD2<Double> { var r = m.columns.0 * v.x; r += m.columns.1 * v.y; return r }
  @inlinable public static func * (v: SIMD2<Double>, m: simd_double2x2) -> SIMD2<Double> { SIMD2<Double>(dot(v, m.columns.0), dot(v, m.columns.1)) }
  @inlinable @inline(__always) public static func * (a: simd_double2x2, b: simd_double2x2) -> simd_double2x2 { simd_double2x2(a * b.columns.0, a * b.columns.1) }
  @inlinable public static func *= (a: inout simd_double2x2, b: simd_double2x2) { a = a * b }
  @inlinable public static func += (a: inout simd_double2x2, b: simd_double2x2) { a = a + b }
  @inlinable public static func -= (a: inout simd_double2x2, b: simd_double2x2) { a = a - b }
  @inlinable public static func * (s: Double, m: simd_double2x2) -> simd_double2x2 { simd_double2x2(m.columns.0 * s, m.columns.1 * s) }
  @inlinable public static func * (m: simd_double2x2, s: Double) -> simd_double2x2 { s * m }
  @inlinable public static func + (a: simd_double2x2, b: simd_double2x2) -> simd_double2x2 { simd_double2x2(a.columns.0 + b.columns.0, a.columns.1 + b.columns.1) }
  @inlinable public static func - (a: simd_double2x2, b: simd_double2x2) -> simd_double2x2 { simd_double2x2(a.columns.0 - b.columns.0, a.columns.1 - b.columns.1) }
  @inlinable public var determinant: Double { columns.0.x*columns.1.y - columns.1.x*columns.0.y }
  @inlinable public var inverse: simd_double2x2 { let k = 1/determinant; return simd_double2x2(SIMD2<Double>(columns.1.y, -columns.0.y)*k, SIMD2<Double>(-columns.1.x, columns.0.x)*k) }
}
public let matrix_identity_double2x2 = simd_double2x2(1)
public typealias double2x2 = simd_double2x2
public typealias matrix_double2x2 = simd_double2x2
public func simd_inverse(_ m: simd_double2x2) -> simd_double2x2 { m.inverse }
public func simd_transpose(_ m: simd_double2x2) -> simd_double2x2 { m.transpose }
public func simd_determinant(_ m: simd_double2x2) -> Double { m.determinant }
@inlinable public func simd_mul(_ a: simd_double2x2, _ b: simd_double2x2) -> simd_double2x2 { a * b }
@inlinable public func simd_mul(_ a: simd_double2x2, _ b: SIMD2<Double>) -> SIMD2<Double> { a * b }
public struct simd_float3x3: Equatable, Sendable {
  public var columns: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)
  @inlinable public init() { columns = (.zero, .zero, .zero) }
  @inlinable public init(columns: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)) { self.columns = columns }
  @inlinable public init(_ c0: SIMD3<Float>, _ c1: SIMD3<Float>, _ c2: SIMD3<Float>) { columns = (c0, c1, c2) }
  @inlinable public init(_ c: [SIMD3<Float>]) { precondition(c.count == 3); columns = (c[0], c[1], c[2]) }
  @inlinable public init(rows r: [SIMD3<Float>]) { precondition(r.count == 3); columns = (SIMD3<Float>(r[0].x, r[1].x, r[2].x), SIMD3<Float>(r[0].y, r[1].y, r[2].y), SIMD3<Float>(r[0].z, r[1].z, r[2].z)) }
  @inlinable public init(diagonal d: SIMD3<Float>) { columns = (SIMD3<Float>(d.x, 0, 0), SIMD3<Float>(0, d.y, 0), SIMD3<Float>(0, 0, d.z)) }
  @inlinable public init(_ s: Float) { self.init(diagonal: SIMD3<Float>(repeating: s)) }
  @inlinable public subscript(c: Int) -> SIMD3<Float> { get { switch c { case 0: return columns.0; case 1: return columns.1; default: return columns.2 } } set { switch c { case 0: columns.0 = newValue; case 1: columns.1 = newValue; default: columns.2 = newValue } } }
  @inlinable public subscript(c: Int, r: Int) -> Float { get { self[c][r] } set { self[c][r] = newValue } }
  @inlinable public var transpose: simd_float3x3 { simd_float3x3(SIMD3<Float>(columns.0.x, columns.1.x, columns.2.x), SIMD3<Float>(columns.0.y, columns.1.y, columns.2.y), SIMD3<Float>(columns.0.z, columns.1.z, columns.2.z)) }
  @inlinable public static func == (a: simd_float3x3, b: simd_float3x3) -> Bool { a.columns.0 == b.columns.0 && a.columns.1 == b.columns.1 && a.columns.2 == b.columns.2 }
  @inlinable @inline(__always) public static func * (m: simd_float3x3, v: SIMD3<Float>) -> SIMD3<Float> { var r = m.columns.0 * v.x; r += m.columns.1 * v.y; r += m.columns.2 * v.z; return r }
  @inlinable public static func * (v: SIMD3<Float>, m: simd_float3x3) -> SIMD3<Float> { SIMD3<Float>(dot(v, m.columns.0), dot(v, m.columns.1), dot(v, m.columns.2)) }
  @inlinable @inline(__always) public static func * (a: simd_float3x3, b: simd_float3x3) -> simd_float3x3 { simd_float3x3(a * b.columns.0, a * b.columns.1, a * b.columns.2) }
  @inlinable public static func *= (a: inout simd_float3x3, b: simd_float3x3) { a = a * b }
  @inlinable public static func += (a: inout simd_float3x3, b: simd_float3x3) { a = a + b }
  @inlinable public static func -= (a: inout simd_float3x3, b: simd_float3x3) { a = a - b }
  @inlinable public static func * (s: Float, m: simd_float3x3) -> simd_float3x3 { simd_float3x3(m.columns.0 * s, m.columns.1 * s, m.columns.2 * s) }
  @inlinable public static func * (m: simd_float3x3, s: Float) -> simd_float3x3 { s * m }
  @inlinable public static func + (a: simd_float3x3, b: simd_float3x3) -> simd_float3x3 { simd_float3x3(a.columns.0 + b.columns.0, a.columns.1 + b.columns.1, a.columns.2 + b.columns.2) }
  @inlinable public static func - (a: simd_float3x3, b: simd_float3x3) -> simd_float3x3 { simd_float3x3(a.columns.0 - b.columns.0, a.columns.1 - b.columns.1, a.columns.2 - b.columns.2) }
  @inlinable public var determinant: Float { dot(columns.0, cross(columns.1, columns.2)) }
  @inlinable public var inverse: simd_float3x3 {
    let (a, b, c) = columns
    let k = 1 / determinant
    return simd_float3x3(rows: [cross(b, c) * k, cross(c, a) * k, cross(a, b) * k])
  }
}
public let matrix_identity_float3x3 = simd_float3x3(1)
public typealias float3x3 = simd_float3x3
public typealias matrix_float3x3 = simd_float3x3
public func simd_inverse(_ m: simd_float3x3) -> simd_float3x3 { m.inverse }
public func simd_transpose(_ m: simd_float3x3) -> simd_float3x3 { m.transpose }
public func simd_determinant(_ m: simd_float3x3) -> Float { m.determinant }
@inlinable public func simd_mul(_ a: simd_float3x3, _ b: simd_float3x3) -> simd_float3x3 { a * b }
@inlinable public func simd_mul(_ a: simd_float3x3, _ b: SIMD3<Float>) -> SIMD3<Float> { a * b }
public struct simd_double3x3: Equatable, Sendable {
  public var columns: (SIMD3<Double>, SIMD3<Double>, SIMD3<Double>)
  @inlinable public init() { columns = (.zero, .zero, .zero) }
  @inlinable public init(columns: (SIMD3<Double>, SIMD3<Double>, SIMD3<Double>)) { self.columns = columns }
  @inlinable public init(_ c0: SIMD3<Double>, _ c1: SIMD3<Double>, _ c2: SIMD3<Double>) { columns = (c0, c1, c2) }
  @inlinable public init(_ c: [SIMD3<Double>]) { precondition(c.count == 3); columns = (c[0], c[1], c[2]) }
  @inlinable public init(rows r: [SIMD3<Double>]) { precondition(r.count == 3); columns = (SIMD3<Double>(r[0].x, r[1].x, r[2].x), SIMD3<Double>(r[0].y, r[1].y, r[2].y), SIMD3<Double>(r[0].z, r[1].z, r[2].z)) }
  @inlinable public init(diagonal d: SIMD3<Double>) { columns = (SIMD3<Double>(d.x, 0, 0), SIMD3<Double>(0, d.y, 0), SIMD3<Double>(0, 0, d.z)) }
  @inlinable public init(_ s: Double) { self.init(diagonal: SIMD3<Double>(repeating: s)) }
  @inlinable public subscript(c: Int) -> SIMD3<Double> { get { switch c { case 0: return columns.0; case 1: return columns.1; default: return columns.2 } } set { switch c { case 0: columns.0 = newValue; case 1: columns.1 = newValue; default: columns.2 = newValue } } }
  @inlinable public subscript(c: Int, r: Int) -> Double { get { self[c][r] } set { self[c][r] = newValue } }
  @inlinable public var transpose: simd_double3x3 { simd_double3x3(SIMD3<Double>(columns.0.x, columns.1.x, columns.2.x), SIMD3<Double>(columns.0.y, columns.1.y, columns.2.y), SIMD3<Double>(columns.0.z, columns.1.z, columns.2.z)) }
  @inlinable public static func == (a: simd_double3x3, b: simd_double3x3) -> Bool { a.columns.0 == b.columns.0 && a.columns.1 == b.columns.1 && a.columns.2 == b.columns.2 }
  @inlinable @inline(__always) public static func * (m: simd_double3x3, v: SIMD3<Double>) -> SIMD3<Double> { var r = m.columns.0 * v.x; r += m.columns.1 * v.y; r += m.columns.2 * v.z; return r }
  @inlinable public static func * (v: SIMD3<Double>, m: simd_double3x3) -> SIMD3<Double> { SIMD3<Double>(dot(v, m.columns.0), dot(v, m.columns.1), dot(v, m.columns.2)) }
  @inlinable @inline(__always) public static func * (a: simd_double3x3, b: simd_double3x3) -> simd_double3x3 { simd_double3x3(a * b.columns.0, a * b.columns.1, a * b.columns.2) }
  @inlinable public static func *= (a: inout simd_double3x3, b: simd_double3x3) { a = a * b }
  @inlinable public static func += (a: inout simd_double3x3, b: simd_double3x3) { a = a + b }
  @inlinable public static func -= (a: inout simd_double3x3, b: simd_double3x3) { a = a - b }
  @inlinable public static func * (s: Double, m: simd_double3x3) -> simd_double3x3 { simd_double3x3(m.columns.0 * s, m.columns.1 * s, m.columns.2 * s) }
  @inlinable public static func * (m: simd_double3x3, s: Double) -> simd_double3x3 { s * m }
  @inlinable public static func + (a: simd_double3x3, b: simd_double3x3) -> simd_double3x3 { simd_double3x3(a.columns.0 + b.columns.0, a.columns.1 + b.columns.1, a.columns.2 + b.columns.2) }
  @inlinable public static func - (a: simd_double3x3, b: simd_double3x3) -> simd_double3x3 { simd_double3x3(a.columns.0 - b.columns.0, a.columns.1 - b.columns.1, a.columns.2 - b.columns.2) }
  @inlinable public var determinant: Double { dot(columns.0, cross(columns.1, columns.2)) }
  @inlinable public var inverse: simd_double3x3 {
    let (a, b, c) = columns
    let k = 1 / determinant
    return simd_double3x3(rows: [cross(b, c) * k, cross(c, a) * k, cross(a, b) * k])
  }
}
public let matrix_identity_double3x3 = simd_double3x3(1)
public typealias double3x3 = simd_double3x3
public typealias matrix_double3x3 = simd_double3x3
public func simd_inverse(_ m: simd_double3x3) -> simd_double3x3 { m.inverse }
public func simd_transpose(_ m: simd_double3x3) -> simd_double3x3 { m.transpose }
public func simd_determinant(_ m: simd_double3x3) -> Double { m.determinant }
@inlinable public func simd_mul(_ a: simd_double3x3, _ b: simd_double3x3) -> simd_double3x3 { a * b }
@inlinable public func simd_mul(_ a: simd_double3x3, _ b: SIMD3<Double>) -> SIMD3<Double> { a * b }
public struct simd_float4x4: Equatable, Sendable {
  public var columns: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
  @inlinable public init() { columns = (.zero, .zero, .zero, .zero) }
  @inlinable public init(columns: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)) { self.columns = columns }
  @inlinable public init(_ c0: SIMD4<Float>, _ c1: SIMD4<Float>, _ c2: SIMD4<Float>, _ c3: SIMD4<Float>) { columns = (c0, c1, c2, c3) }
  @inlinable public init(_ c: [SIMD4<Float>]) { precondition(c.count == 4); columns = (c[0], c[1], c[2], c[3]) }
  @inlinable public init(rows r: [SIMD4<Float>]) { precondition(r.count == 4); columns = (SIMD4<Float>(r[0].x, r[1].x, r[2].x, r[3].x), SIMD4<Float>(r[0].y, r[1].y, r[2].y, r[3].y), SIMD4<Float>(r[0].z, r[1].z, r[2].z, r[3].z), SIMD4<Float>(r[0].w, r[1].w, r[2].w, r[3].w)) }
  @inlinable public init(diagonal d: SIMD4<Float>) { columns = (SIMD4<Float>(d.x, 0, 0, 0), SIMD4<Float>(0, d.y, 0, 0), SIMD4<Float>(0, 0, d.z, 0), SIMD4<Float>(0, 0, 0, d.w)) }
  @inlinable public init(_ s: Float) { self.init(diagonal: SIMD4<Float>(repeating: s)) }
  @inlinable public subscript(c: Int) -> SIMD4<Float> { get { switch c { case 0: return columns.0; case 1: return columns.1; case 2: return columns.2; default: return columns.3 } } set { switch c { case 0: columns.0 = newValue; case 1: columns.1 = newValue; case 2: columns.2 = newValue; default: columns.3 = newValue } } }
  @inlinable public subscript(c: Int, r: Int) -> Float { get { self[c][r] } set { self[c][r] = newValue } }
  @inlinable public var transpose: simd_float4x4 { simd_float4x4(SIMD4<Float>(columns.0.x, columns.1.x, columns.2.x, columns.3.x), SIMD4<Float>(columns.0.y, columns.1.y, columns.2.y, columns.3.y), SIMD4<Float>(columns.0.z, columns.1.z, columns.2.z, columns.3.z), SIMD4<Float>(columns.0.w, columns.1.w, columns.2.w, columns.3.w)) }
  @inlinable public static func == (a: simd_float4x4, b: simd_float4x4) -> Bool { a.columns.0 == b.columns.0 && a.columns.1 == b.columns.1 && a.columns.2 == b.columns.2 && a.columns.3 == b.columns.3 }
  @inlinable @inline(__always) public static func * (m: simd_float4x4, v: SIMD4<Float>) -> SIMD4<Float> { var r = m.columns.0 * v.x; r += m.columns.1 * v.y; r += m.columns.2 * v.z; r += m.columns.3 * v.w; return r }
  @inlinable public static func * (v: SIMD4<Float>, m: simd_float4x4) -> SIMD4<Float> { SIMD4<Float>(dot(v, m.columns.0), dot(v, m.columns.1), dot(v, m.columns.2), dot(v, m.columns.3)) }
  @inlinable @inline(__always) public static func * (a: simd_float4x4, b: simd_float4x4) -> simd_float4x4 { simd_float4x4(a * b.columns.0, a * b.columns.1, a * b.columns.2, a * b.columns.3) }
  @inlinable public static func *= (a: inout simd_float4x4, b: simd_float4x4) { a = a * b }
  @inlinable public static func += (a: inout simd_float4x4, b: simd_float4x4) { a = a + b }
  @inlinable public static func -= (a: inout simd_float4x4, b: simd_float4x4) { a = a - b }
  @inlinable public static func * (s: Float, m: simd_float4x4) -> simd_float4x4 { simd_float4x4(m.columns.0 * s, m.columns.1 * s, m.columns.2 * s, m.columns.3 * s) }
  @inlinable public static func * (m: simd_float4x4, s: Float) -> simd_float4x4 { s * m }
  @inlinable public static func + (a: simd_float4x4, b: simd_float4x4) -> simd_float4x4 { simd_float4x4(a.columns.0 + b.columns.0, a.columns.1 + b.columns.1, a.columns.2 + b.columns.2, a.columns.3 + b.columns.3) }
  @inlinable public static func - (a: simd_float4x4, b: simd_float4x4) -> simd_float4x4 { simd_float4x4(a.columns.0 - b.columns.0, a.columns.1 - b.columns.1, a.columns.2 - b.columns.2, a.columns.3 - b.columns.3) }
  @usableFromInline var minors: (s: (Float,Float,Float,Float,Float,Float), c: (Float,Float,Float,Float,Float,Float)) {
    let (a, b, c, d) = columns
    return ((a.x*b.y-b.x*a.y, a.x*b.z-b.x*a.z, a.x*b.w-b.x*a.w, a.y*b.z-b.y*a.z, a.y*b.w-b.y*a.w, a.z*b.w-b.z*a.w),
            (c.x*d.y-d.x*c.y, c.x*d.z-d.x*c.z, c.x*d.w-d.x*c.w, c.y*d.z-d.y*c.z, c.y*d.w-d.y*c.w, c.z*d.w-d.z*c.w))
  }
  public var determinant: Float { let (s, c) = minors; let p = s.0*c.5 - s.1*c.4 + s.2*c.3; return p + s.3*c.2 - s.4*c.1 + s.5*c.0 }
  public var inverse: simd_float4x4 {
    let (a, b, c, d) = columns
    let (s, m) = minors
    let p = s.0*m.5 - s.1*m.4 + s.2*m.3
    let k = 1 / (p + s.3*m.2 - s.4*m.1 + s.5*m.0)
    let c0 = SIMD4<Float>(b.y*m.5 - b.z*m.4 + b.w*m.3, -a.y*m.5 + a.z*m.4 - a.w*m.3, d.y*s.5 - d.z*s.4 + d.w*s.3, -c.y*s.5 + c.z*s.4 - c.w*s.3)
    let c1 = SIMD4<Float>(-b.x*m.5 + b.z*m.2 - b.w*m.1, a.x*m.5 - a.z*m.2 + a.w*m.1, -d.x*s.5 + d.z*s.2 - d.w*s.1, c.x*s.5 - c.z*s.2 + c.w*s.1)
    let c2 = SIMD4<Float>(b.x*m.4 - b.y*m.2 + b.w*m.0, -a.x*m.4 + a.y*m.2 - a.w*m.0, d.x*s.4 - d.y*s.2 + d.w*s.0, -c.x*s.4 + c.y*s.2 - c.w*s.0)
    let c3 = SIMD4<Float>(-b.x*m.3 + b.y*m.1 - b.z*m.0, a.x*m.3 - a.y*m.1 + a.z*m.0, -d.x*s.3 + d.y*s.1 - d.z*s.0, c.x*s.3 - c.y*s.1 + c.z*s.0)
    return simd_float4x4(c0 * k, c1 * k, c2 * k, c3 * k)
  }
}
public let matrix_identity_float4x4 = simd_float4x4(1)
public typealias float4x4 = simd_float4x4
public typealias matrix_float4x4 = simd_float4x4
public func simd_inverse(_ m: simd_float4x4) -> simd_float4x4 { m.inverse }
public func simd_transpose(_ m: simd_float4x4) -> simd_float4x4 { m.transpose }
public func simd_determinant(_ m: simd_float4x4) -> Float { m.determinant }
@inlinable public func simd_mul(_ a: simd_float4x4, _ b: simd_float4x4) -> simd_float4x4 { a * b }
@inlinable public func simd_mul(_ a: simd_float4x4, _ b: SIMD4<Float>) -> SIMD4<Float> { a * b }
public struct simd_double4x4: Equatable, Sendable {
  public var columns: (SIMD4<Double>, SIMD4<Double>, SIMD4<Double>, SIMD4<Double>)
  @inlinable public init() { columns = (.zero, .zero, .zero, .zero) }
  @inlinable public init(columns: (SIMD4<Double>, SIMD4<Double>, SIMD4<Double>, SIMD4<Double>)) { self.columns = columns }
  @inlinable public init(_ c0: SIMD4<Double>, _ c1: SIMD4<Double>, _ c2: SIMD4<Double>, _ c3: SIMD4<Double>) { columns = (c0, c1, c2, c3) }
  @inlinable public init(_ c: [SIMD4<Double>]) { precondition(c.count == 4); columns = (c[0], c[1], c[2], c[3]) }
  @inlinable public init(rows r: [SIMD4<Double>]) { precondition(r.count == 4); columns = (SIMD4<Double>(r[0].x, r[1].x, r[2].x, r[3].x), SIMD4<Double>(r[0].y, r[1].y, r[2].y, r[3].y), SIMD4<Double>(r[0].z, r[1].z, r[2].z, r[3].z), SIMD4<Double>(r[0].w, r[1].w, r[2].w, r[3].w)) }
  @inlinable public init(diagonal d: SIMD4<Double>) { columns = (SIMD4<Double>(d.x, 0, 0, 0), SIMD4<Double>(0, d.y, 0, 0), SIMD4<Double>(0, 0, d.z, 0), SIMD4<Double>(0, 0, 0, d.w)) }
  @inlinable public init(_ s: Double) { self.init(diagonal: SIMD4<Double>(repeating: s)) }
  @inlinable public subscript(c: Int) -> SIMD4<Double> { get { switch c { case 0: return columns.0; case 1: return columns.1; case 2: return columns.2; default: return columns.3 } } set { switch c { case 0: columns.0 = newValue; case 1: columns.1 = newValue; case 2: columns.2 = newValue; default: columns.3 = newValue } } }
  @inlinable public subscript(c: Int, r: Int) -> Double { get { self[c][r] } set { self[c][r] = newValue } }
  @inlinable public var transpose: simd_double4x4 { simd_double4x4(SIMD4<Double>(columns.0.x, columns.1.x, columns.2.x, columns.3.x), SIMD4<Double>(columns.0.y, columns.1.y, columns.2.y, columns.3.y), SIMD4<Double>(columns.0.z, columns.1.z, columns.2.z, columns.3.z), SIMD4<Double>(columns.0.w, columns.1.w, columns.2.w, columns.3.w)) }
  @inlinable public static func == (a: simd_double4x4, b: simd_double4x4) -> Bool { a.columns.0 == b.columns.0 && a.columns.1 == b.columns.1 && a.columns.2 == b.columns.2 && a.columns.3 == b.columns.3 }
  @inlinable @inline(__always) public static func * (m: simd_double4x4, v: SIMD4<Double>) -> SIMD4<Double> { var r = m.columns.0 * v.x; r += m.columns.1 * v.y; r += m.columns.2 * v.z; r += m.columns.3 * v.w; return r }
  @inlinable public static func * (v: SIMD4<Double>, m: simd_double4x4) -> SIMD4<Double> { SIMD4<Double>(dot(v, m.columns.0), dot(v, m.columns.1), dot(v, m.columns.2), dot(v, m.columns.3)) }
  @inlinable @inline(__always) public static func * (a: simd_double4x4, b: simd_double4x4) -> simd_double4x4 { simd_double4x4(a * b.columns.0, a * b.columns.1, a * b.columns.2, a * b.columns.3) }
  @inlinable public static func *= (a: inout simd_double4x4, b: simd_double4x4) { a = a * b }
  @inlinable public static func += (a: inout simd_double4x4, b: simd_double4x4) { a = a + b }
  @inlinable public static func -= (a: inout simd_double4x4, b: simd_double4x4) { a = a - b }
  @inlinable public static func * (s: Double, m: simd_double4x4) -> simd_double4x4 { simd_double4x4(m.columns.0 * s, m.columns.1 * s, m.columns.2 * s, m.columns.3 * s) }
  @inlinable public static func * (m: simd_double4x4, s: Double) -> simd_double4x4 { s * m }
  @inlinable public static func + (a: simd_double4x4, b: simd_double4x4) -> simd_double4x4 { simd_double4x4(a.columns.0 + b.columns.0, a.columns.1 + b.columns.1, a.columns.2 + b.columns.2, a.columns.3 + b.columns.3) }
  @inlinable public static func - (a: simd_double4x4, b: simd_double4x4) -> simd_double4x4 { simd_double4x4(a.columns.0 - b.columns.0, a.columns.1 - b.columns.1, a.columns.2 - b.columns.2, a.columns.3 - b.columns.3) }
  @usableFromInline var minors: (s: (Double,Double,Double,Double,Double,Double), c: (Double,Double,Double,Double,Double,Double)) {
    let (a, b, c, d) = columns
    return ((a.x*b.y-b.x*a.y, a.x*b.z-b.x*a.z, a.x*b.w-b.x*a.w, a.y*b.z-b.y*a.z, a.y*b.w-b.y*a.w, a.z*b.w-b.z*a.w),
            (c.x*d.y-d.x*c.y, c.x*d.z-d.x*c.z, c.x*d.w-d.x*c.w, c.y*d.z-d.y*c.z, c.y*d.w-d.y*c.w, c.z*d.w-d.z*c.w))
  }
  public var determinant: Double { let (s, c) = minors; let p = s.0*c.5 - s.1*c.4 + s.2*c.3; return p + s.3*c.2 - s.4*c.1 + s.5*c.0 }
  public var inverse: simd_double4x4 {
    let (a, b, c, d) = columns
    let (s, m) = minors
    let p = s.0*m.5 - s.1*m.4 + s.2*m.3
    let k = 1 / (p + s.3*m.2 - s.4*m.1 + s.5*m.0)
    let c0 = SIMD4<Double>(b.y*m.5 - b.z*m.4 + b.w*m.3, -a.y*m.5 + a.z*m.4 - a.w*m.3, d.y*s.5 - d.z*s.4 + d.w*s.3, -c.y*s.5 + c.z*s.4 - c.w*s.3)
    let c1 = SIMD4<Double>(-b.x*m.5 + b.z*m.2 - b.w*m.1, a.x*m.5 - a.z*m.2 + a.w*m.1, -d.x*s.5 + d.z*s.2 - d.w*s.1, c.x*s.5 - c.z*s.2 + c.w*s.1)
    let c2 = SIMD4<Double>(b.x*m.4 - b.y*m.2 + b.w*m.0, -a.x*m.4 + a.y*m.2 - a.w*m.0, d.x*s.4 - d.y*s.2 + d.w*s.0, -c.x*s.4 + c.y*s.2 - c.w*s.0)
    let c3 = SIMD4<Double>(-b.x*m.3 + b.y*m.1 - b.z*m.0, a.x*m.3 - a.y*m.1 + a.z*m.0, -d.x*s.3 + d.y*s.1 - d.z*s.0, c.x*s.3 - c.y*s.1 + c.z*s.0)
    return simd_double4x4(c0 * k, c1 * k, c2 * k, c3 * k)
  }
}
public let matrix_identity_double4x4 = simd_double4x4(1)
public typealias double4x4 = simd_double4x4
public typealias matrix_double4x4 = simd_double4x4
public func simd_inverse(_ m: simd_double4x4) -> simd_double4x4 { m.inverse }
public func simd_transpose(_ m: simd_double4x4) -> simd_double4x4 { m.transpose }
public func simd_determinant(_ m: simd_double4x4) -> Double { m.determinant }
@inlinable public func simd_mul(_ a: simd_double4x4, _ b: simd_double4x4) -> simd_double4x4 { a * b }
@inlinable public func simd_mul(_ a: simd_double4x4, _ b: SIMD4<Double>) -> SIMD4<Double> { a * b }

public struct simd_quatf: Equatable, Sendable {
  public var vector: SIMD4<Float>
  @inlinable public init() { vector = .zero }
  @inlinable public init(vector: SIMD4<Float>) { self.vector = vector }
  @inlinable public init(ix: Float, iy: Float, iz: Float, r: Float) { vector = SIMD4(ix, iy, iz, r) }
  @inlinable public init(real: Float, imag: SIMD3<Float>) { vector = SIMD4(imag, real) }
  @inlinable public init(angle: Float, axis: SIMD3<Float>) {
    let half: Float = angle * 0.5; vector = SIMD4<Float>(axis * sinf(half), cosf(half))
  }
  // The shortest turn between two unit vectors.
  public init(from: SIMD3<Float>, to: SIMD3<Float>) {
    func half(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> simd_quatf {
      let h = normalize(a + b)
      return simd_quatf(real: dot(a, h), imag: cross(a, h))
    }
    if dot(from, to) >= 0 { self = half(from, to); return }
    let h = from + to
    if length_squared(h) > 1e-10 {   // two smaller turns keep their precision
      let mid = normalize(h)
      self = half(mid, to) * half(from, mid)
      return
    }
    let a = Swift.abs(from.x), b = Swift.abs(from.y), c = Swift.abs(from.z)
    let other = a <= b && a <= c ? SIMD3<Float>(1, 0, 0) : b <= c ? SIMD3<Float>(0, 1, 0) : SIMD3<Float>(0, 0, 1)
    self.init(real: 0, imag: normalize(cross(from, other)))
  }
  public init(_ m: simd_float3x3) {
    let (a, b, c) = m.columns
    let trace = a.x + b.y + c.z
    if trace >= 0 {
      let r = 2 * (1 + trace).squareRoot(), k = 1 / r
      self.init(ix: k * (b.z - c.y), iy: k * (c.x - a.z), iz: k * (a.y - b.x), r: r * 0.25)
    } else if a.x >= b.y && a.x >= c.z {
      let r = 2 * (1 - b.y - c.z + a.x).squareRoot(), k = 1 / r
      self.init(ix: r * 0.25, iy: k * (b.x + a.y), iz: k * (c.x + a.z), r: k * (b.z - c.y))
    } else if b.y >= c.z {
      let r = 2 * (1 - a.x - c.z + b.y).squareRoot(), k = 1 / r
      self.init(ix: k * (b.x + a.y), iy: r * 0.25, iz: k * (c.y + b.z), r: k * (c.x - a.z))
    } else {
      let r = 2 * (1 - a.x - b.y + c.z).squareRoot(), k = 1 / r
      self.init(ix: k * (c.x + a.z), iy: k * (c.y + b.z), iz: r * 0.25, r: k * (a.y - b.x))
    }
  }
  public init(_ m: simd_float4x4) {
    let c = m.columns
    self.init(simd_float3x3(SIMD3(c.0.x, c.0.y, c.0.z), SIMD3(c.1.x, c.1.y, c.1.z), SIMD3(c.2.x, c.2.y, c.2.z)))
  }
  @inlinable public var real: Float { get { vector.w } set { vector.w = newValue } }
  @inlinable public var imag: SIMD3<Float> {
    get { SIMD3(vector.x, vector.y, vector.z) } set { vector = SIMD4(newValue, vector.w) }
  }
  @inlinable public var length: Float { dot(vector, vector).squareRoot() }
  @inlinable public var angle: Float { let s: Float = simd_length(imag); return 2 * atan2f(s, vector.w) }
  @inlinable public var axis: SIMD3<Float> { simd_normalize(imag) }
  @inlinable public var conjugate: simd_quatf { simd_quatf(vector: vector * SIMD4(-1, -1, -1, 1)) }
  @inlinable public var inverse: simd_quatf { simd_quatf(vector: conjugate.vector * (1 / dot(vector, vector))) }
  @inlinable public var normalized: simd_quatf {
    let n = dot(vector, vector)
    return n == 0 ? simd_quatf(vector: SIMD4(0, 0, 0, 1)) : simd_quatf(vector: vector * (1 / n.squareRoot()))
  }
  @inlinable public func act(_ v: SIMD3<Float>) -> SIMD3<Float> {
    let u = imag, t = 2 * cross(u, v)
    return v + vector.w * t + cross(u, t)
  }
  @inlinable public static func * (p: simd_quatf, q: simd_quatf) -> simd_quatf {
    let a = p.imag, b = q.imag
    return simd_quatf(real: p.real * q.real - dot(a, b), imag: p.real * b + q.real * a + cross(a, b))
  }
  @inlinable public static func *= (p: inout simd_quatf, q: simd_quatf) { p = p * q }
  @inlinable public static func * (q: simd_quatf, s: Float) -> simd_quatf { simd_quatf(vector: q.vector * s) }
  @inlinable public static func * (s: Float, q: simd_quatf) -> simd_quatf { simd_quatf(vector: q.vector * s) }
  @inlinable public static func + (a: simd_quatf, b: simd_quatf) -> simd_quatf { simd_quatf(vector: a.vector + b.vector) }
  @inlinable public static func - (a: simd_quatf, b: simd_quatf) -> simd_quatf { simd_quatf(vector: a.vector - b.vector) }
  @inlinable public static prefix func - (a: simd_quatf) -> simd_quatf { simd_quatf(vector: -a.vector) }
}
public func simd_normalize(_ q: simd_quatf) -> simd_quatf { q.normalized }
public func simd_inverse(_ q: simd_quatf) -> simd_quatf { q.inverse }
public func simd_conjugate(_ q: simd_quatf) -> simd_quatf { q.conjugate }
public func simd_dot(_ a: simd_quatf, _ b: simd_quatf) -> Float { dot(a.vector, b.vector) }
public func dot(_ a: simd_quatf, _ b: simd_quatf) -> Float { dot(a.vector, b.vector) }
public func simd_length(_ q: simd_quatf) -> Float { q.length }
public func simd_act(_ q: simd_quatf, _ v: SIMD3<Float>) -> SIMD3<Float> { q.act(v) }
public func simd_mul(_ a: simd_quatf, _ b: simd_quatf) -> simd_quatf { a * b }
private func slerpLong(_ a: simd_quatf, _ b: simd_quatf, _ t: Float) -> simd_quatf {
  let far: Float = length(a.vector - b.vector), near: Float = length(a.vector + b.vector); let angle: Float = 2 * atan2f(far, near)
  func sinc(_ x: Float) -> Float { x == 0 ? 1 : sinf(x) / x }
  let s = 1 - t, r = 1 / sinc(angle)
  return simd_quatf(vector: a.vector * (sinc(s * angle) * r * s) + b.vector * (sinc(t * angle) * r * t)).normalized
}
/// The short way round, as in the original.
public func simd_slerp(_ a: simd_quatf, _ b: simd_quatf, _ t: Float) -> simd_quatf {
  dot(a.vector, b.vector) >= 0 ? slerpLong(a, b, t) : slerpLong(a, -b, t)
}
extension simd_float3x3 {
  public init(_ q: simd_quatf) {
    let v = q.vector
    self.init(
      SIMD3(1 - 2 * (v.y*v.y + v.z*v.z), 2 * (v.x*v.y + v.z*v.w), 2 * (v.x*v.z - v.y*v.w)),
      SIMD3(2 * (v.x*v.y - v.z*v.w), 1 - 2 * (v.z*v.z + v.x*v.x), 2 * (v.y*v.z + v.x*v.w)),
      SIMD3(2 * (v.z*v.x + v.y*v.w), 2 * (v.y*v.z - v.x*v.w), 1 - 2 * (v.y*v.y + v.x*v.x)))
  }
}
extension simd_float4x4 {
  public init(_ q: simd_quatf) {
    let m = simd_float3x3(q)
    self.init(SIMD4(m.columns.0, 0), SIMD4(m.columns.1, 0), SIMD4(m.columns.2, 0), SIMD4(0, 0, 0, 1))
  }
}
