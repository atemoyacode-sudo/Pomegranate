import Foundation

/// Metal Shading Language source, compiled at runtime with
/// `MTLDevice.makeLibrary(source:options:)`.
///
/// Runtime compilation (a few ms, once per renderer) is deliberate: it keeps
/// the package buildable without the separately-downloaded Metal Toolchain,
/// and SwiftPM's `.metal`-resource path silently copies the source file
/// instead of producing a `default.metallib` on such installs.
enum ShaderSource {
    /// Vertices are packed as float4(x, y, u, v): position in source-image
    /// pixels, texture coordinates in [0, 1]. The uniform transform maps image
    /// pixels to NDC with aspect-fit and y-flip already folded in.
    static let metal = """
    #include <metal_stdlib>
    using namespace metal;

    struct ArilsUniforms {
        float2 scale;
        float2 offset;
        float opacity;
    };

    struct ArilsVaryings {
        float4 position [[position]];
        float2 uv;
    };

    vertex ArilsVaryings arils_vertex(
        uint vertexID [[vertex_id]],
        const device float4 *vertices [[buffer(0)]],
        constant ArilsUniforms &uniforms [[buffer(1)]]
    ) {
        float4 packed = vertices[vertexID];
        ArilsVaryings out;
        out.position = float4(packed.xy * uniforms.scale + uniforms.offset, 0.0, 1.0);
        out.uv = packed.zw;
        return out;
    }

    fragment float4 arils_fragment(
        ArilsVaryings in [[stage_in]],
        texture2d<float> layerTexture [[texture(0)]],
        constant ArilsUniforms &uniforms [[buffer(1)]]
    ) {
        constexpr sampler linearSampler(
            mag_filter::linear,
            min_filter::linear,
            address::clamp_to_zero
        );
        // Textures are premultiplied; opacity scales all four channels so the
        // premultiplied blend (ONE, ONE_MINUS_SRC_ALPHA) stays consistent.
        return layerTexture.sample(linearSampler, in.uv) * uniforms.opacity;
    }
    """
}
