#include <metal_stdlib>
using namespace metal;

// Draws a stacked-alpha video frame (colour on top, grey mask below) as one see-through picture.
// Orientation follows Metal's rules: texture row 0 is the top, and NDC y = +1 is the top of the target.

struct StackedAlphaOut {
    float4 position [[position]];
    float2 t;                       // 0..1 across the target, origin top-left
};

vertex StackedAlphaOut stackedAlphaVertex(uint vid [[vertex_id]]) {
    // Triangle strip corners: (0,0) (1,0) (0,1) (1,1).
    float2 c = float2(vid & 1, (vid >> 1) & 1);
    StackedAlphaOut o;
    o.position = float4(c.x * 2.0 - 1.0, 1.0 - c.y * 2.0, 0.0, 1.0);
    o.t = c;
    return o;
}

// map = the placed picture in 0..1 target coords: (x, y, width, height), origin top-left.
fragment float4 stackedAlphaFragment(StackedAlphaOut in [[stage_in]],
                                     texture2d<float> src [[texture(0)]],
                                     constant float4 &map [[buffer(0)]]) {
    constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = (in.t - map.xy) / map.zw;
    if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) { return float4(0.0); }
    float h2 = float(src.get_height());                 // 2H, the whole stacked frame
    float vc = clamp(uv.y * 0.5, 0.5 / h2, 0.5 - 0.5 / h2);
    float vm = clamp(0.5 + uv.y * 0.5, 0.5 + 0.5 / h2, 1.0 - 0.5 / h2);
    float4 colour = src.sample(smp, float2(uv.x, vc));
    float4 mask = src.sample(smp, float2(uv.x, vm));
    float a = dot(mask.rgb, float3(0.299, 0.587, 0.114));
    return float4(colour.rgb * a, a);                   // premultiplied
}
