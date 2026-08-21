import Foundation

/// Schwarzschild geodesic tracer adapted for Metal from the MIT-licensed
/// s0xDk/ghostty-blackhole project. See THIRD_PARTY_NOTICES.md.
enum GeodesicBlackHoleShaders {
    static let source = #"""
    #include <metal_stdlib>
    using namespace metal;

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
    };

    struct Uniforms {
        float4 lens;          // time, lens strength, shadow radius, capture available
        float4 cursorRect;    // origin.xy, size.zw in panel UV
        float4 diskControls;  // brightness, thickness, style, inclination degrees
    };

    constant float B_CRIT = 2.5980762;
    constant int N_STEPS = 48;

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
        p = fract(p * float2(234.34, 435.345));
        p += dot(p, p + 34.23);
        return fract(p.x * p.y);
    }

    float wrappedMod(float value, float period) {
        return value - floor(value / period) * period;
    }

    float vnoiseWrapY(float2 p, float periodY) {
        float2 i = floor(p);
        float2 f = fract(p);
        f = f * f * (3.0 - 2.0 * f);
        float y0 = wrappedMod(i.y, periodY);
        float y1 = wrappedMod(i.y + 1.0, periodY);
        return mix(mix(hash21(float2(i.x, y0)),
                       hash21(float2(i.x + 1.0, y0)), f.x),
                   mix(hash21(float2(i.x, y1)),
                       hash21(float2(i.x + 1.0, y1)), f.x), f.y);
    }

    float2 mirrorUV(float2 uv) {
        float2 repeated = uv - floor(uv / 2.0) * 2.0;
        return 1.0 - abs(1.0 - repeated);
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

    float3 blackbody(float temperature) {
        float t = clamp(temperature, 1500.0, 40000.0) / 100.0;
        float red = t <= 66.0
            ? 1.0
            : clamp(1.292936 * pow(t - 60.0, -0.1332047), 0.0, 1.0);
        float green = t <= 66.0
            ? clamp(0.3900816 * log(t) - 0.6318414, 0.0, 1.0)
            : clamp(1.1298909 * pow(t - 60.0, -0.0755148), 0.0, 1.0);
        float blue = t >= 66.0
            ? 1.0
            : (t <= 19.0
                ? 0.0
                : clamp(0.5432068 * log(t - 10.0) - 1.1962540, 0.0, 1.0));
        return float3(red, green, blue);
    }

    fragment float4 blackHoleFragment(
        VertexOut in [[stage_in]],
        texture2d<float> background [[texture(0)]],
        texture2d<float> cursorTexture [[texture(1)]],
        constant Uniforms &u [[buffer(0)]]) {

        constexpr sampler linearSampler(address::clamp_to_edge, filter::linear);
        float time = u.lens.x;
        float lensStrength = u.lens.y;
        float shadowRadius = u.lens.z;
        float captureAvailable = u.lens.w;
        float diskBrightness = clamp(u.diskControls.x, 0.0, 2.2);
        float diskThickness = clamp(u.diskControls.y, 0.60, 1.75);
        float textureStyle = clamp(u.diskControls.z, 0.0, 2.0);
        float inclination = clamp(u.diskControls.w, 55.0, 89.0) * 0.01745329252;

        float sparseWeight = 1.0 - smoothstep(0.25, 0.75, textureStyle);
        float filledWeight = smoothstep(1.25, 1.75, textureStyle);
        float mediumWeight = max(0.0, 1.0 - sparseWeight - filledWeight);

        float2 p = in.uv - 0.5;
        float screenRadius = length(p);
        const float lensLimit = 0.415;
        if (screenRadius > lensLimit) return float4(0.0);
        float lensAlpha = 1.0 - smoothstep(0.350, lensLimit, screenRadius);

        // B_CRIT maps the apparent Schwarzschild shadow to the requested screen radius.
        float worldScale = B_CRIT / max(shadowRadius, 0.0001);
        float2 impact = float2(p.x, -p.y) * worldScale;
        float h2 = dot(impact, impact);

        const float diskInner = 2.15;
        const float diskOuter = 7.0;
        const float cameraZ = 14.0;
        // Parallel light ray launched from a finite camera. Leapfrog integration of
        // x'' = -(3/2) h² x/r⁵ follows exact Schwarzschild null geodesics.
        float3 x = float3(impact, cameraZ);
        float3 velocity = float3(0.0, 0.0, -1.0);

        float ci = cos(inclination);
        float si = sin(inclination);
        float3 diskNormal = float3(0.0, si, ci);
        float3 diskAxis = float3(0.0, ci, -si);

        float halfThickness = mix(0.035, 0.18,
                                  clamp((diskThickness - 0.60) / 1.15, 0.0, 1.0));
        float3 emitted = float3(0.0);
        float transmittance = 1.0;
        bool captured = false;
        float3 previousX = x;
        float previousPlaneDistance = dot(x, diskNormal);

        for (int step = 0; step < N_STEPS; ++step) {
            float r2 = dot(x, x);
            if (r2 < 1.0) {
                captured = true;
                break;
            }
            if (x.z < -cameraZ && velocity.z < 0.0) break;
            if (r2 > 4.0 * cameraZ * cameraZ) break;

            float radius = sqrt(r2);
            float dt = clamp(0.16 * radius, 0.03, 1.5);
            float3 acceleration = -1.5 * h2 * x / max(r2 * r2 * radius, 0.00001);
            velocity += acceleration * (0.5 * dt);
            x += velocity * dt;

            r2 = dot(x, x);
            if (r2 < 1.0) {
                captured = true;
                break;
            }
            radius = sqrt(r2);
            acceleration = -1.5 * h2 * x / max(r2 * r2 * radius, 0.00001);
            velocity += acceleration * (0.5 * dt);

            // Robust segment/plane intersections cannot be skipped by the adaptive
            // integration step. Three parallel layers provide continuous thickness.
            float currentPlaneDistance = dot(x, diskNormal);
            for (int layer = 0; layer < 3; ++layer) {
                float layerF = float(layer) - 1.0;
                float layerOffset = layerF * halfThickness;
                float previousSide = previousPlaneDistance - layerOffset;
                float currentSide = currentPlaneDistance - layerOffset;
                if (previousSide * currentSide <= 0.0
                    && abs(previousSide - currentSide) > 0.000001
                    && transmittance > 0.015) {

                    float crossing = clamp(previousSide / (previousSide - currentSide),
                                           0.0, 1.0);
                    float3 crossedPoint = mix(previousX, x, crossing);
                    float3 onPlane = crossedPoint - diskNormal * layerOffset;
                    float diskRadius = length(onPlane);
                    if (diskRadius <= diskInner || diskRadius >= diskOuter) continue;

                    float radialBand = smoothstep(diskInner, diskInner * 1.22, diskRadius)
                                     * (1.0 - smoothstep(diskOuter * 0.72,
                                                        diskOuter,
                                                        diskRadius));

                    float phi = atan2(dot(onPlane, diskAxis), onPlane.x);
                    float turns = phi / 6.2831853;
                    float kepler = pow(diskInner / diskRadius, 1.5);
                    float localClock = sqrt(max(1.0 - 1.5 / diskRadius, 0.02));
                    float swirl = diskRadius * 0.84
                                - time * kepler * 2.4 * localClock;
                    float streakNoise = vnoiseWrapY(
                        float2(diskRadius * 2.8, turns * 19.0 + swirl * 3.0), 19.0) * 0.65
                                      + vnoiseWrapY(
                        float2(diskRadius, turns * 9.0 + swirl * 1.5 + 7.0), 9.0) * 0.35;

                    float sparseTexture = 0.10 + 0.90 * pow(streakNoise, 4.0);
                    float mediumTexture = 0.52 + 0.62 * streakNoise * streakNoise;
                    float filledTexture = 0.90 + 0.10 * streakNoise;
                    float matterTexture = sparseTexture * sparseWeight
                                        + mediumTexture * mediumWeight
                                        + filledTexture * filledWeight;

                    // Relativistic Doppler shift and beaming for circularly orbiting gas.
                    float3 gasDirection = normalize(cross(diskNormal, onPlane));
                    float beta = clamp(rsqrt(max(2.0 * (diskRadius - 1.0), 0.2)),
                                       0.0, 0.99);
                    float shift = localClock / max(
                        1.0 + beta * dot(gasDirection, normalize(velocity)), 0.05);
                    shift = mix(1.0, shift, 0.42);

                    float innerTerm = max(1.0 - sqrt(diskInner / diskRadius), 0.0);
                    float temperatureProfile = pow(diskInner / diskRadius, 0.75)
                                             * pow(innerTerm, 0.25) / 0.488;
                    float3 thermalColor = blackbody(4700.0 * temperatureProfile * shift);
                    float relativisticBoost = pow(shift, 2.1);
                    float layerWeight = layer == 1 ? 0.58 : 0.21;
                    float density = radialBand * matterTexture * layerWeight;

                    emitted += transmittance * thermalColor
                             * (1.52 * diskBrightness * density
                                * temperatureProfile * temperatureProfile
                                * relativisticBoost);
                    transmittance *= 1.0 - clamp(0.62 * density, 0.0, 0.72);
                }
            }
            previousPlaneDistance = currentPlaneDistance;
            previousX = x;
        }

        if (!captured && dot(x, x) < 4.0) captured = true;

        float3 backgroundColor = float3(0.0);
        float backgroundAlpha = 0.0;
        if (!captured) {
            // A bounded point-mass mapping is more stable for the small desktop
            // capture texture than projecting the geodesic onto an infinite sky.
            // The signed radius flips inside the Einstein ring, giving the inner image.
            float2 radialDirection = p / max(screenRadius, 0.0001);
            float einsteinRadius = shadowRadius * (1.23 + 0.34 * lensStrength);
            float distanceFade = 1.0 - smoothstep(0.225, lensLimit, screenRadius);
            float deflection = lensStrength * einsteinRadius * einsteinRadius
                             / max(screenRadius, 0.012) * distanceFade;
            float sourceRadius = screenRadius - deflection;
            float2 sampledUV = mirrorUV(0.5 + radialDirection * sourceRadius);
            float4 scene = sampleScene(background, cursorTexture, linearSampler,
                                       sampledUV, u.cursorRect);
            backgroundColor = scene.rgb;
            backgroundAlpha = scene.a;
        }

        float exposure = 1.18;
        float3 diskLight = 1.0 - exp(-emitted * exposure);
        float3 color = backgroundColor * transmittance + diskLight;
        float diskAlpha = 1.0 - exp(-max(emitted.r, max(emitted.g, emitted.b)) * exposure);
        float shadowAlpha = captured ? 1.0 : 0.0;
        float visualAlpha = max(lensAlpha * captureAvailable,
                                max(backgroundAlpha, max(shadowAlpha, diskAlpha)));
        visualAlpha *= 1.0 - smoothstep(0.405, lensLimit, screenRadius);
        return float4(color, clamp(visualAlpha, 0.0, 1.0));
    }
    """#
}
