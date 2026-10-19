// GPU effects for SwiftUI (iOS 17+): applied with .colorEffect / .distortionEffect.
// Kept small and branch-light so they run every frame on any iPhone that runs iOS 17.

#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Cheap per-cell random number in 0...1.
float ef_hash(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

// Smooth rainbow: cosine palette, one full spectrum per unit of t.
float3 ef_spectrum(float t) {
    return 0.5 + 0.5 * cos(6.28318 * (t + float3(0.0, 0.33, 0.67)));
}

// Holographic foil. Rainbow bands that slide as the phone tilts, a glare spot that follows
// the light, and tiny glints that twinkle. `strength` 0...1 comes from the card's rarity.
[[ stitchable ]] half4 holoFoil(float2 position, half4 color, float2 size, float2 tilt, float time, float strength) {
    if (color.a < 0.001h || strength <= 0.0) {
        return color;
    }
    float2 uv = position / max(size, float2(1.0));
    float band = (uv.x * 0.8 + uv.y * 1.2) * 1.6 + tilt.x * 0.9 - tilt.y * 0.6 + time * 0.03;
    float3 rainbow = ef_spectrum(band);

    float2 light = float2(0.5 - tilt.x * 0.45, 0.35 - tilt.y * 0.45);
    float2 toLight = uv - light;
    float spot = exp(-dot(toLight, toLight) * 6.0);

    float2 cell = floor(position / 7.0);
    float h = ef_hash(cell);
    float twinkle = 0.5 + 0.5 * sin(time * 3.0 + h * 40.0 + (tilt.x + tilt.y) * 12.0);
    float glint = step(0.965, h) * pow(twinkle, 8.0) * strength;

    float3 base = float3(color.rgb);
    float a = float(color.a);
    float luma = dot(base, float3(0.299, 0.587, 0.114));
    float amount = strength * (0.18 + 0.45 * spot);
    float3 tinted = base * (0.6 + rainbow) + rainbow * 0.25 * (1.0 - luma) * a;
    float3 outColor = mix(base, tinted, amount);
    outColor += glint * a;
    outColor += spot * 0.18 * strength * a;
    outColor = min(outColor, float3(a));
    return half4(half3(outColor), color.a);
}

// A ring of displacement that races outward from `origin` (a hit, a reveal).
// `progress` runs 0 -> 1; the ring fades as it grows.
[[ stitchable ]] float2 shockwave(float2 position, float2 origin, float progress, float amplitude) {
    float2 d = position - origin;
    float dist = length(d);
    float radius = progress * 600.0;
    float x = (dist - radius) / 60.0;
    float wave = exp(-x * x) * (1.0 - progress);
    float2 dir = dist > 0.001 ? d / dist : float2(0.0);
    return position - dir * wave * amplitude;
}

// Soft heat shimmer for fire arenas: a gentle vertical wobble that drifts upward.
[[ stitchable ]] float2 heatHaze(float2 position, float time, float amount) {
    float wobble = sin(position.y * 0.045 - time * 2.4) * cos(position.x * 0.03 + time * 1.3);
    return position + float2(wobble * amount, 0.0);
}
