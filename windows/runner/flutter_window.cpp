#include "flutter_window.h"

#include <optional>
#include <string>
#include <algorithm>
#include <cmath>
#include <cstring>
#include <vector>
#include <gdiplus.h>
#include <shlobj.h>
#include <windowsx.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"
#include "utils.h"

namespace {
using Value = flutter::EncodableValue;
using Map = flutter::EncodableMap;
HWND lyrics_window = nullptr;
std::unique_ptr<flutter::MethodChannel<Value>> lyrics_channel;
ULONG_PTR gdiplus_token = 0;
std::wstring lyrics_text = L"暂无歌词", lyrics_next;
struct Segment { int start, length; double progress; };
std::vector<Segment> lyrics_segments;
int text_color = 0xffffff, highlight_color = 0x56caff, background_color = 0;
double background_opacity = 0, font_size = 28;
int line_count = 2;
std::optional<int> lyrics_line_index;
bool lyrics_locked = false, lyrics_show_unlock = false;

const Value* Field(const Map* map, const char* key) {
  if (!map) return nullptr;
  auto it = map->find(Value(key));
  return it == map->end() ? nullptr : &it->second;
}
double Number(const Value* value, double fallback) {
  if (!value) return fallback;
  if (const auto* n = std::get_if<int32_t>(value)) return *n;
  if (const auto* n = std::get_if<int64_t>(value)) return static_cast<double>(*n);
  if (const auto* n = std::get_if<double>(value)) return *n;
  return fallback;
}
std::wstring LyricsUtf16(const std::string& text) {
  if (text.empty()) return L"";
  int size = MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), nullptr, 0);
  std::wstring result(size, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), result.data(), size);
  return result;
}
Gdiplus::Color ColorOf(int rgb, BYTE alpha = 255) {
  return Gdiplus::Color(alpha, static_cast<BYTE>((rgb >> 16) & 255),
                        static_cast<BYTE>((rgb >> 8) & 255), static_cast<BYTE>(rgb & 255));
}

void DrawLyricsLine(Gdiplus::Graphics& graphics, const std::wstring& text,
                    float y, float width, int alignment, bool highlighted) {
  if (text.empty()) return;
  using namespace Gdiplus;
  float size = static_cast<float>(font_size);
  FontFamily family(L"Microsoft YaHei UI");
  StringFormat format(StringFormat::GenericTypographic());
  format.SetFormatFlags(StringFormatFlagsMeasureTrailingSpaces | StringFormatFlagsNoWrap);
  RectF measured;
  while (size > 12) {
    Font font(&family, size, FontStyleBold, UnitPixel);
    graphics.MeasureString(text.c_str(), static_cast<INT>(text.length()), &font,
                           PointF(0, 0), &format, &measured);
    if (measured.Width <= width - 102) break;
    size -= 1;
  }
  Font font(&family, size, FontStyleBold, UnitPixel);
  graphics.MeasureString(text.c_str(), static_cast<INT>(text.length()), &font,
                         PointF(0, 0), &format, &measured);
  const float x = alignment < 0 ? 20.0f : alignment > 0
      ? width - 50.0f - measured.Width : (width - measured.Width) / 2;
  SolidBrush shadow(Color(190, 0, 0, 0)), normal(ColorOf(text_color)), active(ColorOf(highlight_color));
  graphics.DrawString(text.c_str(), static_cast<INT>(text.length()), &font, PointF(x + 1, y + 2), &format, &shadow);
  graphics.DrawString(text.c_str(), static_cast<INT>(text.length()), &font, PointF(x, y), &format, &normal);
  if (!highlighted) return;
  for (const auto& segment : lyrics_segments) {
    if (segment.start < 0 || segment.length <= 0 || segment.start + segment.length > static_cast<int>(text.size()) || segment.progress <= 0) continue;
    RectF prefix, word;
    if (segment.start > 0) graphics.MeasureString(text.c_str(), segment.start, &font, PointF(0, 0), &format, &prefix);
    graphics.MeasureString(text.c_str() + segment.start, segment.length, &font, PointF(0, 0), &format, &word);
    GraphicsState state = graphics.Save();
    graphics.SetClip(RectF(x + prefix.Width, y - 4, word.Width * static_cast<float>(std::min(1.0, segment.progress)), size * 1.7f));
    graphics.DrawString(text.c_str(), static_cast<INT>(text.length()), &font, PointF(x, y), &format, &active);
    graphics.Restore(state);
  }
}

void RenderLyrics() {
  if (!lyrics_window || !gdiplus_token) return;
  using namespace Gdiplus;
  RECT rect; GetWindowRect(lyrics_window, &rect);
  const int width = rect.right - rect.left, height = rect.bottom - rect.top;
  if (width <= 0 || height <= 0) return;
  Bitmap bitmap(width, height, PixelFormat32bppPARGB);
  {
    Graphics graphics(&bitmap);
    graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    graphics.SetTextRenderingHint(TextRenderingHintAntiAliasGridFit);
    graphics.Clear(Color(0, 0, 0, 0));
    // Layered windows ignore mouse input on fully transparent pixels.
    const BYTE background_alpha = static_cast<BYTE>(std::max(1.0, std::clamp(background_opacity, 0.0, 1.0) * 255));
    SolidBrush bg(ColorOf(background_color, background_alpha));
    graphics.FillRectangle(&bg, 0, 0, width, height);
    const float row = static_cast<float>(font_size * 1.45);
    const bool alternating = line_count == 2 && lyrics_line_index.has_value();
    const int count = alternating ? 2 : 1;
    const float top = (static_cast<float>(height) - row * static_cast<float>(count)) / 2;
    if (alternating) {
      const bool current_on_top = *lyrics_line_index % 2 == 0;
      DrawLyricsLine(graphics, lyrics_text, current_on_top ? top : top + row,
                     static_cast<float>(width), current_on_top ? -1 : 1, true);
      DrawLyricsLine(graphics, lyrics_next, current_on_top ? top + row : top,
                     static_cast<float>(width), current_on_top ? 1 : -1, false);
    } else {
      DrawLyricsLine(graphics, lyrics_text, top, static_cast<float>(width), 0, true);
    }
    SolidBrush button_bg(Color(150, 0, 0, 0));
    Pen button_pen(Color(255, 255, 255, 255), 1.8f);
    if (!lyrics_locked) {
      graphics.FillEllipse(&button_bg, width - 32, 4, 24, 24);
      graphics.DrawLine(&button_pen, width - 25, 11, width - 15, 21);
      graphics.DrawLine(&button_pen, width - 15, 11, width - 25, 21);
    }
    if (!lyrics_locked || lyrics_show_unlock) {
      const int x = width - (lyrics_locked ? 32 : 64);
      graphics.FillEllipse(&button_bg, x, 4, 24, 24);
      graphics.DrawRectangle(&button_pen, x + 7, 15, 10, 8);
      if (lyrics_locked) {
        graphics.DrawArc(&button_pen, x + 6, 6, 8, 10, 180, 180);
        graphics.DrawLine(&button_pen, x + 6, 11, x + 6, 15);
      } else {
        graphics.DrawArc(&button_pen, x + 8, 8, 8, 11, 180, 180);
        graphics.DrawLine(&button_pen, x + 8, 13, x + 8, 15);
        graphics.DrawLine(&button_pen, x + 16, 13, x + 16, 15);
      }
    }
  }
  BITMAPINFO info = {}; info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  info.bmiHeader.biWidth = width; info.bmiHeader.biHeight = -height;
  info.bmiHeader.biPlanes = 1; info.bmiHeader.biBitCount = 32; info.bmiHeader.biCompression = BI_RGB;
  HDC screen = GetDC(nullptr), memory = CreateCompatibleDC(screen);
  void* bits = nullptr;
  HBITMAP dib = CreateDIBSection(screen, &info, DIB_RGB_COLORS, &bits, nullptr, 0);
  if (dib && bits) {
    BitmapData data; Rect area(0, 0, width, height);
    if (bitmap.LockBits(&area, ImageLockModeRead, PixelFormat32bppPARGB, &data) == Ok) {
      for (int y = 0; y < height; ++y) std::memcpy(static_cast<BYTE*>(bits) + y * width * 4, static_cast<BYTE*>(data.Scan0) + y * data.Stride, width * 4);
      bitmap.UnlockBits(&data);
      HGDIOBJ old = SelectObject(memory, dib);
      SIZE size = {width, height}; POINT source = {0, 0}, position = {rect.left, rect.top};
      BLENDFUNCTION blend = {AC_SRC_OVER, 0, 255, AC_SRC_ALPHA};
      UpdateLayeredWindow(lyrics_window, screen, &position, &size, memory, &source, 0, &blend, ULW_ALPHA);
      SelectObject(memory, old);
    }
  }
  if (dib) DeleteObject(dib);
  DeleteDC(memory); ReleaseDC(nullptr, screen);
}

LRESULT CALLBACK LyricsWindowProc(HWND window, UINT message, WPARAM wparam, LPARAM lparam) {
  switch (message) {
    case WM_NCHITTEST: {
      POINT p = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)}; ScreenToClient(window, &p);
      RECT r; GetClientRect(window, &r);
      return lyrics_locked || (p.x >= r.right - 68 && p.y <= 32) ? HTCLIENT : HTCAPTION;
    }
    case WM_LBUTTONUP: {
      RECT r; GetClientRect(window, &r);
      const int x = GET_X_LPARAM(lparam), y = GET_Y_LPARAM(lparam);
      const bool in_close = x >= r.right - 36 && y >= 0 && y <= 32;
      const bool in_lock = x >= r.right - 68 && x < r.right - 36 && y >= 0 && y <= 32;
      if (lyrics_locked) {
        if (lyrics_show_unlock && in_close) {
          lyrics_locked = false;
          lyrics_show_unlock = false;
        } else {
          lyrics_show_unlock = true;
        }
        RenderLyrics();
      } else if (in_lock) {
        lyrics_locked = true;
        lyrics_show_unlock = false;
        RenderLyrics();
      } else if (in_close) {
        ShowWindow(window, SW_HIDE);
        if (lyrics_channel) lyrics_channel->InvokeMethod("closed", std::make_unique<Value>());
      }
      return 0;
    }
    case WM_DESTROY: lyrics_window = nullptr; return 0;
  }
  return DefWindowProc(window, message, wparam, lparam);
}
void ResizeLyrics() {
  if (!lyrics_window) return;
  RECT r; GetWindowRect(lyrics_window, &r);
  const int height = std::max(72, static_cast<int>(font_size * line_count * 1.45 + 24));
  SetWindowPos(lyrics_window, HWND_TOPMOST, r.left, r.top, r.right - r.left, height, SWP_NOACTIVATE);
  RenderLyrics();
}
void ShowLyricsWindow() {
  if (!lyrics_window) {
    WNDCLASSW wc = {}; wc.lpfnWndProc = LyricsWindowProc; wc.hInstance = GetModuleHandle(nullptr);
    wc.lpszClassName = L"RengarDesktopLyrics"; wc.hCursor = LoadCursor(nullptr, IDC_SIZEALL);
    RegisterClassW(&wc);
    RECT work; SystemParametersInfo(SPI_GETWORKAREA, 0, &work, 0);
    const int width = static_cast<int>(std::min(720L, work.right - work.left));
    lyrics_window = CreateWindowExW(WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_TOPMOST,
        wc.lpszClassName, L"桌面歌词", WS_POPUP, work.left + (work.right - work.left - width) / 2,
        work.bottom - 180, width, 110, nullptr, nullptr, wc.hInstance, nullptr);
  }
  if (lyrics_window) { ResizeLyrics(); ShowWindow(lyrics_window, SW_SHOWNOACTIVATE); }
}
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  auto channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "rengar_music/download_storage",
      &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() != "musicDirectory") {
      result->NotImplemented();
      return;
    }
    PWSTR path = nullptr;
    if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_Music, 0, nullptr, &path))) {
      result->Success(flutter::EncodableValue(Utf8FromUtf16(path)));
      CoTaskMemFree(path);
    } else {
      result->Error("directory_unavailable", "Unable to find the Music folder");
    }
  });
  Gdiplus::GdiplusStartupInput gdiplus_input;
  Gdiplus::GdiplusStartup(&gdiplus_token, &gdiplus_input, nullptr);
  lyrics_channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "rengar_music/desktop_lyrics",
      &flutter::StandardMethodCodec::GetInstance());
  lyrics_channel->SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() == "show") {
      ShowLyricsWindow();
      if (!lyrics_window) {
        result->Error("window_error", "Unable to open desktop lyrics");
        return;
      }
    } else if (call.method_name() == "hide") {
      if (lyrics_window) ShowWindow(lyrics_window, SW_HIDE);
    } else if (call.method_name() == "setStyle") {
      const auto* args = std::get_if<Map>(call.arguments());
      text_color = static_cast<int>(static_cast<int64_t>(Number(Field(args, "textColor"), 0xffffffff)) & 0xffffff);
      highlight_color = static_cast<int>(static_cast<int64_t>(Number(Field(args, "highlightColor"), 0xff56caff)) & 0xffffff);
      background_color = static_cast<int>(static_cast<int64_t>(Number(Field(args, "backgroundColor"), 0xff000000)) & 0xffffff);
      background_opacity = std::clamp(Number(Field(args, "backgroundOpacity"), 0), 0.0, 1.0);
      font_size = std::clamp(Number(Field(args, "fontSize"), 28), 16.0, 48.0);
      line_count = Number(Field(args, "lineCount"), 2) == 1 ? 1 : 2;
      ResizeLyrics();
    } else if (call.method_name() == "setText") {
      const auto* args = std::get_if<Map>(call.arguments());
      const auto* line_index = Field(args, "lineIndex");
      lyrics_line_index = line_index && !std::holds_alternative<std::monostate>(*line_index)
          ? std::optional<int>(static_cast<int>(Number(line_index, 0))) : std::nullopt;
      if (const auto* value = Field(args, "text")) {
        if (const auto* text = std::get_if<std::string>(value)) lyrics_text = LyricsUtf16(*text);
      }
      if (const auto* value = Field(args, "next")) {
        if (const auto* text = std::get_if<std::string>(value)) lyrics_next = LyricsUtf16(*text);
      }
      lyrics_segments.clear();
      if (const auto* value = Field(args, "segments")) {
        if (const auto* list = std::get_if<flutter::EncodableList>(value)) {
          for (const auto& item : *list) {
            const auto* segment = std::get_if<Map>(&item);
            if (segment) lyrics_segments.push_back({static_cast<int>(Number(Field(segment, "start"), 0)), static_cast<int>(Number(Field(segment, "length"), 0)), Number(Field(segment, "progress"), 0)});
          }
        }
      }
      RenderLyrics();
    } else {
      result->NotImplemented();
      return;
    }
    result->Success();
  });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (lyrics_window) DestroyWindow(lyrics_window);
  lyrics_channel.reset();
  if (gdiplus_token) { Gdiplus::GdiplusShutdown(gdiplus_token); gdiplus_token = 0; }
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
