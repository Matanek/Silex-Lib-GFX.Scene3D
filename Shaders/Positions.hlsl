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

cbuffer Projection : register(b0, space1) {
    float4x4 viewProjection;
};

cbuffer View : register(b1, space1) {
    float4x4 view;
};

struct VertexOutput {
    float3 eye : TEXCOORD0;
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
    output.eye = mul(view, world).xyz;
    return output;
}

float4 fragment_main(VertexOutput input) : SV_Target0 {
    // Differentiate the original triangle before quantizing the buffer.
    const float3 plane = cross(ddy(input.eye), ddx(input.eye));
    const float3 normal = plane * rsqrt(max(dot(plane, plane), 1e-20));
    return float4(normal, -input.eye.z);
}
