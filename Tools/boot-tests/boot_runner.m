// Headless libretro boot test, built for the iOS Simulator and started with `xcrun simctl spawn`.
//
// It loads one core binary (the committed ios-arm64-simulator slice of a Cores/*.xcframework, built from the same
// sources and patches as the device slice), boots one test program, runs a number of frames and reports what happened
// as one JSON line that starts with "BOOTTEST_RESULT ". Tools/boot-tests/run.py decides pass or fail from it.
//
// The environment answers follow the app's frontend (Texel/Emulation/EmulatorSession.swift, LibretroHost.swift,
// OpenGLRender.swift): core options v2, the option presets the app sets (passed here with -o), OpenGL ES 3 for cores
// that ask for it and, with --vulkan, Vulkan through the app's TexelHardwareRender.c on MoltenVK.

#import <Foundation/Foundation.h>
#import <OpenGLES/EAGL.h>
#import <OpenGLES/ES3/gl.h>
#include <dlfcn.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <signal.h>
#include <unistd.h>
#include <zlib.h>
#include <CommonCrypto/CommonDigest.h>
#include "libretro.h"
#ifdef BOOTTEST_VULKAN
// The app's own Vulkan frontend half (Texel/Emulation/HardwareRender), on the MoltenVK simulator slice.
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#include "TexelHardwareRender.h"
#endif

// MARK: - Options

typedef struct {
    char *key;
    char *def;
    char **values;
    int count;
} Option;

static Option options[1024];
static int optionCount;
static char *presetKeys[128], *presetValues[128];
static int presetCount;
static char badPresets[4096];

static void addPreset(const char *pair) {
    const char *eq = strchr(pair, '=');
    if (!eq || presetCount >= 128) return;
    presetKeys[presetCount] = strndup(pair, (size_t)(eq - pair));
    presetValues[presetCount] = strdup(eq + 1);
    presetCount++;
}

static void clearOptions(void) {
    for (int i = 0; i < optionCount; i++) {
        free(options[i].key);
        free(options[i].def);
        for (int j = 0; j < options[i].count; j++) free(options[i].values[j]);
        free(options[i].values);
    }
    optionCount = 0;
}

static void declareOption(const char *key, const char *def, const char **values, int count) {
    if (optionCount >= 1024) return;
    Option *o = &options[optionCount++];
    o->key = strdup(key);
    o->values = calloc((size_t)count + 1, sizeof(char *));
    for (int i = 0; i < count; i++) o->values[i] = strdup(values[i]);
    o->count = count;
    o->def = strdup(def ? def : (count ? values[0] : ""));
}

static void declareV1(const struct retro_core_option_definition *d) {
    clearOptions();
    for (; d && d->key; d++) {
        const char *values[RETRO_NUM_CORE_OPTION_VALUES_MAX];
        int n = 0;
        while (n < RETRO_NUM_CORE_OPTION_VALUES_MAX && d->values[n].value) { values[n] = d->values[n].value; n++; }
        declareOption(d->key, d->default_value, values, n);
    }
}

static void declareV2(const struct retro_core_options_v2 *table) {
    clearOptions();
    if (!table) return;
    for (const struct retro_core_option_v2_definition *d = table->definitions; d && d->key; d++) {
        const char *values[RETRO_NUM_CORE_OPTION_VALUES_MAX];
        int n = 0;
        while (n < RETRO_NUM_CORE_OPTION_VALUES_MAX && d->values[n].value) { values[n] = d->values[n].value; n++; }
        declareOption(d->key, d->default_value, values, n);
    }
}

static void declareLegacy(const struct retro_variable *v) {
    clearOptions();
    for (; v && v->key; v++) {
        // "Title; first|second|third"
        const char *text = v->value ? v->value : "";
        const char *list = strchr(text, ';');
        list = list ? list + 1 : text;
        while (*list == ' ') list++;
        char *copy = strdup(list), *save = NULL;
        const char *values[RETRO_NUM_CORE_OPTION_VALUES_MAX];
        int n = 0;
        for (char *part = strtok_r(copy, "|", &save); part && n < RETRO_NUM_CORE_OPTION_VALUES_MAX; part = strtok_r(NULL, "|", &save)) values[n++] = part;
        declareOption(v->key, n ? values[0] : "", values, n);
        free(copy);
    }
}

/// The app's rule (CoreOptions.value): its preset if the core lists that value, else the core's default.
static bool givenOptionsOnly;  // --given-options-only: unset options read as nothing, not the declared default
static const char *optionValue(const char *key) {
    Option *o = NULL;
    for (int i = 0; i < optionCount; i++) if (!strcmp(options[i].key, key)) { o = &options[i]; break; }
    for (int i = 0; i < presetCount; i++) {
        if (strcmp(presetKeys[i], key)) continue;
        if (!o) return presetValues[i];
        for (int j = 0; j < o->count; j++) if (!strcmp(o->values[j], presetValues[i])) return presetValues[i];
        // A preset the core doesn't offer: the app silently uses the default. Report it, it usually means a rename.
        if (!strstr(badPresets, key) && strlen(badPresets) + strlen(key) + strlen(presetValues[i]) + 4 < sizeof(badPresets)) {
            if (badPresets[0]) strcat(badPresets, ", ");
            strcat(badPresets, key);
            strcat(badPresets, "=");
            strcat(badPresets, presetValues[i]);
        }
    }
    return o && !givenOptionsOnly ? o->def : NULL;
}

// MARK: - State

static char systemDir[1024], saveDir[1024];
static enum retro_pixel_format pixelFormat = RETRO_PIXEL_FORMAT_0RGB1555;
static struct retro_hw_render_callback glRequest;
static bool glRequested;
static bool vulkanLoaded, vulkanActive;
static uint64_t vulkanSerial;
static EAGLContext *glContext;
static GLuint glFramebuffer, glColor, glDepth;
enum { GL_MAX_W = 1920, GL_MAX_H = 1440 };

static uint64_t videoCalls, framesWithData, dupedFrames, hwFrames;
static uint64_t audioFrames, audioNonzero;
static unsigned lastWidth, lastHeight;
static uint8_t *lastRGBA;          // last picture, RGBA8, top row first
static size_t lastRGBACapacity;
static uint64_t lastHash;
static uint64_t distinctHashes[64];
static int distinctHashCount;
static bool recordHashes;
static uint64_t recorded[512];
static int recordedCount;
static int logLines;
static const char *volatile stage = "dlopen";

static void timedOut(int sig) {
    (void)sig;
    // Only async-signal-safe calls here.
    static const char head[] = "BOOTTEST_TIMEOUT stage=";
    write(1, head, sizeof head - 1);
    write(1, (const char *)stage, strlen((const char *)stage));
    write(1, "\n", 1);
    _exit(3);
}

static void RETRO_CALLCONV coreLog(enum retro_log_level level, const char *fmt, ...) {
    if (logLines++ > 4000) return;
    static const char *names[] = {"debug", "info", "warn", "error"};
    fprintf(stderr, "[core %s] ", names[level < 4 ? level : 3]);
    va_list args;
    va_start(args, fmt);
    vfprintf(stderr, fmt, args);
    va_end(args);
}

#ifdef BOOTTEST_VULKAN
static void hwLog(int level, const char *message) {
    if (logLines++ > 4000 || !message) return;
    fprintf(stderr, "[hw %d] %s\n", level, message);
}
#endif

static uintptr_t RETRO_CALLCONV glCurrentFramebuffer(void) { return glFramebuffer; }
static retro_proc_address_t RETRO_CALLCONV glProcAddress(const char *name) {
    return name ? (retro_proc_address_t)dlsym(RTLD_DEFAULT, name) : NULL;
}

static bool RETRO_CALLCONV environment(unsigned cmd, void *data) {
    switch (cmd) {
    case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT:
        if (!data) return false;
        pixelFormat = *(const enum retro_pixel_format *)data;
        return pixelFormat <= RETRO_PIXEL_FORMAT_RGB565;
    case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
        *(const char **)data = systemDir;
        return true;
    case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY:
        *(const char **)data = saveDir;
        return true;
    case RETRO_ENVIRONMENT_GET_INPUT_BITMASKS:
        return true;
    case RETRO_ENVIRONMENT_GET_CAN_DUPE:
        if (data) *(bool *)data = true;
        return true;
    case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE:
        if (data) *(bool *)data = false;
        return true;
    case RETRO_ENVIRONMENT_GET_CORE_OPTIONS_VERSION:
        if (data) *(unsigned *)data = 2;
        return true;
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_V2:
        declareV2(data);
        return true;
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_V2_INTL:
        declareV2(data ? ((const struct retro_core_options_v2_intl *)data)->us : NULL);
        return true;
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS:
        declareV1(data);
        return true;
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_INTL:
        declareV1(data ? ((const struct retro_core_options_intl *)data)->us : NULL);
        return true;
    case RETRO_ENVIRONMENT_SET_VARIABLES:
        declareLegacy(data);
        return true;
    case RETRO_ENVIRONMENT_GET_VARIABLE: {
        struct retro_variable *v = data;
        if (!v || !v->key) return false;
        v->value = optionValue(v->key);
        return v->value != NULL;
    }
    case RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME:
        return true;
    case RETRO_ENVIRONMENT_GET_LOG_INTERFACE:
        ((struct retro_log_callback *)data)->log = coreLog;
        return true;
    case RETRO_ENVIRONMENT_GET_PREFERRED_HW_RENDER:
        // The app answers GLES3 to Flycast only; others hear "none" when Vulkan isn't loaded.
        if (getenv("BOOTTEST_PREFER_GLES3")) { *(unsigned *)data = RETRO_HW_CONTEXT_OPENGLES3; return true; }
        break;
    case RETRO_ENVIRONMENT_SET_HW_RENDER: {
        struct retro_hw_render_callback *cb = data;
        if (!cb) return false;
        // OpenGLRenderContext.adopt: context types 2, 4 and 5 (OpenGL ES 2, 3 and versioned ES).
        if (cb->context_type != RETRO_HW_CONTEXT_OPENGLES2 && cb->context_type != RETRO_HW_CONTEXT_OPENGLES3 &&
            cb->context_type != RETRO_HW_CONTEXT_OPENGLES_VERSION) break;
        cb->get_current_framebuffer = glCurrentFramebuffer;
        cb->get_proc_address = glProcAddress;
        glRequest = *cb;
        glRequested = true;
        fprintf(stderr, "boottest: core asked for OpenGL ES (context type %d, version %u.%u)\n", (int)cb->context_type,
                cb->version_major, cb->version_minor);
        return true;
    }
    default:
        break;
    }
#ifdef BOOTTEST_VULKAN
    // Everything else goes to the app's Vulkan half, as LibretroHost.environment does.
    if (vulkanLoaded && data) {
        int answer = texel_hw_environment(cmd, data);
        if (answer >= 0) return answer != 0;
    }
#endif
    return false;
}

static uint64_t fnv(const uint8_t *p, size_t n, uint64_t h) {
    for (size_t i = 0; i < n; i++) { h ^= p[i]; h *= 1099511628211ULL; }
    return h;
}

static void keepPicture(unsigned w, unsigned h) {
    lastWidth = w;
    lastHeight = h;
    lastHash = fnv(lastRGBA, (size_t)w * h * 4, 14695981039346656037ULL);
    bool seen = false;
    for (int i = 0; i < distinctHashCount; i++) if (distinctHashes[i] == lastHash) seen = true;
    if (!seen && distinctHashCount < 64) distinctHashes[distinctHashCount++] = lastHash;
    if (recordHashes && recordedCount < 512) recorded[recordedCount++] = lastHash;
}

static void ensurePicture(size_t bytes) {
    if (bytes > lastRGBACapacity) {
        lastRGBA = realloc(lastRGBA, bytes);
        lastRGBACapacity = bytes;
    }
}

static void RETRO_CALLCONV videoRefresh(const void *data, unsigned w, unsigned h, size_t pitch) {
    videoCalls++;
    if (!data) { dupedFrames++; return; }
    if (w == 0 || h == 0 || w > 8192 || h > 8192) return;
    framesWithData++;
#ifdef BOOTTEST_VULKAN
    if (vulkanActive) {
        // EmulatorSession.receiveHardwareFrame: present the new image; the capture is the presented picture (BGRX).
        hwFrames++;
        texel_hw_request_capture();
        texel_hw_present();
        uint32_t cw = 0, ch = 0;
        uint64_t serial = texel_hw_copy_capture(NULL, 0, &cw, &ch);
        if (serial && serial != vulkanSerial && cw && ch) {
            ensurePicture((size_t)cw * ch * 4);
            if (texel_hw_copy_capture(lastRGBA, lastRGBACapacity, &cw, &ch)) {
                vulkanSerial = serial;
                for (size_t i = 0; i < (size_t)cw * ch; i++) {
                    uint8_t b = lastRGBA[i * 4];
                    lastRGBA[i * 4] = lastRGBA[i * 4 + 2];
                    lastRGBA[i * 4 + 2] = b;
                    lastRGBA[i * 4 + 3] = 255;
                }
                keepPicture(cw, ch);
            }
        }
        return;
    }
#endif
    if (data == RETRO_HW_FRAME_BUFFER_VALID) {
        hwFrames++;
        if (!glContext) return;
        unsigned rw = w < GL_MAX_W ? w : GL_MAX_W, rh = h < GL_MAX_H ? h : GL_MAX_H;
        ensurePicture((size_t)rw * rh * 4);
        uint8_t *rows = malloc((size_t)rw * rh * 4);
        GLint previous = 0;
        glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &previous);
        glBindFramebuffer(GL_READ_FRAMEBUFFER, glFramebuffer);
        glPixelStorei(GL_PACK_ALIGNMENT, 1);
        glReadPixels(0, 0, (GLsizei)rw, (GLsizei)rh, GL_RGBA, GL_UNSIGNED_BYTE, rows);
        glBindFramebuffer(GL_READ_FRAMEBUFFER, (GLuint)previous);
        // glReadPixels gives the bottom row first; a core with a bottom-left origin draws the picture's top there last.
        bool flip = glRequest.bottom_left_origin;
        for (unsigned y = 0; y < rh; y++) {
            const uint8_t *src = rows + (size_t)(flip ? rh - 1 - y : y) * rw * 4;
            uint8_t *dst = lastRGBA + (size_t)y * rw * 4;
            for (unsigned x = 0; x < rw; x++) { dst[x * 4] = src[x * 4]; dst[x * 4 + 1] = src[x * 4 + 1]; dst[x * 4 + 2] = src[x * 4 + 2]; dst[x * 4 + 3] = 255; }
        }
        free(rows);
        keepPicture(rw, rh);
        return;
    }
    ensurePicture((size_t)w * h * 4);
    for (unsigned y = 0; y < h; y++) {
        const uint8_t *row = (const uint8_t *)data + (size_t)y * pitch;
        uint8_t *dst = lastRGBA + (size_t)y * w * 4;
        for (unsigned x = 0; x < w; x++) {
            uint8_t r, g, b;
            if (pixelFormat == RETRO_PIXEL_FORMAT_XRGB8888) {
                uint32_t p = ((const uint32_t *)row)[x];
                r = (uint8_t)(p >> 16); g = (uint8_t)(p >> 8); b = (uint8_t)p;
            } else if (pixelFormat == RETRO_PIXEL_FORMAT_RGB565) {
                uint16_t p = ((const uint16_t *)row)[x];
                r = (uint8_t)(((p >> 11) & 31) << 3); g = (uint8_t)(((p >> 5) & 63) << 2); b = (uint8_t)((p & 31) << 3);
            } else {
                uint16_t p = ((const uint16_t *)row)[x];
                r = (uint8_t)(((p >> 10) & 31) << 3); g = (uint8_t)(((p >> 5) & 31) << 3); b = (uint8_t)((p & 31) << 3);
            }
            dst[x * 4] = r; dst[x * 4 + 1] = g; dst[x * 4 + 2] = b; dst[x * 4 + 3] = 255;
        }
    }
    keepPicture(w, h);
}

static void countAudio(const int16_t *s, size_t frames) {
    audioFrames += frames;
    for (size_t i = 0; i < frames * 2; i++) if (s[i] > 64 || s[i] < -64) { audioNonzero++; break; }
}
static void RETRO_CALLCONV audioSample(int16_t l, int16_t r) { int16_t s[2] = {l, r}; countAudio(s, 1); }
static size_t RETRO_CALLCONV audioBatch(const int16_t *data, size_t frames) { if (data) countAudio(data, frames); return frames; }
static void RETRO_CALLCONV inputPoll(void) {}
static uint64_t runFrame;
static int pressStartAt = -1;
// --kinp (Tools/netplay-test): recorded buttons, 12 bytes per player per frame (kestrel-android docs/netplay.md):
// buttons int32 (bit n = RETRO_DEVICE_ID_JOYPAD n), then left X, left Y, right X, right Y (int16), little-endian.
static NSData *kinp;
static unsigned kinpPlayers, kinpFrames;
static int16_t kinpRead16(const uint8_t *p) { return (int16_t)(uint16_t)(p[0] | p[1] << 8); }
static int16_t recordedInput(unsigned port, unsigned device, unsigned index, unsigned id) {
    if (port >= kinpPlayers || runFrame >= kinpFrames) return 0;
    const uint8_t *p = (const uint8_t *)kinp.bytes + 10 + ((size_t)runFrame * kinpPlayers + port) * 12;
    uint32_t buttons = (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24;
    // The shared keypad (kestrel-android docs/online-cores.md, section 3): keys 1-9, *, 0, # are buttons bits 16-27,
    // asked as joypad ids 16-27 (or, from a core that asks so, joypad subclass 1 ids 0-11).
    if (device == RETRO_DEVICE_SUBCLASS(RETRO_DEVICE_JOYPAD, 1)) return id < 12 && (buttons >> (16 + id) & 1) ? 1 : 0;
    switch (device & RETRO_DEVICE_MASK) {
    case RETRO_DEVICE_JOYPAD:
        if (id == RETRO_DEVICE_ID_JOYPAD_MASK) return (int16_t)(buttons & 0xFFFF);
        return id < 32 && (buttons >> id & 1) ? 1 : 0;  // 16-27: the shared keypad
    case RETRO_DEVICE_ANALOG:
        if (index > 1 || id > 1) return 0;
        return kinpRead16(p + 4 + index * 4 + id * 2);
    default:
        return 0;
    }
}

static int16_t RETRO_CALLCONV inputState(unsigned port, unsigned device, unsigned index, unsigned id) {
    if (kinp) return recordedInput(port, device, index, id);
    (void)index;
    // Optional: hold Start for a few frames once, to get past a title screen.
    bool start = pressStartAt >= 0 && runFrame >= (uint64_t)pressStartAt && runFrame < (uint64_t)pressStartAt + 6 && port == 0;
    if ((device & RETRO_DEVICE_MASK) != RETRO_DEVICE_JOYPAD || !start) return 0;
    if (id == RETRO_DEVICE_ID_JOYPAD_MASK) return 1 << RETRO_DEVICE_ID_JOYPAD_START;
    return id == RETRO_DEVICE_ID_JOYPAD_START;
}

static bool makeGLContext(char *why, size_t whyLen) {
    glContext = [[EAGLContext alloc] initWithAPI:kEAGLRenderingAPIOpenGLES3];
    if (!glContext) { snprintf(why, whyLen, "EAGLContext (OpenGL ES 3) unavailable"); return false; }
    [EAGLContext setCurrentContext:glContext];
    glGenFramebuffers(1, &glFramebuffer);
    glBindFramebuffer(GL_FRAMEBUFFER, glFramebuffer);
    glGenTextures(1, &glColor);
    glBindTexture(GL_TEXTURE_2D, glColor);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, GL_MAX_W, GL_MAX_H, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, glColor, 0);
    glGenRenderbuffers(1, &glDepth);
    glBindRenderbuffer(GL_RENDERBUFFER, glDepth);
    glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH24_STENCIL8, GL_MAX_W, GL_MAX_H);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_STENCIL_ATTACHMENT, GL_RENDERBUFFER, glDepth);
    if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) { snprintf(why, whyLen, "framebuffer incomplete"); return false; }
    glClearColor(0, 0, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    return true;
}

// MARK: - Output

static void put32(uint8_t *p, uint32_t v) { p[0] = (uint8_t)(v >> 24); p[1] = (uint8_t)(v >> 16); p[2] = (uint8_t)(v >> 8); p[3] = (uint8_t)v; }

static void writeChunk(FILE *f, const char *type, const uint8_t *data, uint32_t len) {
    uint8_t head[8];
    put32(head, len);
    memcpy(head + 4, type, 4);
    fwrite(head, 1, 8, f);
    if (len) fwrite(data, 1, len, f);
    uLong crc = crc32(0, (const Bytef *)type, 4);
    if (len) crc = crc32(crc, data, len);
    uint8_t c[4];
    put32(c, (uint32_t)crc);
    fwrite(c, 1, 4, f);
}

static void writePNG(const char *path) {
    if (!lastRGBA || !lastWidth) return;
    size_t rowBytes = (size_t)lastWidth * 3 + 1, rawLen = rowBytes * lastHeight;
    uint8_t *raw = malloc(rawLen);
    for (unsigned y = 0; y < lastHeight; y++) {
        raw[y * rowBytes] = 0;
        for (unsigned x = 0; x < lastWidth; x++) memcpy(raw + y * rowBytes + 1 + x * 3, lastRGBA + ((size_t)y * lastWidth + x) * 4, 3);
    }
    uLongf zlen = compressBound(rawLen);
    uint8_t *z = malloc(zlen);
    compress2(z, &zlen, raw, rawLen, 6);
    FILE *f = fopen(path, "wb");
    if (f) {
        static const uint8_t sig[8] = {137, 80, 78, 71, 13, 10, 26, 10};
        fwrite(sig, 1, 8, f);
        uint8_t ihdr[13];
        put32(ihdr, lastWidth);
        put32(ihdr + 4, lastHeight);
        ihdr[8] = 8; ihdr[9] = 2; ihdr[10] = 0; ihdr[11] = 0; ihdr[12] = 0;
        writeChunk(f, "IHDR", ihdr, 13);
        writeChunk(f, "IDAT", z, (uint32_t)zlen);
        writeChunk(f, "IEND", NULL, 0);
        fclose(f);
    }
    free(raw);
    free(z);
}

static int distinctColours(void) {
    if (!lastRGBA) return 0;
    uint32_t seen[256];
    int n = 0;
    size_t count = (size_t)lastWidth * lastHeight;
    for (size_t i = 0; i < count && n < 256; i++) {
        uint32_t c = (uint32_t)lastRGBA[i * 4] << 16 | (uint32_t)lastRGBA[i * 4 + 1] << 8 | lastRGBA[i * 4 + 2];
        bool found = false;
        for (int j = 0; j < n; j++) if (seen[j] == c) { found = true; break; }
        if (!found) seen[n++] = c;
    }
    return n;
}

static void jsonString(FILE *f, const char *s) {
    fputc('"', f);
    for (; s && *s; s++) {
        unsigned char c = (unsigned char)*s;
        if (c == '"' || c == '\\') { fputc('\\', f); fputc(c, f); }
        else if (c < 0x20) fprintf(f, "\\u%04x", c);
        else fputc(c, f);
    }
    fputc('"', f);
}

static double now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (double)t.tv_sec + t.tv_nsec / 1e9;
}

static void sha1Hex(const void *data, size_t length, char out[41]) {
    unsigned char digest[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1(data, (CC_LONG)length, digest);
    for (int i = 0; i < CC_SHA1_DIGEST_LENGTH; i++) snprintf(out + i * 2, 3, "%02x", digest[i]);
}

static void usage(void) {
    fprintf(stderr, "usage: boot_runner --core <binary> --content <file> [--frames N] [--state-frames N] [--fullpath]\n"
                    "       [--init-first] [-o key=value]... [--png out.png] [--start-at N] [--timeout S] [--system-dir D] [--save-dir D]\n"
                    "       [--kinp recording.kinp --result out.txt [--no-halfway] [--dump folder]]\n");
    exit(2);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        const char *vulkanPath = NULL;
        const char *corePath = NULL, *content = NULL, *png = NULL, *sys = NULL, *save = NULL;
        int frames = 300, stateFrames = 60, timeout = 0;
        bool fullPath = false, initFirst = false, halfway = true;
        const char *kinpPath = NULL, *resultPath = NULL, *dumpDir = NULL;
        for (int i = 1; i < argc; i++) {
            const char *a = argv[i];
            const char *next = i + 1 < argc ? argv[i + 1] : NULL;
            if (!strcmp(a, "--core") && next) { corePath = next; i++; }
            else if (!strcmp(a, "--content") && next) { content = next; i++; }
            else if (!strcmp(a, "--frames") && next) { frames = atoi(next); i++; }
            else if (!strcmp(a, "--state-frames") && next) { stateFrames = atoi(next); i++; }
            else if (!strcmp(a, "--png") && next) { png = next; i++; }
            else if (!strcmp(a, "--system-dir") && next) { sys = next; i++; }
            else if (!strcmp(a, "--save-dir") && next) { save = next; i++; }
            else if (!strcmp(a, "--timeout") && next) { timeout = atoi(next); i++; }
            else if (!strcmp(a, "--start-at") && next) { pressStartAt = atoi(next); i++; }
            else if (!strcmp(a, "-o") && next) { addPreset(next); i++; }
            else if (!strcmp(a, "--vulkan") && next) { vulkanPath = next; i++; }
            else if (!strcmp(a, "--fullpath")) fullPath = true;
            else if (!strcmp(a, "--kinp") && next) { kinpPath = next; i++; }
            else if (!strcmp(a, "--result") && next) { resultPath = next; i++; }
            else if (!strcmp(a, "--no-halfway")) halfway = false;
            else if (!strcmp(a, "--given-options-only")) givenOptionsOnly = true;
            else if (!strcmp(a, "--dump") && next) { dumpDir = next; i++; }
            else if (!strcmp(a, "--init-first")) initFirst = true;
            else usage();
        }
        if (!corePath || !content || (kinpPath && !resultPath)) usage();
        if (kinpPath) {
            kinp = [NSData dataWithContentsOfFile:@(kinpPath)];
            const uint8_t *k = kinp.bytes;
            if (kinp.length < 10 || memcmp(k, "KINP", 4) || k[4] != 1) { fprintf(stderr, "not a version 1 .kinp\n"); exit(2); }
            kinpPlayers = k[5];
            kinpFrames = (unsigned)k[6] | (unsigned)k[7] << 8 | (unsigned)k[8] << 16 | (unsigned)k[9] << 24;
            if (kinp.length != 10 + (size_t)kinpFrames * kinpPlayers * 12) { fprintf(stderr, ".kinp has the wrong length\n"); exit(2); }
        }
        snprintf(systemDir, sizeof systemDir, "%s", sys ? sys : "/tmp/boottest-system");
        snprintf(saveDir, sizeof saveDir, "%s", save ? save : "/tmp/boottest-save");
        mkdir(systemDir, 0755);
        mkdir(saveDir, 0755);
        setvbuf(stdout, NULL, _IOLBF, 0);
        if (timeout > 0) { signal(SIGALRM, timedOut); alarm((unsigned)timeout); }

        char error[512] = "";
        bool loaded = false, stateSaved = false, stateLoaded = false, stateSame = false;
        size_t stateSize = 0;
        double loadSeconds = 0, runSeconds = 0;
        int stateCompared = 0, stateMismatchAt = -1;
        // BOOTTEST_STATE_OUT: write the saved state to this file. BOOTTEST_STATE_IN: after the run, load this
        // state (one saved elsewhere, e.g. on another device) and report whether the core took it.
        const char *stateOut = getenv("BOOTTEST_STATE_OUT"), *stateIn = getenv("BOOTTEST_STATE_IN");
        bool givenTried = false, givenLoaded = false;
        struct retro_system_info info = {0};
        struct retro_system_av_info av = {0};

        void *core = dlopen(corePath, RTLD_NOW | RTLD_LOCAL);
#define SYM(name) __typeof__(&name) p_##name = core ? (__typeof__(&name))dlsym(core, #name) : NULL
        SYM(retro_api_version);
        SYM(retro_get_system_info);
        SYM(retro_get_system_av_info);
        SYM(retro_set_environment);
        SYM(retro_set_video_refresh);
        SYM(retro_set_audio_sample);
        SYM(retro_set_audio_sample_batch);
        SYM(retro_set_input_poll);
        SYM(retro_set_input_state);
        SYM(retro_init);
        SYM(retro_deinit);
        SYM(retro_load_game);
        SYM(retro_unload_game);
        SYM(retro_run);
        SYM(retro_serialize_size);
        SYM(retro_serialize);
        SYM(retro_unserialize);
        SYM(retro_get_memory_data);
        SYM(retro_get_memory_size);
        SYM(retro_set_controller_port_device);
        if (!core) {
            snprintf(error, sizeof error, "%s", dlerror());
        } else if (!p_retro_api_version || !p_retro_init || !p_retro_load_game || !p_retro_run || !p_retro_set_environment ||
                   !p_retro_get_system_av_info || !p_retro_serialize_size || !p_retro_serialize || !p_retro_unserialize) {
            stage = "symbols";
            snprintf(error, sizeof error, "missing retro_* symbols");
        } else if (p_retro_api_version() != RETRO_API_VERSION) {
            stage = "api";
            snprintf(error, sizeof error, "retro_api_version %u", p_retro_api_version());
        } else {
            if (p_retro_get_system_info) p_retro_get_system_info(&info);
            stage = "init";
#ifdef BOOTTEST_VULKAN
            if (vulkanPath) {
                // LibretroHost.prepare: cores that load Vulkan themselves find it through LIBVULKAN_PATH.
                texel_log_set_sink(hwLog);
                texel_hw_reset();
                setenv("LIBVULKAN_PATH", vulkanPath, 1);
                vulkanLoaded = texel_hw_load_vulkan(vulkanPath);
                if (!vulkanLoaded) fprintf(stderr, "vulkan unavailable: %s\n", texel_hw_last_error());
            }
#else
            (void)vulkanPath;
#endif
            p_retro_set_environment(environment);
            // Mirrors EmulatorSession: Mesen and Mesen-S need retro_init before their callbacks are set.
            if (initFirst) p_retro_init();
            p_retro_set_video_refresh(videoRefresh);
            p_retro_set_audio_sample(audioSample);
            p_retro_set_audio_sample_batch(audioBatch);
            p_retro_set_input_poll(inputPoll);
            p_retro_set_input_state(inputState);
            if (!initFirst) p_retro_init();

            stage = "load";
            NSData *bytes = nil;
            if (!fullPath) bytes = [NSData dataWithContentsOfFile:@(content)];
            struct retro_game_info game = {content, bytes.bytes, bytes ? bytes.length : 0, NULL};
            double t0 = now();
            loaded = p_retro_load_game(&game);
            loadSeconds = now() - t0;
            if (!loaded) {
                snprintf(error, sizeof error, "retro_load_game returned false");
            } else {
                // Online test rule (kestrel-android docs/online-cores.md): after load_game, every port up to the
                // player count holds a joypad, as the apps do when a room starts.
                if (kinp && p_retro_set_controller_port_device)
                    for (unsigned port = 0; port < kinpPlayers; port++) p_retro_set_controller_port_device(port, RETRO_DEVICE_JOYPAD);
                p_retro_get_system_av_info(&av);
#ifdef BOOTTEST_VULKAN
                if (vulkanLoaded && texel_hw_requested()) {
                    // LibretroHost.makeLayer and EmulatorSession: a 1280x896 BGRA8 Metal layer, never on screen here.
                    stage = "vulkan";
                    CAMetalLayer *layer = [CAMetalLayer layer];
                    layer.device = MTLCreateSystemDefaultDevice();
                    layer.opaque = YES;
                    layer.framebufferOnly = YES;
                    layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
                    layer.drawableSize = CGSizeMake(1280, 896);
                    texel_hw_set_upscaler(0);
                    if (texel_hw_context_create((__bridge_retained void *)layer, 1280, 896)) {
                        vulkanActive = true;
                    } else {
                        snprintf(error, sizeof error, "Vulkan context: %s", texel_hw_last_error());
                        loaded = false;
                    }
                }
#endif
                if (glRequested) {
                    stage = "gl";
                    if (makeGLContext(error, sizeof error)) {
                        if (glRequest.context_reset) glRequest.context_reset();
                    } else {
                        loaded = false;
                    }
                }
            }
            if (loaded && kinp) {
                // Tools/netplay-test: frame f gets record f; before frame frames/2 the state is saved and loaded straight
                // back; after every 120 frames, the SHA-1 of the state and of the main memory.
                stage = "netplay";
                FILE *r = fopen(resultPath, "w");
                if (!r) { snprintf(error, sizeof error, "can't write %s", resultPath); loaded = false; }
                else {
                    fprintf(r, "%s@%s:ios-arm64\n", info.library_name ? info.library_name : "?", info.library_version ? info.library_version : "?");
                    for (unsigned f = 0; f < kinpFrames && !error[0]; f++) {
                        if (halfway && f == kinpFrames / 2) {
                            size_t size = p_retro_serialize_size();
                            void *state = size ? calloc(1, size) : NULL;
                            if (!state || !p_retro_serialize(state, size) || !p_retro_unserialize(state, size))
                                snprintf(error, sizeof error, "the halfway state didn't save and load");
                            free(state);
                        }
                        runFrame = f;
                        p_retro_run();
                        if ((f + 1) % 120 != 0) continue;
                        char stateHash[41] = "-", memoryHash[41] = "-";
                        size_t size = p_retro_serialize_size();
                        void *state = size ? calloc(1, size) : NULL;
                        if (state && p_retro_serialize(state, size)) {
                            sha1Hex(state, size, stateHash);
                            if (dumpDir) {  // the whole state at each check, to find the first differing bytes
                                char path[1024];
                                snprintf(path, sizeof path, "%s/%05u.state", dumpDir, f + 1);
                                FILE *d = fopen(path, "wb");
                                if (d) { fwrite(state, 1, size, d); fclose(d); }
                            }
                        }
                        free(state);
                        void *memory = p_retro_get_memory_data ? p_retro_get_memory_data(RETRO_MEMORY_SYSTEM_RAM) : NULL;
                        size_t memorySize = p_retro_get_memory_size ? p_retro_get_memory_size(RETRO_MEMORY_SYSTEM_RAM) : 0;
                        if (memory && memorySize) {
                            sha1Hex(memory, memorySize, memoryHash);
                            if (dumpDir) {
                                char path[1024];
                                snprintf(path, sizeof path, "%s/%05u.ram", dumpDir, f + 1);
                                FILE *d = fopen(path, "wb");
                                if (d) { fwrite(memory, 1, memorySize, d); fclose(d); }
                            }
                        }
                        fprintf(r, "%u %s %s\n", f + 1, stateHash, memoryHash);
                    }
                    if (error[0]) fprintf(r, "error: %s\n", error);
                    fclose(r);
                    stage = error[0] ? "netplay" : "done";
                }
            } else if (loaded) {
                stage = "run";
                t0 = now();
                for (int f = 0; f < frames; f++) {
                    runFrame = (uint64_t)f;
                    p_retro_run();
                    // Progress in the log, so a hang shows how far the core got.
                    if (f % 60 == 0) fprintf(stderr, "boottest: frame %d, %.1f s, pictures %llu, audio %llu\n",
                                             f, now() - t0, framesWithData, audioFrames);
                }
                runSeconds = now() - t0;

                stage = "state";
                stateSize = p_retro_serialize_size();
                if (stateSize > 0 && stateSize < (size_t)1 << 31) {
                    void *state = calloc(1, stateSize);
                    stateSaved = p_retro_serialize(state, stateSize);
                    if (stateSaved && stateOut) {
                        FILE *f = fopen(stateOut, "wb");
                        if (f) { fwrite(state, 1, stateSize, f); fclose(f); }
                    }
                    if (stateSaved && stateFrames > 0) {
                        // Run on, load the state back, run the same frames again: the pictures should repeat.
                        uint64_t first[512];
                        int n = stateFrames < 512 ? stateFrames : 512;
                        recordedCount = 0;
                        recordHashes = true;
                        for (int f = 0; f < n; f++) { runFrame = (uint64_t)(frames + f); p_retro_run(); }
                        memcpy(first, recorded, sizeof(uint64_t) * (size_t)recordedCount);
                        int firstCount = recordedCount;
                        stateLoaded = p_retro_unserialize(state, stateSize);
                        recordedCount = 0;
                        for (int f = 0; f < n; f++) { runFrame = (uint64_t)(frames + f); p_retro_run(); }
                        recordHashes = false;
                        stateCompared = firstCount < recordedCount ? firstCount : recordedCount;
                        stateSame = stateLoaded && stateCompared > 0 && firstCount == recordedCount;
                        for (int i = 0; i < stateCompared; i++) if (first[i] != recorded[i]) { stateSame = false; stateMismatchAt = i; break; }
                    } else if (stateSaved) {
                        stateLoaded = p_retro_unserialize(state, stateSize);
                    }
                    free(state);
                }
                if (stateIn) {
                    stage = "given state";
                    NSData *given = [NSData dataWithContentsOfFile:@(stateIn)];
                    givenTried = true;
                    givenLoaded = given.length > 0 && p_retro_unserialize(given.bytes, given.length);
                    for (int f = 0; f < 30; f++) { runFrame = (uint64_t)(frames + stateFrames + f); p_retro_run(); }
                    // What the core says after it: BOOTTEST_STATE_OUT with ".after".
                    size_t size = givenLoaded && stateOut ? p_retro_serialize_size() : 0;
                    void *after = size ? calloc(1, size) : NULL;
                    if (after && p_retro_serialize(after, size)) {
                        [[NSData dataWithBytes:after length:size] writeToFile:[@(stateOut) stringByAppendingString:@".after"] atomically:YES];
                    }
                    free(after);
                }
                stage = "done";
            }
        }

        if (png) writePNG(png);
        FILE *o = stdout;
        fprintf(o, "BOOTTEST_RESULT {");
        fprintf(o, "\"stage\":"); jsonString(o, (const char *)stage);
        fprintf(o, ",\"error\":"); jsonString(o, error);
        fprintf(o, ",\"library\":"); jsonString(o, info.library_name);
        fprintf(o, ",\"version\":"); jsonString(o, info.library_version);
        fprintf(o, ",\"loaded\":%s", loaded ? "true" : "false");
        fprintf(o, ",\"gl\":%s,\"vulkan\":%s", glRequested ? "true" : "false", vulkanActive ? "true" : "false");
        fprintf(o, ",\"fps\":%.3f,\"sample_rate\":%.1f", av.timing.fps, av.timing.sample_rate);
        fprintf(o, ",\"video_calls\":%llu,\"frames_with_data\":%llu,\"duped\":%llu,\"hw_frames\":%llu",
                videoCalls, framesWithData, dupedFrames, hwFrames);
        fprintf(o, ",\"width\":%u,\"height\":%u,\"colours\":%d,\"distinct_pictures\":%d,\"last_hash\":\"%016llx\"",
                lastWidth, lastHeight, distinctColours(), distinctHashCount, lastHash);
        fprintf(o, ",\"audio_frames\":%llu,\"audio_nonzero_batches\":%llu", audioFrames, audioNonzero);
        fprintf(o, ",\"state_size\":%zu,\"state_saved\":%s,\"state_loaded\":%s,\"state_same\":%s,\"state_compared\":%d,\"state_mismatch_at\":%d",
                stateSize, stateSaved ? "true" : "false", stateLoaded ? "true" : "false", stateSame ? "true" : "false",
                stateCompared, stateMismatchAt);
        if (givenTried) fprintf(o, ",\"given_state_loaded\":%s", givenLoaded ? "true" : "false");
        fprintf(o, ",\"load_seconds\":%.3f,\"run_seconds\":%.3f", loadSeconds, runSeconds);
        fprintf(o, ",\"bad_presets\":"); jsonString(o, badPresets);
        fprintf(o, "}\n");
        fflush(o);
        // Leave without unloading: some cores crash in teardown, which is not what this test is about, and the
        // result is already out. (A crash before this line is reported by run.py as a crash.)
        _exit(0);
    }
}
