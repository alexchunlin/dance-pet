#include "CWinPlatform.h"

#ifdef _WIN32

#ifndef _ALLOW_COMPILER_AND_STL_VERSION_MISMATCH
#define _ALLOW_COMPILER_AND_STL_VERSION_MISMATCH
#endif

#ifndef NOMINMAX
#define NOMINMAX
#endif

#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

#include <windows.h>
#include <unknwn.h>
#include <objidl.h>
#include <objbase.h>
using std::max;
using std::min;
#include <gdiplus.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <mmreg.h>
#include <mmsystem.h>
#include <bcrypt.h>

#ifdef _MSC_VER
#pragma comment(lib, "gdiplus.lib")
#pragma comment(lib, "gdi32.lib")
#pragma comment(lib, "user32.lib")
#pragma comment(lib, "ole32.lib")
#pragma comment(lib, "winmm.lib")
#pragma comment(lib, "bcrypt.lib")
#endif

namespace {

std::mutex g_gdiplusMutex;
ULONG_PTR g_gdiplusToken = 0;
int g_gdiplusRefCount = 0;

// Standard KSDATAFORMAT_SUBTYPE GUIDs defined inline to avoid extra ksguid.lib linkage.
const GUID kSubformatPcm = {
    0x00000001u, 0x0000u, 0x0010u,
    {0x80u, 0x00u, 0x00u, 0xAAu, 0x00u, 0x38u, 0x9Bu, 0x71u}
};
const GUID kSubformatIeeeFloat = {
    0x00000003u, 0x0000u, 0x0010u,
    {0x80u, 0x00u, 0x00u, 0xAAu, 0x00u, 0x38u, 0x9Bu, 0x71u}
};

std::wstring utf8ToWide(const char* utf8) {
    if (!utf8 || utf8[0] == '\0') {
        return std::wstring();
    }
    if (utf8[0] == '/' &&
        std::isalpha(static_cast<unsigned char>(utf8[1])) &&
        utf8[2] == ':') {
        utf8 += 1;
    }
    int needed = MultiByteToWideChar(CP_UTF8, 0, utf8, -1, nullptr, 0);
    if (needed <= 1) {
        return std::wstring();
    }
    std::wstring result(static_cast<size_t>(needed - 1), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, utf8, -1, &result[0], needed);
    return result;
}

inline void normalizeRect(float& x, float& y, float& w, float& h) {
    if (w < 0.0f) {
        x += w;
        w = -w;
    }
    if (h < 0.0f) {
        y += h;
        h = -h;
    }
}

bool getPngEncoderClsid(CLSID* outClsid) {
    if (!outClsid) {
        return false;
    }
    UINT num = 0;
    UINT size = 0;
    if (Gdiplus::GetImageEncodersSize(&num, &size) != Gdiplus::Ok || size == 0) {
        return false;
    }
    std::vector<uint8_t> storage(size);
    auto* codecs = reinterpret_cast<Gdiplus::ImageCodecInfo*>(storage.data());
    if (Gdiplus::GetImageEncoders(num, size, codecs) != Gdiplus::Ok) {
        return false;
    }
    for (UINT i = 0; i < num; ++i) {
        if (codecs[i].MimeType && wcscmp(codecs[i].MimeType, L"image/png") == 0) {
            *outClsid = codecs[i].Clsid;
            return true;
        }
    }
    return false;
}

void writeError(char* errBuf, int errBufSize, const char* msg) {
    if (!errBuf || errBufSize <= 0) {
        return;
    }
    if (!msg) {
        errBuf[0] = '\0';
        return;
    }
    std::snprintf(errBuf, static_cast<size_t>(errBufSize), "%s", msg);
}

void writeHrError(char* errBuf, int errBufSize, const char* step, HRESULT hr) {
    if (!errBuf || errBufSize <= 0) {
        return;
    }
    std::snprintf(
        errBuf,
        static_cast<size_t>(errBufSize),
        "%s failed (HRESULT 0x%08lX)",
        step,
        static_cast<unsigned long>(hr));
}

} // namespace

/* =========================================================================
 * Opaque Struct Definitions
 * ========================================================================= */

struct dpw_canvas {
    HDC hdc;
    HBITMAP hbitmap;
    HGDIOBJ oldBitmap;
    uint8_t* pixels; // Top-down 32bpp premultiplied BGRA owned by hbitmap
    int width;
    int height;
    Gdiplus::Bitmap* bitmap;     // Wraps `pixels` directly as PixelFormat32bppPARGB
    Gdiplus::Graphics* graphics; // Renders into `bitmap` (and thus `pixels` / `hdc`)
};

struct dpw_path {
    Gdiplus::GraphicsPath* path;
    float curX;
    float curY;
    float startX;
    float startY;
    bool hasCurrent;
};

struct dpw_image {
    Gdiplus::Bitmap* bitmap;
    uint8_t* ownedPixels; // Top-down 32bpp premultiplied BGRA
    int width;
    int height;
};

struct dpw_wasapi {
    dpw_audio_callback_t callback;
    dpw_audio_error_callback_t errorCallback;
    void* userData;
    HANDLE stopEvent;
    HANDLE readyEvent;
    HANDLE thread;
    bool startedOk;
    char initError[256];
};

/* =========================================================================
 * 1. GDI+ Lifecycle
 * ========================================================================= */

bool dpw_gdiplus_init(void) {
    std::lock_guard<std::mutex> lock(g_gdiplusMutex);
    if (g_gdiplusRefCount > 0) {
        ++g_gdiplusRefCount;
        return true;
    }
    Gdiplus::GdiplusStartupInput input;
    ULONG_PTR token = 0;
    if (Gdiplus::GdiplusStartup(&token, &input, nullptr) != Gdiplus::Ok) {
        return false;
    }
    g_gdiplusToken = token;
    g_gdiplusRefCount = 1;
    return true;
}

void dpw_gdiplus_shutdown(void) {
    std::lock_guard<std::mutex> lock(g_gdiplusMutex);
    if (g_gdiplusRefCount <= 0) {
        return;
    }
    --g_gdiplusRefCount;
    if (g_gdiplusRefCount == 0 && g_gdiplusToken != 0) {
        Gdiplus::GdiplusShutdown(g_gdiplusToken);
        g_gdiplusToken = 0;
    }
}

/* =========================================================================
 * 2. Offscreen 32-bit Premultiplied ARGB Canvas
 * ========================================================================= */

dpw_canvas_t* dpw_canvas_create(int width, int height) {
    if (width <= 0 || height <= 0) {
        return nullptr;
    }

    HDC hdc = CreateCompatibleDC(nullptr);
    if (!hdc) {
        return nullptr;
    }

    BITMAPINFO bmi{};
    bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    bmi.bmiHeader.biWidth = width;
    bmi.bmiHeader.biHeight = -height; // Top-down DIB
    bmi.bmiHeader.biPlanes = 1;
    bmi.bmiHeader.biBitCount = 32;
    bmi.bmiHeader.biCompression = BI_RGB;

    void* bits = nullptr;
    HBITMAP hbitmap = CreateDIBSection(hdc, &bmi, DIB_RGB_COLORS, &bits, nullptr, 0);
    if (!hbitmap || !bits) {
        if (hbitmap) {
            DeleteObject(hbitmap);
        }
        DeleteDC(hdc);
        return nullptr;
    }

    HGDIOBJ oldBitmap = SelectObject(hdc, hbitmap);
    auto* pixels = static_cast<uint8_t*>(bits);
    std::memset(pixels, 0, static_cast<size_t>(width) * static_cast<size_t>(height) * 4u);

    auto* bitmap = new Gdiplus::Bitmap(
        width, height, width * 4, PixelFormat32bppPARGB, pixels);
    if (bitmap->GetLastStatus() != Gdiplus::Ok) {
        delete bitmap;
        SelectObject(hdc, oldBitmap);
        DeleteObject(hbitmap);
        DeleteDC(hdc);
        return nullptr;
    }

    Gdiplus::Graphics* graphics = Gdiplus::Graphics::FromImage(bitmap);
    if (!graphics || graphics->GetLastStatus() != Gdiplus::Ok) {
        delete graphics;
        delete bitmap;
        SelectObject(hdc, oldBitmap);
        DeleteObject(hbitmap);
        DeleteDC(hdc);
        return nullptr;
    }

    graphics->SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
    graphics->SetPixelOffsetMode(Gdiplus::PixelOffsetModeHalf);
    graphics->SetCompositingMode(Gdiplus::CompositingModeSourceOver);
    graphics->SetCompositingQuality(Gdiplus::CompositingQualityHighQuality);
    graphics->SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
    graphics->SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);

    auto* c = new dpw_canvas();
    c->hdc = hdc;
    c->hbitmap = hbitmap;
    c->oldBitmap = oldBitmap;
    c->pixels = pixels;
    c->width = width;
    c->height = height;
    c->bitmap = bitmap;
    c->graphics = graphics;
    return c;
}

void dpw_canvas_destroy(dpw_canvas_t* c) {
    if (!c) {
        return;
    }
    // Destroy GDI+ wrappers before releasing the underlying DIBSection pixel buffer.
    delete c->graphics;
    delete c->bitmap;
    if (c->hdc) {
        if (c->oldBitmap) {
            SelectObject(c->hdc, c->oldBitmap);
        }
        if (c->hbitmap) {
            DeleteObject(c->hbitmap);
        }
        DeleteDC(c->hdc);
    }
    delete c;
}

void* dpw_canvas_hdc(dpw_canvas_t* c) {
    if (!c) {
        return nullptr;
    }
    if (c->graphics) {
        c->graphics->Flush(Gdiplus::FlushIntentionSync);
    }
    return static_cast<void*>(c->hdc);
}

uint8_t* dpw_canvas_pixels(dpw_canvas_t* c) {
    if (!c) {
        return nullptr;
    }
    if (c->graphics) {
        c->graphics->Flush(Gdiplus::FlushIntentionSync);
    }
    return c->pixels;
}

int dpw_canvas_width(dpw_canvas_t* c) {
    return c ? c->width : 0;
}

int dpw_canvas_height(dpw_canvas_t* c) {
    return c ? c->height : 0;
}

void dpw_canvas_clear(dpw_canvas_t* c) {
    if (!c || !c->pixels) {
        return;
    }
    if (c->graphics) {
        c->graphics->Flush(Gdiplus::FlushIntentionSync);
    }
    std::memset(c->pixels, 0, static_cast<size_t>(c->width) * static_cast<size_t>(c->height) * 4u);
}

void dpw_canvas_clear_rect(dpw_canvas_t* c, float x, float y, float w, float h) {
    if (!c || !c->graphics) {
        return;
    }
    normalizeRect(x, y, w, h);
    if (w <= 0.0f || h <= 0.0f) {
        return;
    }
    Gdiplus::CompositingMode prev = c->graphics->GetCompositingMode();
    c->graphics->SetCompositingMode(Gdiplus::CompositingModeSourceCopy);
    Gdiplus::SolidBrush transparent(Gdiplus::Color(0, 0, 0, 0));
    c->graphics->FillRectangle(&transparent, x, y, w, h);
    c->graphics->SetCompositingMode(prev);
}

uint32_t dpw_canvas_save(dpw_canvas_t* c) {
    if (!c || !c->graphics) {
        return 0;
    }
    return static_cast<uint32_t>(c->graphics->Save());
}

void dpw_canvas_restore(dpw_canvas_t* c, uint32_t state) {
    if (!c || !c->graphics) {
        return;
    }
    c->graphics->Restore(static_cast<Gdiplus::GraphicsState>(state));
}

void dpw_canvas_concat_matrix(
    dpw_canvas_t* c,
    float m11, float m12,
    float m21, float m22,
    float dx, float dy) {
    if (!c || !c->graphics) {
        return;
    }
    Gdiplus::Matrix m(m11, m12, m21, m22, dx, dy);
    c->graphics->MultiplyTransform(&m, Gdiplus::MatrixOrderPrepend);
}

void dpw_canvas_clip_rect(dpw_canvas_t* c, float x, float y, float w, float h) {
    if (!c || !c->graphics) {
        return;
    }
    normalizeRect(x, y, w, h);
    c->graphics->SetClip(Gdiplus::RectF(x, y, w, h), Gdiplus::CombineModeIntersect);
}

void dpw_canvas_set_antialias(dpw_canvas_t* c, bool enabled) {
    if (!c || !c->graphics) {
        return;
    }
    c->graphics->SetSmoothingMode(
        enabled ? Gdiplus::SmoothingModeAntiAlias : Gdiplus::SmoothingModeNone);
}

void dpw_canvas_set_interpolation_nearest(dpw_canvas_t* c, bool nearest) {
    if (!c || !c->graphics) {
        return;
    }
    c->graphics->SetInterpolationMode(
        nearest ? Gdiplus::InterpolationModeNearestNeighbor
                : Gdiplus::InterpolationModeHighQualityBicubic);
}

void dpw_canvas_fill_rect(dpw_canvas_t* c, float x, float y, float w, float h, uint32_t argb) {
    if (!c || !c->graphics) {
        return;
    }
    normalizeRect(x, y, w, h);
    if (w <= 0.0f || h <= 0.0f) {
        return;
    }
    Gdiplus::SolidBrush brush(Gdiplus::Color(static_cast<Gdiplus::ARGB>(argb)));
    c->graphics->FillRectangle(&brush, x, y, w, h);
}

void dpw_canvas_stroke_rect(
    dpw_canvas_t* c,
    float x, float y, float w, float h,
    uint32_t argb,
    float lineWidth) {
    if (!c || !c->graphics || lineWidth <= 0.0f) {
        return;
    }
    normalizeRect(x, y, w, h);
    Gdiplus::Pen pen(Gdiplus::Color(static_cast<Gdiplus::ARGB>(argb)), lineWidth);
    c->graphics->DrawRectangle(&pen, x, y, w, h);
}

void dpw_canvas_fill_ellipse(dpw_canvas_t* c, float x, float y, float w, float h, uint32_t argb) {
    if (!c || !c->graphics) {
        return;
    }
    normalizeRect(x, y, w, h);
    if (w <= 0.0f || h <= 0.0f) {
        return;
    }
    Gdiplus::SolidBrush brush(Gdiplus::Color(static_cast<Gdiplus::ARGB>(argb)));
    c->graphics->FillEllipse(&brush, x, y, w, h);
}

void dpw_canvas_stroke_ellipse(
    dpw_canvas_t* c,
    float x, float y, float w, float h,
    uint32_t argb,
    float lineWidth) {
    if (!c || !c->graphics || lineWidth <= 0.0f) {
        return;
    }
    normalizeRect(x, y, w, h);
    if (w <= 0.0f || h <= 0.0f) {
        return;
    }
    Gdiplus::Pen pen(Gdiplus::Color(static_cast<Gdiplus::ARGB>(argb)), lineWidth);
    c->graphics->DrawEllipse(&pen, x, y, w, h);
}

dpw_path_t* dpw_path_create(void) {
    auto* gp = new Gdiplus::GraphicsPath(Gdiplus::FillModeWinding);
    if (gp->GetLastStatus() != Gdiplus::Ok) {
        delete gp;
        return nullptr;
    }
    auto* p = new dpw_path();
    p->path = gp;
    p->curX = 0.0f;
    p->curY = 0.0f;
    p->startX = 0.0f;
    p->startY = 0.0f;
    p->hasCurrent = false;
    return p;
}

void dpw_path_destroy(dpw_path_t* p) {
    if (!p) {
        return;
    }
    delete p->path;
    delete p;
}

void dpw_path_move_to(dpw_path_t* p, float x, float y) {
    if (!p || !p->path) {
        return;
    }
    p->path->StartFigure();
    p->curX = x;
    p->curY = y;
    p->startX = x;
    p->startY = y;
    p->hasCurrent = true;
}

void dpw_path_line_to(dpw_path_t* p, float x, float y) {
    if (!p || !p->path) {
        return;
    }
    if (!p->hasCurrent) {
        dpw_path_move_to(p, x, y);
        return;
    }
    p->path->AddLine(p->curX, p->curY, x, y);
    p->curX = x;
    p->curY = y;
}

void dpw_path_quad_to(dpw_path_t* p, float cx, float cy, float x, float y) {
    if (!p || !p->path) {
        return;
    }
    if (!p->hasCurrent) {
        dpw_path_move_to(p, x, y);
        return;
    }
    // Exact degree elevation: quadratic (p0, c, p1) -> cubic (p0, c1, c2, p1).
    float p0x = p->curX;
    float p0y = p->curY;
    float c1x = p0x + (2.0f / 3.0f) * (cx - p0x);
    float c1y = p0y + (2.0f / 3.0f) * (cy - p0y);
    float c2x = x + (2.0f / 3.0f) * (cx - x);
    float c2y = y + (2.0f / 3.0f) * (cy - y);
    p->path->AddBezier(p0x, p0y, c1x, c1y, c2x, c2y, x, y);
    p->curX = x;
    p->curY = y;
}

void dpw_path_cubic_to(dpw_path_t* p, float c1x, float c1y, float c2x, float c2y, float x, float y) {
    if (!p || !p->path) {
        return;
    }
    if (!p->hasCurrent) {
        dpw_path_move_to(p, x, y);
        return;
    }
    p->path->AddBezier(p->curX, p->curY, c1x, c1y, c2x, c2y, x, y);
    p->curX = x;
    p->curY = y;
}

void dpw_path_close(dpw_path_t* p) {
    if (!p || !p->path) {
        return;
    }
    p->path->CloseFigure();
    if (p->hasCurrent) {
        p->curX = p->startX;
        p->curY = p->startY;
    }
}

void dpw_canvas_fill_path(dpw_canvas_t* c, dpw_path_t* p, uint32_t argb) {
    if (!c || !c->graphics || !p || !p->path) {
        return;
    }
    Gdiplus::SolidBrush brush(Gdiplus::Color(static_cast<Gdiplus::ARGB>(argb)));
    c->graphics->FillPath(&brush, p->path);
}

void dpw_canvas_stroke_path(
    dpw_canvas_t* c,
    dpw_path_t* p,
    uint32_t argb,
    float lineWidth,
    int lineCap,
    int lineJoin) {
    if (!c || !c->graphics || !p || !p->path || lineWidth <= 0.0f) {
        return;
    }
    Gdiplus::Pen pen(Gdiplus::Color(static_cast<Gdiplus::ARGB>(argb)), lineWidth);

    Gdiplus::LineCap cap = Gdiplus::LineCapFlat;
    if (lineCap == 1) {
        cap = Gdiplus::LineCapRound;
    } else if (lineCap == 2) {
        cap = Gdiplus::LineCapSquare;
    }
    pen.SetStartCap(cap);
    pen.SetEndCap(cap);

    Gdiplus::LineJoin join = Gdiplus::LineJoinMiter;
    if (lineJoin == 1) {
        join = Gdiplus::LineJoinRound;
    } else if (lineJoin == 2) {
        join = Gdiplus::LineJoinBevel;
    }
    pen.SetLineJoin(join);

    c->graphics->DrawPath(&pen, p->path);
}

void dpw_canvas_draw_text_centered(
    dpw_canvas_t* c,
    const char* utf8Text,
    float cx, float cy,
    float fontSize,
    bool bold,
    uint32_t argb) {
    if (!c || !c->graphics || !utf8Text || utf8Text[0] == '\0' || fontSize <= 0.0f) {
        return;
    }
    std::wstring wtext = utf8ToWide(utf8Text);
    if (wtext.empty()) {
        return;
    }

    Gdiplus::FontFamily segoe(L"Segoe UI");
    const Gdiplus::FontFamily* family =
        (segoe.GetLastStatus() == Gdiplus::Ok) ? &segoe : Gdiplus::FontFamily::GenericSansSerif();
    INT style = bold ? Gdiplus::FontStyleBold : Gdiplus::FontStyleRegular;
    Gdiplus::Font font(family, fontSize, style, Gdiplus::UnitPixel);
    if (font.GetLastStatus() != Gdiplus::Ok) {
        return;
    }

    Gdiplus::StringFormat fmt(Gdiplus::StringFormat::GenericTypographic());
    fmt.SetAlignment(Gdiplus::StringAlignmentCenter);
    fmt.SetLineAlignment(Gdiplus::StringAlignmentCenter);
    fmt.SetFormatFlags(
        fmt.GetFormatFlags() | Gdiplus::StringFormatFlagsNoWrap | Gdiplus::StringFormatFlagsMeasureTrailingSpaces);

    Gdiplus::SolidBrush brush(Gdiplus::Color(static_cast<Gdiplus::ARGB>(argb)));
    c->graphics->DrawString(
        wtext.c_str(),
        static_cast<INT>(wtext.size()),
        &font,
        Gdiplus::PointF(cx, cy),
        &fmt,
        &brush);
}

static dpw_image_t* createImageFromOwnedBgra(int width, int height, uint8_t* bgra) {
    auto* bitmap = new Gdiplus::Bitmap(
        width, height, width * 4, PixelFormat32bppPARGB, bgra);
    if (bitmap->GetLastStatus() != Gdiplus::Ok) {
        delete bitmap;
        delete[] bgra;
        return nullptr;
    }
    auto* img = new dpw_image();
    img->bitmap = bitmap;
    img->ownedPixels = bgra;
    img->width = width;
    img->height = height;
    return img;
}

dpw_image_t* dpw_image_from_png_file(const char* utf8Path) {
    if (!utf8Path || utf8Path[0] == '\0') {
        return nullptr;
    }
    std::wstring wpath = utf8ToWide(utf8Path);
    if (wpath.empty()) {
        return nullptr;
    }

    Gdiplus::Bitmap* loaded = Gdiplus::Bitmap::FromFile(wpath.c_str(), FALSE);
    if (!loaded || loaded->GetLastStatus() != Gdiplus::Ok) {
        delete loaded;
        return nullptr;
    }

    int w = static_cast<int>(loaded->GetWidth());
    int h = static_cast<int>(loaded->GetHeight());
    if (w <= 0 || h <= 0) {
        delete loaded;
        return nullptr;
    }

    // Copy immediately into an owned 32bpp premultiplied BGRA buffer and close the file handle.
    Gdiplus::Rect lockRect(0, 0, w, h);
    Gdiplus::BitmapData bd{};
    if (loaded->LockBits(&lockRect, Gdiplus::ImageLockModeRead, PixelFormat32bppPARGB, &bd) != Gdiplus::Ok) {
        delete loaded;
        return nullptr;
    }

    size_t rowBytes = static_cast<size_t>(w) * 4u;
    auto* bgra = new uint8_t[rowBytes * static_cast<size_t>(h)];
    const auto* scan0 = static_cast<const uint8_t*>(bd.Scan0);
    for (int y = 0; y < h; ++y) {
        const uint8_t* srcRow = scan0 + static_cast<ptrdiff_t>(y) * static_cast<ptrdiff_t>(bd.Stride);
        std::memcpy(bgra + static_cast<size_t>(y) * rowBytes, srcRow, rowBytes);
    }
    loaded->UnlockBits(&bd);
    delete loaded;

    return createImageFromOwnedBgra(w, h, bgra);
}

dpw_image_t* dpw_image_from_rgba(int width, int height, const uint8_t* rgbaPremultiplied) {
    if (width <= 0 || height <= 0 || !rgbaPremultiplied) {
        return nullptr;
    }
    size_t pixelCount = static_cast<size_t>(width) * static_cast<size_t>(height);
    auto* bgra = new uint8_t[pixelCount * 4u];
    for (size_t i = 0; i < pixelCount; ++i) {
        size_t o = i * 4u;
        bgra[o + 0] = rgbaPremultiplied[o + 2]; // B
        bgra[o + 1] = rgbaPremultiplied[o + 1]; // G
        bgra[o + 2] = rgbaPremultiplied[o + 0]; // R
        bgra[o + 3] = rgbaPremultiplied[o + 3]; // A
    }
    return createImageFromOwnedBgra(width, height, bgra);
}

dpw_image_t* dpw_image_from_canvas(dpw_canvas_t* c) {
    if (!c || !c->pixels || c->width <= 0 || c->height <= 0) {
        return nullptr;
    }
    if (c->graphics) {
        c->graphics->Flush(Gdiplus::FlushIntentionSync);
    }
    size_t bytes = static_cast<size_t>(c->width) * static_cast<size_t>(c->height) * 4u;
    auto* bgra = new uint8_t[bytes];
    std::memcpy(bgra, c->pixels, bytes);
    return createImageFromOwnedBgra(c->width, c->height, bgra);
}

int dpw_image_width(dpw_image_t* img) {
    return img ? img->width : 0;
}

int dpw_image_height(dpw_image_t* img) {
    return img ? img->height : 0;
}

bool dpw_image_copy_rgba(dpw_image_t* img, uint8_t* outRgba, int maxBytes) {
    if (!img || !img->ownedPixels || !outRgba || img->width <= 0 || img->height <= 0 || maxBytes < 0) {
        return false;
    }
    size_t pixelCount = static_cast<size_t>(img->width) * static_cast<size_t>(img->height);
    size_t needed = pixelCount * 4u;
    if (static_cast<size_t>(maxBytes) < needed) {
        return false;
    }
    const uint8_t* src = img->ownedPixels;
    for (size_t i = 0; i < pixelCount; ++i) {
        size_t o = i * 4u;
        outRgba[o + 0] = src[o + 2]; // R
        outRgba[o + 1] = src[o + 1]; // G
        outRgba[o + 2] = src[o + 0]; // B
        outRgba[o + 3] = src[o + 3]; // A
    }
    return true;
}

void dpw_image_destroy(dpw_image_t* img) {
    if (!img) {
        return;
    }
    delete img->bitmap;
    delete[] img->ownedPixels;
    delete img;
}

void dpw_canvas_draw_image(
    dpw_canvas_t* c,
    dpw_image_t* img,
    float dx, float dy, float dw, float dh,
    float sx, float sy, float sw, float sh,
    float alpha) {
    if (!c || !c->graphics || !img || !img->bitmap) {
        return;
    }
    if (alpha <= 0.0f) {
        return;
    }
    if (alpha > 1.0f) {
        alpha = 1.0f;
    }
    if (sw <= 0.0f || sh <= 0.0f) {
        sx = 0.0f;
        sy = 0.0f;
        sw = static_cast<float>(img->width);
        sh = static_cast<float>(img->height);
    }

    Gdiplus::ImageAttributes attrs;
    attrs.SetWrapMode(Gdiplus::WrapModeTileFlipXY);
    if (alpha < 0.9999f) {
        Gdiplus::ColorMatrix cm = {{
            {1.0f, 0.0f, 0.0f, 0.0f, 0.0f},
            {0.0f, 1.0f, 0.0f, 0.0f, 0.0f},
            {0.0f, 0.0f, 1.0f, 0.0f, 0.0f},
            {0.0f, 0.0f, 0.0f, alpha, 0.0f},
            {0.0f, 0.0f, 0.0f, 0.0f, 1.0f}
        }};
        attrs.SetColorMatrix(&cm, Gdiplus::ColorMatrixFlagsDefault, Gdiplus::ColorAdjustTypeBitmap);
    }

    // 3-point parallelogram supports both positive and flipped (negative dw/dh) destinations.
    Gdiplus::PointF destPts[3] = {
        Gdiplus::PointF(dx, dy),
        Gdiplus::PointF(dx + dw, dy),
        Gdiplus::PointF(dx, dy + dh)
    };
    c->graphics->DrawImage(
        img->bitmap,
        destPts,
        3,
        sx, sy, sw, sh,
        Gdiplus::UnitPixel,
        &attrs);
}

bool dpw_canvas_save_png(dpw_canvas_t* c, const char* utf8Path) {
    if (!c || !c->bitmap || !utf8Path || utf8Path[0] == '\0') {
        return false;
    }
    if (c->graphics) {
        c->graphics->Flush(Gdiplus::FlushIntentionSync);
    }
    CLSID pngClsid{};
    if (!getPngEncoderClsid(&pngClsid)) {
        return false;
    }
    std::wstring wpath = utf8ToWide(utf8Path);
    if (wpath.empty()) {
        return false;
    }
    return c->bitmap->Save(wpath.c_str(), &pngClsid, nullptr) == Gdiplus::Ok;
}

/* =========================================================================
 * 3. WASAPI System Audio Loopback Capture
 * ========================================================================= */

static DWORD WINAPI wasapiThreadProc(LPVOID param) {
    auto* handle = static_cast<dpw_wasapi*>(param);

    HRESULT comHr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    bool comInitialized = SUCCEEDED(comHr);

    IMMDeviceEnumerator* enumerator = nullptr;
    IMMDevice* device = nullptr;
    IAudioClient* audioClient = nullptr;
    IAudioCaptureClient* captureClient = nullptr;
    WAVEFORMATEX* mixFormat = nullptr;
    bool clientStarted = false;
    bool unexpectedError = false;
    char runtimeError[256] = {};

    do {
        if (FAILED(comHr) && comHr != RPC_E_CHANGED_MODE) {
            writeHrError(handle->initError, sizeof(handle->initError), "CoInitializeEx", comHr);
            break;
        }

        HRESULT hr = CoCreateInstance(
            __uuidof(MMDeviceEnumerator),
            nullptr,
            CLSCTX_ALL,
            __uuidof(IMMDeviceEnumerator),
            reinterpret_cast<void**>(&enumerator));
        if (FAILED(hr) || !enumerator) {
            writeHrError(handle->initError, sizeof(handle->initError), "CoCreateInstance(MMDeviceEnumerator)", hr);
            break;
        }

        hr = enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &device);
        if (FAILED(hr) || !device) {
            writeHrError(handle->initError, sizeof(handle->initError), "GetDefaultAudioEndpoint", hr);
            break;
        }

        hr = device->Activate(
            __uuidof(IAudioClient),
            CLSCTX_ALL,
            nullptr,
            reinterpret_cast<void**>(&audioClient));
        if (FAILED(hr) || !audioClient) {
            writeHrError(handle->initError, sizeof(handle->initError), "Activate(IAudioClient)", hr);
            break;
        }

        hr = audioClient->GetMixFormat(&mixFormat);
        if (FAILED(hr) || !mixFormat) {
            writeHrError(handle->initError, sizeof(handle->initError), "GetMixFormat", hr);
            break;
        }

        int channels = static_cast<int>(mixFormat->nChannels);
        double sampleRate = static_cast<double>(mixFormat->nSamplesPerSec);
        bool isFloat32 = false;
        bool isPcm16 = false;
        bool isPcm32 = false;

        if (mixFormat->wFormatTag == WAVE_FORMAT_IEEE_FLOAT && mixFormat->wBitsPerSample == 32) {
            isFloat32 = true;
        } else if (mixFormat->wFormatTag == WAVE_FORMAT_PCM && mixFormat->wBitsPerSample == 16) {
            isPcm16 = true;
        } else if (mixFormat->wFormatTag == WAVE_FORMAT_PCM && mixFormat->wBitsPerSample == 32) {
            isPcm32 = true;
        } else if (mixFormat->wFormatTag == WAVE_FORMAT_EXTENSIBLE && mixFormat->cbSize >= 22) {
            const auto* ext = reinterpret_cast<const WAVEFORMATEXTENSIBLE*>(mixFormat);
            if (IsEqualGUID(ext->SubFormat, kSubformatIeeeFloat) && mixFormat->wBitsPerSample == 32) {
                isFloat32 = true;
            } else if (IsEqualGUID(ext->SubFormat, kSubformatPcm) && mixFormat->wBitsPerSample == 16) {
                isPcm16 = true;
            } else if (IsEqualGUID(ext->SubFormat, kSubformatPcm) && mixFormat->wBitsPerSample == 32) {
                isPcm32 = true;
            }
        }

        if (channels <= 0 || sampleRate <= 0.0 || (!isFloat32 && !isPcm16 && !isPcm32)) {
            std::snprintf(
                handle->initError,
                sizeof(handle->initError),
                "Unsupported WASAPI mix format (tag=0x%X, bits=%u, ch=%d, sr=%.0f)",
                static_cast<unsigned>(mixFormat->wFormatTag),
                static_cast<unsigned>(mixFormat->wBitsPerSample),
                channels,
                sampleRate);
            break;
        }

        const REFERENCE_TIME bufferDuration = 1000000; // 100 ms in 100-ns units
        hr = audioClient->Initialize(
            AUDCLNT_SHAREMODE_SHARED,
            AUDCLNT_STREAMFLAGS_LOOPBACK,
            bufferDuration,
            0,
            mixFormat,
            nullptr);
        if (FAILED(hr)) {
            writeHrError(handle->initError, sizeof(handle->initError), "IAudioClient::Initialize", hr);
            break;
        }

        hr = audioClient->GetService(
            __uuidof(IAudioCaptureClient),
            reinterpret_cast<void**>(&captureClient));
        if (FAILED(hr) || !captureClient) {
            writeHrError(handle->initError, sizeof(handle->initError), "GetService(IAudioCaptureClient)", hr);
            break;
        }

        hr = audioClient->Start();
        if (FAILED(hr)) {
            writeHrError(handle->initError, sizeof(handle->initError), "IAudioClient::Start", hr);
            break;
        }
        clientStarted = true;

        handle->startedOk = true;
        SetEvent(handle->readyEvent);

        std::vector<float> zeroBuf;
        std::vector<float> convBuf;

        while (WaitForSingleObject(handle->stopEvent, 10) == WAIT_TIMEOUT) {
            UINT32 packetFrames = 0;
            hr = captureClient->GetNextPacketSize(&packetFrames);
            if (FAILED(hr)) {
                unexpectedError = true;
                if (hr == AUDCLNT_E_DEVICE_INVALIDATED) {
                    writeError(runtimeError, sizeof(runtimeError), "Audio output device changed");
                } else {
                    writeHrError(runtimeError, sizeof(runtimeError), "GetNextPacketSize", hr);
                }
                break;
            }

            while (packetFrames > 0) {
                if (WaitForSingleObject(handle->stopEvent, 0) == WAIT_OBJECT_0) {
                    break;
                }

                BYTE* data = nullptr;
                UINT32 numFrames = 0;
                DWORD flags = 0;
                hr = captureClient->GetBuffer(&data, &numFrames, &flags, nullptr, nullptr);
                if (hr == AUDCLNT_S_BUFFER_EMPTY) {
                    break;
                }
                if (FAILED(hr)) {
                    unexpectedError = true;
                    if (hr == AUDCLNT_E_DEVICE_INVALIDATED) {
                        writeError(runtimeError, sizeof(runtimeError), "Audio output device changed");
                    } else {
                        writeHrError(runtimeError, sizeof(runtimeError), "GetBuffer", hr);
                    }
                    packetFrames = 0;
                    break;
                }

                if (numFrames > 0) {
                    if ((flags & AUDCLNT_BUFFERFLAGS_SILENT) != 0 || data == nullptr) {
                        if (zeroBuf.size() < static_cast<size_t>(numFrames)) {
                            zeroBuf.assign(static_cast<size_t>(numFrames), 0.0f);
                        }
                        handle->callback(
                            zeroBuf.data(),
                            zeroBuf.data(),
                            1,
                            static_cast<int>(numFrames),
                            sampleRate,
                            handle->userData);
                    } else if (isFloat32) {
                        const auto* samples = reinterpret_cast<const float*>(data);
                        const float* left = samples;
                        const float* right = (channels >= 2) ? (samples + 1) : samples;
                        handle->callback(
                            left,
                            right,
                            channels,
                            static_cast<int>(numFrames),
                            sampleRate,
                            handle->userData);
                    } else if (isPcm16) {
                        convBuf.resize(static_cast<size_t>(numFrames) * 2u);
                        const auto* samples = reinterpret_cast<const int16_t*>(data);
                        const float scale = 1.0f / 32768.0f;
                        for (UINT32 f = 0; f < numFrames; ++f) {
                            const int16_t* frame = samples + static_cast<size_t>(f) * static_cast<size_t>(channels);
                            convBuf[static_cast<size_t>(f) * 2u + 0u] = static_cast<float>(frame[0]) * scale;
                            convBuf[static_cast<size_t>(f) * 2u + 1u] =
                                static_cast<float>(channels >= 2 ? frame[1] : frame[0]) * scale;
                        }
                        handle->callback(
                            convBuf.data(),
                            convBuf.data() + 1,
                            2,
                            static_cast<int>(numFrames),
                            sampleRate,
                            handle->userData);
                    } else if (isPcm32) {
                        convBuf.resize(static_cast<size_t>(numFrames) * 2u);
                        const auto* samples = reinterpret_cast<const int32_t*>(data);
                        const float scale = 1.0f / 2147483648.0f;
                        for (UINT32 f = 0; f < numFrames; ++f) {
                            const int32_t* frame = samples + static_cast<size_t>(f) * static_cast<size_t>(channels);
                            convBuf[static_cast<size_t>(f) * 2u + 0u] = static_cast<float>(frame[0]) * scale;
                            convBuf[static_cast<size_t>(f) * 2u + 1u] =
                                static_cast<float>(channels >= 2 ? frame[1] : frame[0]) * scale;
                        }
                        handle->callback(
                            convBuf.data(),
                            convBuf.data() + 1,
                            2,
                            static_cast<int>(numFrames),
                            sampleRate,
                            handle->userData);
                    }
                }

                hr = captureClient->ReleaseBuffer(numFrames);
                if (FAILED(hr)) {
                    unexpectedError = true;
                    if (hr == AUDCLNT_E_DEVICE_INVALIDATED) {
                        writeError(runtimeError, sizeof(runtimeError), "Audio output device changed");
                    } else {
                        writeHrError(runtimeError, sizeof(runtimeError), "ReleaseBuffer", hr);
                    }
                    break;
                }

                hr = captureClient->GetNextPacketSize(&packetFrames);
                if (FAILED(hr)) {
                    unexpectedError = true;
                    if (hr == AUDCLNT_E_DEVICE_INVALIDATED) {
                        writeError(runtimeError, sizeof(runtimeError), "Audio output device changed");
                    } else {
                        writeHrError(runtimeError, sizeof(runtimeError), "GetNextPacketSize", hr);
                    }
                    break;
                }
            }
            if (unexpectedError) {
                break;
            }
        }
    } while (false);

    if (clientStarted && audioClient) {
        audioClient->Stop();
    }
    if (captureClient) {
        captureClient->Release();
    }
    if (audioClient) {
        audioClient->Release();
    }
    if (device) {
        device->Release();
    }
    if (enumerator) {
        enumerator->Release();
    }
    if (mixFormat) {
        CoTaskMemFree(mixFormat);
    }
    if (!handle->startedOk) {
        SetEvent(handle->readyEvent);
    }
    if (comInitialized) {
        CoUninitialize();
    }
    if (unexpectedError &&
        handle->errorCallback &&
        WaitForSingleObject(handle->stopEvent, 0) != WAIT_OBJECT_0) {
        const char* msg = runtimeError[0] != '\0' ? runtimeError : "WASAPI capture stopped unexpectedly";
        handle->errorCallback(msg, handle->userData);
    }
    return 0;
}

dpw_wasapi_t* dpw_wasapi_start(
    dpw_audio_callback_t cb,
    dpw_audio_error_callback_t errorCb,
    void* userData,
    char* errBuf,
    int errBufSize) {
    if (errBuf && errBufSize > 0) {
        errBuf[0] = '\0';
    }
    if (!cb) {
        writeError(errBuf, errBufSize, "Null audio callback");
        return nullptr;
    }

    auto* handle = new dpw_wasapi();
    handle->callback = cb;
    handle->errorCallback = errorCb;
    handle->userData = userData;
    handle->stopEvent = CreateEventW(nullptr, TRUE, FALSE, nullptr);
    handle->readyEvent = CreateEventW(nullptr, TRUE, FALSE, nullptr);
    handle->thread = nullptr;
    handle->startedOk = false;
    handle->initError[0] = '\0';

    if (!handle->stopEvent || !handle->readyEvent) {
        writeError(errBuf, errBufSize, "CreateEventW failed");
        if (handle->stopEvent) {
            CloseHandle(handle->stopEvent);
        }
        if (handle->readyEvent) {
            CloseHandle(handle->readyEvent);
        }
        delete handle;
        return nullptr;
    }

    handle->thread = CreateThread(nullptr, 0, wasapiThreadProc, handle, 0, nullptr);
    if (!handle->thread) {
        writeError(errBuf, errBufSize, "CreateThread failed");
        CloseHandle(handle->stopEvent);
        CloseHandle(handle->readyEvent);
        delete handle;
        return nullptr;
    }

    DWORD waitRes = WaitForSingleObject(handle->readyEvent, 10000);
    if (waitRes != WAIT_OBJECT_0 || !handle->startedOk) {
        SetEvent(handle->stopEvent);
        WaitForSingleObject(handle->thread, INFINITE);
        if (handle->initError[0] != '\0') {
            writeError(errBuf, errBufSize, handle->initError);
        } else if (waitRes == WAIT_TIMEOUT) {
            writeError(errBuf, errBufSize, "WASAPI initialization timed out");
        } else {
            writeError(errBuf, errBufSize, "WASAPI initialization failed");
        }
        CloseHandle(handle->thread);
        CloseHandle(handle->stopEvent);
        CloseHandle(handle->readyEvent);
        delete handle;
        return nullptr;
    }

    return handle;
}

void dpw_wasapi_stop(dpw_wasapi_t* handle) {
    if (!handle) {
        return;
    }
    if (handle->stopEvent) {
        SetEvent(handle->stopEvent);
    }
    if (handle->thread) {
        WaitForSingleObject(handle->thread, INFINITE);
        CloseHandle(handle->thread);
    }
    if (handle->stopEvent) {
        CloseHandle(handle->stopEvent);
    }
    if (handle->readyEvent) {
        CloseHandle(handle->readyEvent);
    }
    delete handle;
}

/* =========================================================================
 * 4. Sound, Process, Monotonic Time, & Random Helpers
 * ========================================================================= */

void dpw_play_wav_async(const char* utf8Path) {
    if (!utf8Path || utf8Path[0] == '\0') {
        return;
    }
    std::wstring wpath = utf8ToWide(utf8Path);
    if (wpath.empty()) {
        return;
    }
    PlaySoundW(wpath.c_str(), nullptr, SND_FILENAME | SND_ASYNC | SND_NODEFAULT);
}

bool dpw_is_process_alive(int32_t pid) {
    if (pid <= 0) {
        return false;
    }
    HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, static_cast<DWORD>(pid));
    if (!h) {
        return GetLastError() == ERROR_ACCESS_DENIED;
    }
    DWORD exitCode = 0;
    BOOL ok = GetExitCodeProcess(h, &exitCode);
    CloseHandle(h);
    return ok && exitCode == STILL_ACTIVE;
}

double dpw_monotonic_seconds(void) {
    static const LARGE_INTEGER freq = []() {
        LARGE_INTEGER f{};
        QueryPerformanceFrequency(&f);
        return f;
    }();
    LARGE_INTEGER now{};
    QueryPerformanceCounter(&now);
    if (freq.QuadPart <= 0) {
        return 0.0;
    }
    return static_cast<double>(now.QuadPart) / static_cast<double>(freq.QuadPart);
}

bool dpw_random_bytes(uint8_t* buf, size_t len) {
    if (len == 0) {
        return true;
    }
    if (!buf) {
        return false;
    }
    size_t offset = 0;
    while (offset < len) {
        size_t remaining = len - offset;
        ULONG chunk = remaining > 0x7FFFFFFFUL ? 0x7FFFFFFFUL : static_cast<ULONG>(remaining);
        NTSTATUS status = BCryptGenRandom(
            nullptr,
            buf + offset,
            chunk,
            BCRYPT_USE_SYSTEM_PREFERRED_RNG);
        if (status < 0) {
            return false;
        }
        offset += chunk;
    }
    return true;
}

#else /* !_WIN32 */

/* Empty non-Windows stubs so the C/C++ target remains link-safe if parsed off Windows. */

bool dpw_gdiplus_init(void) { return false; }
void dpw_gdiplus_shutdown(void) {}

dpw_canvas_t* dpw_canvas_create(int width, int height) { (void)width; (void)height; return nullptr; }
void dpw_canvas_destroy(dpw_canvas_t* c) { (void)c; }
void* dpw_canvas_hdc(dpw_canvas_t* c) { (void)c; return nullptr; }
uint8_t* dpw_canvas_pixels(dpw_canvas_t* c) { (void)c; return nullptr; }
int dpw_canvas_width(dpw_canvas_t* c) { (void)c; return 0; }
int dpw_canvas_height(dpw_canvas_t* c) { (void)c; return 0; }
void dpw_canvas_clear(dpw_canvas_t* c) { (void)c; }
void dpw_canvas_clear_rect(dpw_canvas_t* c, float x, float y, float w, float h) {
    (void)c; (void)x; (void)y; (void)w; (void)h;
}

uint32_t dpw_canvas_save(dpw_canvas_t* c) { (void)c; return 0; }
void dpw_canvas_restore(dpw_canvas_t* c, uint32_t state) { (void)c; (void)state; }
void dpw_canvas_concat_matrix(
    dpw_canvas_t* c,
    float m11, float m12,
    float m21, float m22,
    float dx, float dy) {
    (void)c; (void)m11; (void)m12; (void)m21; (void)m22; (void)dx; (void)dy;
}
void dpw_canvas_clip_rect(dpw_canvas_t* c, float x, float y, float w, float h) {
    (void)c; (void)x; (void)y; (void)w; (void)h;
}
void dpw_canvas_set_antialias(dpw_canvas_t* c, bool enabled) { (void)c; (void)enabled; }
void dpw_canvas_set_interpolation_nearest(dpw_canvas_t* c, bool nearest) { (void)c; (void)nearest; }

void dpw_canvas_fill_rect(dpw_canvas_t* c, float x, float y, float w, float h, uint32_t argb) {
    (void)c; (void)x; (void)y; (void)w; (void)h; (void)argb;
}
void dpw_canvas_stroke_rect(
    dpw_canvas_t* c, float x, float y, float w, float h, uint32_t argb, float lineWidth) {
    (void)c; (void)x; (void)y; (void)w; (void)h; (void)argb; (void)lineWidth;
}
void dpw_canvas_fill_ellipse(dpw_canvas_t* c, float x, float y, float w, float h, uint32_t argb) {
    (void)c; (void)x; (void)y; (void)w; (void)h; (void)argb;
}
void dpw_canvas_stroke_ellipse(
    dpw_canvas_t* c, float x, float y, float w, float h, uint32_t argb, float lineWidth) {
    (void)c; (void)x; (void)y; (void)w; (void)h; (void)argb; (void)lineWidth;
}

dpw_path_t* dpw_path_create(void) { return nullptr; }
void dpw_path_destroy(dpw_path_t* p) { (void)p; }
void dpw_path_move_to(dpw_path_t* p, float x, float y) { (void)p; (void)x; (void)y; }
void dpw_path_line_to(dpw_path_t* p, float x, float y) { (void)p; (void)x; (void)y; }
void dpw_path_quad_to(dpw_path_t* p, float cx, float cy, float x, float y) {
    (void)p; (void)cx; (void)cy; (void)x; (void)y;
}
void dpw_path_cubic_to(dpw_path_t* p, float c1x, float c1y, float c2x, float c2y, float x, float y) {
    (void)p; (void)c1x; (void)c1y; (void)c2x; (void)c2y; (void)x; (void)y;
}
void dpw_path_close(dpw_path_t* p) { (void)p; }
void dpw_canvas_fill_path(dpw_canvas_t* c, dpw_path_t* p, uint32_t argb) {
    (void)c; (void)p; (void)argb;
}
void dpw_canvas_stroke_path(
    dpw_canvas_t* c,
    dpw_path_t* p,
    uint32_t argb,
    float lineWidth,
    int lineCap,
    int lineJoin) {
    (void)c; (void)p; (void)argb; (void)lineWidth; (void)lineCap; (void)lineJoin;
}

void dpw_canvas_draw_text_centered(
    dpw_canvas_t* c,
    const char* utf8Text,
    float cx, float cy,
    float fontSize,
    bool bold,
    uint32_t argb) {
    (void)c; (void)utf8Text; (void)cx; (void)cy; (void)fontSize; (void)bold; (void)argb;
}

dpw_image_t* dpw_image_from_png_file(const char* utf8Path) { (void)utf8Path; return nullptr; }
dpw_image_t* dpw_image_from_rgba(int width, int height, const uint8_t* rgbaPremultiplied) {
    (void)width; (void)height; (void)rgbaPremultiplied; return nullptr;
}
dpw_image_t* dpw_image_from_canvas(dpw_canvas_t* c) { (void)c; return nullptr; }
int dpw_image_width(dpw_image_t* img) { (void)img; return 0; }
int dpw_image_height(dpw_image_t* img) { (void)img; return 0; }
bool dpw_image_copy_rgba(dpw_image_t* img, uint8_t* outRgba, int maxBytes) {
    (void)img; (void)outRgba; (void)maxBytes; return false;
}
void dpw_image_destroy(dpw_image_t* img) { (void)img; }
void dpw_canvas_draw_image(
    dpw_canvas_t* c,
    dpw_image_t* img,
    float dx, float dy, float dw, float dh,
    float sx, float sy, float sw, float sh,
    float alpha) {
    (void)c; (void)img; (void)dx; (void)dy; (void)dw; (void)dh;
    (void)sx; (void)sy; (void)sw; (void)sh; (void)alpha;
}
bool dpw_canvas_save_png(dpw_canvas_t* c, const char* utf8Path) { (void)c; (void)utf8Path; return false; }

dpw_wasapi_t* dpw_wasapi_start(
    dpw_audio_callback_t cb,
    dpw_audio_error_callback_t errorCb,
    void* userData,
    char* errBuf,
    int errBufSize) {
    (void)cb; (void)errorCb; (void)userData;
    if (errBuf && errBufSize > 0) {
        errBuf[0] = '\0';
    }
    return nullptr;
}
void dpw_wasapi_stop(dpw_wasapi_t* handle) { (void)handle; }

void dpw_play_wav_async(const char* utf8Path) { (void)utf8Path; }
bool dpw_is_process_alive(int32_t pid) { (void)pid; return false; }
double dpw_monotonic_seconds(void) { return 0.0; }
bool dpw_random_bytes(uint8_t* buf, size_t len) { (void)buf; (void)len; return false; }

#endif /* _WIN32 */
