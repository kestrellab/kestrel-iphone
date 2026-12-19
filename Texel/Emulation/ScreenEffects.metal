// Screen effects for software-rendered consoles (ScreenEffect.swift, ScreenEffectLayer.swift).
//
// Each effect is one full-screen pass from the game's frame to the screen, at the screen's own resolution.
// Ported from the libretro shader collections (https://github.com/libretro/slang-shaders), keeping each
// author's notice below. Texel is GPL-3.0; the GPL-2.0-or-later code is used under version 3.
//
// Changes for Texel, common to all three: Metal Shading Language; a crop rectangle so one frame can feed
// each of the DS's two screens; and a "grid" that halves frames of more than 300 lines (N64 and PlayStation
// at 480 lines), so scanlines stay the size of the console's own lines.

#include <metal_stdlib>
using namespace metal;

// Must match ScreenEffectUniforms in ScreenEffectLayer.swift.
struct ScreenEffectUniforms {
    float2 sourceOrigin;   // the crop's top-left corner in the frame, in frame pixels
    float2 sourceSize;     // the crop's size in frame pixels
    float2 textureSize;    // the whole frame's size
    float2 outputSize;     // the drawable's size in screen pixels
    float2 gridSize;       // the console's pixel grid: sourceSize, or half of it for 480-line frames
    float2 flags;          // CRT only: x = 1 decodes the frame's gamma, y = 1 encodes the output's (not sRGB-typed)
    float4 parameters;     // per effect, see ScreenEffect.parameters(for:)
};

struct ScreenEffectVertex {
    float4 position [[position]];
    float2 uv;             // 0...1 across the crop, y down
};

// One triangle that covers the drawable.
vertex ScreenEffectVertex screenEffectVertex(uint vid [[vertex_id]]) {
    float2 corner = float2((vid << 1) & 2, vid & 2);
    ScreenEffectVertex out;
    out.position = float4(corner * 2.0 - 1.0, 0.0, 1.0);
    out.uv = float2(corner.x, 1.0 - corner.y);
    return out;
}

constexpr sampler linearClamp(address::clamp_to_edge, filter::linear);

// The colour of one cell of the console's grid. For a full-size grid that is exactly one frame pixel; for a
// halved grid the linear filter averages the frame pixels that make it up.
static inline float3 gridTexel(texture2d<float> frame, float2 cell, constant ScreenEffectUniforms &u) {
    cell = clamp(cell, float2(0.0), u.gridSize - 1.0);
    float2 pixel = u.sourceOrigin + (cell + 0.5) * (u.sourceSize / u.gridSize);
    return frame.sample(linearClamp, pixel / u.textureSize).rgb;
}

// A point on the grid (in grid cells) to texture coordinates, filtered, kept inside the crop.
static inline float3 gridSample(texture2d<float> frame, float2 position, constant ScreenEffectUniforms &u) {
    position = clamp(position, float2(0.5), u.gridSize - 0.5);
    float2 pixel = u.sourceOrigin + position * (u.sourceSize / u.gridSize);
    return frame.sample(linearClamp, pixel / u.textureSize).rgb;
}

// ---------------------------------------------------------------------------------------------------------
// LCD grid, from zfast_lcd_standard (handheld/shaders/zfast_lcd.slang):
//
//    zfast_lcd_standard - A very simple LCD shader meant to be used at 1080p
//        on the raspberry pi 3.
//
//    Copyright (C) 2017 Greg Hogan (SoltanGris42)
//    This program is free software; you can redistribute it and/or modify it
//    under the terms of the GNU General Public License as published by the Free
//    Software Foundation; either version 2 of the License, or (at your option)
//    any later version.
//
// Texel's changes: the lines fade out when a frame pixel covers fewer than four screen pixels, where a grid
// would only shimmer; the "GBA gamma hack" is a parameter, on for the Game Boy family.
//
// parameters.x: border multiplier (zfast's BORDERMULT). parameters.y: 1 darkens mid-tones (GBAGAMMA).

fragment float4 screenEffectLCD(ScreenEffectVertex in [[stage_in]],
                                texture2d<float> frame [[texture(0)]],
                                constant ScreenEffectUniforms &u [[buffer(0)]]) {
    float2 position = in.uv * u.gridSize;
    float2 cell = floor(position);
    float2 distanceFromCentre = abs(position - cell - 0.5);

    float y = max(distanceFromCentre.x, distanceFromCentre.y);
    y = y * y;
    float yy = y * y;
    float yyy = yy * y;

    float scale = min(u.outputSize.x / u.gridSize.x, u.outputSize.y / u.gridSize.y);
    float border = u.parameters.x * smoothstep(2.0, 4.0, scale);
    float lineWeight = 1.0 - border * (yy - 2.7 * yyy);

    float3 colour = gridTexel(frame, cell, u) * lineWeight;
    if (u.parameters.y > 0.5) colour *= 0.6 + 0.4 * colour;
    return float4(colour, 1.0);
}

// ---------------------------------------------------------------------------------------------------------
// Scanlines, from zfast_crt_standard (crt/shaders/zfast_crt/zfast_crt_impl.inc), with its fine mask:
//
//    zfast_crt_standard - A simple, fast CRT shader.
//
//    Copyright (C) 2017 Greg Hogan (SoltanGris42)
//
//    This program is free software; you can redistribute it and/or modify it
//    under the terms of the GNU General Public License as published by the Free
//    Software Foundation; either version 2 of the License, or (at your option)
//    any later version.
//
//    Notes:  This shader does scaling with a weighted linear filter for adjustable
//    sharpness on the x and y axes based on the algorithm by Inigo Quilez here:
//    http://www.iquilezles.org/www/articles/texture/texture.htm
//    but modified to be somewhat sharper.  Then a scanline effect that varies
//    based on pixel brighness is applied along with a monochrome aperture mask.
//
// Texel's changes: the default parameters are constants.

constant float kZfastBlurScaleX = 0.30;
constant float kZfastLowLumScan = 6.0;
constant float kZfastHighLumScan = 8.0;
constant float kZfastBrightBoost = 1.25;
constant float kZfastMaskDark = 0.25;
constant float kZfastMaskFade = 0.8;

fragment float4 screenEffectScanlines(ScreenEffectVertex in [[stage_in]],
                                      texture2d<float> frame [[texture(0)]],
                                      constant ScreenEffectUniforms &u [[buffer(0)]]) {
    // Like "Quilez scaling", but sharper.
    float2 p = in.uv * u.gridSize;
    float2 i = floor(p) + 0.5;
    float2 f = p - i;
    p = i + 4.0 * f * f * f;
    p.x = mix(p.x, in.uv.x * u.gridSize.x, kZfastBlurScaleX);
    float y = f.y * f.y;
    float yy = y * y;

    float whichMask = fract(floor(in.position.x) * -0.4999);
    float mask = 1.0 + float(whichMask < 0.5) * -kZfastMaskDark;

    float3 colour = gridSample(frame, p, u);

    float scanLineWeight = kZfastBrightBoost - kZfastLowLumScan * (y - 2.05 * yy);
    float scanLineWeightB = 1.0 - kZfastHighLumScan * (yy - 2.8 * yy * y);
    float maskFade = 0.3333 * kZfastMaskFade;
    return float4(colour * mix(scanLineWeight * mask, scanLineWeightB, dot(colour, float3(maskFade))), 1.0);
}

// ---------------------------------------------------------------------------------------------------------
// CRT, from crt-lottes (crt/shaders/crt-lottes.slang):
//
//    PUBLIC DOMAIN CRT STYLED SCAN-LINE SHADER
//
//      by Timothy Lottes
//
//    This is more along the style of a really good CGA arcade monitor.
//    With RGB inputs instead of NTSC.
//    The shadow mask example has the mask rotated 90 degrees for less chromatic aberration.
//
//    Left it unoptimized to show the theory behind the algorithm.
//
//    It is an example what I personally would want as a display option for pixel art games.
//    Please take and use, change, or whatever.
//
// Texel's changes: the frame and the drawable use sRGB pixel formats, so the GPU converts to and from linear
// light instead of the shader; the filter shape is fixed at 2 (a Gaussian, so no pow per tap); the parameters
// are libretro's defaults as constants, except the brightness boost, applied after the mask in linear light;
// the curved edge is antialiased and black; the bloom reads only the taps that carry light (see below). Frames from Vulkan cores (PSP) arrive without an sRGB view, so
// for them the shader converts with a 2.2 gamma itself (flags).
//
// parameters.x: brightness boost.

constant float kLottesHardScan = -8.0;
constant float kLottesHardPix = -3.0;
constant float kLottesWarpX = 0.031;
constant float kLottesWarpY = 0.041;
constant float kLottesMaskDark = 0.5;
constant float kLottesMaskLight = 1.5;
constant float kLottesHardBloomPix = -1.5;
constant float kLottesHardBloomScan = -2.0;
constant float kLottesBloomAmount = 0.15;

// 1D Gaussian.
static inline float lottesGaus(float position, float scale) {
    return exp2(scale * position * position);
}

// The scanlines (libretro's Tri: 3 + 5 + 3 taps over the nearest three lines) plus the small bloom, from one set of
// 15 reads: the nearest three lines, five pixels each. The original's bloom also reads lines +-2 and pixels +-3; at
// these settings those taps weigh under 1% of the light (exp2(-2 * 1.5^2) * bloom 0.15 for the lines, exp2(-1.5 * 2.5^2)
// for the pixels), so they are left out: 15 reads and 13 exp2 per screen pixel instead of 42 and 42.
static inline float3 lottesScanlinesAndBloom(texture2d<float> frame, float2 position, constant ScreenEffectUniforms &u) {
    float2 base = floor(position);
    float2 distance = 0.5 - (position - base);
    float pixWeight[5], bloomWeight[5];
    for (int tap = -2; tap <= 2; tap++) {
        pixWeight[tap + 2] = lottesGaus(distance.x + float(tap), kLottesHardPix);
        bloomWeight[tap + 2] = lottesGaus(distance.x + float(tap), kLottesHardBloomPix);
    }
    float3 scanlines = 0.0;
    float3 bloom = 0.0;
    for (int line = -1; line <= 1; line++) {
        int pixRadius = line == 0 ? 2 : 1; // Tri: 5 taps on the current line, 3 on its neighbours
        float3 pixSum = 0.0, bloomSum = 0.0;
        float pixWeights = 0.0, bloomWeights = 0.0;
        for (int tap = -2; tap <= 2; tap++) {
            float3 texel = gridTexel(frame, base + float2(tap, line), u);
            if (u.flags.x > 0.5) texel = pow(texel, 2.2);
            bloomSum += texel * bloomWeight[tap + 2];
            bloomWeights += bloomWeight[tap + 2];
            if (abs(tap) <= pixRadius) {
                pixSum += texel * pixWeight[tap + 2];
                pixWeights += pixWeight[tap + 2];
            }
        }
        scanlines += pixSum / pixWeights * lottesGaus(distance.y + float(line), kLottesHardScan);
        bloom += bloomSum / bloomWeights * lottesGaus(distance.y + float(line), kLottesHardBloomScan);
    }
    return scanlines + bloom * kLottesBloomAmount;
}

// Distortion of scanlines.
static inline float2 lottesWarp(float2 uv) {
    uv = uv * 2.0 - 1.0;
    uv *= float2(1.0 + uv.y * uv.y * kLottesWarpX, 1.0 + uv.x * uv.x * kLottesWarpY);
    return uv * 0.5 + 0.5;
}

// Stretched VGA style shadow mask (libretro's shadowMask 3), in screen pixels.
static inline float3 lottesMask(float2 pixel) {
    float3 mask = float3(kLottesMaskDark);
    float x = fract((pixel.x + pixel.y * 3.0) * 0.166666666);
    if (x < 0.333) mask.r = kLottesMaskLight;
    else if (x < 0.666) mask.g = kLottesMaskLight;
    else mask.b = kLottesMaskLight;
    return mask;
}

fragment float4 screenEffectCRT(ScreenEffectVertex in [[stage_in]],
                                texture2d<float> frame [[texture(0)]],
                                constant ScreenEffectUniforms &u [[buffer(0)]]) {
    float2 uv = lottesWarp(in.uv);
    // Black beyond the curved edge, with a one-pixel fade.
    float2 inside = min(uv, 1.0 - uv) * u.outputSize;
    float visible = saturate(min(inside.x, inside.y) + 0.5);
    if (visible <= 0.0) return float4(0.0, 0.0, 0.0, 1.0);

    float2 position = uv * u.gridSize;
    float3 colour = lottesScanlinesAndBloom(frame, position, u);
    colour *= u.parameters.x * lottesMask(in.position.xy);
    colour *= visible;
    if (u.flags.y > 0.5) colour = pow(saturate(colour), 1.0 / 2.2);
    return float4(colour, 1.0);
}

// ---------------------------------------------------------------------------------------------------------
// Pocket Green, Soft Panel and Arcade Tube: original Kestrel code (GPL-3.0), one pass each like the effects above.
// Each runs only while it is chosen; with no effect the frame never comes through these shaders.

constant float3 kLuma = float3(0.299, 0.587, 0.114);

// How visible a grid can be at this size: none while a console pixel covers fewer than two screen pixels (a grid
// would only shimmer), full from four.
static inline float gridVisibility(constant ScreenEffectUniforms &u) {
    float scale = min(u.outputSize.x / u.gridSize.x, u.outputSize.y / u.gridSize.y);
    return smoothstep(2.0, 4.0, scale);
}

// ---------------------------------------------------------------------------------------------------------
// Pocket Green: each console pixel becomes a square dot in one of four shades of pea green, picked by its
// brightness, and the bare panel shows between the dots.
//
// parameters.x: how much of the bare panel shows at the dots' edges.

constant float3 kPocketShades[4] = {
    float3(0.098, 0.188, 0.110),
    float3(0.247, 0.388, 0.204),
    float3(0.553, 0.659, 0.278),
    float3(0.792, 0.851, 0.522),
};

fragment float4 screenEffectPocketGreen(ScreenEffectVertex in [[stage_in]],
                                        texture2d<float> frame [[texture(0)]],
                                        constant ScreenEffectUniforms &u [[buffer(0)]]) {
    float2 position = in.uv * u.gridSize;
    float2 cell = floor(position);
    float2 local = abs(position - cell - 0.5);

    float brightness = dot(gridTexel(frame, cell, u), kLuma);
    int shade = int(clamp(floor(brightness * 4.0), 0.0, 3.0));
    float3 colour = kPocketShades[shade];

    float edge = smoothstep(0.30, 0.5, max(local.x, local.y)) * gridVisibility(u);
    float3 panel = kPocketShades[3] * 0.94;
    colour = mix(colour, panel, edge * u.parameters.x);
    return float4(colour, 1.0);
}

// ---------------------------------------------------------------------------------------------------------
// Soft Panel: a gently blurred, slightly washed-out handheld screen with a faint grid. The sharp pixel and the
// filtered picture are blended, the colours drift towards grey, blacks lift a little, and fine lines show between
// the pixels.
//
// parameters.x: how dark the lines between pixels are. parameters.y: how far colours wash towards grey.
// parameters.z: 1 darkens mid-tones, as the LCD grid does for the Game Boy family.

constant float kSoftPanelBlend = 0.6;

fragment float4 screenEffectSoftPanel(ScreenEffectVertex in [[stage_in]],
                                      texture2d<float> frame [[texture(0)]],
                                      constant ScreenEffectUniforms &u [[buffer(0)]]) {
    float2 position = in.uv * u.gridSize;
    float2 cell = floor(position);
    float2 local = abs(position - cell - 0.5);

    float3 sharp = gridTexel(frame, cell, u);
    float3 soft = gridSample(frame, position, u);
    float3 colour = mix(sharp, soft, kSoftPanelBlend);

    colour = mix(colour, float3(dot(colour, kLuma)), u.parameters.y);
    colour = colour * 0.94 + 0.035;
    if (u.parameters.z > 0.5) colour *= 0.7 + 0.3 * colour;

    float lines = smoothstep(0.34, 0.5, max(local.x, local.y)) * gridVisibility(u);
    colour *= 1.0 - u.parameters.x * lines;
    return float4(colour, 1.0);
}

// ---------------------------------------------------------------------------------------------------------
// Arcade Tube: a cabinet monitor. A deeper curve than CRT, rounded dark corners, scanline beams that widen with
// brightness, a vertical stripe mask and a light vignette. Works in linear light like CRT (sRGB formats, or the
// flags for the PSP's Vulkan frames).
//
// parameters.x: brightness boost.

constant float kTubeWarpX = 0.06;
constant float kTubeWarpY = 0.08;
constant float kTubeCorner = 0.05;     // corner radius, as a share of the drawable's shorter side
constant float kTubeScan = 10.0;       // how quickly a beam fades away from its line's centre
constant float kTubeSharpen = 0.75;    // 0 is plain linear filtering along the line, 1 is fully sharpened
constant float kTubeMaskDark = 0.7;
constant float kTubeMaskLight = 1.3;

static inline float2 tubeWarp(float2 uv) {
    uv = uv * 2.0 - 1.0;
    uv *= float2(1.0 + uv.y * uv.y * kTubeWarpX, 1.0 + uv.x * uv.x * kTubeWarpY);
    return uv * 0.5 + 0.5;
}

// A beam's light `away` lines from its centre: bright pixels make wider beams.
static inline float3 tubeBeam(float3 colour, float away) {
    return colour * exp2(-kTubeScan * away * away / mix(float3(0.45), float3(1.0), colour));
}

fragment float4 screenEffectArcadeTube(ScreenEffectVertex in [[stage_in]],
                                       texture2d<float> frame [[texture(0)]],
                                       constant ScreenEffectUniforms &u [[buffer(0)]]) {
    float2 uv = tubeWarp(in.uv);

    // A rounded rectangle in screen pixels, black outside with a one-pixel fade.
    float radius = kTubeCorner * min(u.outputSize.x, u.outputSize.y);
    float2 halfSize = u.outputSize * 0.5;
    float2 corner = abs((uv - 0.5) * u.outputSize) - (halfSize - radius);
    float outside = length(max(corner, float2(0.0))) + min(max(corner.x, corner.y), 0.0) - radius;
    float visible = saturate(0.5 - outside);
    if (visible <= 0.0) return float4(0.0, 0.0, 0.0, 1.0);

    float2 position = uv * u.gridSize;
    // Along the line: sharpened towards each pixel's centre, a little of the plain filter kept.
    float centre = floor(position.x) + 0.5;
    float offset = position.x - centre;
    float x = mix(position.x, centre + 4.0 * offset * offset * offset, kTubeSharpen);
    // The two nearest lines and how far this point is from the first.
    float row = floor(position.y - 0.5);
    float between = position.y - 0.5 - row;

    float3 upper = gridSample(frame, float2(x, row + 0.5), u);
    float3 lower = gridSample(frame, float2(x, row + 1.5), u);
    if (u.flags.x > 0.5) {
        upper = pow(upper, 2.2);
        lower = pow(lower, 2.2);
    }
    float3 colour = tubeBeam(upper, between) + tubeBeam(lower, 1.0 - between);

    int stripe = int(in.position.x) % 3;
    float3 mask = float3(kTubeMaskDark);
    if (stripe == 0) mask.r = kTubeMaskLight;
    else if (stripe == 1) mask.g = kTubeMaskLight;
    else mask.b = kTubeMaskLight;

    float2 edges = uv * (1.0 - uv);
    float vignette = 0.85 + 0.15 * saturate(edges.x * edges.y * 16.0);

    colour *= u.parameters.x * mask * vignette * visible;
    if (u.flags.y > 0.5) colour = pow(saturate(colour), 1.0 / 2.2);
    return float4(colour, 1.0);
}

// ---------------------------------------------------------------------------------------------------------
// Curved glass: Arcade Tube's curve alone, for a skin that draws its own tube around the picture. Frame pixels stay
// sharp: only the screen pixels on a border between two of them are blended.

fragment float4 screenEffectCurvedGlass(ScreenEffectVertex in [[stage_in]],
                                        texture2d<float> frame [[texture(0)]],
                                        constant ScreenEffectUniforms &u [[buffer(0)]]) {
    float2 uv = tubeWarp(in.uv);
    // Black beyond the curved edge, with a one-pixel fade.
    float2 beyond = (abs(uv - 0.5) - 0.5) * u.outputSize;
    float visible = saturate(0.5 - max(beyond.x, beyond.y));
    if (visible <= 0.0) return float4(0.0, 0.0, 0.0, 1.0);

    float2 position = uv * u.sourceSize;
    float2 scale = max(u.outputSize / u.sourceSize, float2(1.0));
    float2 cell = floor(position);
    float2 offset = position - cell - 0.5;
    float2 level = 0.5 - 0.5 / scale;
    float2 pixel = cell + 0.5 + (offset - clamp(offset, -level, level)) * scale;
    pixel = clamp(pixel, float2(0.5), u.sourceSize - 0.5);
    float3 colour = frame.sample(linearClamp, (u.sourceOrigin + pixel) / u.textureSize).rgb;
    return float4(colour * visible, 1.0);
}
