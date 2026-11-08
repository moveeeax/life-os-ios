#include <metal_stdlib>
#include <RealityKit/RealityKit.h>

using namespace metal;

// Ani's toon look: the texture's colour, a soft two-tone shadow from the
// site's key light, a cool rim from its back light, and the PMX sphere map
// (multiplied or added) looked up by the view-space normal, as MMD does.
//
// custom.value: x sphere mode (0 none, 1 multiply, 2 add), y 1 for skin
// (warmer shadow), z the strength of an added sphere. custom.texture: the
// sphere map.

constexpr sampler repeatSampler(filter::linear, mip_filter::linear, address::repeat);
constexpr sampler clampSampler(filter::linear, address::clamp_to_edge);

// The site's lights (engine.ts), from where they shine: key (-6, 12, 10),
// warm; rim (8, 10, -6), cool.
constant float3 keyDir = float3(-0.3841, 0.7682, 0.6402);
constant float3 rimDir = float3(0.5698, 0.7123, -0.4274);
constant half3 keyTint = half3(1.0, 0.96, 0.93);
constant half3 rimTint = half3(0.62, 0.72, 1.0);

[[visible]]
void aniToon(realitykit::surface_parameters params)
{
    auto geometry = params.geometry();
    auto textures = params.textures();
    auto constants = params.material_constants();
    float4 custom = params.uniforms().custom_parameter();

    float2 uv = geometry.uv0();
    uv.y = 1.0 - uv.y;
    half4 texel = textures.base_color().sample(repeatSampler, uv);
    half3 colour = texel.rgb * half3(constants.base_color_tint());

    float3 n = normalize(geometry.normal());
    float3 v = normalize(geometry.view_direction());

    // Two tones with a narrow soft edge; the shadow keeps most of the light.
    float lit = smoothstep(-0.05, 0.2, dot(n, keyDir));
    half3 shadow = custom.y > 0.5 ? half3(0.86, 0.76, 0.78) : half3(0.78, 0.79, 0.86);
    colour *= mix(shadow, keyTint, half(lit));

    // A thin cool rim where the surface turns away, on the back light's side.
    float edge = pow(1.0 - saturate(abs(dot(n, v))), 3.0);
    float rim = edge * saturate(dot(n, rimDir) + 0.35) * 0.35;
    colour += rimTint * half(rim) * texel.rgb;

    // The sphere map by the view-space normal.
    if (custom.x > 0.5) {
        float3 nv = normalize((params.uniforms().world_to_view() * float4(n, 0.0)).xyz);
        float2 suv = float2(nv.x * 0.5 + 0.5, 0.5 - nv.y * 0.5);
        half3 sphere = textures.custom().sample(clampSampler, suv).rgb;
        colour = custom.x < 1.5 ? colour * sphere : colour + sphere * half(custom.z);
    }

    // Unlit, the opaque materials show the emissive colour, the blended ones
    // the base colour: both carry it.
    params.surface().set_base_color(saturate(colour));
    params.surface().set_emissive_color(saturate(colour));
    params.surface().set_opacity(texel.a * half(constants.opacity_scale()));
}
