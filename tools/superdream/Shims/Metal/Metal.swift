// The part of Metal's interface that superdream uses. Calls are recorded by the classes that
// implement these protocols; the OpenGL ES side lives in the app.
@_exported import Foundation
#if canImport(Android)
@_exported import Android
#endif
public struct MTLSize { public var width, height, depth: Int
  public init(width: Int, height: Int, depth: Int) { self.width = width; self.height = height; self.depth = depth } }
public func MTLSizeMake(_ w: Int, _ h: Int, _ d: Int) -> MTLSize { MTLSize(width: w, height: h, depth: d) }
public struct MTLOrigin { public var x, y, z: Int
  public init(x: Int = 0, y: Int = 0, z: Int = 0) { self.x = x; self.y = y; self.z = z } }
public struct MTLRegion { public var origin: MTLOrigin, size: MTLSize
  public init(origin: MTLOrigin, size: MTLSize) { self.origin = origin; self.size = size } }
public func MTLRegionMake2D(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> MTLRegion { MTLRegion(origin: MTLOrigin(x: x, y: y, z: 0), size: MTLSizeMake(w, h, 1)) }
public func MTLRegionMake3D(_ x: Int, _ y: Int, _ z: Int, _ w: Int, _ h: Int, _ d: Int) -> MTLRegion { MTLRegion(origin: MTLOrigin(x: x, y: y, z: z), size: MTLSizeMake(w, h, d)) }
public struct MTLClearColor { public var red, green, blue, alpha: Double
  public init(red: Double, green: Double, blue: Double, alpha: Double) { self.red = red; self.green = green; self.blue = blue; self.alpha = alpha } }
public func MTLClearColorMake(_ r: Double, _ g: Double, _ b: Double, _ a: Double) -> MTLClearColor { MTLClearColor(red: r, green: g, blue: b, alpha: a) }
public struct MTLScissorRect { public var x, y, width, height: Int
  public init(x: Int, y: Int, width: Int, height: Int) { self.x = x; self.y = y; self.width = width; self.height = height } }
public struct MTLViewport { public var originX, originY, width, height, znear, zfar: Double
  public init(originX: Double, originY: Double, width: Double, height: Double, znear: Double, zfar: Double) { self.originX = originX; self.originY = originY; self.width = width; self.height = height; self.znear = znear; self.zfar = zfar } }
public enum MTLPixelFormat: Sendable { case invalid, r8Unorm, r16Float, r32Float, rg8Unorm, rg16Float, rgba8Unorm, rgba8Unorm_srgb, bgra8Unorm, bgra8Unorm_srgb, rgba16Float, rg11b10Float, rgb9e5Float, depth32Float, depth16Unorm, depth32Float_stencil8, astc_4x4_srgb, astc_6x6_srgb, astc_4x4_ldr, astc_6x6_ldr, bgr10a2Unorm, bgra10_xr, bgra10_xr_srgb }
public enum MTLPrimitiveType: Sendable { case point, line, lineStrip, triangle, triangleStrip }
public enum MTLIndexType: Sendable { case uint16, uint32 }
public enum MTLCullMode: Sendable { case none, front, back }
public enum MTLWinding: Sendable { case clockwise, counterClockwise }
public enum MTLCompareFunction: Sendable { case never, less, equal, lessEqual, greater, notEqual, greaterEqual, always }
public enum MTLBlendFactor: Sendable { case zero, one, sourceColor, oneMinusSourceColor, sourceAlpha, oneMinusSourceAlpha, destinationColor, oneMinusDestinationColor, destinationAlpha, oneMinusDestinationAlpha, sourceAlphaSaturated, source1Color, oneMinusSource1Color, source1Alpha, oneMinusSource1Alpha }
public enum MTLBlendOperation: Sendable { case add, subtract, reverseSubtract, min, max }
public enum MTLLoadAction: Sendable { case dontCare, load, clear }
public enum MTLStoreAction: Sendable { case dontCare, store, multisampleResolve, storeAndMultisampleResolve }
public enum MTLStorageMode: Sendable { case shared, `private`, memoryless }
public enum MTLTextureType: Sendable { case type2D, type2DArray, type2DMultisample, type3D, typeCube }
public enum MTLFunctionType: Sendable { case vertex, fragment, kernel }
public enum MTLDataType: Sendable { case bool, float, int, uint, float2, float3, float4 }
public struct MTLTextureUsage: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }
  public static let shaderRead = Self(rawValue: 1), shaderWrite = Self(rawValue: 2), renderTarget = Self(rawValue: 4) }
public struct MTLResourceOptions: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }
  public static let storageModeShared = Self([]), storageModePrivate = Self(rawValue: 32), cpuCacheModeWriteCombined = Self(rawValue: 1), storageModeMemoryless = Self(rawValue: 48) }
public struct MTLColorWriteMask: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }
  public static let red = Self(rawValue: 8), green = Self(rawValue: 4), blue = Self(rawValue: 2), alpha = Self(rawValue: 1), all = Self(rawValue: 15) }
public struct MTLRenderStages: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }
  public static let vertex = Self(rawValue: 1), fragment = Self(rawValue: 2) }

public protocol MTLFunction: AnyObject { var name: String { get } }
public protocol MTLLibrary: AnyObject {
  var functionNames: [String] { get }
  func makeFunction(name: String) -> MTLFunction?
  func makeFunction(name: String, constantValues: MTLFunctionConstantValues) throws -> MTLFunction
}
public final class MTLFunctionConstantValues { public private(set) var values = [Int: [UInt8]](); public init() {}
  public func setConstantValue(_ v: UnsafeRawPointer, type: MTLDataType, index: Int) {
    let n: Int = switch type { case .bool: 1; case .float, .int, .uint: 4; case .float2: 8; case .float3, .float4: 16 }
    values[index] = Array(UnsafeRawBufferPointer(start: v, count: n)) } }
public protocol MTLResource: AnyObject { var label: String? { get set }; var device: MTLDevice { get } }
public protocol MTLBuffer: MTLResource { var length: Int { get }; func contents() -> UnsafeMutableRawPointer }
public protocol MTLTexture: MTLResource {
  var width: Int { get }; var height: Int { get }; var depth: Int { get }; var arrayLength: Int { get }; var mipmapLevelCount: Int { get }; var sampleCount: Int { get }
  var pixelFormat: MTLPixelFormat { get }; var textureType: MTLTextureType { get }
  func replace(region: MTLRegion, mipmapLevel: Int, withBytes: UnsafeRawPointer, bytesPerRow: Int)
  func replace(region: MTLRegion, mipmapLevel: Int, slice: Int, withBytes: UnsafeRawPointer, bytesPerRow: Int, bytesPerImage: Int)
}
public protocol MTLRenderPipelineState: AnyObject {}
public protocol MTLComputePipelineState: AnyObject { var threadExecutionWidth: Int { get }; var maxTotalThreadsPerThreadgroup: Int { get } }
public protocol MTLDepthStencilState: AnyObject {}
public final class MTLDepthStencilDescriptor { public var depthCompareFunction = MTLCompareFunction.always, isDepthWriteEnabled = false; public init() {} }
public final class MTLRenderPipelineColorAttachmentDescriptor {
  public var pixelFormat = MTLPixelFormat.invalid, isBlendingEnabled = false, writeMask = MTLColorWriteMask.all
  public var sourceRGBBlendFactor = MTLBlendFactor.one, destinationRGBBlendFactor = MTLBlendFactor.zero, rgbBlendOperation = MTLBlendOperation.add
  public var sourceAlphaBlendFactor = MTLBlendFactor.one, destinationAlphaBlendFactor = MTLBlendFactor.zero, alphaBlendOperation = MTLBlendOperation.add
  public init() {} }
public final class MTLRenderPipelineColorAttachmentDescriptorArray { var items = [Int: MTLRenderPipelineColorAttachmentDescriptor]()
  public subscript(i: Int) -> MTLRenderPipelineColorAttachmentDescriptor! { get { if items[i] == nil { items[i] = .init() }; return items[i] } set { items[i] = newValue } } }
public final class MTLRenderPipelineDescriptor {
  public var label: String?, vertexFunction: MTLFunction?, fragmentFunction: MTLFunction?
  public let colorAttachments = MTLRenderPipelineColorAttachmentDescriptorArray()
  public var depthAttachmentPixelFormat = MTLPixelFormat.invalid, rasterSampleCount = 1, isAlphaToCoverageEnabled = false
  public init() {} }
public final class MTLTextureDescriptor {
  public var textureType = MTLTextureType.type2D, pixelFormat = MTLPixelFormat.rgba8Unorm, width = 1, height = 1, depth = 1
  public var mipmapLevelCount = 1, sampleCount = 1, arrayLength = 1, usage = MTLTextureUsage.shaderRead, storageMode = MTLStorageMode.shared
  public init() {}
  public static func texture2DDescriptor(pixelFormat: MTLPixelFormat, width: Int, height: Int, mipmapped: Bool) -> MTLTextureDescriptor {
    let d = MTLTextureDescriptor(); d.pixelFormat = pixelFormat; d.width = width; d.height = height
    if mipmapped { d.mipmapLevelCount = Int.bitWidth - max(width, height).leadingZeroBitCount }
    return d } }
public class MTLRenderPassAttachmentDescriptor { public var texture: MTLTexture?, resolveTexture: MTLTexture?, slice = 0, level = 0, loadAction = MTLLoadAction.dontCare, storeAction = MTLStoreAction.store; public init() {} }
public final class MTLRenderPassColorAttachmentDescriptor: MTLRenderPassAttachmentDescriptor { public var clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1) }
public final class MTLRenderPassDepthAttachmentDescriptor: MTLRenderPassAttachmentDescriptor { public var clearDepth = 1.0 }
public final class MTLRenderPassColorAttachmentDescriptorArray { var items = [Int: MTLRenderPassColorAttachmentDescriptor]()
  public subscript(i: Int) -> MTLRenderPassColorAttachmentDescriptor! { get { if items[i] == nil { items[i] = .init() }; return items[i] } set { items[i] = newValue } } }
public final class MTLRenderPassDescriptor { public let colorAttachments = MTLRenderPassColorAttachmentDescriptorArray(); public var depthAttachment: MTLRenderPassDepthAttachmentDescriptor! = .init(); public init() {} }
public protocol MTLCommandEncoder: AnyObject { var label: String? { get set }; var device: MTLDevice { get }; func endEncoding() }
public protocol MTLRenderCommandEncoder: MTLCommandEncoder {
  func setRenderPipelineState(_ s: MTLRenderPipelineState); func setDepthStencilState(_ s: MTLDepthStencilState?)
  func setCullMode(_ m: MTLCullMode); func setFrontFacing(_ w: MTLWinding); func setViewport(_ v: MTLViewport); func setScissorRect(_ r: MTLScissorRect)
  func setDepthBias(_ b: Float, slopeScale: Float, clamp: Float)
  func setVertexBuffer(_ b: MTLBuffer?, offset: Int, index: Int); func setVertexBufferOffset(_ o: Int, index: Int); func setVertexBytes(_ p: UnsafeRawPointer, length: Int, index: Int); func setVertexTexture(_ t: MTLTexture?, index: Int)
  func setFragmentBuffer(_ b: MTLBuffer?, offset: Int, index: Int); func setFragmentBytes(_ p: UnsafeRawPointer, length: Int, index: Int); func setFragmentTexture(_ t: MTLTexture?, index: Int)
  func drawPrimitives(type: MTLPrimitiveType, vertexStart: Int, vertexCount: Int); func drawPrimitives(type: MTLPrimitiveType, vertexStart: Int, vertexCount: Int, instanceCount: Int)
  func drawPrimitives(type: MTLPrimitiveType, vertexStart: Int, vertexCount: Int, instanceCount: Int, baseInstance: Int)
  func drawIndexedPrimitives(type: MTLPrimitiveType, indexCount: Int, indexType: MTLIndexType, indexBuffer: MTLBuffer, indexBufferOffset: Int)
  func drawIndexedPrimitives(type: MTLPrimitiveType, indexCount: Int, indexType: MTLIndexType, indexBuffer: MTLBuffer, indexBufferOffset: Int, instanceCount: Int)
}
public protocol MTLComputeCommandEncoder: MTLCommandEncoder {
  func setComputePipelineState(_ s: MTLComputePipelineState); func setTexture(_ t: MTLTexture?, index: Int); func setBuffer(_ b: MTLBuffer?, offset: Int, index: Int); func setBytes(_ p: UnsafeRawPointer, length: Int, index: Int)
  func dispatchThreads(_ n: MTLSize, threadsPerThreadgroup: MTLSize); func dispatchThreadgroups(_ n: MTLSize, threadsPerThreadgroup: MTLSize) }
public protocol MTLBlitCommandEncoder: MTLCommandEncoder { func generateMipmaps(for t: MTLTexture); func copy(from: MTLTexture, to: MTLTexture)
  func copy(from: MTLTexture, sourceSlice: Int, sourceLevel: Int, sourceOrigin: MTLOrigin, sourceSize: MTLSize, to: MTLTexture, destinationSlice: Int, destinationLevel: Int, destinationOrigin: MTLOrigin) }
public protocol MTLCommandBuffer: AnyObject {
  var device: MTLDevice { get }
  var label: String? { get set }; var error: Error? { get }
  func makeRenderCommandEncoder(descriptor: MTLRenderPassDescriptor) -> MTLRenderCommandEncoder?; func makeComputeCommandEncoder() -> MTLComputeCommandEncoder?; func makeBlitCommandEncoder() -> MTLBlitCommandEncoder?
  func addCompletedHandler(_ f: @escaping @Sendable (MTLCommandBuffer) -> Void); func commit(); func waitUntilCompleted() }
public protocol MTLCommandQueue: AnyObject { func makeCommandBuffer() -> MTLCommandBuffer? }
public protocol MTLDevice: AnyObject {
  var name: String { get }
  func makeCommandQueue() -> MTLCommandQueue?; func makeDefaultLibrary() -> MTLLibrary?
  func makeBuffer(length: Int, options: MTLResourceOptions) -> MTLBuffer?; func makeBuffer(bytes: UnsafeRawPointer, length: Int, options: MTLResourceOptions) -> MTLBuffer?
  func makeBuffer(bytesNoCopy: UnsafeMutableRawPointer, length: Int, options: MTLResourceOptions, deallocator: ((UnsafeMutableRawPointer, Int) -> Void)?) -> MTLBuffer?
  func makeTexture(descriptor: MTLTextureDescriptor) -> MTLTexture?; func makeDepthStencilState(descriptor: MTLDepthStencilDescriptor) -> MTLDepthStencilState?
  func makeRenderPipelineState(descriptor: MTLRenderPipelineDescriptor) throws -> MTLRenderPipelineState; func makeComputePipelineState(function: MTLFunction) throws -> MTLComputePipelineState
  func supportsTextureSampleCount(_ n: Int) -> Bool }
extension MTLDevice {
  public func makeBuffer(length: Int) -> MTLBuffer? { makeBuffer(length: length, options: []) }
  public func makeBuffer(bytes: UnsafeRawPointer, length: Int) -> MTLBuffer? { makeBuffer(bytes: bytes, length: length, options: []) } }

/// Set by the app once its OpenGL side is up.
nonisolated(unsafe) public var systemDevice: MTLDevice?
public func MTLCreateSystemDefaultDevice() -> MTLDevice? { systemDevice }
