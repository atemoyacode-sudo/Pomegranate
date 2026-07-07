import Foundation
import Metal
import MetalKit
import simd

import ArilsCore
import ArilsRig

/// Abstraction over the drawing backend so the Metal implementation can be
/// replaced (SpriteKit, a software rasterizer for tests, ...) without touching
/// the engine. Implementations receive resolved parameters, not motion state.
@MainActor
public protocol AvatarRendering: AnyObject {
    func draw(
        parameters: [ParameterID: Float],
        renderPassDescriptor: MTLRenderPassDescriptor,
        drawable: CAMetalDrawable,
        drawableSize: CGSize
    )
}

/// Metal mesh renderer: one dynamic vertex buffer per part, deformed on the
/// CPU each frame (a few hundred vertices — microseconds), drawn back-to-front
/// with premultiplied alpha.
///
/// The GPU never sees motion state; it just draws whatever geometry the
/// `DeformationEvaluator` produced, which keeps the whole visual result
/// testable CPU-side.
@MainActor
public final class MetalAvatarRenderer: AvatarRendering {
    public enum RendererError: Error {
        case deviceUnavailable
        case libraryUnavailable
        case textureCreationFailed(partID: String)
    }

    private struct PartResources {
        let partID: String
        let vertexBuffer: MTLBuffer
        let indexBuffer: MTLBuffer
        let indexCount: Int
        let vertexCount: Int
        let uvs: [SIMD2<Float>]
        let texture: MTLTexture
        let opacity: Float
    }

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipelineState: MTLRenderPipelineState
    private let evaluator: DeformationEvaluator
    private var parts: [PartResources] = []
    private let imageSize: SIMD2<Float>

    public init(device: MTLDevice, avatar: RiggedAvatar, colorPixelFormat: MTLPixelFormat) throws {
        self.device = device
        guard let queue = device.makeCommandQueue() else {
            throw RendererError.deviceUnavailable
        }
        self.commandQueue = queue
        self.evaluator = DeformationEvaluator(rig: avatar.rig)
        self.imageSize = SIMD2(Float(avatar.rig.imageWidth), Float(avatar.rig.imageHeight))

        let library: MTLLibrary
        do {
            library = try device.makeLibrary(source: ShaderSource.metal, options: nil)
        } catch {
            throw RendererError.libraryUnavailable
        }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "arils_vertex")
        descriptor.fragmentFunction = library.makeFunction(name: "arils_fragment")
        let attachment = descriptor.colorAttachments[0]!
        attachment.pixelFormat = colorPixelFormat
        attachment.isBlendingEnabled = true
        // Premultiplied-alpha over.
        attachment.rgbBlendOperation = .add
        attachment.alphaBlendOperation = .add
        attachment.sourceRGBBlendFactor = .one
        attachment.sourceAlphaBlendFactor = .one
        attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
        attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        self.pipelineState = try device.makeRenderPipelineState(descriptor: descriptor)

        for part in avatar.rig.partsInDrawOrder {
            guard let cgImage = avatar.textures[part.id] else { continue }
            // Normalize through Bitmap (premultiplied RGBA8) instead of
            // MTKTextureLoader: archived textures come back from PNG with
            // *straight* alpha, and feeding that into the premultiplied blend
            // makes every feathered edge glow white. Drawing through a
            // premultiplied CGContext converts any input correctly.
            guard let texture = Self.makeTexture(device: device, image: cgImage) else {
                throw RendererError.textureCreationFailed(partID: part.id)
            }

            let vertexCount = part.mesh.vertexCount
            guard vertexCount > 0,
                  let vertexBuffer = device.makeBuffer(
                      length: vertexCount * MemoryLayout<SIMD4<Float>>.stride,
                      options: .storageModeShared
                  ),
                  let indexBuffer = device.makeBuffer(
                      bytes: part.mesh.indices,
                      length: part.mesh.indices.count * MemoryLayout<UInt32>.stride,
                      options: .storageModeShared
                  ) else {
                continue
            }
            parts.append(PartResources(
                partID: part.id,
                vertexBuffer: vertexBuffer,
                indexBuffer: indexBuffer,
                indexCount: part.mesh.indices.count,
                vertexCount: vertexCount,
                uvs: part.mesh.uvs,
                texture: texture,
                opacity: part.opacity
            ))
        }
    }

    /// CGImage → premultiplied RGBA8 texture (gamma-encoded values as-is; we
    /// blend in gamma space like every conventional 2D compositor).
    private static func makeTexture(device: MTLDevice, image: CGImage) -> MTLTexture? {
        guard let bitmap = Bitmap(image: image), bitmap.width > 0, bitmap.height > 0 else {
            return nil
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm,
            width: bitmap.width,
            height: bitmap.height,
            mipmapped: false
        )
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        bitmap.pixels.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            texture.replace(
                region: MTLRegionMake2D(0, 0, bitmap.width, bitmap.height),
                mipmapLevel: 0,
                withBytes: base,
                bytesPerRow: bitmap.width * 4
            )
        }
        return texture
    }

    private struct Uniforms {
        var scale: SIMD2<Float>
        var offset: SIMD2<Float>
        var opacity: Float
    }

    public func draw(
        parameters: [ParameterID: Float],
        renderPassDescriptor: MTLRenderPassDescriptor,
        drawable: CAMetalDrawable,
        drawableSize: CGSize
    ) {
        guard drawableSize.width > 1, drawableSize.height > 1,
              imageSize.x > 0, imageSize.y > 0 else { return }

        let deformed = evaluator.evaluate(parameters: parameters)

        // Upload deformed geometry.
        for part in parts {
            guard let vertices = deformed[part.partID], vertices.count == part.vertexCount else {
                continue
            }
            let destination = part.vertexBuffer.contents()
                .assumingMemoryBound(to: SIMD4<Float>.self)
            for index in 0..<part.vertexCount {
                destination[index] = SIMD4(
                    vertices[index].x,
                    vertices[index].y,
                    part.uvs[index].x,
                    part.uvs[index].y
                )
            }
        }

        // Aspect-fit the image into the drawable, centered, y flipped to NDC.
        let drawableW = Float(drawableSize.width)
        let drawableH = Float(drawableSize.height)
        let fit = min(drawableW / imageSize.x, drawableH / imageSize.y)
        let ndcScale = SIMD2(2 * fit / drawableW, -2 * fit / drawableH)
        let ndcOffset = SIMD2(
            -imageSize.x / 2 * ndcScale.x,
            -imageSize.y / 2 * ndcScale.y
        )

        guard let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDescriptor) else {
            return
        }
        encoder.setRenderPipelineState(pipelineState)
        for part in parts {
            var uniforms = Uniforms(scale: ndcScale, offset: ndcOffset, opacity: part.opacity)
            encoder.setVertexBuffer(part.vertexBuffer, offset: 0, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
            encoder.setFragmentTexture(part.texture, index: 0)
            encoder.drawIndexedPrimitives(
                type: .triangle,
                indexCount: part.indexCount,
                indexType: .uint32,
                indexBuffer: part.indexBuffer,
                indexBufferOffset: 0
            )
        }
        encoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}
