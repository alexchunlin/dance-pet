#ifndef CWINPLATFORM_H
#define CWINPLATFORM_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct dpw_canvas dpw_canvas_t;
typedef struct dpw_path dpw_path_t;
typedef struct dpw_image dpw_image_t;
typedef struct dpw_wasapi dpw_wasapi_t;

/* -------------------------------------------------------------------------
 * 1. GDI+ Lifecycle
 * ------------------------------------------------------------------------- */

bool dpw_gdiplus_init(void);
void dpw_gdiplus_shutdown(void);

/* -------------------------------------------------------------------------
 * 2. Offscreen 32-bit Premultiplied ARGB Canvas (BGRA memory layout)
 * ------------------------------------------------------------------------- */

dpw_canvas_t* dpw_canvas_create(int width, int height);
void dpw_canvas_destroy(dpw_canvas_t* c);
void* dpw_canvas_hdc(dpw_canvas_t* c);
uint8_t* dpw_canvas_pixels(dpw_canvas_t* c);
int dpw_canvas_width(dpw_canvas_t* c);
int dpw_canvas_height(dpw_canvas_t* c);
void dpw_canvas_clear(dpw_canvas_t* c);
void dpw_canvas_clear_rect(dpw_canvas_t* c, float x, float y, float w, float h);

/* State & Transforms */
uint32_t dpw_canvas_save(dpw_canvas_t* c);
void dpw_canvas_restore(dpw_canvas_t* c, uint32_t state);
void dpw_canvas_concat_matrix(
    dpw_canvas_t* c,
    float m11, float m12,
    float m21, float m22,
    float dx, float dy);
void dpw_canvas_clip_rect(dpw_canvas_t* c, float x, float y, float w, float h);
void dpw_canvas_set_antialias(dpw_canvas_t* c, bool enabled);
void dpw_canvas_set_interpolation_nearest(dpw_canvas_t* c, bool nearest);

/* Drawing Primitives (argb = 0xAARRGGBB) */
void dpw_canvas_fill_rect(dpw_canvas_t* c, float x, float y, float w, float h, uint32_t argb);
void dpw_canvas_stroke_rect(dpw_canvas_t* c, float x, float y, float w, float h, uint32_t argb, float lineWidth);
void dpw_canvas_fill_ellipse(dpw_canvas_t* c, float x, float y, float w, float h, uint32_t argb);
void dpw_canvas_stroke_ellipse(dpw_canvas_t* c, float x, float y, float w, float h, uint32_t argb, float lineWidth);

/* Path API (lineCap: 0=butt, 1=round, 2=square; lineJoin: 0=miter, 1=round, 2=bevel) */
dpw_path_t* dpw_path_create(void);
void dpw_path_destroy(dpw_path_t* p);
void dpw_path_move_to(dpw_path_t* p, float x, float y);
void dpw_path_line_to(dpw_path_t* p, float x, float y);
void dpw_path_quad_to(dpw_path_t* p, float cx, float cy, float x, float y);
void dpw_path_cubic_to(dpw_path_t* p, float c1x, float c1y, float c2x, float c2y, float x, float y);
void dpw_path_close(dpw_path_t* p);
void dpw_canvas_fill_path(dpw_canvas_t* c, dpw_path_t* p, uint32_t argb);
void dpw_canvas_stroke_path(
    dpw_canvas_t* c,
    dpw_path_t* p,
    uint32_t argb,
    float lineWidth,
    int lineCap,
    int lineJoin);

/* Text */
void dpw_canvas_draw_text_centered(
    dpw_canvas_t* c,
    const char* utf8Text,
    float cx, float cy,
    float fontSize,
    bool bold,
    uint32_t argb);

/* Images & PNG I/O */
dpw_image_t* dpw_image_from_png_file(const char* utf8Path);
dpw_image_t* dpw_image_from_rgba(int width, int height, const uint8_t* rgbaPremultiplied);
dpw_image_t* dpw_image_from_canvas(dpw_canvas_t* c);
int dpw_image_width(dpw_image_t* img);
int dpw_image_height(dpw_image_t* img);
bool dpw_image_copy_rgba(dpw_image_t* img, uint8_t* outRgba, int maxBytes);
void dpw_image_destroy(dpw_image_t* img);
void dpw_canvas_draw_image(
    dpw_canvas_t* c,
    dpw_image_t* img,
    float dx, float dy, float dw, float dh,
    float sx, float sy, float sw, float sh,
    float alpha);
bool dpw_canvas_save_png(dpw_canvas_t* c, const char* utf8Path);

/* -------------------------------------------------------------------------
 * 3. WASAPI System Audio Loopback Capture
 * ------------------------------------------------------------------------- */

typedef void (*dpw_audio_callback_t)(
    const float* interleavedOrLeft,
    const float* right,
    int stride,
    int frames,
    double sampleRate,
    void* userData);

typedef void (*dpw_audio_error_callback_t)(
    const char* message,
    void* userData);

dpw_wasapi_t* dpw_wasapi_start(
    dpw_audio_callback_t cb,
    dpw_audio_error_callback_t errorCb,
    void* userData,
    char* errBuf,
    int errBufSize);
void dpw_wasapi_stop(dpw_wasapi_t* handle);

/* -------------------------------------------------------------------------
 * 4. Sound, Process, Monotonic Time, & Random Helpers
 * ------------------------------------------------------------------------- */

void dpw_play_wav_async(const char* utf8Path);
bool dpw_is_process_alive(int32_t pid);
double dpw_monotonic_seconds(void);
bool dpw_random_bytes(uint8_t* buf, size_t len);

#ifdef __cplusplus
}
#endif

#endif /* CWINPLATFORM_H */
