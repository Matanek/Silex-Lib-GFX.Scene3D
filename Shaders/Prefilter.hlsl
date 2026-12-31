// Importance sample an isotropic GGX lobe once per captured probe revision.
cbuffer FilterSettings : register(b0, space3) {
    float4 settings; // face, perceptual roughness, source resolution, sample count
};
TextureCube<float4> room : register(t0, space2);
SamplerState roomSampler : register(s0, space2);

struct Output {
    float2 face : TEXCOORD0;
    float4 position : SV_Position;
};

Output vertex_main(uint id : SV_VertexID) {
    Output o;
    o.face = float2(id == 1 ? 3 : -1, id == 2 ? 3 : -1);
    o.position = float4(o.face.x,-o.face.y,0,1);
    return o;
}

float3 cube_direction(int face, float2 p) {
    if (face == 0) return float3(1,-p.y,-p.x);
    if (face == 1) return float3(-1,-p.y,p.x);
    if (face == 2) return float3(p.x,1,p.y);
    if (face == 3) return float3(p.x,-1,-p.y);
    if (face == 4) return float3(p.x,-p.y,1);
    return float3(-p.x,-p.y,-1);
}

float4 fragment_main(Output input) : SV_Target0 {
    float3 n = normalize(cube_direction((int)settings.x,input.face));
    if (settings.y == 0) return room.SampleLevel(roomSampler,n,0);
    float3 axis = abs(n.z) < 0.99 ? float3(0,0,1) : float3(1,0,0);
    float3 tangent = normalize(cross(axis,n));
    float3 bitangent = cross(n,tangent);
    float a = settings.y * settings.y;
    float a2 = a*a;
    float3 sum = 0;
    float weight = 0;
    [loop] for (int i = 0; i < (int)settings.w; ++i) {
        float u = (i + 0.5) / settings.w;
        float phi = i * 2.39996323;
        float cos2 = (1-u) / (1-u+u*a2);
        float3 h = sqrt(cos2)*n + sqrt(saturate(1-cos2))*(cos(phi)*tangent+sin(phi)*bitangent);
        float3 l = reflect(-n,h);
        float nl = saturate(dot(n,l));
        // Ratio of the solid angle per sample to one source texel.
        float denom = 1-cos2+cos2*a2;
        float lod = 0.5*log2(max(1.0,6*settings.z*settings.z*denom*denom/(settings.w*a2)));
        sum += room.SampleLevel(roomSampler,l,lod).rgb*nl;
        weight += nl;
    }
    return float4(sum/max(weight,1e-5),1);
}
