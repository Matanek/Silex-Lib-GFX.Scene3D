// Same bilateral kernel for the standalone pass and the reduced ray target.
// Depth and occlusion are read from the same raw half-resolution texel.
float2 filter_occlusion(Texture2D<float4> sourceMap, SamplerState sourceSampler,
    float2 uv, float2 texel) {
    const float2 center = sourceMap.SampleLevel(sourceSampler, uv, 0).rg;
    if (center.y <= 0.0) return 0.0;
    const float tolerance = max(0.012 * center.y, 0.015);
    float sum = 0.0;
    float weights = 0.0;
    [unroll]
    for (int y = -1; y <= 1; ++y) {
        [unroll]
        for (int x = -1; x <= 1; ++x) {
            const float2 tap = (x == 0 && y == 0) ? center : sourceMap.SampleLevel(sourceSampler, uv + float2(x, y) * texel, 0).rg;
            const float difference = (tap.y - center.y) / tolerance;
            const float weight = (2 - abs(x)) * (2 - abs(y)) / (1.0 + difference * difference);
            weights += weight;
            sum += weight * tap.x;
        }
    }
    return float2(sum / weights, center.y);
}
