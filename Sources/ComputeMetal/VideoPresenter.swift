// SPDX-License-Identifier: MIT

import CoreVideo
import Foundation
import Metal
import simd

/// Matches `pw_prism_backdrop_uniforms_t` (64 bytes, 16B aligned).
public struct PrismBackdropUniforms: Sendable, Equatable {
    public var obsidianBase: SIMD4<Float>
    public var cyanStop: SIMD4<Float>
    public var magentaStop: SIMD4<Float>
    public var timeSeconds: Float
    public var dispersionIntensity: Float
    public var grainAmplitude: Float
    public var reserved: Float

    public init(
        obsidianBase: SIMD4<Float> = SIMD4<Float>(0.04, 0.045, 0.06, 1.0),
        cyanStop: SIMD4<Float> = SIMD4<Float>(0.0, 0.96, 1.0, 1.0),
        magentaStop: SIMD4<Float> = SIMD4<Float>(1.0, 0.12, 0.54, 1.0),
        timeSeconds: Float = 0.0,
        dispersionIntensity: Float = 0.32,
        grainAmplitude: Float = 0.015
    ) {
        self.obsidianBase = obsidianBase
        self.cyanStop = cyanStop
        self.magentaStop = magentaStop
        self.timeSeconds = timeSeconds
        self.dispersionIntensity = dispersionIntensity
        self.grainAmplitude = grainAmplitude
        self.reserved = 0
    }
}

/// Matches `pw_media_video_uniforms_t` (48 bytes, 16B aligned).
public struct MediaVideoUniforms: Sendable, Equatable {
    public var gradeBCGS: SIMD4<Float>
    public var sourcePx: SIMD2<Float>
    public var viewportPx: SIMD2<Float>
    public var detailGain: Float
    public var lutIntensity: Float
    public var flags: UInt32
    public var reserved: UInt32

    public init(
        brightness: Float = 0.0,
        contrast: Float = 1.0,
        gamma: Float = 1.0,
        saturation: Float = 1.0,
        sourcePx: SIMD2<Float> = SIMD2<Float>(1920, 1080),
        viewportPx: SIMD2<Float> = SIMD2<Float>(1920, 1080),
        detailGain: Float = 0.65,
        lutIntensity: Float = 0.0,
        flags: UInt32 = 0
    ) {
        self.gradeBCGS = SIMD4<Float>(brightness, contrast, gamma, saturation)
        self.sourcePx = sourcePx
        self.viewportPx = viewportPx
        self.detailGain = detailGain
        self.lutIntensity = lutIntensity
        self.flags = flags
        self.reserved = 0
    }
}

/// Matches `pw_devtools_overlay_uniforms_t` (112 bytes, 16B aligned).
public struct DevToolsOverlayUniforms: Sendable, Equatable {
    public var contentRect: SIMD4<Float>
    public var paddingRect: SIMD4<Float>
    public var borderRect: SIMD4<Float>
    public var marginRect: SIMD4<Float>
    public var containerRect: SIMD4<Float>
    public var viewportSizePx: SIMD2<Float>
    public var gridGapPx: SIMD2<Float>
    public var gridCols: UInt32
    public var gridRows: UInt32
    public var flags: UInt32
    public var backingScale: Float

    public init(
        contentRect: SIMD4<Float> = .zero,
        paddingRect: SIMD4<Float> = .zero,
        borderRect: SIMD4<Float> = .zero,
        marginRect: SIMD4<Float> = .zero,
        containerRect: SIMD4<Float> = .zero,
        viewportSizePx: SIMD2<Float> = SIMD2<Float>(1280, 800),
        gridGapPx: SIMD2<Float> = .zero,
        gridCols: UInt32 = 0,
        gridRows: UInt32 = 0,
        flags: UInt32 = 0,
        backingScale: Float = 2.0
    ) {
        self.contentRect = contentRect
        self.paddingRect = paddingRect
        self.borderRect = borderRect
        self.marginRect = marginRect
        self.containerRect = containerRect
        self.viewportSizePx = viewportSizePx
        self.gridGapPx = gridGapPx
        self.gridCols = gridCols
        self.gridRows = gridRows
        self.flags = flags
        self.backingScale = backingScale
    }
}

public enum MetalPipelineError: Error, Sendable {
    case deviceUnavailable
    case missingResource(String)
    case missingFunction(String)
}

/// Zero-copy Apple Silicon `CVPixelBuffer` → `MTLTexture` presenter and unified-memory shader pipeline.
public final class VideoPresenter: @unchecked Sendable {
    public let device: MTLDevice?
    public let commandQueue: MTLCommandQueue?
    public let backdropBuffer: MTLBuffer?
    public let mediaBuffer: MTLBuffer?
    public let overlayBuffer: MTLBuffer?

    private var textureCache: CVMetalTextureCache?
    private let lock = NSLock()
    private var cachedLibrary: MTLLibrary?

    public init(device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        precondition(MemoryLayout<PrismBackdropUniforms>.stride == 64)
        precondition(MemoryLayout<MediaVideoUniforms>.stride == 48)
        precondition(MemoryLayout<DevToolsOverlayUniforms>.stride == 112)
        precondition(MemoryLayout<DevToolsOverlayUniforms>.alignment == 16)

        self.device = device
        self.commandQueue = device?.makeCommandQueue()
        if let device {
            var b = PrismBackdropUniforms()
            self.backdropBuffer = device.makeBuffer(bytes: &b, length: MemoryLayout<PrismBackdropUniforms>.stride, options: [.storageModeShared])
            var m = MediaVideoUniforms()
            self.mediaBuffer = device.makeBuffer(bytes: &m, length: MemoryLayout<MediaVideoUniforms>.stride, options: [.storageModeShared])
            var o = DevToolsOverlayUniforms()
            self.overlayBuffer = device.makeBuffer(bytes: &o, length: MemoryLayout<DevToolsOverlayUniforms>.stride, options: [.storageModeShared])
            var cache: CVMetalTextureCache?
            CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &cache)
            self.textureCache = cache
        } else {
            self.backdropBuffer = nil
            self.mediaBuffer = nil
            self.overlayBuffer = nil
        }
    }

    public func updateOverlay(_ uniforms: DevToolsOverlayUniforms) {
        overlayBuffer?.contents().storeBytes(of: uniforms, as: DevToolsOverlayUniforms.self)
    }

    public func readOverlay() -> DevToolsOverlayUniforms? {
        overlayBuffer?.contents().load(as: DevToolsOverlayUniforms.self)
    }

    /// Wraps a VideoToolbox `CVPixelBuffer` into a zero-copy `MTLTexture`.
    public func makeZeroCopyTexture(from pixelBuffer: CVPixelBuffer) -> MTLTexture? {
        guard let cache = textureCache else { return nil }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        var cvTex: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, cache, pixelBuffer, nil, .bgra8Unorm, width, height, 0, &cvTex
        )
        guard status == kCVReturnSuccess, let cvTex else { return nil }
        return CVMetalTextureGetTexture(cvTex)
    }

    public func compileLibrary() throws -> MTLLibrary {
        lock.lock()
        if let cached = cachedLibrary {
            lock.unlock()
            return cached
        }
        lock.unlock()

        guard let device else { throw MetalPipelineError.deviceUnavailable }
        guard let kURL = Bundle.module.url(forResource: "kernels", withExtension: "metal") else {
            throw MetalPipelineError.missingResource("kernels.metal")
        }
        guard let sURL = Bundle.module.url(forResource: "shader_types", withExtension: "h", subdirectory: "include"),
              let oURL = Bundle.module.url(forResource: "overlay_types", withExtension: "h", subdirectory: "include") else {
            throw MetalPipelineError.missingResource("include/*.h")
        }
        let sSrc = try String(contentsOf: sURL, encoding: .utf8)
        let oSrc = try String(contentsOf: oURL, encoding: .utf8).replacingOccurrences(of: "#include \"shader_types.h\"", with: "")
        let kSrc = try String(contentsOf: kURL, encoding: .utf8)
            .replacingOccurrences(of: "#include \"shader_types.h\"", with: sSrc)
            .replacingOccurrences(of: "#include \"overlay_types.h\"", with: oSrc)

        let lib = try device.makeLibrary(source: kSrc, options: MTLCompileOptions())
        lock.lock()
        if cachedLibrary == nil { cachedLibrary = lib }
        let out = cachedLibrary ?? lib
        lock.unlock()
        return out
    }

    public func makeDevToolsOverlayPipeline(pixelFormat: MTLPixelFormat = .bgra8Unorm) throws -> MTLRenderPipelineState {
        guard let device else { throw MetalPipelineError.deviceUnavailable }
        let lib = try compileLibrary()
        guard let vs = lib.makeFunction(name: "pw_fullscreen_vertex"),
              let fs = lib.makeFunction(name: "pw_devtools_overlay_fragment") else {
            throw MetalPipelineError.missingFunction("pw_devtools_overlay_fragment")
        }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vs
        desc.fragmentFunction = fs
        desc.colorAttachments[0].pixelFormat = pixelFormat
        desc.colorAttachments[0].isBlendingEnabled = true
        desc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
        desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        return try device.makeRenderPipelineState(descriptor: desc)
    }

    public func makeMediaComputePipeline() throws -> MTLComputePipelineState {
        guard let device else { throw MetalPipelineError.deviceUnavailable }
        let lib = try compileLibrary()
        guard let fn = lib.makeFunction(name: "pw_media_video_compute_kernel") else {
            throw MetalPipelineError.missingFunction("pw_media_video_compute_kernel")
        }
        return try device.makeComputePipelineState(function: fn)
    }
}
