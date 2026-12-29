struct VertexInput {
    float3 position : TEXCOORD0;
    float3 normal : TEXCOORD1;
    float2 uv : TEXCOORD2;
    float4 color : TEXCOORD3;
    float4 modelColumn0 : TEXCOORD4;
    float4 modelColumn1 : TEXCOORD5;
    float4 modelColumn2 : TEXCOORD6;
    float4 modelColumn3 : TEXCOORD7;
};

cbuffer ShadowDrawUniforms : register(b0, space1) {
    float4x4 viewProjection;
};

cbuffer ShadowCoverage : register(b0, space3) {
    float4 coverage;
};

struct VertexOutput {
    float2 plane : TEXCOORD0;
    float4 position : SV_Position;
};

VertexOutput vertex_main(VertexInput input) {
    VertexOutput output;
    const float4x4 model = transpose(float4x4(
        input.modelColumn0,
        input.modelColumn1,
        input.modelColumn2,
        input.modelColumn3
    ));
    float4 world = mul(model, float4(input.position, 1.0));
    output.position = mul(viewProjection, world);
    // Remove translation and projection scale so sun rays share the same
    // pattern through overlapping leaves, even when a cascade moves.
    output.plane = float2(dot(normalize(viewProjection[0].xyz), world.xyz),
                          dot(normalize(viewProjection[1].xyz), world.xyz));
    return output;
}

float hash_cell(float2 p) {
    float3 q = frac(p.xyx * float3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return frac((q.x + q.y) * q.z);
}

float canopy(float2 p) {
    float2 c = floor(p);
    float2 f = smoothstep(0.0, 1.0, frac(p));
    return lerp(lerp(hash_cell(c), hash_cell(c + float2(1,0)), f.x),
                lerp(hash_cell(c + float2(0,1)), hash_cell(c + 1.0), f.x), f.y);
}

void fragment_main(VertexOutput input) {
    if (coverage.x > 0.0) {
        float field = 0.65 * canopy(input.plane * 2.8) + 0.35 * canopy(input.plane * 7.3);
        clip(field - saturate(coverage.x));
    }
}
