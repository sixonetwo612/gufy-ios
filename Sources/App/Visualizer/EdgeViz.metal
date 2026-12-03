#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// The liquid edge of the mini player: the top edge of the bar bends up with the music, with a thin
// glowing rim and a soft milky fill under it, following the bar's rounded corners at both ends.
// The six looks (from the desktop player's edge_viz.wgsl) ride that edge and add their own texture.
// Every pixel works out its own small amount of light. Positions are in points; the output is
// premultiplied colour.
// Looks: 1 Milk line, 2 Mist, 3 Pearls, 4 Silk, 5 Breath, 6 Frost peaks.
// On top of every look: a glow on each kick, a thinner "singing" line, ten sparks, and colours that can
// be plain, rainbow or heat, wiped from one song's colour to the next.

constant int EV_COLS = 24;
constant float EV_TAU = 6.2831853;

// What every look needs to know about this frame.
struct EVParams {
    float intensity;
    float phase;
    float breath;
    float rise;       // the headroom above the bar (points)
    float reach;      // how high a full column lifts the edge (points)
    float width;
    float radius;     // the bar's corner radius
    float depth;      // how far below the bar's top edge the layer reaches
    device const float *cols;
};

// How far below the bar's top edge the bar's outline is at lx (0 on the flat top, the radius at the very end).
static float ev_baseline(float lx, float width, float radius) {
    float edge = min(lx, width - lx);
    if (radius <= 0.0 || edge >= radius) { return 0.0; }
    float across = radius - edge;
    return radius - sqrt(max(radius * radius - across * across, 0.0));
}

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

// Light amount (0..0.6) of one look at a position: lx across the bar and hTop above the bar's top
// edge, both in points. Everything is measured from the bar's outline, so at the rounded ends it
// follows the corner down.
static float ev_light(int style, float lx, float hTop, EVParams u) {
    if (style < 1 || style > 6) { return 0.0; }
    float b = ev_baseline(lx, u.width, u.radius);
    float h = hTop + b;
    float intensity = u.intensity;
    float phase = u.phase;
    float breath = u.breath;
    float rise = u.rise;
    float width = u.width;
    device const float *cols = u.cols;

    // Fades only where the corner has dropped below the layer's reach.
    float ends = 1.0 - smoothstep(u.depth - 5.0, u.depth, b);

    // The edge itself: the column curve, eased down a little towards both ends so it meets the corners.
    float t = lx / width * float(EV_COLS);
    float taper = 0.35 + 0.65 * smoothstep(0.0, max(u.radius, 1.0), min(lx, width - lx));
    float v = ev_curve(cols, t) * taper;
    float reach = u.reach;
    float top = v * reach;
    float below = (h < 0.0) ? 1.0 : 0.0;
    float above = 1.0 - below;

    // A very faint lit line right on the edge, and light soaking a little into the glass.
    float rest = 0.12 * ev_gauss(h, 0.9);
    float dip = below * exp(h / 2.2) * (0.05 + 0.10 * v);
    float a = 0.0;

    // The liquid bar every look shares: a thin glowing rim on the edge and a soft milky fill under it.
    float inside = smoothstep(top + 0.7, top - 0.7, h) * smoothstep(-1.0, 0.6, h) * smoothstep(0.0, 2.0, top);
    float fill = inside * (0.07 + 0.09 * clamp(1.0 - h / max(top, 1.0), 0.0, 1.0));
    float rim = ev_gauss(h - top, 0.85) * (0.10 + 0.34 * v);
    float halo = ev_gauss(h - top, 3.2) * 0.12 * v;
    float liquid = ev_over(ev_over(fill, rim), halo);

    if (style == 1) {
        // Milk line: the liquid edge on its own, with a gentle glow under the line.
        float under = smoothstep(-0.5, 1.5, top - h) * exp(-(top - h) / 5.0) * 0.10 * v;
        a = ev_over(ev_over(liquid, under), ev_over(rest, dip));
    } else if (style == 2) {
        // Mist: a low frosted haze whose top follows the curve, drifting with the phase.
        float drift = phase * EV_TAU;
        float n1 = ev_noise(float2(lx * 0.035 + cos(drift) * 2.0, h * 0.09 + sin(drift) * 2.0));
        float n2 = ev_noise(float2(lx * 0.08 - phase * 6.0, h * 0.15 + 3.7));
        float n = 0.55 * n1 + 0.45 * n2;
        float ceiling = 3.0 + top * 0.95;
        float body = (1.0 - smoothstep(ceiling * 0.15, ceiling + 2.0, max(h, 0.0))) * above;
        float haze = body * (0.45 + 0.9 * n) * (0.14 + 0.30 * v);
        a = ev_over(ev_over(haze, liquid), ev_over(rest * 0.6, dip));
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
        a = ev_over(ev_over(pearls, liquid * 0.8), ev_over(rest, dip));
    } else if (style == 4) {
        // Silk: three thin translucent ribbons, slow sine waves that cross each other softly.
        float amp = (0.25 + 0.75 * v) * rise * 0.25;
        float base = 1.5 + top * 0.45;
        float y1 = base + amp * sin(lx * 0.034 + phase * EV_TAU);
        float y2 = base + amp * 0.8 * sin(lx * 0.052 - phase * EV_TAU * 2.0 + 2.1);
        float y3 = base + amp * 0.6 * sin(lx * 0.023 + phase * EV_TAU * 3.0 + 4.2);
        float level = 0.10 + 0.90 * v;
        float r1 = ev_gauss(h - y1, 0.9) * 0.28 + ev_gauss(h - y1, 3.0) * 0.07 * level;
        float r2 = ev_gauss(h - y2, 0.8) * 0.24 + ev_gauss(h - y2, 2.6) * 0.06 * level;
        float r3 = ev_gauss(h - y3, 0.7) * 0.20 + ev_gauss(h - y3, 2.2) * 0.05 * level;
        a = ev_over(ev_over(ev_over(ev_over(r1, r2), r3), liquid * 0.8), ev_over(rest * 0.7, dip * 0.6));
    } else if (style == 5) {
        // Breath: a full-width soft glow whose height and brightness follow the loudness.
        float sway = 1.0 + 0.08 * sin(lx * 0.02 + phase * EV_TAU);
        float glow_h = (3.0 + breath * rise * 0.45) * sway;
        float body = ev_gauss(max(h, 0.0), glow_h * 0.55) * above;
        float glow = body * (0.08 + 0.34 * breath);
        float soak = below * exp(h / 2.6) * (0.06 + 0.12 * breath);
        a = ev_over(ev_over(glow, soak), liquid * 0.9);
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
        float within = 1.0 - smoothstep(shape_top - 0.8, shape_top + 0.8, h);
        float fade = pow(clamp(1.0 - h / shape_top, 0.0, 1.0), 1.1);
        float frostFill = within * above * fade * (0.12 + 0.30 * smoothstep(0.0, 4.0, peak));
        float frostRim = ev_gauss(h - shape_top, 0.8) * (0.10 + 0.22 * smoothstep(0.0, 6.0, peak));
        a = ev_over(ev_over(ev_over(frostFill, frostRim), liquid * 0.7), ev_over(rest, dip));
    }

    return clamp(a * ends * clamp(0.75 + 0.25 * intensity, 0.6, 1.1), 0.0, 0.6);
}

// Two looks cross-blended: `mixW` is how much of look B is in (0 = only A, 1 = only B).
// Only the look(s) actually showing are worked out.
static float ev_mixed(int a, int b, float mixW, float lx, float h, EVParams u) {
    if (mixW >= 1.0) { return ev_light(b, lx, h, u); }
    if (mixW <= 0.0) { return ev_light(a, lx, h, u); }
    return mix(ev_light(a, lx, h, u), ev_light(b, lx, h, u), mixW);
}

// Hue 0...1 to a fully bright colour.
static float3 ev_hue(float h) {
    return clamp(abs(fract(h + float3(0.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0) - 1.0, 0.0, 1.0);
}

// The edge colour at one spot, already mixed into milky white. mode 0: plain, left to right. 1: rainbow,
// the hue runs along the bar and drifts. 2: heat, red low, yellow-white high.
static float3 ev_tint(float mode, float4 colL, float3 colR, float lx, float h, float width, float phase, float reach) {
    float3 milk = float3(0.96, 0.95, 0.98);
    float x = clamp(lx / width, 0.0, 1.0);
    if (mode > 1.5) {
        float t = clamp(h / max(reach, 1.0), 0.0, 1.0);
        float3 c = mix(float3(0.95, 0.15, 0.05), float3(1.0, 0.55, 0.10), smoothstep(0.0, 0.4, t));
        c = mix(c, float3(1.0, 0.88, 0.35), smoothstep(0.4, 0.75, t));
        c = mix(c, float3(1.0, 1.0, 0.85), smoothstep(0.75, 1.0, t));
        return mix(milk, c, 0.85);
    }
    if (mode > 0.5) {
        return mix(milk, ev_hue(fract(x * 0.8 + phase)), 0.8);
    }
    float3 across = mix(colL.rgb, colR, x);
    return mix(milk, across, 0.65 * colL.a);
}

// The extra light on top of any look: the kick glow, the singing line and the sparks.
// lx across the bar, hh the height above the bar's outline there. ex: see EdgeVizFrame in Swift.
static float ev_extra(float lx, float hh, EVParams u, device const float *ex, float v, float top) {
    float a = 0.0;
    // Kick glow: a soft wide glow around the line.
    float glow = ex[0];
    if (glow > 0.003) {
        float g = ev_gauss(hh - top, 5.0) * 0.26 * (0.35 + 0.65 * v) + ev_gauss(hh - top, 11.0) * 0.07 * v;
        a = ev_over(a, g * glow);
    }
    // Singing line: thinner than the main line, following the middle sounds.
    float gate = ex[1];
    if (gate > 0.01) {
        float t = lx / u.width * float(EV_COLS);
        float taper = 0.35 + 0.65 * smoothstep(0.0, max(u.radius, 1.0), min(lx, u.width - lx));
        float vv = ev_curve(ex + 4, t) * taper;
        float vtop = vv * u.reach * 0.8;
        float line = ev_gauss(hh - vtop, 0.6) * 0.26 + ev_gauss(hh - vtop, 2.2) * 0.08 * vv;
        a = ev_over(a, line * gate * smoothstep(0.03, 0.15, vv));
    }
    // Sparks: ten small dots floating up from the line.
    for (int i = 0; i < 10; i = i + 1) {
        float alpha = ex[28 + i * 3 + 2];
        if (alpha > 0.01) {
            float2 at = float2(ex[28 + i * 3] * u.width, ex[28 + i * 3 + 1]);
            float d = length(float2(lx, hh) - at);
            float spot = (1.0 - smoothstep(0.6, 2.0, d)) * 0.55 + ev_gauss(d, 3.2) * 0.18;
            a = ev_over(a, spot * alpha);
        }
    }
    return a;
}

// The SwiftUI colour effect. The input colour is ignored; the view only gives the pixels to paint.
//  size: the layer's size in points. barTop: y of the bar's top edge inside the layer. radius: the
//  bar's corner radius. reach: how high a full column lifts the edge. maxLift: the highest thing drawn
//  now (points), so empty space above it costs nothing. lite: 1 in Low Power Mode (no soft shadow).
//  colL/colR: edge colour at the left and right end (rgb; colL.a is the strength, colR.a the colour mode).
//  oldL/oldR: the colour being wiped away. wipe: x = 0 none, 1 new song (from the left), -1 AutoMix
//  (from the right); y = where the soft edge of the wipe is. cols: the 24 smoothed columns.
//  ex: kick glow, singing line strength and columns, sparks.
[[ stitchable ]] half4 edgeViz(float2 position, half4 color, float2 size, float styleA, float styleB, float mixW,
                               float intensity, float phase, float breath, float barTop, float radius,
                               float reach, float maxLift, float lite, float4 colL, float4 colR,
                               float4 oldL, float4 oldR, float2 wipe,
                               device const float *cols, int colCount, device const float *ex, int exCount) {
    EVParams u;
    u.intensity = intensity;
    u.phase = phase;
    u.breath = breath;
    u.rise = reach;
    u.reach = reach;
    u.width = size.x;
    u.radius = radius;
    u.depth = size.y - barTop;
    u.cols = cols;
    int a = int(styleA + 0.5);
    int b = int(styleB + 0.5);

    // h is the height above the bar's top edge.
    float h = barTop - position.y;
    float lx = position.x;
    if (lx < 0.0 || lx > u.width || position.y < 0.0 || colCount < EV_COLS) {
        return half4(0.0h);
    }
    // Nothing is drawn well above the highest column or spark (the glow reaches about 15 points above it).
    if (h > maxLift + 20.0) { return half4(0.0h); }

    float light = ev_mixed(a, b, mixW, lx, h, u);

    // The extras, measured from the bar's outline like the looks are.
    if (exCount >= 58) {
        float base = ev_baseline(lx, u.width, u.radius);
        float hh = h + base;
        float ends = 1.0 - smoothstep(u.depth - 5.0, u.depth, base);
        float taper = 0.35 + 0.65 * smoothstep(0.0, max(u.radius, 1.0), min(lx, u.width - lx));
        float v = ev_curve(cols, lx / u.width * float(EV_COLS)) * taper;
        float extra = ev_extra(lx, hh, u, ex, v, v * reach) * ends * clamp(0.75 + 0.25 * intensity, 0.6, 1.1);
        light = ev_over(light, clamp(extra, 0.0, 0.6));
    }

    // Soft shadow under the light, like light resting on glass: the light shifted down a little and
    // blurred with a ring of six taps. Skipped in Low Power Mode.
    float sa = 0.0;
    if (lite < 0.5) {
        float hs = h + 1.2;
        float sum = ev_mixed(a, b, mixW, lx, hs, u);
        for (int k = 0; k < 6; k = k + 1) {
            float ang = float(k) * 1.0471976 + 0.5;
            float2 dir = float2(cos(ang), sin(ang));
            sum = sum + 0.8 * ev_mixed(a, b, mixW, lx + dir.x * 3.0, hs + dir.y * 3.0, u);
        }
        float blur = sum / 5.8;
        // Weight by how much light there is, so a faint resting line makes almost no shadow.
        float weight = smoothstep(0.015, 0.07, blur);
        sa = min(2.6 * blur, 0.20) * weight;
    }

    // The edge colour (see ev_tint). While a colour wipe runs, the old and the new colour are both worked
    // out and the wipe decides how much of each shows at this spot.
    float3 rgb = ev_tint(colR.a, colL, colR.rgb, lx, h, u.width, phase, reach);
    if (wipe.x > 0.5 || wipe.x < -0.5) {
        float along = (wipe.x > 0.0) ? lx / u.width : 1.0 - lx / u.width;
        float wNew = 1.0 - smoothstep(wipe.y - 0.12, wipe.y, along);
        float3 old = ev_tint(oldR.a, oldL, oldR.rgb, lx, h, u.width, phase, reach);
        rgb = mix(old, rgb, wNew);
    }
    float3 shadow = float3(0.40, 0.46, 0.60);
    // Premultiplied: milk light over the shadow.
    float outA = light + sa * (1.0 - light);
    float3 outRgb = rgb * light + shadow * sa * (1.0 - light);
    return half4(half3(outRgb), half(outA));
}
