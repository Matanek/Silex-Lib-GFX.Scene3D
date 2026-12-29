cbuffer SkyboxUniforms : register(b0, space3) {
    float4x4 inverseViewProjection;
    float4 environmentCameraPosition;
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
    float4 toneMappingSettings;
    float4 toneMappingComparison;
};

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

// Project onto a curved layer so sampling stays finite near the horizon.
float cloud_hash(float2 p) {
    float3 q = frac(p.xyx * float3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return frac((q.x + q.y) * q.z);
}

float cloud_noise(float2 p) {
    float2 cell = floor(p);
    float2 f = frac(p);
    f = f * f * (3.0 - 2.0 * f);
    return lerp(lerp(cloud_hash(cell), cloud_hash(cell + float2(1, 0)), f.x),
                lerp(cloud_hash(cell + float2(0, 1)), cloud_hash(cell + 1.0), f.x), f.y);
}

float cloud_field(float2 p) {
    float sum = 0.0;
    float weight = 0.51;
    [unroll]
    for (int i = 0; i < 6; ++i) {
        sum += weight * cloud_noise(p);
        p = float2(1.62 * p.x + 1.23 * p.y, 1.62 * p.y - 1.23 * p.x) + 13.7;
        weight *= 0.5;
    }
    return sum;
}

float3 clouds(float3 sky, float3 direction, float3 sun, float daylight) {
    float cover = saturate(environmentSunHalo.w);
    if (cover <= 0.0 || direction.y <= 0.01 || daylight <= 0.0) return sky;
    float2 p = direction.xz * (2.4 / sqrt(direction.y * direction.y + 0.045));
    p += float2(environmentSunGlow.w, 3.17);
    float2 drift = float2(environmentSunGlow.w, 0.0);
    float wisps = cloud_field((p - drift * 0.7) * float2(0.86, 3.8) + 7.2);
    sky = lerp(sky, float3(0.86, 0.91, 1.0) * environmentDayZenith.a,
        smoothstep(0.55, 0.81, wisps) * cover * daylight * smoothstep(0.1, 0.55, direction.y) * 0.42);
    float field = cloud_field(p * 1.18);
    p *= 1.18;
    float threshold = lerp(0.82, 0.24, cover);
    float opacity = smoothstep(threshold - 0.045, threshold + 0.075, field)
        * smoothstep(0.01, 0.16, direction.y) * smoothstep(0.0, 0.15, cover);
    if (opacity <= 0.0) return sky;
    float edge = field - cloud_field(p + 0.14 * (sun.xz - direction.xz * sun.y));
    float light = saturate(0.37 + edge * 4.5 + 0.18 * direction.y + 0.22 * saturate(dot(direction, sun)));
    float3 cloud = lerp(float3(0.27, 0.34, 0.56), float3(2.8, 1.95, 1.35), light * light);
    return lerp(sky, cloud * environmentDayZenith.a, opacity * daylight * 0.96);
}

float3 environment_radiance(float3 direction) {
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

    const float3 sunDirection = normalize(environmentSunDirectionIntensity.xyz);
    const float sunDot = dot(direction, sunDirection);
    const float sunDisc = smoothstep(
        cos(environmentSunShape.x + environmentSunShape.y),
        cos(environmentSunShape.x),
        sunDot
    ) * environmentSunDirectionIntensity.w;
    const float sunHalo = smoothstep(
        cos(environmentSunHalo.y + environmentSunHalo.z),
        cos(environmentSunHalo.y),
        sunDot
    ) * environmentSunHalo.x;
    const float sunGlow = smoothstep(
        cos(environmentSunGlow.y + environmentSunGlow.z),
        cos(environmentSunGlow.y),
        sunDot
    ) * environmentSunGlow.x;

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

    color += environmentSunColor.rgb * (sunDisc + sunHalo + sunGlow);
    color += environmentHorizonGlowColor.rgb * environmentHorizonGlow.x *
        horizonBand * horizonFacing;
    if (environmentDayHorizon.a > 0.5 && direction.y > 0.0) {
        // Approximate molecular scattering and a forward aerosol lobe.
        float mu = clamp(sunDot, -1.0, 1.0);
        float rayleigh = 0.75 * (1.0 + mu * mu);
        float mie = 0.36 * pow(1.64 - 1.6 * mu, -1.5);
        float opticalDepth = exp(-5.6 * direction.y);
        float3 clear = lerp(environmentDayZenith.rgb * rayleigh,
            environmentDayHorizon.rgb, opticalDepth);
        color += (clear - dayUpper + environmentSunColor.rgb * mie * 0.026)
            * environmentDayZenith.a * (1.0 - nightBlend);
    }
    return clouds(max(color, 0.0), direction, sunDirection, 1.0 - nightBlend);
}

float3 tone_map(float3 color) {
    if (toneMappingSettings.x < -0.5) return max(color, 0.0);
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
    const float3 low = color * 12.92;
    const float3 high = 1.055 * pow(color, 1.0 / 2.4) - 0.055;
    return float3(
        color.r <= 0.0031308 ? low.r : high.r,
        color.g <= 0.0031308 ? low.g : high.g,
        color.b <= 0.0031308 ? low.b : high.b
    );
}

float4 fragment_main(VertexOutput input) : SV_Target0 {
    const float4 farWorld = mul(
        inverseViewProjection,
        float4(input.clip, 1.0, 1.0)
    );
    const float3 direction = normalize(
        farWorld.xyz / farWorld.w - environmentCameraPosition.xyz
    );
    return float4(tone_map(environment_radiance(direction)), 1.0);
}
