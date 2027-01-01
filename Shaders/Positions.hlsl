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
    centroid float depth : TEXCOORD1;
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
    output.depth = -output.eye.z;
    return output;
}

float4 fragment_main(VertexOutput input) : SV_Target0 {
    // Differentiate the original triangle before quantizing the buffer.
    const float3 plane = cross(ddy(input.eye), ddx(input.eye));
    const float3 normal = plane * rsqrt(max(dot(plane, plane), 1e-20));
    // Keep a planar depth field for ordinary slopes. A grazing face can
    // extrapolate beyond the bilateral depth tolerance at the pixel
    // centre. In that case use a location covered by the primitive.
    float center = -input.eye.z;
    float tolerance = max(0.012 * input.depth, 0.015);
    float grazing = smoothstep(0.5 * tolerance, tolerance, abs(center - input.depth));
    return float4(normal, lerp(center, input.depth, grazing));
}

// A rigid batch only supplies its object contribution. Camera reprojection
// is evaluated at full output resolution during temporal reconstruction.
cbuffer Motion : register(b2, space1) {
    float4x4 objectDelta;
};

struct MovingVertex {
    float3 eye : TEXCOORD0;
    float4 delta : TEXCOORD1;
    float4 position : SV_Position;
};

MovingVertex moving_vertex(VertexInput input) {
    VertexOutput geometry = vertex_main(input);
    MovingVertex output;
    output.eye = geometry.eye;
    output.position = geometry.position;
    output.delta = mul(objectDelta,float4(input.position,1.0));
    return output;
}

struct MovingSurface {
    float4 geometry : SV_Target0;
    float4 delta : SV_Target1;
};

MovingSurface moving_fragment(MovingVertex input) {
    VertexOutput geometry;
    geometry.eye = input.eye;
    geometry.depth = -input.eye.z;
    geometry.position = input.position;
    MovingSurface output;
    output.geometry = fragment_main(geometry);
    output.delta = input.delta;
    return output;
}
