cbuffer PostSettings : register(b0, space3) {
    float4 toneMappingSettings;
    float4 effects;
};
Texture2D<float4> narrow : register(t1, space2);
SamplerState narrowSampler : register(s1, space2);
Texture2D<float4> mediumMap : register(t2, space2);
SamplerState mediumSampler : register(s2, space2);
Texture2D<float4> wide : register(t3, space2);
SamplerState wideSampler : register(s3, space2);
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


float3 tent(Texture2D<float4> tex, SamplerState smp, float2 uv) {
    uint w, h;
    tex.GetDimensions(w, h);
    float2 d = 0.85 / float2(w, h);
    return 0.25 * (tex.SampleLevel(smp, uv + d, 0).rgb +
                   tex.SampleLevel(smp, uv - d, 0).rgb +
                   tex.SampleLevel(smp, uv + float2(d.x, -d.y), 0).rgb +
                   tex.SampleLevel(smp, uv + float2(-d.x, d.y), 0).rgb);
}

float4 fragment_main(VertexOutput input) : SV_Target0 {
    float2 uv = input.clip * float2(0.5, -0.5) + 0.5;
    float3 c = tent(sourceMap, sourceSampler, uv);
    if (effects.z > 0.5) {
        float peak = max(c.r, max(c.g, c.b)) * exp2(toneMappingSettings.y);
        float knee = clamp(peak - 0.42, 0.0, 0.56);
        c *= max(knee * knee / 1.12, peak - 0.70) / max(peak, 0.0001);
    }
    return float4(c, 1.0);
}

float3 tone_map(float3 color) {
    color = max(color, 0.0) * exp2(toneMappingSettings.y);
    if (toneMappingSettings.x < 0.5) color = saturate(color);
    else if (toneMappingSettings.x < 1.5) {
        const float whitePoint = toneMappingSettings.z;
        const float luminance = dot(color, float3(0.2126, 0.7152, 0.0722));
        if (luminance > 0.000001) {
            float mappedLuminance;
            if (whitePoint > 0.0) {
                mappedLuminance = luminance *
                    (1.0 + luminance / (whitePoint * whitePoint)) /
                    (1.0 + luminance);
            } else {
                mappedLuminance = luminance / (1.0 + luminance);
            }
            color = saturate(color * (mappedLuminance / luminance));
        } else {
            color = 0.0;
        }
    } else {
        color = saturate((color * (2.51 * color + 0.03)) /
            (color * (2.43 * color + 0.59) + 0.14));
    }
    float luma = dot(color, float3(0.2126, 0.7152, 0.0722));
    float3 tint = lerp(float3(0.94, 1.0, 1.09), float3(1.075, 1.01, 0.94), smoothstep(0.1, 0.72, luma));
    color = saturate(lerp(color, lerp(luma.xxx, color, 1.07) * tint, saturate(effects.y)));
    const float3 low = color * 12.92;
    const float3 high = 1.055 * pow(color, 1.0 / 2.4) - 0.055;
    return float3(
        color.r <= 0.0031308 ? low.r : high.r,
        color.g <= 0.0031308 ? low.g : high.g,
        color.b <= 0.0031308 ? low.b : high.b
    );
}


float4 compose_main(VertexOutput input) : SV_Target0 {
    float2 uv = input.clip * float2(0.5, -0.5) + 0.5;
    float4 scene = sourceMap.SampleLevel(sourceSampler, uv, 0);
    // Sharpen scene detail before bloom. Bound the gain in linear light and
    // fade it across large luminance jumps to avoid ringing around emitters.
    const float strength = saturate(toneMappingSettings.w);
    [branch] if (strength > 0.0) {
        const float3 weights = float3(0.2126, 0.7152, 0.0722);
        float center = dot(scene.rgb, weights);
        uint w, h;
        sourceMap.GetDimensions(w, h);
        float2 stepUV = 1.0 / float2(w, h);
        float2 dx = float2(stepUV.x, 0);
        float2 dy = float2(0, stepUV.y);
        float4 neighbors = float4(
            dot(sourceMap.SampleLevel(sourceSampler, uv - dx, 0).rgb, weights),
            dot(sourceMap.SampleLevel(sourceSampler, uv - dy, 0).rgb, weights),
            dot(sourceMap.SampleLevel(sourceSampler, uv + dx, 0).rgb, weights),
            dot(sourceMap.SampleLevel(sourceSampler, uv + dy, 0).rgb, weights));

        // A gradient reversal across either axis marks a narrow ridge
        // or trough. Do not amplify changes in its subpixel coverage.
        float2 lo = min(neighbors.xy, neighbors.zw);
        float2 hi = max(neighbors.xy, neighbors.zw);
        float2 reversal = abs(center - clamp(center, lo, hi));
        float ridge = smoothstep(0.008, 0.08, max(reversal.x, reversal.y) / (center + 0.012));

        // Use the strongest transition, not the average, to suppress
        // halos at contacts. Keep headroom for dim edges against black.
        float low = min(lo.x, lo.y);
        float high = max(hi.x, hi.y);
        float rise = (high - center) / (high + center + 0.012);
        float fall = (center - low) / (center + low + 0.012);
        float edge = max(rise, fall * smoothstep(0.35, 0.70, center));
        float surround = dot(neighbors, float4(0.25, 0.25, 0.25, 0.25));
        float contrast = (center - surround) / (center + surround + 0.012);
        float gain = lerp(clamp(contrast * 1.56, -0.14, 0.14), -0.4 * contrast, ridge);
        scene.rgb *= 1.0 + strength * gain * (1.0 - smoothstep(0.12, 0.37, edge));
    }
    if (effects.x > 0.0) {
        scene.rgb += effects.x * (0.25 * narrow.SampleLevel(narrowSampler, uv, 0).rgb +
            0.35 * mediumMap.SampleLevel(mediumSampler, uv, 0).rgb + 0.40 * wide.SampleLevel(wideSampler, uv, 0).rgb);
    }
    return float4(tone_map(scene.rgb), effects.w > 0.5 ? 1.0 : scene.a);
}
