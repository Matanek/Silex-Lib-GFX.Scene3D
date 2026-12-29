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

// Interpolate adjacent noise slices for a continuous density in space.
float cloud_volume(float3 p) {
    float2 slice = floor(p.y) * float2(37.0, 17.0);
    float t = frac(p.y);
    return lerp(cloud_noise(p.xz + slice), cloud_noise(p.xz + slice + float2(37.0, 17.0)),
                t * t * (3.0 - 2.0 * t));
}

float cumulus_density(float3 p, float threshold, float time) {
    float h = (p.y - 2.4) / 0.48;
    if (h <= 0.0 || h >= 1.0) return 0.0;
    float field = 0.55 * cloud_noise(p.xz) +
                  0.30 * cloud_volume(p * 2.4 + float3(8.7, -time, 3.2)) +
                  0.15 * cloud_volume(p * 6.1 + float3(time, -time * 1.7, 0.0));
    // Flatten the base and let only denser towers reach the upper boundary.
    float profile = 0.15 * h * h + 0.14 * saturate(1.0 - 6.0 * h);
    return smoothstep(threshold - 0.075, threshold + 0.095, field - profile)
        * smoothstep(0.0, 0.09, h) * (1.0 - smoothstep(0.82, 1.0, h));
}

float3 clouds(float3 sky, float3 direction, float3 sun, float daylight) {
    float cover = saturate(environmentSunHalo.w);
    if (cover <= 0.0 || direction.y <= 0.01 || daylight <= 0.0) return sky;
    float time = environmentSunGlow.w;
    float fade = smoothstep(0.01, 0.18, direction.y) * smoothstep(0.0, 0.15, cover) * daylight;
    float3 ray = float3(direction.xz / sqrt(direction.y * direction.y + 0.045), 1.0).xzy;
    float3 origin = float3(environmentCameraPosition.x * 0.0015 + time, 0.0,
                           environmentCameraPosition.z * 0.0015 + 3.17 + time * 0.24);
    float threshold = lerp(0.81, 0.18, cover);
    float forwardLight = pow(saturate(dot(direction, sun)), 6.0);
    float3 direct = lerp(1.0.xxx, environmentSunColor.rgb, 0.62) *
                    (1.25 + 1.55 * forwardLight) * smoothstep(-0.1, 0.2, sun.y);
    float3 radiance = 0.0;
    float transmission = 1.0;
    float stepLength = length(ray) * 0.04;
    // Integrate front to back. Thin edges see more sun than the dense core.
    [loop]
    for (int i = 0; i < 12; ++i) {
        float3 p = origin + ray * (2.4 + (i + 0.5) * 0.04);
        float density = cumulus_density(p, threshold, time);
        if (density <= 0.0) continue;
        float opticalDepth = 0.06 * density +
            0.15 * cumulus_density(p + sun * 0.11, threshold, time) +
            0.30 * cumulus_density(p + sun * 0.33, threshold, time);
        float3 ambient = lerp(float3(0.34, 0.41, 0.59), float3(0.86, 0.90, 1.0),
                              saturate((p.y - 2.4) / 0.48));
        float opacity = 1.0 - exp(-density * stepLength * 13.0);
        radiance += transmission * opacity * (ambient + direct * exp(-opticalDepth * 7.0));
        transmission *= 1.0 - opacity;
        if (transmission < 0.01) break;
    }
    sky = lerp(sky, sky * transmission + radiance * environmentDayZenith.a, fade);

    // Closer filaments move across the main bank with independent shear.
    float2 nearOrigin = environmentCameraPosition.xz * 0.003 + float2(time * 1.9, time * 0.48);
    float veil = 0.0;
    [unroll]
    for (int j = 0; j < 3; ++j) {
        float2 uv = nearOrigin + ray.xz * (1.45 + 0.045 * j);
        uv.y += 0.12 * cloud_noise(uv * 1.8 + time * 0.7);
        float2 stretched = uv * float2(1.25, 4.2) + 7.2;
        float body = cloud_noise(stretched) * 0.65 +
                     cloud_noise(stretched * 2.7 + float2(-time, time)) * 0.35;
        veil += smoothstep(0.60, 0.88, body) * (0.25 + 0.16 * j);
    }
    float3 veilLight = float3(0.78, 0.86, 1.0) + direct * (0.52 - 0.23 * veil);
    return lerp(sky, veilLight * environmentDayZenith.a,
        fade * smoothstep(0.07, 0.35, direction.y) * (1.0 - exp(-veil * cover * 0.8)));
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
