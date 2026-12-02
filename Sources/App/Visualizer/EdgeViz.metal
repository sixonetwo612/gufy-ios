#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Milky edge visualizer: soft frosted-white light along the top edge of the mini player.
// A direct port of the desktop player's edge_viz.wgsl (secret_player). Every pixel works out its own
// small amount of light. Positions are in points; the output is premultiplied colour.
// Looks: 1 Milk line, 2 Mist, 3 Pearls, 4 Silk, 5 Breath, 6 Frost peaks.

constant int EV_COLS = 24;
constant float EV_TAU = 6.2831853;
constant float EV_FADE_PX = 28.0;

// What every look needs to know about this frame.
struct EVParams {
    float intensity;
    float phase;
    float breath;
    float rise;
    float width;
    device const float *cols;
};

static float ev_col(device const float *cols, int i) {
    return clamp(cols[clamp(i, 0, EV_COLS - 1)], 0.0, 1.0);
}

// Smooth (Catmull-Rom) value of the columns at a position across the width, in column units.
static float ev_curve(device const float *cols, float t) {
    float f = t - 0.5;
    int i = int(floor(f));
    float k = f - floor(f);
    float p0 = ev_col(cols, i - 1);
    float p1 = ev_col(cols, i);
    float p2 = ev_col(cols, i + 1);
    float p3 = ev_col(cols, i + 2);
    float v = 0.5 * ((2.0 * p1) + (-p0 + p2) * k + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * k * k + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * k * k * k);
    return clamp(v, 0.0, 1.0);
}

static float ev_gauss(float d, float sigma) {
    return exp(-(d * d) / (2.0 * sigma * sigma));
}

static float ev_hash(float2 p) {
    float2 q = fract(p * float2(123.34, 456.21));
    float2 r = q + dot(q, q + 45.32);
    return fract(r.x * r.y);
}

// Soft value noise.
static float ev_noise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 s = f * f * (3.0 - 2.0 * f);
    float a = ev_hash(i);
    float b = ev_hash(i + float2(1.0, 0.0));
    float c = ev_hash(i + float2(0.0, 1.0));
    float d = ev_hash(i + float2(1.0, 1.0));
    return mix(mix(a, b, s.x), mix(c, d, s.x), s.y);
}

// Combine light amounts so they add up softly and never pass 1.
static float ev_over(float a, float b) {
    return 1.0 - (1.0 - a) * (1.0 - b);
}

// Light amount (0..0.55) of one look at a position: lx across the widget and h above the bar's top
// edge, both in points.
static float ev_light(int style, float lx, float h, EVParams u) {
    if (style < 1 || style > 6) { return 0.0; }
    float intensity = u.intensity;
    float phase = u.phase;
    float breath = u.breath;
    float rise = u.rise;
    float width = u.width;
    device const float *cols = u.cols;

    // Everything fades away near both ends so nothing hangs past the bar's rounded corners.
    float ends = smoothstep(0.0, EV_FADE_PX, lx) * smoothstep(0.0, EV_FADE_PX, width - lx);

    float t = lx / width * float(EV_COLS);
    float v = ev_curve(cols, t);
    float reach = rise * 0.65;
    float top = v * reach;
    float below = (h < 0.0) ? 1.0 : 0.0;
    float above = 1.0 - below;

    // A very faint lit line right on the edge, and light soaking a little into the glass.
    float rest = 0.12 * ev_gauss(h, 0.9);
    float dip = below * exp(h / 2.2) * (0.05 + 0.10 * v);
    float a = 0.0;

    if (style == 1) {
        // Milk line: a thin soft line on the curve with a gentle glow under it.
        float line = ev_gauss(h - top, 0.8) * (0.30 + 0.25 * v);
        float under = smoothstep(-0.5, 1.5, top - h) * exp(-(top - h) / 5.0) * 0.17 * v;
        a = ev_over(ev_over(line, under), ev_over(rest, dip));
    } else if (style == 2) {
        // Mist: a low frosted haze whose top follows the curve, drifting with the phase.
        float drift = phase * EV_TAU;
        float n1 = ev_noise(float2(lx * 0.035 + cos(drift) * 2.0, h * 0.09 + sin(drift) * 2.0));
        float n2 = ev_noise(float2(lx * 0.08 - phase * 6.0, h * 0.15 + 3.7));
        float n = 0.55 * n1 + 0.45 * n2;
        float ceiling = 3.0 + top * 0.95;
        float body = (1.0 - smoothstep(ceiling * 0.15, ceiling + 2.0, max(h, 0.0))) * above;
        float haze = body * (0.45 + 0.9 * n) * (0.14 + 0.30 * v);
        a = ev_over(haze, ev_over(rest * 0.6, dip));
    } else if (style == 3) {
        // Pearls: one small soft dot per column, rising, brightening and growing with it.
        float spacing = width / float(EV_COLS);
        int mid = int(floor(lx / spacing));
        float pearls = 0.0;
        for (int k = -1; k <= 1; k = k + 1) {
            int i = clamp(mid + k, 0, EV_COLS - 1);
            float value = ev_col(cols, i);
            float cx = (float(i) + 0.5) * spacing;
            float r = 2.5 + 1.5 * value;
            float cy = 1.5 + value * reach;
            float d = length(float2(lx - cx, h - cy));
            float core = (1.0 - smoothstep(r - 1.3, r + 0.7, d)) * (0.40 + 0.30 * value);
            float halo = ev_gauss(d, r * 1.7) * (0.10 + 0.20 * value);
            pearls = ev_over(pearls, ev_over(core, halo));
        }
        a = ev_over(pearls, ev_over(rest, dip));
    } else if (style == 4) {
        // Silk: three thin translucent ribbons, slow sine waves that cross each other softly.
        float amp = (0.25 + 0.75 * v) * rise * 0.33;
        float base = 1.5 + top * 0.45;
        float y1 = base + amp * sin(lx * 0.034 + phase * EV_TAU);
        float y2 = base + amp * 0.8 * sin(lx * 0.052 - phase * EV_TAU * 2.0 + 2.1);
        float y3 = base + amp * 0.6 * sin(lx * 0.023 + phase * EV_TAU * 3.0 + 4.2);
        float level = 0.10 + 0.90 * v;
        float r1 = ev_gauss(h - y1, 0.9) * 0.28 + ev_gauss(h - y1, 3.0) * 0.07 * level;
        float r2 = ev_gauss(h - y2, 0.8) * 0.24 + ev_gauss(h - y2, 2.6) * 0.06 * level;
        float r3 = ev_gauss(h - y3, 0.7) * 0.20 + ev_gauss(h - y3, 2.2) * 0.05 * level;
        a = ev_over(ev_over(ev_over(r1, r2), r3), ev_over(rest * 0.7, dip * 0.6));
    } else if (style == 5) {
        // Breath: a full-width soft glow whose height and brightness follow the loudness.
        float sway = 1.0 + 0.08 * sin(lx * 0.02 + phase * EV_TAU);
        float glow_h = (3.0 + breath * rise * 0.7) * sway;
        float body = ev_gauss(max(h, 0.0), glow_h * 0.55) * above;
        float glow = body * (0.08 + 0.34 * breath);
        float soak = below * exp(h / 2.6) * (0.06 + 0.12 * breath);
        a = ev_over(glow, soak);
    } else {
        // Frost peaks: smooth rounded bumps, milky at the edge, fading upwards, with a brighter rim.
        float spacing = width / float(EV_COLS);
        int mid = int(floor(lx / spacing));
        float sum = 0.0;
        for (int k = -2; k <= 2; k = k + 1) {
            int i = clamp(mid + k, 0, EV_COLS - 1);
            float cx = (float(i) + 0.5) * spacing;
            float bump = ev_gauss(lx - cx, spacing * 0.42);
            float hc = ev_col(cols, i) * reach * bump;
            float q = hc * hc;
            sum = sum + q * q;
        }
        float peak = sqrt(sqrt(sum));
        float shape_top = max(peak, 1.2);
        float inside = 1.0 - smoothstep(shape_top - 0.8, shape_top + 0.8, h);
        float fade = pow(clamp(1.0 - h / shape_top, 0.0, 1.0), 1.1);
        float fill = inside * above * fade * (0.12 + 0.30 * smoothstep(0.0, 4.0, peak));
        float rim = ev_gauss(h - shape_top, 0.8) * (0.10 + 0.22 * smoothstep(0.0, 6.0, peak));
        a = ev_over(ev_over(fill, rim), ev_over(rest, dip));
    }

    return clamp(a * ends * clamp(0.75 + 0.25 * intensity, 0.6, 1.1), 0.0, 0.55);
}

// Two looks cross-blended: `mixW` is how much of look B is in (0 = only A, 1 = only B).
// Only the look(s) actually showing are worked out.
static float ev_mixed(int a, int b, float mixW, float lx, float h, EVParams u) {
    if (mixW >= 1.0) { return ev_light(b, lx, h, u); }
    if (mixW <= 0.0) { return ev_light(a, lx, h, u); }
    return mix(ev_light(a, lx, h, u), ev_light(b, lx, h, u), mixW);
}

// The SwiftUI colour effect. The input colour is ignored; the view only gives the pixels to paint.
//  size: the view's size in points (height = rise + dip). styleA/styleB: the looks being blended.
//  tint: rgb and strength (a = 0 means no tint). cols: the 24 smoothed columns.
[[ stitchable ]] half4 edgeViz(float2 position, half4 color, float2 size, float styleA, float styleB, float mixW,
                               float intensity, float phase, float breath, float rise, float4 tint,
                               device const float *cols, int colCount) {
    EVParams u;
    u.intensity = intensity;
    u.phase = phase;
    u.breath = breath;
    u.rise = rise;
    u.width = size.x;
    u.cols = cols;
    int a = int(styleA + 0.5);
    int b = int(styleB + 0.5);

    // h is the height above the bar's top edge.
    float h = rise - position.y;
    float lx = position.x;
    if (lx < 0.0 || lx > u.width || position.y < 0.0 || colCount < EV_COLS) {
        return half4(0.0h);
    }

    float light = ev_mixed(a, b, mixW, lx, h, u);

    // Soft underlay: a Gaussian-weighted blur of the light (centre plus rings at 2.5 and 5 points,
    // six taps each), shifted 1.2 points down like light resting on glass.
    float hs = h + 1.2;
    float sum = ev_mixed(a, b, mixW, lx, hs, u);
    float wsum = 1.0;
    for (int k = 0; k < 6; k = k + 1) {
        float ang = float(k) * 1.0471976 + 0.5;
        float2 dir = float2(cos(ang), sin(ang));
        sum = sum + 0.71 * ev_mixed(a, b, mixW, lx + dir.x * 2.5, hs + dir.y * 2.5, u);
        sum = sum + 0.25 * ev_mixed(a, b, mixW, lx + dir.x * 5.0, hs + dir.y * 5.0, u);
        wsum = wsum + 0.96;
    }
    float blur = sum / wsum;
    // Weight by how much light there is, so a faint resting line makes almost no shadow.
    float weight = smoothstep(0.015, 0.07, blur);
    float sa = min(2.6 * blur, 0.20) * weight;

    float3 rgb = float3(0.96, 0.95, 0.98);
    rgb = mix(rgb, tint.rgb, 0.25 * tint.a);
    float3 shadow = float3(0.40, 0.46, 0.60);
    // Premultiplied: milk light over the shadow.
    float outA = light + sa * (1.0 - light);
    float3 outRgb = rgb * light + shadow * sa * (1.0 - light);
    return half4(half3(outRgb), half(outA));
}
