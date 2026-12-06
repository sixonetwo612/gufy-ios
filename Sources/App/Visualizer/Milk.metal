#include <metal_stdlib>
using namespace metal;

// The Milk feedback engine's passes, after MilkDrop: a direct port of the desktop player's milk.wgsl.
// The picture is warped from the last frame into the next, the seeds (shapes and waves) are drawn over
// that, and the result is composited to the screen. See MilkRenderer.swift for the order of the passes.
//
// Bindings (the same in every pass):
//   buffer(0)  uniforms (116 floats, set with setFragmentBytes; the order MilkEngine.uniforms makes)
//   texture(0) last frame (rgba16Float)       texture(1) the colour loop (256 x 1, RGBA8)
// Seed vertices come in as MilkVertex: float2 pos (clip space), float2 uv, float4 colour = 32 bytes.

struct MilkWarp {
    float4 z;     // zoom, zoom exponent, rotation, warp
    float4 c;     // centre x, centre y, drift x, drift y
    float4 s;     // stretch x, stretch y, decay, blur
    float4 zr;    // zoom against distance from the centre: size, how many, where
    float4 rr;    // rotation against distance from the centre: size, how many, where
    float4 za;    // zoom against angle: size, how many, where
    float4 ra;    // rotation against angle: size, how many, where
    float4 wx;    // sideways drift across the picture: size, how many, where; upward drift's size
    float4 wy;    // upward drift across the picture: how many, where; hue drift, saturation drift
    float4 fold;  // kaleidoscope segments, its turn, mirror x, mirror y
    float4 time;  // warp clock, one over the warp's scale, tile, sharpen
    float4 f;     // the warp's four frequencies
};

struct MilkUniforms {
    MilkWarp a;
    MilkWarp b;
    float4 ctl;   // how far along b gives way to a, which pattern, clock, whether there is a b
    float4 size;  // one over the texture's width and height, aspect x, aspect y
    float4 comp;  // gamma, echo zoom, echo amount, echo orientation
    float4 tone;  // brighten, darken, solarize, invert
    float4 pal;   // how much is mapped onto the cover's colours, where the mapping starts, saturation, vignette
};

constant float MILK_TAU = 6.2831853;

// The picture's real shape (width over height): 16:9 on a wide screen, about 0.46 on a tall phone.
// It reaches the shader as aspect x over aspect y. Mirrored in Swift by MilkAspect (Core/MilkEngine.swift).
static float milk_aspect(constant MilkUniforms &u) {
    return u.size.z / u.size.w;
}

constexpr sampler milkWrap(coord::normalized, address::repeat, filter::linear);

struct MilkFull {
    float4 position [[position]];
    float2 uv;
};

// One big triangle that covers the screen.
vertex MilkFull vs_full(uint index [[vertex_id]]) {
    float x = float((index << 1) & 2u);
    float y = float(index & 2u);
    MilkFull v;
    v.position = float4(x * 2.0 - 1.0, 1.0 - y * 2.0, 0.0, 1.0);
    v.uv = float2(x, y);
    return v;
}

// Where a point of this frame comes from in the last one. The order of it is MilkDrop's: zoom, stretch,
// warp, rotate, drift.
static float2 milk_warped(MilkWarp w, float2 uv, constant MilkUniforms &u) {
    float x = uv.x * 2.0 - 1.0;
    float y = 1.0 - uv.y * 2.0;
    float ax = u.size.z;
    float ay = u.size.w;
    float2 p = float2(x * ax / ay, y);
    // From 0 in the middle to about 1 in the corners, the way MilkDrop reckons it.
    float asp = milk_aspect(u);
    float rad = length(p) / sqrt(asp * asp + 1.0);
    float ang = atan2(p.y, p.x);
    float zoom = max(w.z.x + w.zr.x * sin(rad * w.zr.y + w.zr.z) + w.za.x * sin(ang * w.za.y + w.za.z), 0.02);
    float rot = w.z.z + w.rr.x * sin(rad * w.rr.y + w.rr.z) + w.ra.x * sin(ang * w.ra.y + w.ra.z);
    float zoom2 = pow(zoom, pow(w.z.y, rad * 2.0 - 1.0));
    float uu = x * ax * 0.5 / zoom2 + 0.5;
    float vv = -y * ay * 0.5 / zoom2 + 0.5;
    uu = (uu - w.c.x) / w.s.x + w.c.x;
    vv = (vv - w.c.y) / w.s.y + w.c.y;
    float t = w.time.x;
    float si = w.time.y;
    float amount = w.z.w * 0.0035;
    uu += amount * sin(t * 0.333 + si * (x * w.f.x - y * w.f.w));
    vv += amount * cos(t * 0.375 - si * (x * w.f.z + y * w.f.y));
    uu += amount * cos(t * 0.753 - si * (x * w.f.y - y * w.f.z));
    vv += amount * sin(t * 0.825 + si * (x * w.f.x + y * w.f.w));
    float u2 = uu - w.c.x;
    float v2 = vv - w.c.y;
    float cr = cos(rot);
    float sr = sin(rot);
    uu = u2 * cr - v2 * sr + w.c.x;
    vv = u2 * sr + v2 * cr + w.c.y;
    uu -= w.c.z + w.wx.x * sin(vv * w.wx.y + w.wx.z);
    vv -= w.c.w + w.wx.w * sin(uu * w.wy.x + w.wy.y);
    uu = (uu - 0.5) / ax + 0.5;
    vv = (vv - 0.5) / ay + 0.5;
    float2 result = float2(uu, vv);
    if (w.fold.x >= 2.0) {
        float2 q = float2((result.x - 0.5) * asp, result.y - 0.5);
        float seg = MILK_TAU / w.fold.x;
        float an = abs(fract((atan2(q.y, q.x) + w.fold.y) / seg + 0.5) - 0.5) * seg;
        float r = length(q);
        result = float2(0.5 + r * cos(an) / asp, 0.5 + r * sin(an));
    }
    if (w.fold.z > 0.5) {
        result.x = 0.5 - abs(result.x - 0.5);
    }
    if (w.fold.w > 0.5) {
        result.y = 0.5 - abs(result.y - 0.5);
    }
    if (w.time.z > 1.0) {
        result = fract(result * w.time.z);
    }
    return result;
}

// How much a point belongs to a as the two presets give way to each other: a pattern from 0 to 1, swept
// over. These are the shapes of MilkDrop3's double presets.
static float milk_pattern(float2 uv, float amount, float kind, constant MilkUniforms &u) {
    float2 q = float2((uv.x - 0.5) * milk_aspect(u), uv.y - 0.5);
    float f = 0.5;
    if (kind < 0.5) {
        return amount;
    } else if (kind < 1.5) {
        f = length(q) / 1.02;
    } else if (kind < 2.5) {
        float clock = u.ctl.z * 0.2;
        f = 0.5 + 0.25 * sin(q.x * 5.0 + clock + 2.0 * sin(q.y * 3.0 - clock)) + 0.25 * sin(q.y * 6.0 - clock * 1.3);
    } else if (kind < 3.5) {
        f = uv.x;
    } else if (kind < 4.5) {
        f = (uv.x + uv.y) * 0.5;
    } else if (kind < 5.5) {
        float2 cells = floor(uv * float2(8.0, 4.5));
        f = fract((cells.x + cells.y) * 0.5) * 2.0 * 0.5 + 0.25;
    } else {
        f = fract(uv.y * 6.0);
    }
    float soft = 0.12;
    return smoothstep(f - soft, f + soft, amount * (1.0 + 2.0 * soft) - soft);
}

// The warp: the last frame, moved, blurred or sharpened, turned in hue and faded a little.
fragment float4 fs_warp(MilkFull v [[stage_in]],
                        constant MilkUniforms &u [[buffer(0)]],
                        texture2d<float> lastFrame [[texture(0)]]) {
    float m = u.ctl.x;
    float2 uv = milk_warped(u.a, v.uv, u);
    float blur = u.a.s.w;
    float decay = u.a.s.z;
    float hue = u.a.wy.z;
    float satur = u.a.wy.w;
    float sharpen = u.a.time.w;
    if (u.ctl.w > 0.5) {
        float weight = milk_pattern(v.uv, m, u.ctl.y, u);
        uv = mix(milk_warped(u.b, v.uv, u), uv, weight);
        blur = mix(u.b.s.w, blur, weight);
        decay = mix(u.b.s.z, decay, weight);
        hue = mix(u.b.wy.z, hue, weight);
        satur = mix(u.b.wy.w, satur, weight);
        sharpen = mix(u.b.time.w, sharpen, weight);
    }
    float3 col = lastFrame.sample(milkWrap, uv, level(0.0)).rgb;
    if (blur > 0.001 || sharpen > 0.001) {
        float2 d = u.size.xy * 1.5;
        float3 around = (lastFrame.sample(milkWrap, uv + float2(d.x, 0.0), level(0.0)).rgb
            + lastFrame.sample(milkWrap, uv - float2(d.x, 0.0), level(0.0)).rgb
            + lastFrame.sample(milkWrap, uv + float2(0.0, d.y), level(0.0)).rgb
            + lastFrame.sample(milkWrap, uv - float2(0.0, d.y), level(0.0)).rgb) * 0.25;
        col = mix(col, around, min(blur, 0.8));
        col += (col - around) * sharpen;
    }
    if (hue != 0.0) {
        // Round the grey axis, a small way each frame.
        float3 k = float3(0.57735);
        float c = cos(hue);
        col = col * c + cross(k, col) * sin(hue) + k * dot(k, col) * (1.0 - c);
    }
    if (satur != 0.0) {
        col = mix(float3(dot(col, float3(0.299, 0.587, 0.114))), col, 1.0 + satur);
    }
    // A last small step down, so what is nearly gone goes all the way.
    col = max(col * decay - float3(0.0008), float3(0.0));
    return float4(col, 1.0);
}

// The seeds: shapes and waves, one corner at a time.
struct MilkSeedIn {
    float2 pos [[attribute(0)]];
    float2 uv [[attribute(1)]];
    float4 colour [[attribute(2)]];
};

struct MilkSeed {
    float4 position [[position]];
    float2 uv;
    float4 colour;
};

vertex MilkSeed vs_seed(MilkSeedIn in [[stage_in]]) {
    MilkSeed v;
    v.position = float4(in.pos, 0.0, 1.0);
    v.uv = in.uv;
    v.colour = in.colour;
    return v;
}

fragment float4 fs_seed(MilkSeed v [[stage_in]]) {
    return v.colour;
}

// A shape filled with a piece of the last frame, which is what makes the copies within copies.
fragment float4 fs_seed_copy(MilkSeed v [[stage_in]],
                             texture2d<float> lastFrame [[texture(0)]]) {
    float3 col = lastFrame.sample(milkWrap, v.uv, level(0.0)).rgb;
    return float4(col * v.colour.rgb, v.colour.a);
}

constexpr sampler milkClamp(coord::normalized, address::clamp_to_edge, filter::linear);

// A piece of the cover picture itself (texture 1), tinted and faded by the corner colour.
fragment float4 fs_seed_cover(MilkSeed v [[stage_in]],
                              texture2d<float> cover [[texture(1)]]) {
    float4 c = cover.sample(milkClamp, v.uv, level(0.0));
    return float4(c.rgb * v.colour.rgb, v.colour.a);
}

static float3 milk_colour_at(texture2d<float> colours, float h) {
    return colours.sample(milkWrap, float2(fract(h), 0.5), level(0.0)).rgb;
}

// The composite: the finished frame, echoed, mapped onto the cover's colours and toned, to the screen.
fragment float4 fs_comp(MilkFull v [[stage_in]],
                        constant MilkUniforms &u [[buffer(0)]],
                        texture2d<float> lastFrame [[texture(0)]],
                        texture2d<float> colours [[texture(1)]]) {
    float3 col = lastFrame.sample(milkWrap, v.uv, level(0.0)).rgb;
    if (u.comp.z > 0.001) {
        float2 e = 0.5 + (v.uv - 0.5) / u.comp.y;
        uint orient = uint(u.comp.w + 0.5);
        if (orient == 1u || orient == 3u) {
            e.x = 1.0 - e.x;
        }
        if (orient >= 2u) {
            e.y = 1.0 - e.y;
        }
        col = mix(col, lastFrame.sample(milkWrap, e, level(0.0)).rgb, u.comp.z);
    }
    col *= u.comp.x;
    // Over the top, a colour keeps its hue. Where colours have piled up into white the cover's come back,
    // one after another as the light builds, so the brightest parts keep a shape and stay in the cover's colours.
    float top = max(col.r, max(col.g, col.b));
    if (top > 1.0) {
        float washed = smoothstep(0.35, 0.85, min(col.r, min(col.g, col.b)) / top) * smoothstep(1.0, 2.0, top);
        col /= top;
        if (washed > 0.0) {
            col = mix(col, milk_colour_at(colours, u.pal.y + 0.18 * log2(top)), washed * 0.85);
        }
    }
    float luma = dot(col, float3(0.299, 0.587, 0.114));
    if (u.pal.x > 0.001) {
        float3 mapped = milk_colour_at(colours, u.pal.y + luma * 0.85) * smoothstep(0.0, 0.25, luma) * (0.55 + 0.6 * luma);
        col = mix(col, mapped, u.pal.x);
    }
    if (u.tone.x > 0.5) {
        col = float3(1.0) - (float3(1.0) - col) * (float3(1.0) - col);
    }
    if (u.tone.y > 0.5) {
        col = col * col;
    }
    // These two fold and flip how bright a colour is and keep its hue, so nothing leaves the cover's
    // colours. What is black has no hue of its own and takes the cover's.
    if (u.tone.z > 0.5 || u.tone.w > 0.5) {
        float3 base = col + milk_colour_at(colours, u.pal.y) * 0.002;
        float lvl = max(base.r, max(base.g, base.b));
        float3 hue = base / max(lvl, 0.0001);
        float bright = max(col.r, max(col.g, col.b));
        if (u.tone.z > 0.5) {
            col = hue * clamp(bright * (1.0 - bright) * 4.0, 0.0, 1.0);
        }
        if (u.tone.w > 0.5) {
            col = hue * (1.0 - max(col.r, max(col.g, col.b)));
        }
    }
    if (u.pal.z != 1.0) {
        col = mix(float3(dot(col, float3(0.299, 0.587, 0.114))), col, u.pal.z);
    }
    float edge = length((v.uv - 0.5) * float2(milk_aspect(u) / 1.3, 1.0));
    col *= 1.0 - u.pal.w * smoothstep(0.35, 0.8, edge);
    float bright2 = max(col.r, max(col.g, col.b));
    return float4(clamp(col, float3(0.0), float3(1.0)), clamp(0.15 + bright2 * 1.2, 0.0, 0.94));
}
