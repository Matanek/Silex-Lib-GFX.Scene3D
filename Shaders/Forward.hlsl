#include "OcclusionFilter.hlsl"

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

cbuffer DrawUniforms : register(b0, space1) {
    float4x4 viewProjection;
    float4 materialAlbedo;
};

cbuffer MaterialUniforms : register(b0, space3) {
    float4 materialSurface;
    float4 materialEmission;
    float4 cameraPosition;
    float4 materialSettings;
    float4 albedoTransform;
    float4 normalTransform;
    float4 metallicRoughnessTransform;
    float4 occlusionTransform;
    float4 emissionTransform;
    float4 textureRotationsA;
    float4 textureRotationsB;
    float4 probeOriginIntensity;
    float4 probeMinMip;
    float4 probeMaxAO;
    float4 finish; // roughness variation, coat coverage, coat roughness, shared ORM sample
};

struct LightData {
    float4 directionIntensity;
    float4 colorType;
    float4 positionReach;
    float4 anglesFalloffSoftness;
    float4 projection;
};

cbuffer LightingUniforms : register(b1, space3) {
    float4 ambientLight;
    float4 lightingSettings;
    LightData lights[16];
    float4 environmentDayZenith;
    float4 environmentDayHorizon;
    float4 environmentNightZenith;
    float4 environmentNightHorizon;
    float4 environmentSunDirectionIntensity;
    float4 environmentSunColor;
    float4 environmentSunShape;
    float4 environmentSunHalo;
    float4 environmentSunGlow;
    float4 environmentHorizonGlowColor;
    float4 environmentHorizonGlow;
    float4 sunVolume;
    float4 sunGroundAlbedo; // RGB reflectance, W world-space ray step limit
    float4 volumeOrigin;
    float4 volumeGrid;
    float4x4 historyProjection;
};

cbuffer ShadowUniforms : register(b3, space3) {
    float4 shadowSettings[16];
    float4 shadowSlots[16];
    float4x4 shadowMatrices[16];
    float4 shadowAtlasRects[16];
    float4 pointShadowAtlasRects[96];
    float4 shadowProjectedDepths[16];
    float4 shadowCameraForward;
};

cbuffer ToneMappingUniforms : register(b2, space3) {
    float4 toneMappingSettings;
    float4 toneMappingComparison;
};

Texture2D<float> shadowAtlas : register(t0, space2);
SamplerComparisonState shadowSampler : register(s0, space2);
Texture2D<float4> albedoMap : register(t1, space2);
SamplerState albedoSampler : register(s1, space2);
Texture2D<float4> normalMap : register(t2, space2);
SamplerState normalSampler : register(s2, space2);
Texture2D<float4> metallicRoughnessMap : register(t3, space2);
SamplerState metallicRoughnessSampler : register(s3, space2);
Texture2D<float4> occlusionMap : register(t4, space2);
SamplerState occlusionSampler : register(s4, space2);
Texture2D<float4> emissionMap : register(t5, space2);
SamplerState emissionSampler : register(s5, space2);

Texture2D<float4> irradianceMap : register(t6, space2);
SamplerState irradianceSampler : register(s6, space2);
Texture2D<float4> ambientMap : register(t7, space2);
SamplerState ambientSampler : register(s7, space2);

TextureCube<float4> reflectionMap : register(t8, space2);
SamplerState reflectionSampler : register(s8, space2);

Texture2D<float4> historyMap : register(t9, space2);
SamplerState historySampler : register(s9, space2);

struct VertexOutput {
    float3 worldPosition : TEXCOORD0;
    float3 worldNormal : TEXCOORD1;
    float2 uv : TEXCOORD2;
    float4 color : COLOR0;
    float4 position : SV_Position;
    // Preserve projected XY for arbitrary offscreen viewports. The rasterizer
    // already supplies reciprocal clip W at the pixel centre, also under MSAA.
    float2 screen : TEXCOORD3;
};

VertexOutput vertex_main(VertexInput input) {
    VertexOutput output;
    const float4x4 model = transpose(float4x4(
        input.modelColumn0,
        input.modelColumn1,
        input.modelColumn2,
        input.modelColumn3
    ));
    const float4 world = mul(model, float4(input.position, 1.0));
    output.position = mul(viewProjection, world);
    output.screen = output.position.xy * float2(0.5, -0.5) + output.position.w * 0.5;
    output.worldPosition = world.xyz;
    output.worldNormal = normalize(mul((float3x3)model, input.normal));
    output.uv = input.uv;
    output.color = input.color * materialAlbedo;
    return output;
}

static const float pbrPi = 3.14159265;

float2 transformed_uv(float2 uv, float4 transform, float rotation) {
    const float2 scaled = uv * transform.zw;
    const float cosine = cos(rotation);
    const float sine = sin(rotation);
    return transform.xy + float2(
        cosine * scaled.x - sine * scaled.y,
        sine * scaled.x + cosine * scaled.y
    );
}

float3 mapped_normal(
    float3 position,
    float3 geometryNormal,
    float2 uv,
    float normalScale
) {
    float3 sampled = normalMap.Sample(normalSampler, uv).xyz * 2.0 - 1.0;
    sampled.xy *= normalScale;
    const float3 positionX = ddx(position);
    const float3 positionY = ddy(position);
    const float2 uvX = ddx(uv);
    const float2 uvY = ddy(uv);
    const float determinant = uvX.x * uvY.y - uvX.y * uvY.x;
    if (abs(determinant) < 0.000001) return geometryNormal;
    const float inverseDeterminant = 1.0 / determinant;
    const float3 tangent = normalize(
        (positionX * uvY.y - positionY * uvX.y) * inverseDeterminant
    );
    const float3 bitangent = normalize(
        (positionY * uvX.x - positionX * uvY.x) * inverseDeterminant
    );
    return normalize(
        tangent * sampled.x + bitangent * sampled.y + geometryNormal * sampled.z
    );
}

float distribution_ggx(float3 normal, float3 halfDirection, float roughness) {
    const float alpha = roughness * roughness;
    const float alphaSquared = alpha * alpha;
    const float normalHalfDot = saturate(dot(normal, halfDirection));
    const float denominator = normalHalfDot * normalHalfDot *
        (alphaSquared - 1.0) + 1.0;
    return alphaSquared / max(pbrPi * denominator * denominator, 0.00001);
}

float geometry_schlick(float amount, float roughness) {
    const float r = roughness + 1.0;
    const float k = r * r / 8.0;
    return amount / max(amount * (1.0 - k) + k, 0.00001);
}

float3 fresnel_schlick(float amount, float3 reflectance) {
    return reflectance + (1.0 - reflectance) * pow(1.0 - amount, 5.0);
}

float3 fresnel_schlick_roughness(
    float amount,
    float3 reflectance,
    float roughness
) {
    return reflectance + (max(1.0 - roughness, reflectance) - reflectance) *
        pow(1.0 - amount, 5.0);
}

float3 environment_radiance(float3 direction, float roughness) {
    direction = normalize(direction);
    const float upperElevation = pow(saturate(direction.y), 0.72);
    const float lowerElevation = pow(saturate(-direction.y), 0.55);
    const float horizonSoftness = max(environmentHorizonGlow.w * 0.25, 0.0001);
    const float upperHemisphere = smoothstep(
        -horizonSoftness,
        horizonSoftness,
        direction.y
    );
    const float3 dayUpper = lerp(
        environmentDayHorizon.rgb,
        environmentDayZenith.rgb,
        upperElevation
    );
    const float3 dayLower = lerp(
        environmentDayHorizon.rgb * 0.55,
        environmentDayZenith.rgb * 0.08,
        lowerElevation
    );
    const float3 nightUpper = lerp(
        environmentNightHorizon.rgb,
        environmentNightZenith.rgb,
        upperElevation
    );
    const float3 nightLower = lerp(
        environmentNightHorizon.rgb * 0.45,
        environmentNightZenith.rgb * 0.05,
        lowerElevation
    );
    const float3 daySky = lerp(dayLower, dayUpper, upperHemisphere) *
        environmentDayZenith.a;
    const float3 nightSky = lerp(nightLower, nightUpper, upperHemisphere) *
        environmentDayZenith.a;
    const float automaticNight = smoothstep(
        -0.18,
        0.08,
        -environmentSunDirectionIntensity.y
    );
    const float nightBlend = environmentNightHorizon.a >= 0.0
        ? environmentNightHorizon.a
        : automaticNight;
    float3 color = lerp(daySky, nightSky, nightBlend);

    const float blur = roughness * roughness;
    const float sunDot = dot(direction, normalize(environmentSunDirectionIntensity.xyz));
    const float sunDisc = smoothstep(
        cos(environmentSunShape.x + environmentSunShape.y + blur * 0.45),
        cos(environmentSunShape.x),
        sunDot
    ) * environmentSunDirectionIntensity.w * (1.0 - blur * 0.75);
    const float sunHalo = smoothstep(
        cos(environmentSunHalo.y + environmentSunHalo.z + blur * 0.65),
        cos(environmentSunHalo.y),
        sunDot
    ) * environmentSunHalo.x * (1.0 - blur * 0.6);
    const float sunGlow = smoothstep(
        cos(environmentSunGlow.y + environmentSunGlow.z + blur * 0.8),
        cos(environmentSunGlow.y),
        sunDot
    ) * environmentSunGlow.x;
    color += environmentSunColor.rgb * (sunDisc + sunHalo + sunGlow);

    const float horizonBand = pow(
        saturate(1.0 - abs(direction.y) / max(environmentHorizonGlow.y, 0.0001)),
        max(environmentHorizonGlow.z, 0.0001)
    );
    const float2 sunFlat = environmentSunDirectionIntensity.xz;
    const float2 directionFlat = direction.xz;
    float horizonFacing = 0.0;
    if (length(sunFlat) > 0.0001 && length(directionFlat) > 0.0001) {
        horizonFacing = pow(
            saturate(dot(normalize(sunFlat), normalize(directionFlat)) * 0.5 + 0.5),
            max(environmentSunShape.w, 0.0001)
        );
    }
    color += environmentHorizonGlowColor.rgb * environmentHorizonGlow.x *
        horizonBand * horizonFacing;

    const float3 averageSky = lerp(
        environmentDayHorizon.rgb,
        environmentDayZenith.rgb,
        0.45
    ) * environmentDayZenith.a;
    return max(lerp(color, averageSky, blur * 0.55), 0.0);
}

float3 screen_reflection(float3 position, float3 ray, float roughness, float3 fallback) {
    if (volumeGrid.z < 0.5 || roughness >= 0.46) return fallback;
    // The previous HDR resolve already contains linear depth. March in world
    // units and fade to the local probe at the viewport edge and at misses.
    float4 start = mul(historyProjection,float4(position,1));
    float4 delta = mul(historyProjection,float4(ray,0));
    float lastGap = -1.0;
    [loop] for (int i = 1; i <= 10; ++i) {
        float distance = 0.12 * i * i;
        float4 clip = start + delta * distance;
        if (clip.w <= 0.0) break;
        float2 uv = clip.xy / clip.w * float2(0.5,-0.5) + 0.5;
        float2 edge = min(uv,1.0-uv);
        if (min(edge.x,edge.y) < 0.0) break;
        float4 sampleValue = historyMap.SampleLevel(historySampler,uv,0);
        float gap = clip.w - sampleValue.a;
        if (sampleValue.a > 0.0 && lastGap < 0.0 && gap > 0.0 && gap < 0.16*i && i > 1) {
            float confidence = saturate(min(edge.x,edge.y)*12.0) * (1.0-smoothstep(0.16,0.46,roughness));
            return lerp(fallback,sampleValue.rgb,confidence*0.65);
        }
        lastGap = gap;
    }
    return fallback;
}

// Intersect the reflected ray with the room, then look back from the
// capture point to the hit. Cube layer +Z faces world -Z (right-handed view).
float3 probe_direction(float3 position, float3 ray) {
    float3 wall = lerp(probeMinMip.xyz, probeMaxAO.xyz, step(0.0, ray));
    float3 travel = abs(wall - position) / max(abs(ray), 1e-6);
    travel = lerp(1e20, travel, step(1e-6, abs(ray)));
    float distance = min(travel.x, min(travel.y, travel.z));
    float3 lookup = position + distance * ray - probeOriginIntensity.xyz;
    lookup.z = -lookup.z;
    return lookup;
}

float3 probe_radiance(float3 lookup, float roughness) {
    // A rough surface subtends a wider cone. Sample the filtered radiance
    // pyramid at a resolution-independent angular footprint.
    float threshold = exp2(0.5 * min(-1.0,probeMinMip.w));
    float lod = probeMinMip.w < 0 ?
        -probeMinMip.w * sqrt(saturate((roughness-threshold)/(1.0-threshold))) :
        max(0.0, probeMinMip.w + log2(max(roughness * roughness * 0.22, 1e-6)));
    return reflectionMap.SampleLevel(reflectionSampler, lookup, lod).rgb;
}

// Linear filtering combines four neighbours within a slice. Invalid probes
// contain zeros, so renormalizing after Y interpolation excludes solid cells.
float3 indirect_light(float3 position, float3 normal) {
    uint w, h;
    irradianceMap.GetDimensions(w,h);
    float3 size = float3(w * 0.25, volumeGrid.x, h / volumeGrid.x);
    float3 p = (position - volumeOrigin.xyz) * volumeOrigin.w;
    if (any(p < -0.5) || any(p > size - 0.5)) return 0.0;
    p = clamp(p + normal * 0.32, 0.0, size - 1.0);
    float layer = min(floor(p.y), size.y - 2.0);
    float2 uv = (p.xz + float2(0.5, 0.5 + layer * size.z)) / float2(w,h);
    float4 basis = float4(1.0,normal);
    float3 sum = 0.0;
    float valid = 0.0;
    [unroll] for (int i = 0; i < 4; ++i) {
        float2 at = uv + float2(i * 0.25, 0);
        float4 a = irradianceMap.SampleLevel(irradianceSampler, at, 0);
        float4 b = irradianceMap.SampleLevel(irradianceSampler, at + float2(0,rcp(size.y)), 0);
        float4 value = lerp(a,b,p.y-layer);
        valid = value.a;
        sum += (value.rgb - (i == 0 ? 0.0 : valid * (128.0/255.0))) * basis[i];
    }
    return max(0.0,sum) * (volumeGrid.y / max(valid,0.15));
}

float3 evaluate_environment(
    bool sunProbe, bool localProbe,
    float3 position,
    float3 normal,
    float3 viewDirection,
    float3 albedo,
    float metallic,
    float roughness,
    float coatRoughness
) {
    const bool insideProbe = localProbe && all(position >= probeMinMip.xyz) && all(position <= probeMaxAO.xyz);
    if (!insideProbe && environmentSunShape.z < 0.5) return 0.0;
    const float normalView = saturate(dot(normal, viewDirection));
    const float3 reflectance = lerp(0.04, albedo, metallic);
    const float3 fresnel = fresnel_schlick_roughness(
        normalView,
        reflectance,
        roughness
    );
    const float3 diffuseWeight = (1.0 - fresnel) * (1.0 - metallic);
    float3 irradiance = environment_radiance(normal, 1.0);
    if (environmentDayHorizon.a > 0.5) {
        // Broad sky and warm ground bounce, independent of the visible cloud detail.
        float3 hemisphere = lerp(float3(0.44, 0.31, 0.16), float3(0.34, 0.52, 0.82),
            normal.y * 0.5 + 0.5);
        irradiance = lerp(irradiance, hemisphere * environmentDayZenith.a,
            0.78 * smoothstep(-0.08, 0.18, environmentSunDirectionIntensity.y));
    }
    const float3 diffuse = irradiance * albedo *
        diffuseWeight * environmentNightZenith.a;
    const float3 reflection = reflect(-viewDirection, normal);
    // Both layers reflect along the same ray. Project once and trace SSR only for the base.
    float3 radiance;
    float3 coat = 0.0;
    [branch] if (insideProbe) {
        float3 lookup = probe_direction(position, reflection);
        float3 room = probe_radiance(lookup, roughness);
        radiance = (sunProbe ? room : screen_reflection(position, reflection, roughness, room)) * probeOriginIntensity.w;
        [branch] if (finish.y > 0.0)
            coat = probe_radiance(lookup, coatRoughness) * probeOriginIntensity.w;
    } else {
        radiance = environment_radiance(reflection, roughness) * environmentSunColor.a;
        [branch] if (finish.y > 0.0)
            coat = environment_radiance(reflection, coatRoughness) * environmentSunColor.a;
    }
    float3 base = (environmentSunShape.z < 0.5 ? 0.0 : diffuse) + radiance * fresnel;
    if (finish.y > 0.0) {
        float weight = saturate(finish.y) * fresnel_schlick_roughness(normalView, 0.04, coatRoughness).x;
        base = lerp(base, coat, weight);
    }
    return base;
}

void projector_basis(float3 forward, out float3 right, out float3 up) {
    const float3 reference = abs(dot(forward, float3(0.0, 1.0, 0.0))) > 0.95
        ? float3(0.0, 0.0, 1.0)
        : float3(0.0, 1.0, 0.0);
    right = normalize(cross(forward, reference));
    up = normalize(cross(right, forward));
}

float boundary(float distanceToBoundary, float softness) {
    if (softness <= 0.0001) return distanceToBoundary >= 0.0 ? 1.0 : 0.0;
    return smoothstep(0.0, softness, distanceToBoundary);
}

float distance_attenuation(float distanceToLight, float reach, float falloff) {
    if (distanceToLight >= reach) return 0.0;
    const float core = max(reach - falloff, 0.0);
    if (falloff <= 0.0001 || distanceToLight <= core) return 1.0;
    const float amount = saturate((reach - distanceToLight) / falloff);
    return amount * amount * (3.0 - 2.0 * amount);
}

float projector_attenuation(LightData light, float3 delta) {
    const float3 direction = normalize(light.directionIntensity.xyz);
    const float axial = dot(delta, direction);
    const float kind = light.colorType.w;
    if (kind < 2.5) {
        if (axial <= 0.0) return 0.0;
        const float cone = dot(normalize(delta), direction);
        return smoothstep(
            light.anglesFalloffSoftness.y,
            light.anglesFalloffSoftness.x,
            cone
        );
    }
    const float lengthValue = max(light.projection.z, 0.0001);
    const float softness = max(light.anglesFalloffSoftness.w, 0.0);
    const float falloff = max(light.anglesFalloffSoftness.z, 0.0);
    const float depth = boundary(axial, softness * lengthValue) *
        boundary(lengthValue + falloff - axial, falloff);
    float3 right;
    float3 up;
    projector_basis(direction, right, up);
    if (kind < 4.5) {
        const float halfWidth = max(light.projection.x * 0.5, 0.0001);
        const float halfHeight = max(light.projection.y * 0.5, 0.0001);
        return depth *
            boundary(halfWidth - abs(dot(delta, right)), softness * halfWidth) *
            boundary(halfHeight - abs(dot(delta, up)), softness * halfHeight);
    }
    const float radius = max(light.projection.w, 0.0001);
    const float radial = length(delta - direction * axial);
    return depth * boundary(radius - radial, softness * radius);
}

// cot(91 degrees / 2), matching append_point_faces in Shadows.sx.
static const float pointProjectionScale = 0.9826972631;

float2 point_shadow_uv_for_face(float3 direction, int face) {
    const float3 sampleDirection = normalize(direction);
    const float3 absoluteDirection = abs(sampleDirection);
    float2 uv = float2(0.0, 0.0);
    if (face == 0) uv = float2(-sampleDirection.z, -sampleDirection.y) / absoluteDirection.x;
    if (face == 1) uv = float2(sampleDirection.z, -sampleDirection.y) / absoluteDirection.x;
    if (face == 2) uv = float2(sampleDirection.x, sampleDirection.z) / absoluteDirection.y;
    if (face == 3) uv = float2(sampleDirection.x, -sampleDirection.z) / absoluteDirection.y;
    if (face == 4) uv = float2(sampleDirection.x, -sampleDirection.y) / absoluteDirection.z;
    if (face == 5) uv = float2(-sampleDirection.x, -sampleDirection.y) / absoluteDirection.z;
    return uv * pointProjectionScale * 0.5 + 0.5;
}

float atlas_shadow_compare(
    float2 uv,
    float4 rect,
    float localTexel,
    float receiverDepth
) {
    const float2 atlasTexel = float2(localTexel * rect.x, localTexel * rect.y);
    const float2 atlasMin = rect.zw + atlasTexel * 0.5;
    const float2 atlasMax = rect.zw + rect.xy - atlasTexel * 0.5;
    const float2 atlasUv = uv * rect.xy + rect.zw;
    return shadowAtlas.SampleCmpLevelZero(
        shadowSampler,
        clamp(atlasUv, atlasMin, atlasMax),
        receiverDepth
    );
}

static const float2 shadowPoissonDisk[16] = {
    float2(-0.94201624, -0.39906216), float2( 0.94558609, -0.76890725),
    float2(-0.09418410, -0.92938870), float2( 0.34495938,  0.29387760),
    float2(-0.91588581,  0.45771432), float2(-0.81544232, -0.87912464),
    float2(-0.38277543,  0.27676845), float2( 0.97484398,  0.75648379),
    float2( 0.44323325, -0.97511554), float2( 0.53742981, -0.47373420),
    float2(-0.26496911, -0.41893023), float2( 0.79197514,  0.19090188),
    float2(-0.24188840,  0.99706507), float2(-0.81409955,  0.91437590),
    float2( 0.19984126,  0.78641367), float2( 0.14383161, -0.14100790)
};

float poisson_pcf_shadow(
    float2 uv,
    float4 rect,
    float receiverDepth,
    float texel,
    float radius,
    float2 depthGradient
) {
    float visibility = 0.0;
    // A single full-atlas projection can use the comparison sampler's
    // clamp-to-edge directly. Packed faces still need their own bounds.
    [branch] if (all(rect.xy == 1.0)) {
        [unroll] for (int i = 0; i < 16; ++i) {
            float2 offset = shadowPoissonDisk[i] * radius;
            visibility += shadowAtlas.SampleCmpLevelZero(shadowSampler, uv + offset,
                receiverDepth + dot(depthGradient, offset));
        }
    } else {
        [unroll] for (int i = 0; i < 16; ++i) {
            float2 offset = shadowPoissonDisk[i] * radius;
            visibility += atlas_shadow_compare(uv + offset, rect, texel,
                receiverDepth + dot(depthGradient, offset));
        }
    }
    return visibility * (1.0 / 16.0);
}

float pcss_shadow(
    float2 uv,
    float4 rect,
    float receiverDepth,
    float bias,
    float texel,
    float softness,
    float2 depthGradient,
    float minimumRadius,
    bool sun
) {
    if (softness <= 0.0001) {
        return atlas_shadow_compare(uv, rect, texel, receiverDepth - bias);
    }
    const float2 edgeDistance = min(uv, float2(1.0, 1.0) - uv);
    const float safeRadius = min(edgeDistance.x, edgeDistance.y);
    const float lightSize = 1.5;
    const float searchRadius = min(
        max(lightSize * texel * softness * 0.5,
            minimumRadius > texel ? minimumRadius : 0.0),
        safeRadius
    );
    // The eight search taps share five coordinates per axis. Clamp each
    // axis to this shadow tile before converting to integer atlas pixels.
    uint width, height;
    shadowAtlas.GetDimensions(width, height);
    const float2 size = float2(width, height);
    const float2 halfTexel = 0.5 * texel * rect.xy;
    const float2 low = rect.zw + halfTexel;
    const float2 high = rect.zw + rect.xy - halfTexel;
    const float2 inner = float2(-0.5, 0.5) * searchRadius;
    const float2 outer = float2(-1.0, 1.0) * searchRadius;
    const int2 center = int2(clamp(uv * rect.xy + rect.zw, low, high) * size);
    const int2 nearX = int2(clamp((uv.x + inner) * rect.x + rect.z, low.x, high.x) * size.x);
    const int2 nearY = int2(clamp((uv.y + inner) * rect.y + rect.w, low.y, high.y) * size.y);
    const int2 farX = int2(clamp((uv.x + outer) * rect.x + rect.z, low.x, high.x) * size.x);
    const int2 farY = int2(clamp((uv.y + outer) * rect.y + rect.w, low.y, high.y) * size.y);
    float4 corners = float4(
        shadowAtlas.Load(int3(nearX.x, nearY.x, 0)), shadowAtlas.Load(int3(nearX.y, nearY.x, 0)),
        shadowAtlas.Load(int3(nearX.x, nearY.y, 0)), shadowAtlas.Load(int3(nearX.y, nearY.y, 0)));
    float4 axes = float4(
        shadowAtlas.Load(int3(farX.x, center.y, 0)), shadowAtlas.Load(int3(farX.y, center.y, 0)),
        shadowAtlas.Load(int3(center.x, farY.x, 0)), shadowAtlas.Load(int3(center.x, farY.y, 0)));
    corners -= depthGradient.x * inner.xyxy + depthGradient.y * inner.xxyy;
    axes -= float4(depthGradient.x * outer, depthGradient.y * outer);
    const float reference = receiverDepth - bias;
    const float4 cornerMask = float4(corners < reference);
    const float4 axisMask = float4(axes < reference);
    const float blockerCount = dot(cornerMask + axisMask, 1.0.xxxx);
    // Sparse probes cannot certify the footprint of a wide solar filter.
    // On a miss keep its minimum radius so the final taps fade continuously.
    [branch] if (!sun && blockerCount == 0.0) return 1.0;
    const float blockerDepth = dot(corners, cornerMask) + dot(axes, axisMask);
    const float averageBlocker = blockerCount > 0.0 ? blockerDepth / max(blockerCount, 1.0) : receiverDepth;
    const float penumbra = (receiverDepth - averageBlocker) * lightSize
        / max(averageBlocker, 0.001);
    const float filterRadius = min(
        max(penumbra * texel * softness, minimumRadius),
        safeRadius
    );
    // Confirm the center before skipping the penumbra filter in the umbra.
    [branch] if (!sun && blockerCount == 8.0 && filterRadius <= searchRadius) {
        if (atlas_shadow_compare(uv, rect, texel, reference) == 0.0) return 0.0;
    }
    return poisson_pcf_shadow(
        uv,
        rect,
        receiverDepth - bias,
        texel,
        filterRadius,
        depthGradient
    );
}

// Rotate the plane once per face. Each texel ray is then (p.x, p.y, 1)
// in face space, with the same length and plane intersection as in world space.
float3 point_face_normal(float3 n, int face) {
    if (face == 0) return float3(-n.z, -n.y, n.x);
    if (face == 1) return float3(n.z, -n.y, -n.x);
    if (face == 2) return float3(n.x, n.z, n.y);
    if (face == 3) return float3(n.x, -n.z, -n.y);
    if (face == 4) return float3(n.x, -n.y, n.z);
    return float3(-n.x, -n.y, -n.z);
}

float point_shadow_compare(
    float2 uv,
    float4 rect,
    float4 receiverPlane,
    float bias
) {
    uint width;
    uint height;
    shadowAtlas.GetDimensions(width, height);
    const float2 dimensions = float2(width, height);
    const int2 firstPixel = int2(rect.zw * dimensions);
    const int2 tileSize = int2(rect.xy * dimensions);
    const int2 lastPixel = firstPixel + tileSize - 1;
    const float2 position = uv * float2(tileSize) + float2(firstPixel) - 0.5;
    const int2 base = int2(floor(position));
    const float2 fraction = frac(position);
    float visibility = 0.0;
    // The same four texels as bilinear PCF, each compared against the depth
    // of the receiver plane on its own ray, rather than the center ray.
    [unroll]
    for (int y = 0; y < 2; ++y) {
        [unroll]
        for (int x = 0; x < 2; ++x) {
            const int2 pixel = clamp(base + int2(x, y), firstPixel, lastPixel);
            const float2 localUv = (float2(pixel - firstPixel) + 0.5) / float2(tileSize);
            const float3 ray = float3((localUv * 2.0 - 1.0) / pointProjectionScale, 1.0);
            const float denominator = dot(receiverPlane.xyz, ray);
            float sampleVisibility = 1.0;
            // A neighboring ray beyond the receiver's horizon cannot hit it.
            if (receiverPlane.w * denominator > 0.0) {
                const float receiverDepth = receiverPlane.w * length(ray) / denominator;
                const float storedDepth = shadowAtlas.Load(int3(pixel, 0));
                sampleVisibility = receiverDepth - bias <= storedDepth ? 1.0 : 0.0;
            }
            const float2 weight = float2(
                x == 0 ? 1.0 - fraction.x : fraction.x,
                y == 0 ? 1.0 - fraction.y : fraction.y
            );
            visibility += sampleVisibility * weight.x * weight.y;
        }
    }
    return visibility;
}

float point_face_shadow(
    float3 direction,
    int face,
    int firstFace,
    float4 receiverPlane,
    float bias,
    float texel,
    float softness
) {
    const float2 uv = point_shadow_uv_for_face(direction, face);
    const float4 rect = pointShadowAtlasRects[firstFace + face];
    receiverPlane.xyz = point_face_normal(receiverPlane.xyz, face);
    if (softness <= 0.0001) {
        return point_shadow_compare(uv, rect, receiverPlane, bias);
    }
    // Keep every bilinear tap inside the tile, including the half-texel footprint.
    const float2 edge = min(uv, 1.0 - uv);
    const float radius = min(texel * (0.75 + softness * 1.5),
        max(0.0, min(edge.x, edge.y) - 0.5 * texel));
    // Probe the perimeter and center before resolving the penumbra.
    static const int order[16] = {0, 1, 7, 13, 15, 2, 3, 4, 5, 6, 8, 9, 10, 11, 12, 14};
    float visibility = 0.0;
    [loop]
    for (int sampleIndex = 0; sampleIndex < 16; ++sampleIndex) {
        visibility += point_shadow_compare(
            uv + shadowPoissonDisk[order[sampleIndex]] * radius,
            rect, receiverPlane, bias
        );
        if (sampleIndex == 4 && (visibility <= 0.0 || visibility >= 4.99999))
            return visibility > 0.0 ? 1.0 : 0.0;
    }
    return visibility * (1.0 / 16.0);
}

float projected_face_shadow(
    int lightIndex,
    int projectedFace,
    float3 offsetPosition,
    float3 normal,
    float slope,
    float texel,
    out bool valid
) {
    valid = false;
    const float4 clip = mul(
        shadowMatrices[projectedFace],
        float4(offsetPosition, 1.0)
    );
    if (clip.w <= 0.0001) return 1.0;
    const float3 ndc = clip.xyz / clip.w;
    const float2 uv = float2(ndc.x * 0.5 + 0.5, 0.5 - ndc.y * 0.5);
    if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0
        || ndc.z < 0.0 || ndc.z > 1.0) return 1.0;
    valid = true;
    const float bias = shadowSettings[lightIndex].y * (0.25 + slope * 0.75);
    const bool sun = shadowSlots[lightIndex].z < 0.5;
    float2 depthGradient = 0.0;
    if (sun) {
        // Sun cascades are orthographic. Evaluate the sloping receiver at
        // each filter tap instead of comparing every tap at the center depth.
        const float3 rowX = shadowMatrices[projectedFace][0].xyz;
        const float3 rowY = shadowMatrices[projectedFace][1].xyz;
        const float3 rowZ = shadowMatrices[projectedFace][2].xyz;
        const float normalZ = dot(normal, rowZ);
        if (abs(normalZ) > 1e-7) {
            depthGradient = float2(
                -2.0 * dot(normal, rowX) / dot(rowX, rowX),
                 2.0 * dot(normal, rowY) / dot(rowY, rowY)
            ) * (dot(rowZ, rowZ) / normalZ);
            depthGradient = clamp(depthGradient, -4.0, 4.0);
        }
    }
    return pcss_shadow(
        uv,
        shadowAtlasRects[projectedFace],
        ndc.z,
        bias,
        texel,
        shadowSlots[lightIndex].w,
        depthGradient,
        texel * (sun ? max(1.0, 2.0 * shadowSlots[lightIndex].w) : 1.0),
        sun
    );
}

float shadow_visibility(
    int lightIndex,
    float3 worldPosition,
    float3 normal,
    float3 lightDirection,
    bool specialized
) {
    const float4 settings = shadowSettings[lightIndex];
    if (settings.x < 0.5) return 1.0;
    const int firstFace = (int)shadowSlots[lightIndex].x;
    const float texel = max(settings.z, 0.00001);
    const float normalLightDot = saturate(dot(normal, lightDirection));
    const float slope = 1.0 - normalLightDot;
    const float3 offsetPosition = worldPosition + normal * settings.w * slope;
    if (!specialized && settings.x > 1.5) {
        const float3 toFragment = offsetPosition - lights[lightIndex].positionReach.xyz;
        const float distanceToLight = length(toFragment);
        const float range = max(lights[lightIndex].positionReach.w, 0.0001);
        if (distanceToLight <= 0.0001 || distanceToLight >= range) return 1.0;
        const float bias = settings.y * (0.2 + slope * 0.8);
        const float4 receiverPlane = float4(normal, dot(normal, toFragment) / range);
        const float softness = shadowSlots[lightIndex].w;
        const float3 absoluteDirection = abs(toFragment);
        const float dominant = max(
            absoluteDirection.x,
            max(absoluteDirection.y, absoluteDirection.z)
        );
        // A clamped sample outside a face follows a different ray and can
        // hit a nearby riser. Fade neighbours in only inside the true overlap.
        const float limit = pointProjectionScale / (1.0 - texel);
        const float3 ratios = absoluteDirection / dominant;
        float visibility = 0.0;
        float totalWeight = 0.0;
        [loop]
        for (int axis = 0; axis < 3; ++axis) {
            if (ratios[axis] <= limit) continue;
            const float weight = smoothstep(limit, 1.0, ratios[axis]);
            const int face = axis * 2 + (toFragment[axis] >= 0.0 ? 0 : 1);
            visibility += weight * point_face_shadow(
                toFragment, face, firstFace, receiverPlane, bias, texel, softness
            );
            totalWeight += weight;
        }
        // The dominant face always contributes with unit weight.
        return visibility / totalWeight;
    }
    int projectedFace = firstFace;
    const int faceCount = (int)shadowSlots[lightIndex].y;
    const bool cascaded = !specialized && shadowSlots[lightIndex].z < 0.5 && faceCount > 1;
    float viewDepth = 0.0;
    if (cascaded) {
        viewDepth = dot(
            offsetPosition - cameraPosition.xyz,
            shadowCameraForward.xyz
        );
        [unroll]
        for (int cascade = 0; cascade < 3; ++cascade) {
            if (cascade + 1 < faceCount
                && viewDepth > shadowProjectedDepths[projectedFace].y) {
                projectedFace++;
            }
        }
    }
    bool primaryValid;
    float visibility = projected_face_shadow(
        lightIndex, projectedFace, offsetPosition, normal, slope, texel, primaryValid
    );
    if (cascaded && projectedFace + 1 < firstFace + faceCount) {
        const float2 split = shadowProjectedDepths[projectedFace].xy;
        const float blendWidth = max((split.y - split.x) * 0.08, 0.0001);
        const float blendStart = split.y - blendWidth;
        if (viewDepth > blendStart) {
            bool nextValid;
            const float nextVisibility = projected_face_shadow(
                lightIndex,
                projectedFace + 1,
                offsetPosition,
                normal,
                slope,
                texel,
                nextValid
            );
            if (nextValid) {
                const float blend = smoothstep(
                    blendStart, split.y, viewDepth
                );
                visibility = lerp(visibility, nextVisibility, blend);
            }
        }
    }
    return visibility;
}

float3 evaluate_light(
    int lightIndex,
    LightData light,
    float3 position,
    float3 normal,
    float3 shadowNormal,
    float3 viewDirection,
    float3 albedo,
    float metallic,
    float roughness,
    float coatRoughness,
    bool specialized,
    bool localPoint
) {
    float3 lightDirection;
    float attenuation = 1.0;
    const float kind = specialized ? (localPoint ? 1.0 : 0.0) : light.colorType.w;
    if (kind < 0.5) {
        lightDirection = normalize(-light.directionIntensity.xyz);
    } else {
        const float3 delta = light.positionReach.xyz - position;
        const float distanceToLight = length(delta);
        if (distanceToLight <= 0.0001) return 0.0;
        lightDirection = delta / distanceToLight;
        if (specialized || kind < 1.5) {
            const float radius = max(light.projection.w, 0.0001);
            const float fade = max(light.anglesFalloffSoftness.z, 0.0001);
            attenuation = 1.0 - smoothstep(radius, radius + fade, distanceToLight);
        } else if (kind < 2.5) {
            attenuation = distance_attenuation(
                distanceToLight,
                light.positionReach.w,
                light.anglesFalloffSoftness.z
            ) * projector_attenuation(light, -delta);
        } else {
            attenuation = projector_attenuation(light, -delta);
        }
    }
    float cosine = dot(normal, lightDirection);
    const float normalLight = saturate(cosine);
    // Thin leaves pass diffuse light from the back and soften the terminator.
    float transmission = specialized ? 0.0 : saturate(textureRotationsB.w) * (1.0 - metallic);
    float diffuseLight = lerp(normalLight, 0.25 + 0.75 * abs(cosine), transmission);
    if (diffuseLight <= 0.0 || attenuation <= 0.0) return 0.0;
    const float visibility = localPoint ? 1.0 : shadow_visibility(
        lightIndex,
        position,
        kind > 0.5 && kind < 1.5 ? shadowNormal : normal,
        lightDirection, specialized
    );
    if (visibility <= 0.0) return 0.0;
    const float3 halfDirection = normalLight > 0.0 ? normalize(viewDirection + lightDirection) : normal;
    const float3 reflectance = lerp(0.04, albedo, metallic);
    const float distribution = distribution_ggx(normal, halfDirection, roughness);
    const float geometry = geometry_schlick(saturate(dot(normal, viewDirection)), roughness) *
        geometry_schlick(normalLight, roughness);
    const float3 fresnel = fresnel_schlick(
        saturate(dot(halfDirection, viewDirection)),
        reflectance
    );
    const float3 specular = distribution * geometry * fresnel /
        max(4.0 * saturate(dot(normal, viewDirection)) * normalLight, 0.0001);
    const float3 diffuse = (1.0 - fresnel) * (1.0 - metallic) * albedo / pbrPi;
    float3 response = diffuse * diffuseLight + specular * normalLight;
    [branch] if (finish.y > 0.0 && normalLight > 0.0) {
        float r = coatRoughness;
        float nv = saturate(dot(normal, viewDirection));
        float weight = saturate(finish.y) * fresnel_schlick(saturate(dot(halfDirection, viewDirection)), 0.04).x;
        float coat = distribution_ggx(normal, halfDirection, r) *
            geometry_schlick(nv, r) * geometry_schlick(normalLight, r) / max(4.0 * nv, 0.0001);
        response = lerp(response, coat.xxx, weight);
    }
    return response * light.colorType.rgb * light.directionIntensity.w * attenuation * visibility;
}

// Approximate one diffuse bounce from a horizontal plane. Interpolate
// sun visibility on a world-anchored lattice so camera motion cannot move it.
float3 sun_ground_bounce(int slot, float3 position, float3 normal) {
    float radius = sunVolume.w;
    float height = position.y - sunVolume.z;
    float incidence = saturate(-normalize(lights[slot].directionIntensity.xyz).y);
    float facing = saturate(0.5 - 0.5 * normal.y);
    if (radius <= 0.0 || height < 0.0 || height >= 8.0 * radius ||
        incidence * facing <= 0.001 || shadowSettings[slot].x < 0.5 ||
        shadowSlots[slot].y != 1.0) return 0.0;

    int face = (int)shadowSlots[slot].x;
    float2 footprint = position.xz / radius + normal.xz * (1.0 + min(height / radius, 2.0) * 0.5);
    float2 blend = smoothstep(0.0, 1.0, frac(footprint));
    float visibility = 0.0;
    [unroll]
    for (int i = 0; i < 4; ++i) {
        float2 corner = float2(i & 1, i >> 1);
        float2 xz = (floor(footprint) + corner) * radius;
        float3 ndc = mul(shadowMatrices[face], float4(xz.x, sunVolume.z, xz.y, 1.0)).xyz;
        float2 uv = ndc.xy * float2(0.5, -0.5) + 0.5;
        if (all(saturate(uv) == uv) && ndc.z >= 0.0 && ndc.z <= 1.0) {
            float2 w = lerp(1.0 - blend, blend, corner);
            visibility += w.x * w.y * atlas_shadow_compare(uv, shadowAtlasRects[face],
                shadowSettings[slot].z, ndc.z - shadowSettings[slot].y);
        }
    }
    float falloff = exp2(-height / radius) * (1.0 - smoothstep(6.0, 8.0, height / radius));
    return lights[slot].colorType.rgb * lights[slot].directionIntensity.w * saturate(sunGroundAlbedo.rgb)
        * (incidence * visibility * facing * falloff / pbrPi);
}

// Single scattering along the visible segment. For a single orthographic
// sun map the ray is affine in atlas space, so project only its endpoints.
float sun_scattering(int slot, float3 position, float3 viewDirection, float2 pixel, float jitter, float budget) {
    if (shadowSettings[slot].x < 0.5 || shadowSlots[slot].y != 1.0) return 0.0;
    int face = (int)shadowSlots[slot].x;
    float3 start = mul(shadowMatrices[face], float4(cameraPosition.xyz, 1.0)).xyz;
    float3 end = mul(shadowMatrices[face], float4(position, 1.0)).xyz;
    float rayLength = length(cameraPosition.xyz - position);
    float depth = lightingSettings.y * rayLength;
    float mu = dot(viewDirection, normalize(lights[slot].directionIntensity.xyz));
    float forward = saturate(mu);
    float phase = 0.25 + 0.75 * forward * forward * forward;
    int steps = (int)clamp(ceil(depth * 512.0), 6.0, 32.0);
    float offset = 0.5;
    float transmission = 1.0;
    float weight = (1.0 - exp(-depth)) / float(steps);
    if (sunVolume.x > 0.0) {
        // Stratify the visible segment in world units. A fixed interleaved
        // gradient breaks up bands from repeated skylight bars without flicker.
        steps = (int)clamp(ceil(rayLength / sunVolume.x), 1.0, budget);
        offset = frac(jitter + 52.9829189 * frac(dot(floor(pixel), float2(0.06711056, 0.00583715))));
        transmission = exp(-depth / float(steps));
        weight = 1.0 - transmission;
        // Henyey-Greenstein phase, normalized over the sphere.
        float g = clamp(sunVolume.y, -0.9, 0.9);
        float denom = max(1.0 + g * g - 2.0 * g * mu, 0.01);
        phase = (1.0 - g * g) / (4.0 * pbrPi * denom * sqrt(denom));
    }
    float3 stepRay = (end - start) / float(steps);
    float visibility = 0.0;
    // Orthographic shadow space is affine. When both endpoints are in
    // the light frustum, every sample lies in it too.
    const float4 rect = shadowAtlasRects[face];
    const float texel = shadowSettings[slot].z;
    float3 lo = min(start,end), hi = max(start,end);
    int i = 0;
    [branch] if (all(lo >= float3(-1,-1,0)) && all(hi <= 1.0)) {
        // Four independent comparisons per group, integrated in ray order.
        [loop] for (; i + 3 < steps; i += 4) {
            float4 taps;
            [unroll] for (int lane = 0; lane < 4; ++lane) {
                float3 ndc = start + stepRay * (i + lane + offset);
                float2 uv = ndc.xy * float2(0.5,-0.5) + 0.5;
                taps[lane] = atlas_shadow_compare(uv,rect,texel,ndc.z);
            }
            [unroll] for (int k = 0; k < 4; ++k) {
                visibility += weight * taps[k];
                weight *= transmission;
            }
        }
    }
    // Remaining samples and rays crossing the light frustum.
    [loop] for (; i < steps; ++i) {
        float3 ndc = start + stepRay * (i + offset);
        float2 uv = ndc.xy * float2(0.5, -0.5) + 0.5;
        if (all(saturate(uv) == uv) && ndc.z >= 0.0 && ndc.z <= 1.0)
            visibility += weight * atlas_shadow_compare(uv,rect,texel,ndc.z);
        weight *= transmission;
    }
    return phase * visibility;
}

struct RayVertex {
    float4 world : TEXCOORD0;
    float4 position : SV_Position;
};

RayVertex ray_vertex(uint id : SV_VertexID) {
    RayVertex output;
    output.position = float4(id == 1 ? 3.0 : -1.0, id == 2 ? 3.0 : -1.0, 0.0, 1.0);
    // Inverse VP with clip W=1 gives a ray per unit of linear eye depth.
    output.world = mul(viewProjection, float4(output.position.xy, 0.5, 1.0));
    return output;
}

// Short sun ray in eye space. Reject taps on the receiver plane and
// large depth gaps that could be unrelated foreground silhouettes.
float sun_contact(float4 surface, float2 pixel, float2 extent) {
    float3 light = materialSurface.xyz;
    float reach = materialSurface.w;
    float2 focal = materialEmission.x * float2(1,-1);
    float2 slope = (pixel - 0.5 * extent) / focal;
    float3 normal = dot(surface.xyz, float3(-slope,1)) < 0 ? -surface.xyz : surface.xyz;
    float facing = dot(normal, light);
    if (facing <= 0.0) return 0.0;
    float bias = max(0.002, 0.0012 * surface.w);
    float2 travel = (light.xy + slope * light.z) * focal;
    float shadow = 0.0;
    [unroll] for (int i = 1; i < 6; ++i) {
        float t = i / 6.0;
        float distance = reach * t * t;
        float depth = surface.w - light.z * distance;
        float2 offset = round(travel * distance / max(depth,0.001));
        float2 uv = (pixel + offset) / extent;
        float z = albedoMap.SampleLevel(albedoSampler,uv,0).w;
        float gap = depth - z;
        float3 delta = float3(offset * z / focal + slope * (z-surface.w),surface.w-z);
        float thickness = reach * 0.45;
        if (depth > 0 && z > 0 && all(uv >= 0) && all(uv < 1) &&
            gap > bias && dot(normal,delta) > bias && dot(offset,offset) > 0) {
            float coverage = 1.0 - smoothstep(thickness * 0.5, thickness, gap);
            shadow = max(shadow, coverage * (1.0 - t*t));
        }
    }
    return shadow * smoothstep(0.0,0.22,facing) * 0.7;
}

// Reuse forward bindings t1 (positions), t2 (raw AO), b2 (slot, AO enabled).
float4 ray_main(RayVertex input) : SV_Target0 {
    uint w, h;
    albedoMap.GetDimensions(w, h);
    float2 uv = input.position.xy / float2(w, h);
    float4 surface = albedoMap.SampleLevel(albedoSampler, uv, 0);
    float depth = surface.w;
    if (depth <= 0.0) return 0.0;
    float ao = 0.0;
    [branch] if (toneMappingSettings.y > 0.5 && toneMappingComparison.z < 1.0) {
        float2 texel = 1.0 / float2(w,h);
        ao = filter_occlusion(normalMap, normalSampler, input.position.xy * texel, texel).x;
    }
    float3 ray = input.world.xyz - cameraPosition.xyz * input.world.w;
    float3 world = cameraPosition.xyz + depth * ray;
    float historyWeight = 0.0;
    float2 priorEffects = 0.0; // ambient occlusion and scattering
    // Identical projections map each pixel to its own texel centre. Still
    // reject changed depths when objects move under a stationary camera.
    [branch] if (toneMappingComparison.y > 0.5) {
        float3 previous = metallicRoughnessMap.SampleLevel(metallicRoughnessSampler, uv, 0).rgb;
        float support = saturate(1.0 - abs(previous.g - depth) / max(0.025, depth * 0.012));
        priorEffects = previous.rb;
        historyWeight = previous.g > 0.0 ? toneMappingSettings.z * saturate(support * 1.1) : 0.0;
    } else if (toneMappingSettings.z > 0.0) {
        // Previous view-projection columns occupy the unused material transforms.
        float4 clip = albedoTransform * world.x + normalTransform * world.y +
            metallicRoughnessTransform * world.z + occlusionTransform;
        float2 prior = clip.xy / max(clip.w, 1e-5) * float2(0.5,-0.5) + 0.5;
        if (clip.w > 0.0 && all(prior >= 0.0) && all(prior < 1.0)) {
            // Reject each depth separately before interpolating. A thin foreground
            // object must not pull light across a newly exposed silhouette.
            float2 extent = float2(w, h);
            float2 p = prior * extent - 0.5;
            float2 f = frac(p);
            float support = 0.0;
            [unroll] for (int i = 0; i < 4; ++i) {
                float2 corner = float2(i & 1, i >> 1);
                float2 coord = (floor(p) + corner + 0.5) / extent;
                float3 previous = metallicRoughnessMap.SampleLevel(metallicRoughnessSampler, coord, 0).rgb;
                float2 spatial = lerp(1.0 - f, f, corner);
                float valid = saturate(1.0 - abs(previous.g - clip.w) / max(0.025, clip.w * 0.012));
                float weight = previous.g > 0.0 ? spatial.x * spatial.y * valid : 0.0;
                priorEffects += previous.rb * weight;
                support += weight;
            }
            priorEffects /= max(support, 1e-5);
            historyWeight = toneMappingSettings.z * saturate(support * 1.1);
        }
    }
    // A fixed screen map guarantees the same receiver for each stratum.
    // The scattering history can still be invalidated by a change of sun.
    if (toneMappingComparison.z > 0.0) {
        ao = lerp(ao, priorEffects.x, toneMappingComparison.z);
    } else if (toneMappingSettings.y > 0.5) {
        float change = priorEffects.x - ao;
        float trust = 1.0 - smoothstep(0.18, 0.38, abs(change));
        float weight = toneMappingComparison.y > 0.5 ? 0.5 * historyWeight : min(0.72, historyWeight);
        ao += change * trust * weight;
    }
    // Spend fewer samples only where history covers most of the footprint.
    // Keep the entire camera-to-surface segment and its optical thickness.
    float budget = sunGroundAlbedo.w;
    if (historyWeight >= 0.6 && toneMappingComparison.x > 0.0)
        budget = min(budget, toneMappingComparison.x);
    float scattering = sun_scattering((int)toneMappingSettings.x, world, -normalize(ray),
        input.position.xy, historyWeight > 0.0 ? toneMappingSettings.w : 0.0, budget);
    scattering = lerp(scattering, priorEffects.y, historyWeight);
    float contact = 0.0;
    [branch] if (materialSurface.w > 0.0)
        contact = sun_contact(surface,input.position.xy,float2(w,h));
    return float4(ao, depth, scattering, contact);
}

// A bilinear footprint with independent depth rejection per tap. Leave
// subpixel foreground geometry to the exact integrator if no tap survives.
float2 reconstruct_rays(VertexOutput input, out float visibility) {
    uint w, h;
    ambientMap.GetDimensions(w, h);
    float depth = rcp(input.position.w);
    float2 extent = float2(w, h);
    float2 pixel = input.screen * input.position.w * extent - 0.5;
    float2 f = frac(pixel);
    float3 sum = 0.0;
    float blocked = 0.0;
    [unroll] for (int i = 0; i < 4; ++i) {
        float2 offset = float2(i & 1, i >> 1);
        float2 uv = (floor(pixel) + offset + 0.5) / extent;
        float4 tap = ambientMap.SampleLevel(ambientSampler, uv, 0);
        float2 spatial = lerp(1.0 - f, f, offset);
        float match = saturate(1.0 - abs(tap.g - depth) / max(depth * 0.025, 0.01));
        float weight = tap.g > 0.0 ? spatial.x * spatial.y * match : 0.0;
        sum += float3(tap.ba, 1.0) * weight;
        // Reject unrelated depths before interpolation. A silhouette
        // must not invalidate the other three visibility samples.
        blocked += tap.r * weight;
    }
    // A tilted receiver loses some depth support even on a continuous
    // surface. Normalize that footprint, but fade isolated silhouette taps
    // instead of letting one weak match carry the entire pixel.
    visibility = 1.0 - blocked / max(0.5, sum.z);
    return sum.z > 0.001 ? sum.xy / sum.z : float2(-1.0,0.0);
}

float3 tone_map(float3 color) {
    if (toneMappingSettings.x < -0.5) return max(color, 0.0);
    color = max(color, 0.0) * exp2(toneMappingSettings.y);
    if (toneMappingSettings.x < 0.5) return saturate(color);
    if (toneMappingSettings.x < 1.5) {
        const float whitePoint = toneMappingSettings.z;
        const float luminance = dot(color, float3(0.2126, 0.7152, 0.0722));
        if (luminance <= 0.000001) return 0.0;
        float mappedLuminance;
        if (whitePoint > 0.0) {
            mappedLuminance = (luminance *
                (1.0 + luminance / (whitePoint * whitePoint))) /
                (1.0 + luminance);
        } else {
            mappedLuminance = luminance / (1.0 + luminance);
        }
        color = saturate(color * (mappedLuminance / luminance));
    } else {
        color = saturate((color * (2.51 * color + 0.03)) /
            (color * (2.43 * color + 0.59) + 0.14));
    }
    const float3 low = color * 12.92;
    const float3 high = 1.055 * pow(color, 1.0 / 2.4) - 0.055;
    return float3(
        color.r <= 0.0031308 ? low.r : high.r,
        color.g <= 0.0031308 ? low.g : high.g,
        color.b <= 0.0031308 ? low.b : high.b
    );
}

// Reject samples across silhouettes when upsampling the half-size buffer.
float ambient_visibility(VertexOutput input) {
    const float2 uv = input.screen * input.position.w;
    const float depth = rcp(input.position.w);
    const float2 sampleAO = ambientMap.SampleLevel(ambientSampler, uv, 0).rg;
    const float agreement = saturate(1.0 - abs(sampleAO.y - depth) / max(depth * 0.03, 0.025));
    return 1.0 - sampleAO.x * agreement;
}

// Continuous world-space colour variation for static surfaces. Attenuate
// each octave before its cells become smaller than the pixel footprint.
float grain_hash(float3 p) {
    p += dot(p, p.yzx + 33.33);
    return frac((p.x + p.y) * p.z) - 0.5;
}

float grain(float3 p) {
    float3 cell = floor(p);
    float3 f = frac(p);
    f = f * f * (3.0 - 2.0 * f);
    // Eight corners share just two values on each axis.
    const float3 scale = float3(0.1031, 0.1030, 0.0973);
    const float3 lo = frac(cell * scale);
    const float3 hi = frac((cell + 1.0) * scale);
    float2 layers;
    [unroll]
    for (int i = 0; i < 2; ++i) {
        float z = i == 0 ? lo.z : hi.z;
        layers[i] = lerp(
            lerp(grain_hash(float3(lo.xy,z)), grain_hash(float3(hi.x,lo.y,z)), f.x),
            lerp(grain_hash(float3(lo.x,hi.y,z)), grain_hash(float3(hi.xy,z)), f.x), f.y);
    }
    return lerp(layers.x, layers.y, f.z);
}

float4 shade_surface(VertexOutput input, bool frontFace, bool allowClip, bool ssao, bool localProbe, bool specialized, bool sunProbe = false) {
    // Uniform per draw. Absent maps have neutral values.
    const uint flags = (uint)materialSettings.w;
    const float2 albedoUv = transformed_uv(
        input.uv,
        albedoTransform,
        textureRotationsA.x
    );
    float4 sampledAlbedo = 1.0;
    [branch] if (specialized || (flags & 4u) != 0u) sampledAlbedo = albedoMap.Sample(albedoSampler, albedoUv);
    const bool canvasPanel = !specialized && textureRotationsB.y > 0.5;
    if (canvasPanel) {
        sampledAlbedo.rgb = sampledAlbedo.a > 0.000001
            ? sampledAlbedo.rgb / sampledAlbedo.a
            : float3(0.0, 0.0, 0.0);
    }
    const float4 surfaceColor = input.color * sampledAlbedo;
    const float alphaMode = materialSettings.x;
    if (allowClip && alphaMode > 0.5 && alphaMode < 1.5) {
        clip(surfaceColor.a - materialSettings.y);
    }
    float alpha = surfaceColor.a;
    if (alphaMode < 1.5) alpha = 1.0;
    float3 geometryNormal = normalize(input.worldNormal);
    const bool doubleSided = !specialized && (flags & 1u) != 0u;
    if (doubleSided && !frontFace) geometryNormal = -geometryNormal;
    const float2 normalUv = transformed_uv(
        input.uv,
        normalTransform,
        textureRotationsA.y
    );
    float3 normal = geometryNormal;
    [branch] if (specialized || (flags & 8u) != 0u) normal = mapped_normal(
        input.worldPosition,
        geometryNormal,
        normalUv,
        materialSettings.z
    );
    // Derivatives describe the rasterized triangle plane even with smoothed or
    // normal-mapped shading normals. Compute them before divergent light tests.
    float3 shadowNormal = cross(ddx(input.worldPosition), ddy(input.worldPosition));
    const float planeLengthSquared = dot(shadowNormal, shadowNormal);
    shadowNormal = planeLengthSquared > 1e-20
        ? shadowNormal * rsqrt(planeLengthSquared) : geometryNormal;
    if (dot(shadowNormal, geometryNormal) < 0.0) shadowNormal = -shadowNormal;
    const float3 viewDirection = normalize(cameraPosition.xyz - input.worldPosition);
    const float2 metallicRoughnessUv = transformed_uv(
        input.uv,
        metallicRoughnessTransform,
        textureRotationsA.z
    );
    float4 sampledMetallicRoughness = 1.0;
    [branch] if (specialized || (flags & 16u) != 0u) sampledMetallicRoughness = metallicRoughnessMap.Sample(
        metallicRoughnessSampler,
        metallicRoughnessUv
    );
    const float metallic = saturate(materialSurface.x * sampledMetallicRoughness.b);
    float roughness = clamp(
        materialSurface.y * sampledMetallicRoughness.g,
        0.04,
        1.0
    );
    const float2 occlusionUv = transformed_uv(
        input.uv,
        occlusionTransform,
        textureRotationsA.w
    );
    // Keep t4 and t5 in the reflected sampler layout even for sun_probe_main.
    // Packed ORM and absent emission skip both reads via draw-uniform flags.
    float sampledOcclusion = 1.0;
    [branch] if (finish.w > 0.5) sampledOcclusion = sampledMetallicRoughness.r;
    else if (flags & 32u) sampledOcclusion = occlusionMap.Sample(
        occlusionSampler,
        occlusionUv
    ).r;
    float occlusion = saturate(
        1.0 + materialSurface.z * (sampledOcclusion - 1.0)
    );
    float3 albedo = surfaceColor.rgb;
    if (textureRotationsB.z > 0.0 || finish.x > 0.0) {
        float3 p = input.worldPosition;
        float footprint = length(fwidth(p));
        float variation = grain(p * 0.65) * (1.0 - smoothstep(0.6, 1.5, footprint))
            + 0.65 * grain(p * 5.3) * (1.0 - smoothstep(0.08, 0.2, footprint));
        [branch] if (footprint < 0.03)
            variation += 0.4 * grain(p * 33.0) * (1.0 - smoothstep(0.012, 0.03, footprint));
        albedo *= max(0.0, 1.0 + saturate(textureRotationsB.z) * variation);
        roughness = clamp(roughness * (1.0 + saturate(finish.x) * variation), 0.04, 1.0);
    }
    // A height gradient changes the light response without dirtying the albedo.
    if (!specialized && cameraPosition.w > 0.0) {
        float3 p = input.worldPosition;
        float fade = 1.0 - smoothstep(0.018, 0.08, length(fwidth(p)));
        float height = (grain(p * 6.5) + 0.27 * grain(p * 27.0)) * 0.009;
        float3 dx = cross(ddy(p), normal);
        float3 dy = cross(normal, ddx(p));
        float determinant = dot(ddx(p), dx);
        float3 gradient = (dx * ddx(height) + dy * ddy(height)) *
            sign(determinant) / max(abs(determinant), 1e-10);
        normal = normalize(normal - gradient * fade * saturate(cameraPosition.w));
    }
    if (!specialized && materialEmission.w > 0.0) {
        float2 p = input.worldPosition.xz;
        float phase = lightingSettings.z;
        float wave = sin(dot(p, float2(1.6, 0.75)) - phase) *
                     sin(dot(p, float2(-0.4, 1.2)) - phase * 0.5);
        normal = normalize(normal + float3(0.13, 0.0, 0.04) * wave * saturate(materialEmission.w));
    }
    const bool unlit = !specialized && (flags & 2u) != 0u;
    if (unlit) {
        const float3 mapped = tone_map(albedo);
        return float4(
            canvasPanel && alphaMode > 1.5 ? mapped * alpha : mapped,
            alpha
        );
    }
    // Estimate the normal spread over this pixel before the per-light branches.
    // Broaden the GGX lobes where normal detail would otherwise sparkle.
    float coatRoughness = clamp(finish.z, 0.08, 1.0);
    if (finish.x > 0.0 || finish.y > 0.0) {
        float3 nx = ddx(normal), ny = ddy(normal);
        float variance = min(0.012, 0.15 * (dot(nx, nx) + dot(ny, ny)));
        float2 slopes = float2(roughness * roughness, coatRoughness * coatRoughness);
        float2 filtered = sqrt(sqrt(saturate(slopes * slopes + variance)));
        roughness = filtered.x;
        coatRoughness = filtered.y;
    }
    // Resolve the combined screen map before entering the light loop.
    float2 reduced = float2(-1.0,0.0);
    if (ssao) {
        if ((flags >> 7) != 0u && materialSettings.x < 1.5) {
            float visibility;
            reduced = reconstruct_rays(input, visibility);
            occlusion *= visibility;
        } else occlusion *= ambient_visibility(input);
    }
    const float3 reflectance = lerp(0.04, albedo, metallic);
    const float3 ambientMaterial = albedo * (1.0 - metallic) +
        reflectance * (1.0 - roughness * 0.5);
    float3 color = ambientMaterial * ambientLight.rgb * ambientLight.a * occlusion;
    [branch] if (volumeGrid.y > 0.0 && metallic < 1.0)
        color += indirect_light(input.worldPosition, geometryNormal) * albedo * (1.0-metallic) * occlusion;
    color += evaluate_environment(
        sunProbe, localProbe, input.worldPosition,
        normal,
        viewDirection,
        albedo,
        metallic,
        roughness, coatRoughness
    ) * occlusion;
    // Approximate diffuse ground reflection around a level outdoor floor.
    if (lightingSettings.w > 0.0) {
        float falloff = exp2(-abs(input.worldPosition.y) * 0.55) * saturate(0.5 - 0.5 * normal.y);
        color += albedo * (1.0 - metallic) * occlusion * float3(1.0, 0.83, 0.54)
            * (lightingSettings.w * falloff);
    }
    const int count = min((int)lightingSettings.x, 16);
    // Build the cheap reach mask separately from the divergent shadow loop.
    uint mask = (1u << count) - 1u;
    uint points = 0u;
    [unroll]
    for (int slot = 0; slot < (specialized ? 8 : 16); ++slot) {
        if (slot < count && lights[slot].colorType.w == 1.0) {
            const float3 delta = lights[slot].positionReach.xyz - input.worldPosition;
            const float reach = lights[slot].positionReach.w + 0.0001;
            if (specialized) {
                mask &= ~(1u << slot);
                if (dot(delta, delta) <= reach * reach) points |= 1u << slot;
            } else if (dot(delta, delta) > reach * reach) mask &= ~(1u << slot);
        }
    }
    // Only the local lights diverge across neighbouring pixels. Keep the
    // expensive sun path uniform and out of the unshadowed point loop.
    while (points != 0u) {
        const int pointIndex = firstbitlow(points);
        points &= points - 1u;
        color += evaluate_light(pointIndex, lights[pointIndex], input.worldPosition, normal,
            shadowNormal, viewDirection, albedo, metallic, roughness, coatRoughness, true, true);
    }
    // The reduced-ray slot identifies the only sun in this variant.
    // Point lights were handled above, so no second iteration is needed.
    if (sunProbe) mask = 1u << ((flags >> 7) - 1u);
    while (mask != 0u) {
        const int index = firstbitlow(mask);
        mask = sunProbe ? 0u : (mask & (mask - 1u));
        float contact = 0.0;
        if (lightingSettings.y > 0.0 && environmentSunShape.z > 0.5 &&
            lights[index].colorType.w < 0.5 && materialSettings.x < 1.5) {
            float amount = -1.0;
            if (sunProbe || (ssao && (flags >> 7) == uint(index + 1))) {
                amount = reduced.x;
                contact = reduced.y;
            }
            [branch] if (amount < 0.0)
                amount = sun_scattering(index, input.worldPosition, viewDirection, input.position.xy, 0.0, sunGroundAlbedo.w);
            color += lights[index].colorType.rgb * lights[index].directionIntensity.w * amount;
        }
        if (!sunProbe && lights[index].colorType.w < 0.5 && any(sunGroundAlbedo.rgb > 0.0) && metallic < 1.0) {
            color += sun_ground_bounce(index, input.worldPosition, geometryNormal)
                * albedo * (1.0 - metallic) * occlusion;
        }
        color += (1.0 - contact) * evaluate_light(
            index,
            lights[index],
            input.worldPosition,
            normal,
            shadowNormal,
            viewDirection,
            albedo,
            metallic,
            roughness, coatRoughness, specialized, false
        );
    }
    const float2 emissionUv = transformed_uv(
        input.uv,
        emissionTransform,
        textureRotationsB.x
    );
    float3 sampledEmission = 1.0;
    [branch] if (flags & 64u) sampledEmission = emissionMap.Sample(emissionSampler, emissionUv).rgb;
    color += materialEmission.rgb * sampledEmission * materialSurface.w;
    float haze = environmentHorizonGlowColor.a;
    if (environmentSunShape.z > 0.5 && haze > 0.0) {
        float depth = length(cameraPosition.xyz - input.worldPosition) * haze;
        float3 air = lerp(environmentNightHorizon.rgb, environmentDayHorizon.rgb,
            smoothstep(-0.08, 0.18, environmentSunDirectionIntensity.y));
        color = lerp(color, air * environmentDayZenith.a, 1.0 - exp(-depth * depth));
    }
    const float3 mapped = tone_map(color);
    return float4(
        canvasPanel && alphaMode > 1.5 ? mapped * alpha : mapped,
        alpha
    );
}

// Shared vertex entry keeps depth identical to the forward colour pass.
float4 depth_main() : SV_Target0 {
    return 0.0;
}

// Opaque geometry never discards. Let the GPU reject hidden fragments before
// running the material, lighting and shadow calculations.
float4 opaque_main(VertexOutput input, bool frontFace : SV_IsFrontFace) : SV_Target0 {
    return shade_surface(input, frontFace, false, false, false, false);
}

float4 fragment_main(VertexOutput input, bool frontFace : SV_IsFrontFace) : SV_Target0 {
    return shade_surface(input, frontFace, true, false, false, false);
}

float4 occluded_main(VertexOutput input, bool frontFace : SV_IsFrontFace) : SV_Target0 {
    return shade_surface(input, frontFace, false, true, false, false);
}

float4 probe_main(VertexOutput input, bool frontFace : SV_IsFrontFace) : SV_Target0 {
    return shade_surface(input, frontFace, false, probeMaxAO.w > 0.5, true, false);
}

float4 mapped_main(VertexOutput input, bool frontFace : SV_IsFrontFace) : SV_Target0 {
    return shade_surface(input, frontFace, false, true, false, true);
}

float4 mapped_probe_main(VertexOutput input, bool frontFace : SV_IsFrontFace) : SV_Target0 {
    return shade_surface(input, frontFace, false, probeMaxAO.w > 0.5, true, true);
}

// One shadowed sun with a reduced ray map, local probe and packed ORM.
// The renderer excludes SSR, ground bounce and emission textures here.
float4 sun_probe_main(VertexOutput input, bool frontFace : SV_IsFrontFace) : SV_Target0 {
    return shade_surface(input, frontFace, false, true, true, true, true);
}
