cbuffer OcclusionSettings : register(b0, space3) {
    float4 settings; // world radius, strength, half-resolution focal length
};
Texture2D<float4> positions : register(t0, space2);
SamplerState nearestSampler : register(s0, space2);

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

float3 neighbour(float4 center, float2 uv, float2 axis) {
    const float4 a = positions.SampleLevel(nearestSampler, uv + axis, 0);
    const float4 b = positions.SampleLevel(nearestSampler, uv - axis, 0);
    const float3 forward = a.xyz - center.xyz;
    const float3 backward = center.xyz - b.xyz;
    if (a.w == 0.0 || (b.w > 0.0 && dot(backward, backward) < dot(forward, forward))) {
        return backward;
    }
    return forward;
}

float2 fragment_main(VertexOutput input) : SV_Target0 {
    uint width, height;
    positions.GetDimensions(width, height);
    const float2 texel = 1.0 / float2(width, height);
    const float2 uv = input.position.xy * texel;
    const float4 center = positions.SampleLevel(nearestSampler, uv, 0);
    if (center.w <= 0.0) return 0.0;
    // Use the shorter difference along each axis to avoid crossing depth edges.
    const float3 dx = neighbour(center, uv, float2(texel.x, 0.0));
    const float3 dy = neighbour(center, uv, float2(0.0, texel.y));
    const float3 plane = cross(dy, dx);
    const float3 normal = plane * rsqrt(max(dot(plane, plane), 1e-18));
    const float radius = settings.x;
    const float pixels = min(radius * settings.z / center.w, 96.0);
    const float bias = max(radius * 0.008, length(center.xyz) * 0.0007);
    float sum = 0.0;
    // Mirror the spiral across a 2x2 neighbourhood. Bilinear upsampling
    // combines the patterns without a random texture or temporal history.
    const float2 mirror = frac(floor(input.position.xy) * 0.5) * 4.0 - 1.0;
    [unroll]
    for (int i = 0; i < 16; ++i) {
        const float angle = i * 2.39996323;
        const float scale = (i + 1.5) / 17.0;
        const float2 disk = float2(cos(angle), sin(angle)) * scale * scale;
        const float2 coord = uv + disk * mirror * pixels * texel;
        const float4 tap = positions.SampleLevel(nearestSampler, coord, 0);
        const float3 delta = tap.xyz - center.xyz;
        const float d2 = max(dot(delta, delta), 1e-8);
        const float facing = saturate((dot(delta, normal) - bias) * rsqrt(d2) - 0.04);
        const float falloff = saturate(1.0 - d2 / (radius * radius));
        if (tap.w > 0.0 && all(coord >= 0.0) && all(coord < 1.0)) sum += facing * falloff;
    }
    return float2(min(0.85, sum * (2.4 / 16.0) * settings.y), center.w);
}
