cbuffer OcclusionSettings : register(b0, space3) {
    float4 settings; // world radius, strength, half-resolution focal length, orthographic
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

float2 fragment_main(VertexOutput input) : SV_Target0 {
    uint width, height;
    sourceMap.GetDimensions(width, height);
    const float2 extent = float2(width, height);
    const float2 uv = input.position.xy / extent;
    const float4 center = sourceMap.SampleLevel(sourceSampler, uv, 0);
    if (center.w <= 0.0) return 0.0;
    const bool ortho = settings.w > 0.0;
    const float depth = ortho ? 1.0 : center.w;
    const float2 units = float2(1.0, -1.0) / settings.z;
    const float2 ray = (input.position.xy - extent * 0.5) * units;
    const float3 eye = float3(ortho ? 0.0.xx : -ray, 1.0);
    const float3 normal = dot(center.xyz, eye) < 0.0 ? -center.xyz : center.xyz;
    const float radius = settings.x;
    const float pixels = min(radius * settings.z / depth, 96.0);
    // Cover one half-float depth step, including on distant planar faces.
    const float bias = max(radius * 0.004, center.w * 0.0011);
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
    const float2 center = sourceMap.SampleLevel(sourceSampler, uv, 0).rg;
    if (center.y <= 0.0) return 0.0;
    const float tolerance = max(0.012 * center.y, 0.015);
    float sum = 0.0;
    float weights = 0.0;
    [unroll]
    for (int y = -1; y <= 1; ++y) {
        [unroll]
        for (int x = -1; x <= 1; ++x) {
            const float2 tap = sourceMap.SampleLevel(sourceSampler, uv + float2(x, y) * texel, 0).rg;
            const float difference = (tap.y - center.y) / tolerance;
            const float weight = (2 - abs(x)) * (2 - abs(y)) / (1.0 + difference * difference);
            weights += weight;
            sum += weight * tap.x;
        }
    }
    return float2(sum / weights, settings.w > 0.0 ? 1.0 : center.y);
}

float4 preview_main(VertexOutput input) : SV_Target0 {
    const float2 uv = input.clip * float2(0.5, -0.5) + 0.5;
    const float visibility = 1.0 - sourceMap.SampleLevel(sourceSampler, uv, 0).r;
    return float4(visibility.xxx, 1.0);
}
