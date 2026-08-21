import Foundation

enum AdvancedBlackHoleShaders {
    static let source = #"""
    #include <metal_stdlib>
    using namespace metal;

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
    };

    struct Uniforms {
        float4 lens;
        float4 cursorRect;
        // brightness, thickness, texture style (0 sparse, 1 medium, 2 filled), inclination degrees
        float4 diskControls;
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

    float fbm(float2 p) {
        float value = 0.0;
        float amplitude = 0.5;
        for (int i = 0; i < 4; ++i) {
            value += amplitude * noise(p);
            p = p * 2.03 + float2(17.1, 9.2);
            amplitude *= 0.5;
        }
        return value;
    }

    float ring(float value, float center, float width) {
        return exp(-pow((value - center) / width, 2.0));
    }

    float4 sampleScene(
        texture2d<float> background,
        texture2d<float> cursorTexture,
        sampler sceneSampler,
        float2 uv,
        float4 cursorRect) {

        float4 base = background.sample(sceneSampler, uv);
        float2 cursorUV = (uv - cursorRect.xy) / max(cursorRect.zw, float2(0.00001));
        float inside = step(0.0, cursorUV.x) * step(cursorUV.x, 1.0)
                     * step(0.0, cursorUV.y) * step(cursorUV.y, 1.0);
        float4 cursor = cursorTexture.sample(sceneSampler, clamp(cursorUV, 0.0, 1.0));
        float cursorAlpha = cursor.a * inside;
        base.rgb = mix(base.rgb, cursor.rgb, cursorAlpha);
        base.a = max(base.a, cursorAlpha);
        return base;
    }

    float3 diskTemperature(float radius, float eventRadius) {
        float heat = 1.0 - smoothstep(eventRadius, 0.34, radius);
        float3 bronze = float3(0.34, 0.13, 0.018);
        float3 gold = float3(0.88, 0.49, 0.095);
        float3 paleGold = float3(1.00, 0.88, 0.48);
        return mix(mix(bronze, gold, smoothstep(0.0, 0.72, heat)),
                   paleGold, pow(max(heat, 0.0), 3.0));
    }

    fragment float4 blackHoleFragment(
        VertexOut in [[stage_in]],
        texture2d<float> background [[texture(0)]],
        texture2d<float> cursorTexture [[texture(1)]],
        constant Uniforms &u [[buffer(0)]]) {

        constexpr sampler linearSampler(address::clamp_to_edge, filter::linear);
        const float time = u.lens.x;
        const float lensStrength = u.lens.y;
        const float eventRadius = u.lens.z;
        const float captureAvailable = u.lens.w;
        const float diskBrightness = clamp(u.diskControls.x, 0.0, 2.2);
        const float thicknessScale = clamp(u.diskControls.y, 0.55, 1.85);
        const float textureStyle = clamp(u.diskControls.z, 0.0, 2.0);
        const float inclination = clamp(u.diskControls.w, 55.0, 89.0) * 0.01745329252;
        const float diskOpening = max(0.065, cos(inclination) * 0.78);
        const float edgeOn = smoothstep(0.82, 0.995, sin(inclination));
        const float faceOn = 1.0 - edgeOn;
        const float sparseWeight = 1.0 - smoothstep(0.25, 0.75, textureStyle);
        const float filledWeight = smoothstep(1.25, 1.75, textureStyle);
        const float mediumWeight = max(0.0, 1.0 - sparseWeight - filledWeight);

        float2 p = in.uv - 0.5;
        float r = length(p);
        float2 direction = p / max(r, 0.0001);
        const float lensRadius = 0.405;
        float lensEdge = 1.0 - smoothstep(0.335, lensRadius, r);

        // Signed point-mass lens mapping. Inside the Einstein radius the source
        // direction flips, creating the mirrored inner image instead of a fisheye bulge.
        float einsteinRadius = eventRadius * (1.40 + lensStrength * 0.22);
        float gravityFalloff = 1.0 - smoothstep(0.215, lensRadius, r);
        float deflection = lensStrength * einsteinRadius * einsteinRadius
                         / max(r, 0.018) * gravityFalloff;
        float sourceRadius = r - deflection;
        float2 warpedUV = 0.5 + direction * sourceRadius;

        float chroma = 0.0019 * ring(abs(sourceRadius), 0.0, 0.075) * captureAvailable;
        float red = sampleScene(background, cursorTexture, linearSampler,
                                warpedUV + direction * chroma, u.cursorRect).r;
        float green = sampleScene(background, cursorTexture, linearSampler,
                                  warpedUV, u.cursorRect).g;
        float blue = sampleScene(background, cursorTexture, linearSampler,
                                 warpedUV - direction * chroma, u.cursorRect).b;
        float3 color = float3(red, green, blue) * captureAvailable;

        float gravityShadow = ring(r, eventRadius + 0.080, 0.100) * lensEdge;
        color *= 1.0 - gravityShadow * 0.14;

        // Subtle higher-order images squeeze text and the cursor toward the photon sphere.
        float secondaryAlpha = 0.0;
        for (int order = 0; order < 3; ++order) {
            float orderF = float(order);
            float orderScale = exp(-orderF * 0.82);
            float ringCenter = eventRadius + 0.012 + 0.026 * orderScale;
            float ringWidth = 0.0024 * (0.70 + orderScale);
            float ringMask = ring(r, ringCenter, ringWidth) * captureAvailable;
            float sampledRadius = 0.30 - orderF * 0.042
                                + (r - ringCenter) * (15.0 + orderF * 5.0);
            float2 repeatedUV = 0.5 + direction * sampledRadius;
            float3 repeated = sampleScene(background, cursorTexture, linearSampler,
                                          repeatedUV, u.cursorRect).rgb;
            color = mix(color, repeated, ringMask * (0.34 - orderF * 0.055));
            secondaryAlpha = max(secondaryAlpha, ringMask * 0.52);
        }

        float horizon = 1.0 - smoothstep(eventRadius - 0.004, eventRadius + 0.004, r);
        color *= 1.0 - horizon;

        float photonMain = ring(r, eventRadius + 0.009, 0.0032);
        float photonOuter = ring(r, eventRadius + 0.018, 0.0038);
        float photonFine = ring(r, eventRadius + 0.027, 0.0020) * 0.32;
        float photon = max(photonMain, max(photonOuter * 0.58, photonFine));
        float photonGlow = ring(r, eventRadius + 0.018, 0.028);
        float3 hotGold = float3(0.96, 0.67, 0.22);
        float3 paleGold = float3(1.0, 0.91, 0.57);
        color += hotGold * photonGlow * 0.075;
        color += paleGold * photon * 0.70;

        // Edge-on disk with animated radial stream lines.
        float2 diskP = float2(p.x, p.y / (diskOpening * thicknessScale));
        float diskRadius = length(diskP);
        float diskAngle = atan2(diskP.y, diskP.x);
        float diskExtent = smoothstep(eventRadius * 0.92, eventRadius + 0.026, diskRadius)
                         * (1.0 - smoothstep(0.36, 0.445, diskRadius));
        float edgeThickness = exp(-pow(p.y / (0.014 * thicknessScale), 2.0));
        float diskThickness = mix(1.0, edgeThickness, edgeOn);
        float turbulence = fbm(float2(diskAngle * 2.6 - time * 0.18,
                                      diskRadius * 31.0 - time * 0.62));
        float streamLines = pow(0.5 + 0.5 * cos(diskRadius * 220.0
                                + turbulence * 7.0 - time * 1.20), 5.0);
        float fineLines = pow(0.5 + 0.5 * cos(diskRadius * 440.0
                              - turbulence * 3.0 + time * 0.62), 9.0);
        float sparseDisk = 0.008 + streamLines * 0.42 + fineLines * 0.070;
        float mediumDisk = 0.045 + streamLines * 0.58 + fineLines * 0.16;
        float filledDisk = 0.64 + turbulence * 0.24
                         + 0.08 * noise(float2(diskAngle * 5.0 - time * 0.15,
                                               diskRadius * 20.0));
        float laneTexture = sparseDisk * sparseWeight
                          + mediumDisk * mediumWeight
                          + filledDisk * filledWeight;
        float doppler = 0.78 + 0.30 * smoothstep(0.85, -0.85,
                         p.x / max(diskRadius, 0.001));
        float diskMask = diskExtent * diskThickness * laneTexture;
        float3 diskColor = diskTemperature(diskRadius, eventRadius) * doppler;
        color += diskColor * diskMask * 0.82 * diskBrightness;

        // Far and near sides become different lensed arcs around the silhouette.
        float topArcScale = mix(0.84, 1.0, faceOn) * thicknessScale;
        float bottomArcScale = mix(0.64, 1.0, faceOn) * thicknessScale;
        float topRadius = length(float2(p.x, p.y / topArcScale));
        float bottomRadius = length(float2(p.x, p.y / bottomArcScale));
        float topAngle = atan2(p.y / topArcScale, p.x);
        float bottomAngle = atan2(p.y / bottomArcScale, p.x);
        float topExtent = smoothstep(eventRadius + 0.008, eventRadius + 0.026, topRadius)
                        * (1.0 - smoothstep(0.245, 0.285, topRadius));
        float bottomExtent = smoothstep(eventRadius + 0.010, eventRadius + 0.028, bottomRadius)
                           * (1.0 - smoothstep(0.215, 0.255, bottomRadius));
        float topNoise = fbm(float2(topAngle * 2.6 + time * 0.10,
                                    topRadius * 27.0 - time * 0.34));
        float bottomNoise = fbm(float2(bottomAngle * 2.8 - time * 0.09,
                                       bottomRadius * 29.0 - time * 0.40));
        float topLanes = pow(0.5 + 0.5 * cos(topRadius * 185.0
                            + topNoise * 6.0 - time * 0.46), 5.2);
        float topFine = pow(0.5 + 0.5 * cos(topRadius * 365.0
                           - topNoise * 3.0 + time * 0.30), 9.0);
        float bottomLanes = pow(0.5 + 0.5 * cos(bottomRadius * 205.0
                               + bottomNoise * 6.5 - time * 0.52), 5.4);
        float bottomFine = pow(0.5 + 0.5 * cos(bottomRadius * 410.0
                              - bottomNoise * 3.2 + time * 0.33), 9.0);
        float sparseTop = (0.004 + topLanes * 0.38 + topFine * 0.055)
                        * (0.62 + 0.38 * topNoise);
        float mediumTop = (0.018 + topLanes * 0.54 + topFine * 0.13)
                        * (0.68 + 0.32 * topNoise);
        float filledTop = 0.66 + topNoise * 0.27;
        float topLaneMix = sparseTop * sparseWeight
                         + mediumTop * mediumWeight
                         + filledTop * filledWeight;
        float sparseBottom = (0.003 + bottomLanes * 0.34 + bottomFine * 0.045)
                           * (0.60 + 0.40 * bottomNoise);
        float mediumBottom = (0.014 + bottomLanes * 0.48 + bottomFine * 0.11)
                           * (0.66 + 0.34 * bottomNoise);
        float filledBottom = 0.62 + bottomNoise * 0.28;
        float bottomLaneMix = sparseBottom * sparseWeight
                            + mediumBottom * mediumWeight
                            + filledBottom * filledWeight;
        float topSide = 1.0 - smoothstep(-0.005 * thicknessScale,
                                         0.032 * thicknessScale, p.y);
        float bottomSide = smoothstep(-0.012 * thicknessScale,
                                      0.042 * thicknessScale, p.y);
        float topArc = topExtent * topLaneMix * topSide * (1.0 - horizon);
        float bottomArc = bottomExtent * bottomLaneMix * bottomSide * (1.0 - horizon);
        float topDoppler = 0.80 + 0.26 * smoothstep(0.88, -0.88,
                           p.x / max(topRadius, 0.001));
        float bottomDoppler = 0.78 + 0.24 * smoothstep(0.88, -0.88,
                              p.x / max(bottomRadius, 0.001));
        float3 topColor = diskTemperature(topRadius, eventRadius) * topDoppler;
        float3 bottomColor = diskTemperature(bottomRadius, eventRadius) * bottomDoppler;
        color += topColor * topArc * 0.88 * diskBrightness;
        color += bottomColor * bottomArc * 0.66 * diskBrightness;

        // Thin foreground plane crosses the silhouette after the horizon is rendered.
        float wing = 1.0 - smoothstep(0.355, 0.435, abs(p.x));
        float equatorCore = exp(-pow(p.y / (0.0025 * thicknessScale), 2.0)) * wing * edgeOn;
        float equatorGlow = exp(-pow(p.y / (0.0085 * thicknessScale), 2.0)) * wing * edgeOn;
        float equatorGrain = 0.72 + 0.28 * noise(float2(p.x * 190.0 - time * 1.8,
                                                       time * 0.2));
        color += hotGold * equatorGlow * 0.075 * diskBrightness;
        color += paleGold * equatorCore * equatorGrain * 0.82 * diskBrightness;

        float arcBloom = (topExtent * topSide + bottomExtent * bottomSide) * 0.022;
        float bloomThickness = mix(0.12, 0.030, edgeOn) * thicknessScale;
        float diskBloom = diskExtent * exp(-pow(p.y / bloomThickness, 2.0)) * 0.025;
        color += hotGold * (arcBloom + diskBloom) * diskBrightness;

        float diskOpacity = clamp(diskBrightness, 0.0, 1.0);
        float materialAlpha = max(horizon, max(photonGlow * 0.55,
                              max(diskMask * diskOpacity,
                              max(topArc * diskOpacity,
                              max(bottomArc * diskOpacity,
                              max(equatorCore * diskOpacity,
                                  equatorGlow * diskOpacity * 0.28))))));
        float visualAlpha = max(lensEdge * captureAvailable,
                                max(secondaryAlpha, materialAlpha));
        visualAlpha *= 1.0 - smoothstep(0.395, 0.415, r);
        return float4(color, clamp(visualAlpha, 0.0, 1.0));
    }
    """#
}
