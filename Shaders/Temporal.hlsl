// Reconstruct opaque HDR at output resolution. Camera motion comes from the
// unjittered view projections. The history alpha stores linear eye depth.
cbuffer Resolve : register(b0, space3) {
    float4x4 currentToPrevious;
    float4 projection; // Z scale, Z offset, history weight, unused
    float4 sampling;   // jitter in UV, internal texel size
};
Texture2D<float4> scene : register(t0, space2);
SamplerState linearSampler : register(s0, space2);
Texture2D<float4> geometry : register(t1, space2);
SamplerState pointSampler : register(s1, space2);
Texture2D<float4> history : register(t2, space2);
SamplerState historySampler : register(s2, space2);

Texture2D<float4> motion : register(t3, space2);
SamplerState motionSampler : register(s3, space2);

struct Output {
    float2 uv : TEXCOORD0;
    float4 position : SV_Position;
};

Output vertex_main(uint id : SV_VertexID) {
    Output o;
    o.uv = float2(id == 1 ? 2 : 0, id == 2 ? 2 : 0);
    o.position = float4(o.uv * float2(2,-2) + float2(-1,1), 0, 1);
    return o;
}

float4 fragment_main(Output input) : SV_Target0 {
    float2 uv = input.uv + sampling.xy;
    float3 color = scene.SampleLevel(linearSampler,uv,0).rgb;
    float depth = geometry.SampleLevel(pointSampler,uv,0).w;
    if (depth <= 0 || projection.z <= 0) return float4(color,depth);

    float2 ndc = input.uv * float2(2,-2) + float2(-1,1);
    float4 previous = mul(currentToPrevious,
        float4(ndc * depth, projection.y - projection.x * depth, depth));
    previous += motion.SampleLevel(motionSampler,uv,0);
    float2 prior = previous.xy / max(previous.w,1e-5) * float2(0.5,-0.5) + 0.5;
    if (previous.w <= 0 || any(prior < 0) || any(prior >= 1)) return float4(color,depth);
    float4 old = history.SampleLevel(historySampler,prior,0);
    float valid = saturate(1.0 - abs(old.w-previous.w) / max(0.03,previous.w*0.02));
    // Clamp disoccluded and moving surfaces to the current neighbourhood.
    float2 dx = float2(sampling.z,0);
    float2 dy = float2(0,sampling.w);
    float3 a = scene.SampleLevel(linearSampler,uv+dx,0).rgb;
    float3 b = scene.SampleLevel(linearSampler,uv-dx,0).rgb;
    float3 c = scene.SampleLevel(linearSampler,uv+dy,0).rgb;
    float3 d = scene.SampleLevel(linearSampler,uv-dy,0).rgb;
    float3 lo = min(color,min(min(a,b),min(c,d)));
    float3 hi = max(color,max(max(a,b),max(c,d)));
    float3 clipped = clamp(old.rgb,lo,hi);
    float change = length(color-clipped) / (0.25 + length(color));
    float weight = projection.z * valid / (1.0 + change * 2.0);
    return float4(lerp(color,clipped,weight), depth);
}
