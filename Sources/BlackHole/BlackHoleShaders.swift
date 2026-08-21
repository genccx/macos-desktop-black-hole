import Foundation

enum BlackHoleShaders {
    static let source = #"""
    #include <metal_stdlib>
    using namespace metal;

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
    };

    struct Uniforms {
        float time;
        float lensStrength;
        float eventRadius;
        float captureAvailable;
    };

    vertex VertexOut fullscreenVertex(uint vertexID [[vertex_id]]) {
        const float2 positions[6] = {
            float2(-1.0, -1.0), float2( 1.0, -1.0), float2(-1.0,  1.0),
            float2(-1.0,  1.0), float2( 1.0, -1.0), float2( 1.0,  1.0)
        };
        const float2 uvs[6] = {
            float2(0.0, 1.0), float2(1.0, 1.0), float2(0.0, 0.0),
            float2(0.0, 0.0), float2(1.0, 1.0), float2(1.0, 0.0)
        };
        VertexOut out;
        out.position = float4(positions[vertexID], 0.0, 1.0);
        out.uv = uvs[vertexID];
        return out;
    }

    float hash21(float2 p) {
        p = fract(p * float2(123.34, 456.21));
        p += dot(p, p + 45.32);
        return fract(p.x * p.y);
    }

    float noise(float2 p) {
        float2 i = floor(p);
        float2 f = fract(p);
        f = f * f * (3.0 - 2.0 * f);
        return mix(mix(hash21(i), hash21(i + float2(1, 0)), f.x),
                   mix(hash21(i + float2(0, 1)), hash21(i + float2(1, 1)), f.x), f.y);
    }

    float ring(float value, float center, float width) {
        return exp(-pow((value - center) / width, 2.0));
    }

    fragment float4 blackHoleFragment(
        VertexOut in [[stage_in]],
        texture2d<float> background [[texture(0)]],
        constant Uniforms &u [[buffer(0)]]) {

        constexpr sampler linearSampler(address::clamp_to_edge, filter::linear);
        float2 p = in.uv - 0.5;
        float r = length(p);
        float2 direction = p / max(r, 0.0001);

        const float lensRadius = 0.485;
        float edgeFade = 1.0 - smoothstep(0.43, lensRadius, r);
        float deflection = u.lensStrength * u.eventRadius * u.eventRadius / max(r, 0.055);
        deflection *= smoothstep(lensRadius, 0.18, r);

        float2 warpedUV = 0.5 + direction * (r + deflection);

        // A tiny spectral split around the photon ring makes the lens feel optical.
        float chroma = 0.0016 * ring(r, u.eventRadius * 1.35, 0.095);
        float red = background.sample(linearSampler, warpedUV + direction * chroma).r;
        float green = background.sample(linearSampler, warpedUV).g;
        float blue = background.sample(linearSampler, warpedUV - direction * chroma).b;
        float3 color = float3(red, green, blue) * u.captureAvailable;

        float horizon = 1.0 - smoothstep(u.eventRadius - 0.006, u.eventRadius + 0.005, r);
        color *= 1.0 - horizon;

        // Circular photon ring and soft gravitational glow.
        float photon = ring(r, u.eventRadius + 0.013, 0.0065);
        float innerGlow = ring(r, u.eventRadius + 0.028, 0.044);
        float3 gold = float3(1.0, 0.68, 0.22);
        float3 hot = float3(1.0, 0.94, 0.70);
        color += gold * innerGlow * 0.30;
        color += hot * photon * 1.55;

        // A thin, animated accretion disk seen almost edge-on.
        float2 diskPoint = float2(p.x, p.y * 7.0);
        float diskRadius = length(diskPoint);
        float diskBand = smoothstep(0.14, 0.18, diskRadius) * (1.0 - smoothstep(0.42, 0.49, diskRadius));
        float diskThin = exp(-pow(p.y / 0.020, 2.0));
        float streaks = 0.62 + 0.38 * noise(float2(diskRadius * 48.0 - u.time * 2.1, atan2(p.y, p.x) * 4.0));
        float diskMask = diskBand * diskThin * streaks * (1.0 - horizon);
        float temperature = smoothstep(0.48, 0.15, diskRadius);
        float3 diskColor = mix(float3(0.76, 0.19, 0.035), hot, temperature);
        color += diskColor * diskMask * 2.3;

        // Lensed back side: the disk appears as arcs above and below the horizon.
        float arcRadius = length(float2(p.x, p.y * 2.15));
        float arc = ring(arcRadius, u.eventRadius + 0.050, 0.012);
        float arcSideFade = smoothstep(0.01, 0.08, abs(p.x));
        float arcTexture = 0.72 + 0.28 * noise(float2(atan2(p.y, p.x) * 8.0 + u.time, arcRadius * 90.0));
        float arcMask = arc * arcSideFade * arcTexture * (1.0 - horizon);
        color += mix(gold, hot, 0.58) * arcMask * 1.2;

        float visualAlpha = max(edgeFade * u.captureAvailable,
                                max(horizon, max(photon, max(diskMask, arcMask))));
        visualAlpha *= 1.0 - smoothstep(0.475, 0.5, r);
        return float4(color, clamp(visualAlpha, 0.0, 1.0));
    }
    """#
}
