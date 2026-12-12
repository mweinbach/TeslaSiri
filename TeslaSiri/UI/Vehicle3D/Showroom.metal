#include <metal_stdlib>
#include <RealityKit/RealityKit.h>
using namespace metal;

// A thin transparent coat on the original paint. Keep the underlying glass, panel
// occlusion, metallic pigment and per-car textures in the authored material.
[[visible]]
void showroomCoatOffset(realitykit::geometry_parameters params) {
    auto geometry = params.geometry();
    geometry.set_model_position_offset(geometry.normal() * 0.0008f);
}

// A long rectangular light with a soft border, reflected in world space.
static float strip(float2 uv) {
    float2 edge = smoothstep(float2(0.32f), float2(1.0f), abs(uv));
    return (1.0f - edge.x) * (1.0f - edge.y);
}

[[visible]]
void showroomClearcoat(realitykit::surface_parameters params) {
    auto geometry = params.geometry();
    float3 p = geometry.world_position();
    float3 n = normalize(geometry.normal());
    float3 v = normalize(geometry.view_direction());
    float3 r = reflect(-v, n);

    // Project the reflected ray onto an overhead softbox and two side lights.
    float3 ceiling = p + r * ((3.8f - p.y) / max(0.001f, r.y));
    float3 wall = p + r * ((3.2f + p.x) / max(0.001f, -r.x));
    float3 rear = p + r * ((4.8f - p.z) / max(0.001f, r.z));
    float key = strip((ceiling.xz - float2(-0.57f, -0.65f)) / float2(1.17f, 1.9f));
    float shoulder = strip((wall.yz - float2(2.55f, 4.0f)) / float2(0.42f, 2.55f));
    float rim = strip((rear.xy - float2(-2.05f, 4.36f)) / float2(1.80f, 1.30f));
    float glancing = powr(1.0f - saturate(abs(dot(n, v))), 4.0f);
    float bloom = strip((ceiling.xz - float2(-0.75f, -0.8f)) / float2(1.8f, 2.4f));
    float energy = key * 0.66f + shoulder * 0.37f + rim * 0.69f;
    energy += glancing * smoothstep(0.2f, 0.9f, r.y) * 0.19f + bloom * 0.28f;
    float3 pigment = params.uniforms().custom_parameter().rgb;
    float3 light = mix(pigment, float3(1.0f, 0.97f, 0.96f), 0.10f + 0.86f * smoothstep(0.16f, 0.82f, energy));
    auto surface = params.surface();
    surface.set_emissive_color(half3(light));
    surface.set_opacity(half(saturate(energy)));
}

[[visible]]
void showroomRim(realitykit::surface_parameters params) {
    auto geometry = params.geometry();
    float3 r = reflect(-normalize(geometry.view_direction()), normalize(geometry.normal()));
    float light = smoothstep(0.10f, 0.74f, r.y) + 0.35f * smoothstep(0.80f, 0.99f, r.z);
    params.surface().set_emissive_color(half3(0.72h, 0.74h, 0.77h));
    params.surface().set_opacity(half(0.002f + 0.28f * light));
}

[[visible]]
void showroomTrim(realitykit::surface_parameters params) {
    auto geometry = params.geometry();
    float3 v = normalize(geometry.view_direction());
    float3 n = normalize(geometry.normal());
    float3 r = reflect(-v, n);
    float softbox = strip((r.xy - float2(0.08f, 0.18f)) / float2(0.93f, 0.60f));
    float edge = smoothstep(0.15f, 0.9f, abs(dot(v, n)));
    params.surface().set_emissive_color(half3(0.68h, 0.70h, 0.73h));
    params.surface().set_opacity(half(edge * (0.024f + softbox * 0.25f)));
}

[[visible]]
void showroomCanopy(realitykit::surface_parameters params) {
    auto geometry = params.geometry();
    float3 n = normalize(geometry.normal());
    float3 v = normalize(geometry.view_direction());
    float3 r = reflect(-v, n);
    float sky = smoothstep(0.15f, 0.94f, r.y);
    float grazing = 1.0f - smoothstep(0.06f, 0.42f, abs(dot(n, v)));
    float3 light = mix(float3(0.021f, 0.029f, 0.042f), float3(0.17f, 0.21f, 0.29f), sky);
    params.surface().set_emissive_color(half3(light));
    params.surface().set_opacity(half(0.036f + 0.57f * grazing));
}

// Mirrored normals sample the bright ceiling in the car's studio IBL. Shade the
// floor separately so it stays dim even when the car switches lighting presets.
[[visible]]
void showroomReflection(realitykit::surface_parameters params) {
    auto geometry = params.geometry();
    float3 p = geometry.world_position();
    float3 n = normalize(geometry.normal());
    float3 v = normalize(geometry.view_direction());
    float3 r = reflect(-v, n);
    float3 tint = params.uniforms().custom_parameter().rgb;
    // Intersect the eye ray with the showroom floor. The texture stays on the
    // floor as reflected panels move, and tiles at the exported six-meter scale.
    float2 floorPoint = p.xz - p.y * v.xz / max(0.001f, v.y);
    auto floorMap = params.textures().custom();
    constexpr sampler linearRepeat(address::repeat, filter::linear);
    float2 slope = floorMap.get_width() > 1
        ? float2(floorMap.sample(linearRepeat, floorPoint / 6.0f + 0.5f).rg) * 2.0f - 1.0f
        : float2(0.0f);
    float sweep = smoothstep(0.41f, 0.97f, abs(r.y + 4.0f * slope.y));
    float3 color = tint * (0.042f + 0.68f * sweep) * clamp(1.0f + 4.0f * slope.x, 0.4f, 1.6f);
    params.surface().set_emissive_color(half3(color));
}
