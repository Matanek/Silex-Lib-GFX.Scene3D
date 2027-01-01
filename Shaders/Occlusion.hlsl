#include "OcclusionFilter.hlsl"

cbuffer OcclusionSettings : register(b0, space3) {
    float4 settings; // world radius, strength, half-resolution focal length, orthographic
    float4 options;
};
Texture2D<float4> sourceMap : register(t0, space2);
SamplerState sourceSampler : register(s0, space2);

struct VertexOutput {
    float2 clip : TEXCOORD0;
    float4 position : SV_Position;
};

VertexOutput vertex_main(uint vertexId : SV_VertexID) {
    const float2 clip = float2(
        vertexId == 1 ? 3.0 : -1.0,
        vertexId == 2 ? 3.0 : -1.0
    );
    VertexOutput output;
    output.clip = clip;
    output.position = float4(clip, 0.0, 1.0);
    return output;
}

// Integral of the projected cosine, using the horizon cosine directly.
// The two sides of a slice share cos(n), and sin(n) changes sign.
float arc(float c, float cosN, float sinN) {
    c = clamp(c, -1.0, 1.0);
    float s2 = max(0.0, 1.0 - c*c);
    return 0.5 * (s2 * cosN + (acos(c) - c * sqrt(s2)) * sinN);
}

float2 fragment_main(VertexOutput input) : SV_Target0 {
    uint width, height;
    sourceMap.GetDimensions(width, height);
    const float2 extent = float2(width, height);
    const float2 uv = input.position.xy / extent;
    const float4 center = sourceMap.Load(int3(input.position.xy, 0));
    if (center.w <= 0.0) return 0.0;
    const bool ortho = settings.w > 0.0;
    const float depth = ortho ? 1.0 : center.w;
    const float2 units = float2(1.0, -1.0) / settings.z;
    const float2 ray = (input.position.xy - extent * 0.5) * units;
    const float3 eye = float3(ortho ? 0.0.xx : -ray, 1.0);
    float3 normal = dot(center.xyz, eye) < 0.0 ? -center.xyz : center.xyz;
    const float radius = settings.x;
    const float pixels = min(radius * settings.z / depth, 96.0);
    // Cover one half-float depth step, including on distant planar faces.
    const float bias = max(radius * 0.004, center.w * 0.0011);
    if (options.x > 0.5) {
        // MSAA resolves unit normals to their coverage-weighted mean.
        // Use its direction for the plane test and retain its squared length.
        float coherence = saturate(dot(normal, normal));
        normal *= rsqrt(max(coherence, 1e-8));
        // Depth quantization displaces a point along its view ray. Only
        // the component perpendicular to the receiver changes its plane test.
        // Mixed normals do not define a single plane. Restore the full
        // tolerance at the variance of a 45-degree, equal-coverage bevel.
        float planar = smoothstep(0.85355339, 1.0, coherence);
        float projectedBias = max(radius * 0.004, center.w * 0.0011 * saturate(dot(eye, normal)));
        float planeBias = lerp(bias, projectedBias, planar);
        // Match the separable 1-2-1 filter. On a continuous surface each
        // parity contributes one quarter of the weight at every pixel.
        uint phase = uint(options.y);
        uint2 cell = (uint2(input.position.xy) & 1u) ^ uint2(phase & 1u, phase >> 1u);
        uint stratum = cell.x * 2u + (cell.y ^ cell.x);
        float rotation = (float(stratum) + 0.5) * (1.57079633 / 4.0);
        float jitter = (float(cell.y * 2u + cell.x) + 0.5) * 0.25;
        float3 v = normalize(eye);
        float visible = 0.0;
        float total = 0.0;
        // Two orthogonal slices, three probes on each side. Compare the
        // visible integral to the unoccluded one for the same projected normal.
        [unroll] for (int slice = 0; slice < 2; ++slice) {
            float angle = rotation + 1.57079633 * slice;
            float2 dir = float2(cos(angle),sin(angle));
            float3 tangent = float3(dir.x,-dir.y,0);
            tangent = normalize(tangent - v * dot(v,tangent));
            float2 projected = float2(dot(normal,v),dot(normal,tangent));
            float weight = length(projected);
            float2 axis = float2(max(projected.x,1e-5), projected.y);
            float n = atan2(axis.y,axis.x);
            axis = normalize(axis);
            // arc(pi/2+n,n) + arc(pi/2-n,-n)
            total += weight * (axis.x + n * axis.y);
            [unroll] for (int side = -1; side <= 1; side += 2) {
                float limitCos = -axis.y * side;
                float horizon = limitCos;
                [unroll] for (int j = 0; j < 3; ++j) {
                    float t = (j + 0.55 + jitter * 0.45) / 3.0;
                    // Keep the first tap close to the receiver even when a large
                    // projected radius would skip over millimetre-scale joints.
                    float reach = pixels * t * t;
                    if (j == 0) reach = min(reach, 1.0 + jitter);
                    float2 offset = round(dir * side * max(1.0, reach));
                    float2 coord = uv + offset / extent;
                    float4 probe = sourceMap.SampleLevel(sourceSampler, coord, 0);
                    float z = probe.w;
                    float2 xy = ortho ? offset * units : offset * units * z + ray * (z-center.w);
                    float3 delta = float3(xy,center.w-z);
                    float d2 = max(dot(delta,delta),1e-8);
                    float c = (dot(delta,v)-bias) * rsqrt(d2);
                    // Quantized offsets leave the analytic slice. Reject points
                    // on or behind the actual tangent plane before integrating.
                    // A quantized depth step must not switch an entire slice
                    // on and off as a bevel crosses a half-resolution pixel.
                    float above = dot(delta,normal);
                    float confidence = smoothstep(planeBias, planeBias + max(planeBias, depth * units.x), above);
                    // A resolved silhouette can place a phantom blocker between
                    // two distant surfaces. Trust mixed normals at contact,
                    // then fade their contribution across large depth jumps.
                    // A 3:1 mix of perpendicular normals has variance 3/8.
                    float mixed = saturate((1.0 - dot(probe.xyz, probe.xyz)) * (8.0 / 3.0));
                    confidence *= 1.0 - mixed * smoothstep(0.125, 0.25, delta.z / radius);
                    if (z > 0 && all(coord >= 0) && all(coord < 1))
                        horizon = max(horizon,lerp(limitCos,c,confidence * saturate(1.0-d2/(radius*radius))));
                }
                visible += weight * arc(horizon,axis.x,axis.y * side);
            }
        }
        // At a crease the mean normal tilts away from both faces, reducing
        // their occlusion. Limit compensation to the equal-weight right
        // angle case (squared length 1/2), including at silhouettes.
        float blocked = saturate(1.0 - visible / max(total, 1e-5));
        return float2(min(0.85, blocked * settings.y / max(0.5, coherence)), center.w);
    }
    const float noise = frac(52.982 * frac(dot(floor(input.position.xy), float2(0.06711056, 0.00583715))));
    const float phase = noise * 6.2831853;
    const float2 axis = float2(cos(phase), sin(phase));
    float sum = 0.0;
    [unroll]
    for (int i = 0; i < 12; ++i) {
        const float angle = i * 2.39996323;
        const float scale = (i + 1.0 + noise) / 13.0;
        const float2 direction = axis * cos(angle) + float2(-axis.y, axis.x) * sin(angle);
        // Reconstruct from the actual texel centre, not the continuous spiral.
        const float2 offset = round(direction * (scale * scale * pixels));
        const float2 coord = uv + offset / extent;
        const float z = sourceMap.SampleLevel(sourceSampler, coord, 0).w;
        const float2 xy = ortho ? offset * units : offset * units * z + ray * (z - center.w);
        const float3 delta = float3(xy, center.w - z);
        const float d2 = max(dot(delta, delta), 1e-8);
        const float facing = saturate((dot(delta, normal) - bias) * rsqrt(d2) - 0.035);
        const float falloff = saturate(1.0 - d2 / (radius * radius));
        if (z > 0.0 && all(coord >= 0.0) && all(coord < 1.0)) sum += facing * falloff;
    }
    return float2(min(0.85, sum * (2.4 / 12.0) * settings.y), center.w);
}

float2 filter_main(VertexOutput input) : SV_Target0 {
    uint width, height;
    sourceMap.GetDimensions(width, height);
    const float2 texel = 1.0 / float2(width, height);
    const float2 uv = input.position.xy * texel;
    float2 result = filter_occlusion(sourceMap, sourceSampler, uv, texel);
    if (settings.w > 0.0 && result.y > 0.0) result.y = 1.0;
    return result;
}

float4 preview_main(VertexOutput input) : SV_Target0 {
    const float2 uv = input.clip * float2(0.5, -0.5) + 0.5;
    const float visibility = 1.0 - sourceMap.SampleLevel(sourceSampler, uv, 0).r;
    return float4(visibility.xxx, 1.0);
}
