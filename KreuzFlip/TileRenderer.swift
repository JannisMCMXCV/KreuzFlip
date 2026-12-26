import Metal
import QuartzCore
import UIKit

/// One tile as the shader expects it (see TileShader.metal).
struct TileInstance: Equatable {
    var a: SIMD4<Float>     // center x, center y, size (points), angle
    var b: SIMD4<Float>     // axis, color, flash, theme
    var c: SIMD4<Float>     // tilt x, tilt y
}

/// Draws all tiles with Metal into a transparent layer.
final class TileRenderer {
    let layer = CAMetalLayer()
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState

    init() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary() else { fatalError("Metal not available") }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "tileVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "tileFragment")
        let color = descriptor.colorAttachments[0]!
        color.pixelFormat = .bgra8Unorm
        color.isBlendingEnabled = true      // premultiplied alpha
        color.sourceRGBBlendFactor = .one
        color.sourceAlphaBlendFactor = .one
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        self.queue = queue
        do {
            pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            fatalError("Shader: \(error)")
        }
        layer.device = device
        layer.pixelFormat = .bgra8Unorm
        layer.isOpaque = false
        layer.framebufferOnly = true
    }

    /// Returns false if drawing wasn't possible right now.
    func draw(_ tiles: [TileInstance], size: CGSize, scale: CGFloat) -> Bool {
        guard !tiles.isEmpty, size.width > 0, size.height > 0 else { return false }
        let pixels = CGSize(width: size.width * scale, height: size.height * scale)
        if layer.drawableSize != pixels { layer.drawableSize = pixels }
        guard let drawable = layer.nextDrawable(),
              let buffer = queue.makeCommandBuffer() else { return false }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return false }
        var screen = SIMD4<Float>(Float(size.width), Float(size.height), Float(scale), 0)
        encoder.setRenderPipelineState(pipeline)
        // setVertexBytes allows 4 KB at most, hence the chunks.
        var first = 0
        while first < tiles.count {
            let chunk = Array(tiles[first..<min(first + 80, tiles.count)])
            chunk.withUnsafeBytes { encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 0) }
            encoder.setVertexBytes(&screen, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: chunk.count)
            first += chunk.count
        }
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
        return true
    }
}
