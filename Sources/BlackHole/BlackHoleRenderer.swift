import AppKit
import MetalKit

final class BlackHoleRenderer: NSObject, MTKViewDelegate {
    private struct Uniforms {
        var lens: SIMD4<Float>
        var cursorRect: SIMD4<Float>
        var diskControls: SIMD4<Float>
    }

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let textureLoader: MTKTextureLoader
    private let captureSource: ScreenCaptureSource
    private let fallbackTexture: MTLTexture
    private let cursorTexture: MTLTexture
    private weak var view: MTKView?
    private let startedAt = CFAbsoluteTimeGetCurrent()

    var lensStrength: Float = 0.82
    var eventRadius: Float = 0.128
    var diskBrightness: Float = 1.0
    var diskThickness: Float = 1.0
    var diskStyle: Float = 1.0
    var diskInclination: Float = 82.0

    init?(view: MTKView) {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else { return nil }

        self.device = device
        self.commandQueue = queue
        self.textureLoader = MTKTextureLoader(device: device)
        self.captureSource = ScreenCaptureSource(textureLoader: textureLoader)
        self.view = view

        let fallbackDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm,
            width: 1,
            height: 1,
            mipmapped: false
        )
        fallbackDescriptor.usage = .shaderRead
        guard let fallbackTexture = device.makeTexture(descriptor: fallbackDescriptor) else { return nil }
        var transparentPixel: [UInt8] = [0, 0, 0, 0]
        fallbackTexture.replace(
            region: MTLRegionMake2D(0, 0, 1, 1),
            mipmapLevel: 0,
            withBytes: &transparentPixel,
            bytesPerRow: 4
        )
        self.fallbackTexture = fallbackTexture

        let cursorImage = NSCursor.arrow.image
        var cursorImageRect = CGRect(origin: .zero, size: cursorImage.size)
        if let cursorCGImage = cursorImage.cgImage(
            forProposedRect: &cursorImageRect,
            context: nil,
            hints: nil
        ), let loadedCursor = try? textureLoader.newTexture(cgImage: cursorCGImage, options: [
            .SRGB: false,
            .origin: MTKTextureLoader.Origin.topLeft,
            .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue)
        ]) {
            self.cursorTexture = loadedCursor
        } else {
            self.cursorTexture = fallbackTexture
        }

        do {
            let library = try device.makeLibrary(source: GeodesicBlackHoleShaders.source, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "fullscreenVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "blackHoleFragment")
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            descriptor.colorAttachments[0].isBlendingEnabled = true
            descriptor.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
            descriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            descriptor.colorAttachments[0].sourceAlphaBlendFactor = .one
            descriptor.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            self.pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            NSLog("BlackHole Metal pipeline error: \(error)")
            return nil
        }

        super.init()
        view.device = device
        view.delegate = self
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColorMake(0, 0, 0, 0)
        view.isPaused = false
        view.enableSetNeedsDisplay = false
        view.preferredFramesPerSecond = 60
        view.framebufferOnly = true
        view.layer?.isOpaque = false
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let renderPass = view.currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) else { return }

        let capturedTexture = captureSource.texture(for: view)
        let backgroundTexture = capturedTexture ?? fallbackTexture

        let captureAvailable = capturedTexture == nil ? Float(0) : Float(1)
        var uniforms = Uniforms(
            lens: SIMD4<Float>(
                Float(CFAbsoluteTimeGetCurrent() - startedAt),
                lensStrength,
                eventRadius,
                captureAvailable
            ),
            cursorRect: cursorRect(),
            diskControls: SIMD4<Float>(diskBrightness, diskThickness, diskStyle, diskInclination)
        )

        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(backgroundTexture, index: 0)
        encoder.setFragmentTexture(cursorTexture, index: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        encoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    private func cursorRect() -> SIMD4<Float> {
        guard let window = view?.window else {
            return SIMD4<Float>(-2, -2, 0, 0)
        }

        let frame = window.frame
        let cursor = NSCursor.arrow
        let mouse = NSEvent.mouseLocation
        let cursorSize = cursor.image.size
        let nearbyFrame = frame.insetBy(dx: -cursorSize.width, dy: -cursorSize.height)
        guard nearbyFrame.contains(mouse), frame.width > 0, frame.height > 0 else {
            return SIMD4<Float>(-2, -2, 0, 0)
        }

        let originX = (mouse.x - frame.minX - cursor.hotSpot.x) / frame.width
        let originY = (frame.maxY - mouse.y - cursor.hotSpot.y) / frame.height
        return SIMD4<Float>(
            Float(originX),
            Float(originY),
            Float(cursorSize.width / frame.width),
            Float(cursorSize.height / frame.height)
        )
    }

}
