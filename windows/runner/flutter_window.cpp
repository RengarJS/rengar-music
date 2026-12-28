#include "flutter_window.h"

#include <filesystem>
#include <optional>
#include <deque>
#include <string>
#include <algorithm>
#include <cmath>
#include <cstring>
#include <cstdint>
#include <initializer_list>
#include <vector>
#include <commctrl.h>
#include <dwmapi.h>
#include <gdiplus.h>
#include <shellapi.h>
#include <shlobj.h>
#include <windowsx.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"
#include "utils.h"

#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif
#ifndef DWMWA_BORDER_COLOR
#define DWMWA_BORDER_COLOR 34
#endif
#ifndef DWMWA_CAPTION_COLOR
#define DWMWA_CAPTION_COLOR 35
#endif
#ifndef DWMWA_TEXT_COLOR
#define DWMWA_TEXT_COLOR 36
#endif

namespace {
using Value = flutter::EncodableValue;
using Map = flutter::EncodableMap;
HWND lyrics_window = nullptr;
HWND main_window = nullptr;
std::unique_ptr<flutter::MethodChannel<Value>> lyrics_channel;
std::unique_ptr<flutter::MethodChannel<Value>> window_chrome_channel;
std::unique_ptr<flutter::MethodChannel<Value>> update_channel;
std::unique_ptr<flutter::MethodChannel<Value>> tray_channel;
std::unique_ptr<flutter::MethodChannel<Value>> source_channel;
std::deque<std::string> source_files;
std::unique_ptr<flutter::MethodChannel<Value>> desktop_close_channel;
bool quit_requested = false;
bool tray_icon_available = false;
constexpr UINT kTrayMessage = WM_APP + 1;
UINT taskbar_created_message = 0;
bool tray_has_song = false, tray_playing = false, tray_favorite = false;
bool tray_lyrics_visible = false, tray_lyrics_available = false;
enum TrayCommand { kPlay = 1, kPrevious, kNext, kFavorite, kLyrics, kQuit, kToggleWindow };

void AddTrayIcon(HWND window) {
  NOTIFYICONDATAW icon = {};
  icon.cbSize = sizeof(icon);
  icon.hWnd = window;
  icon.uID = 1;
  icon.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  icon.uCallbackMessage = kTrayMessage;
  icon.hIcon = LoadIcon(GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON));
  wcscpy_s(icon.szTip, L"RengarMusic");
  tray_icon_available = Shell_NotifyIconW(NIM_ADD, &icon) != FALSE;
}

// Menu bitmaps need premultiplied alpha so Windows can draw them on the menu
// background, including when menu items are disabled.
HBITMAP CreateTrayMenuBitmap(HWND window, wchar_t glyph, bool enabled,
                             bool lyrics = false, bool lyrics_visible = false) {
  const UINT dpi = GetDpiForWindow(window);
  const int size = GetSystemMetricsForDpi(SM_CXMENUCHECK, dpi);
  if (size <= 0) return nullptr;
  BITMAPINFO info = {};
  info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  info.bmiHeader.biWidth = size;
  info.bmiHeader.biHeight = -size;
  info.bmiHeader.biPlanes = 1;
  info.bmiHeader.biBitCount = 32;
  info.bmiHeader.biCompression = BI_RGB;
  void* pixels = nullptr;
  HBITMAP bitmap = CreateDIBSection(nullptr, &info, DIB_RGB_COLORS, &pixels, nullptr, 0);
  if (!bitmap || !pixels) return nullptr;
  std::memset(pixels, 0, size * size * 4);
  {
    using namespace Gdiplus;
    Bitmap image(size, size, size * 4, PixelFormat32bppPARGB,
                 static_cast<BYTE*>(pixels));
    Graphics graphics(&image);
    graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    graphics.SetTextRenderingHint(TextRenderingHintAntiAliasGridFit);
    const COLORREF color = GetSysColor(enabled ? COLOR_MENUTEXT : COLOR_GRAYTEXT);
    const Color foreground(255, GetRValue(color), GetGValue(color), GetBValue(color));
    SolidBrush brush(foreground);
    FontFamily family(lyrics ? L"Microsoft YaHei UI" : L"Segoe MDL2 Assets");
    Font font(&family, size * (lyrics ? 0.55f : 0.72f), FontStyleRegular, UnitPixel);
    StringFormat format;
    format.SetAlignment(StringAlignmentCenter);
    format.SetLineAlignment(StringAlignmentCenter);
    const wchar_t text[] = {lyrics ? L'词' : glyph, L'\0'};
    const RectF bounds(0, 0, static_cast<float>(size), static_cast<float>(size));
    graphics.DrawString(text, 1, &font, bounds, &format, &brush);
    if (lyrics) {
      Pen pen(foreground, std::max(1.0f, size / 16.0f));
      graphics.DrawEllipse(&pen, size * 0.08f, size * 0.08f, size * 0.84f, size * 0.84f);
      if (!lyrics_visible) {
        graphics.DrawLine(&pen, size * 0.18f, size * 0.18f, size * 0.82f, size * 0.82f);
      }
    }
  }
  return bitmap;
}

void ShowTrayMenu(HWND window) {
  HMENU menu = CreatePopupMenu();
  if (!menu) return;
  const bool window_visible = IsWindowVisible(window) && !IsIconic(window);
  AppendMenuW(menu, MF_STRING, kToggleWindow, window_visible ? L"隐藏窗口" : L"显示窗口");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  const UINT song_flags = MF_STRING | (tray_has_song ? MF_ENABLED : MF_GRAYED);
  AppendMenuW(menu, song_flags, kPlay, tray_playing ? L"暂停" : L"播放");
  AppendMenuW(menu, song_flags, kPrevious, L"上一首");
  AppendMenuW(menu, song_flags, kNext, L"下一首");
  AppendMenuW(menu, MF_STRING | (tray_has_song && !tray_favorite ? MF_ENABLED : MF_GRAYED),
              kFavorite, tray_favorite ? L"已添加到我喜欢" : L"添加到我喜欢");
  AppendMenuW(menu, MF_STRING | (tray_lyrics_available ? MF_ENABLED : MF_GRAYED),
              kLyrics, tray_lyrics_visible ? L"关闭桌面歌词" : L"开启桌面歌词");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kQuit, L"退出");
  std::vector<HBITMAP> bitmaps;
  const auto set_icon = [&](UINT command, wchar_t glyph, bool enabled,
                            bool lyrics = false) {
    HBITMAP bitmap = CreateTrayMenuBitmap(window, glyph, enabled, lyrics,
                                           tray_lyrics_visible);
    if (!bitmap) return;
    MENUITEMINFOW item = {};
    item.cbSize = sizeof(item);
    item.fMask = MIIM_BITMAP;
    item.hbmpItem = bitmap;
    if (SetMenuItemInfoW(menu, command, FALSE, &item)) {
      bitmaps.push_back(bitmap);
    } else {
      DeleteObject(bitmap);
    }
  };
  set_icon(kPlay, tray_playing ? L'\ue769' : L'\ue768', tray_has_song);
  set_icon(kPrevious, L'\ue892', tray_has_song);
  set_icon(kNext, L'\ue893', tray_has_song);
  set_icon(kFavorite, tray_favorite ? L'\ueb52' : L'\ueb51',
           tray_has_song && !tray_favorite);
  set_icon(kLyrics, 0, tray_lyrics_available, true);
  set_icon(kToggleWindow, L'\ue8a7', true);
  set_icon(kQuit, L'\ue7e8', true);
  POINT point;
  GetCursorPos(&point);
  SetForegroundWindow(window);
  const UINT command = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON,
                                      point.x, point.y, 0, window, nullptr);
  DestroyMenu(menu);
  for (HBITMAP bitmap : bitmaps) DeleteObject(bitmap);
  if (command == kToggleWindow) {
    if (window_visible) {
      ShowWindow(window, SW_HIDE);
    } else {
      ShowWindow(window, IsIconic(window) ? SW_RESTORE : SW_SHOW);
      SetForegroundWindow(window);
    }
    return;
  }
  if (command == kQuit) {
    quit_requested = true;
    PostMessage(window, WM_CLOSE, 0, 0);
    return;
  }
  const char* action = nullptr;
  switch (command) {
    case kPlay: action = "togglePlayback"; break;
    case kPrevious: action = "previousTrack"; break;
    case kNext: action = "nextTrack"; break;
    case kFavorite: action = "addFavorite"; break;
    case kLyrics: action = "toggleDesktopLyrics"; break;
  }
  if (action && tray_channel) tray_channel->InvokeMethod(action, nullptr);
}
ULONG_PTR gdiplus_token = 0;
std::wstring lyrics_text = L"暂无歌词", lyrics_next;
struct Segment { int start, length; double progress; };
std::vector<Segment> lyrics_segments;
int text_color = 0xffffff, highlight_color = 0x56caff, background_color = 0;
double background_opacity = 0, font_size = 28;
double horizontal_offset = 0;
int line_count = 2;
std::optional<int> lyrics_line_index;
bool lyrics_locked = false;
bool lyrics_hovering = false;
bool lyrics_unlock_visible = false;

enum class LyricsControl { none, lock, smaller, larger, settings, close };

int LyricsControlX(LyricsControl control, int width) {
  switch (control) {
    case LyricsControl::lock: return width / 2 - 78;
    case LyricsControl::smaller: return width / 2 - 46;
    case LyricsControl::larger: return width / 2 - 14;
    case LyricsControl::settings: return width / 2 + 18;
    case LyricsControl::close: return width / 2 + 50;
    default: return 0;
  }
}

LyricsControl HitLyricsControl(int x, int y, int width) {
  if (y < 4 || y >= 32) return LyricsControl::none;
  for (auto control : {LyricsControl::lock, LyricsControl::smaller,
                       LyricsControl::larger, LyricsControl::settings,
                       LyricsControl::close}) {
    const int left = LyricsControlX(control, width);
    if (x >= left && x < left + 28) return control;
  }
  return LyricsControl::none;
}

const Value* Field(const Map* map, const char* key) {
  if (!map) return nullptr;
  auto it = map->find(Value(key));
  return it == map->end() ? nullptr : &it->second;
}
bool BoolField(const Map* map, const char* key) {
  const auto* value = Field(map, key);
  const auto* boolean = value ? std::get_if<bool>(value) : nullptr;
  return boolean && *boolean;
}
double Number(const Value* value, double fallback) {
  if (!value) return fallback;
  if (const auto* n = std::get_if<int32_t>(value)) return *n;
  if (const auto* n = std::get_if<int64_t>(value)) return static_cast<double>(*n);
  if (const auto* n = std::get_if<double>(value)) return *n;
  return fallback;
}
COLORREF ColorFromArgb(const Value* value, uint32_t fallback) {
  const uint32_t argb = static_cast<uint32_t>(Number(value, fallback));
  return RGB((argb >> 16) & 0xff, (argb >> 8) & 0xff, argb & 0xff);
}
LRESULT HitTestCustomFrame(HWND hwnd, LPARAM lparam) {
  const POINT cursor = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
  RECT window_rect;
  if (!GetWindowRect(hwnd, &window_rect)) return HTCLIENT;

  const UINT dpi = GetDpiForWindow(hwnd);
  const int resize_border =
      GetSystemMetricsForDpi(SM_CXSIZEFRAME, dpi) +
      GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi);
  if (!IsZoomed(hwnd)) {
    const bool left = cursor.x < window_rect.left + resize_border;
    const bool right = cursor.x >= window_rect.right - resize_border;
    const bool top = cursor.y < window_rect.top + resize_border;
    const bool bottom = cursor.y >= window_rect.bottom - resize_border;
    if (top && left) return HTTOPLEFT;
    if (top && right) return HTTOPRIGHT;
    if (bottom && left) return HTBOTTOMLEFT;
    if (bottom && right) return HTBOTTOMRIGHT;
    if (left) return HTLEFT;
    if (right) return HTRIGHT;
    if (top) return HTTOP;
    if (bottom) return HTBOTTOM;
  }

  if (cursor.y < window_rect.top + MulDiv(32, dpi, 96)) return HTCAPTION;
  return HTCLIENT;
}
bool IsResizeHit(LRESULT hit) {
  return hit == HTLEFT || hit == HTRIGHT || hit == HTTOP || hit == HTBOTTOM ||
         hit == HTTOPLEFT || hit == HTTOPRIGHT || hit == HTBOTTOMLEFT ||
         hit == HTBOTTOMRIGHT;
}

// The Flutter view covers the client area, including the resize border. Let
// Windows hit-test its parent there so the standard resize cursors and drag
// behavior continue to work at every edge and corner.
LRESULT CALLBACK FlutterViewSubclassProc(HWND view, UINT message, WPARAM wparam,
                                        LPARAM lparam, UINT_PTR subclass_id,
                                        DWORD_PTR /*reference_data*/) {
  if (message == WM_NCHITTEST && main_window && !IsZoomed(main_window) &&
      IsResizeHit(HitTestCustomFrame(main_window, lparam))) {
    return HTTRANSPARENT;
  }
  if (message == WM_NCDESTROY) {
    RemoveWindowSubclass(view, FlutterViewSubclassProc, subclass_id);
  }
  return DefSubclassProc(view, message, wparam, lparam);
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

// Material Symbols by Google: https://github.com/google/material-design-icons/blob/master/LICENSE
void DrawFontSizeIcon(Gdiplus::Graphics& graphics, int x, bool increase) {
  using namespace Gdiplus;
  GraphicsPath path(FillModeAlternate);
  auto polygon = [&](std::initializer_list<PointF> vertices) {
    std::vector<PointF> points;
    for (const auto& vertex : vertices) {
      points.emplace_back(x + 4.0f + vertex.X * 20.0f / 24.0f,
                          8.0f + vertex.Y * 20.0f / 24.0f);
    }
    path.AddPolygon(points.data(), static_cast<INT>(points.size()));
  };
  polygon({{1, 19}, {6.25f, 5}, {8.75f, 5}, {14, 19}, {11.6f, 19}, {10.325f, 15.425f}, {4.675f, 15.425f}, {3.4f, 19}});
  polygon({{5.4f, 13.4f}, {9.6f, 13.4f}, {7.55f, 7.6f}, {7.45f, 7.6f}});
  if (increase) {
    polygon({{18, 16}, {18, 13}, {15, 13}, {15, 11}, {18, 11}, {18, 8}, {20, 8}, {20, 11}, {23, 11}, {23, 13}, {20, 13}, {20, 16}});
  } else {
    polygon({{15, 13}, {15, 11}, {23, 11}, {23, 13}});
  }
  SolidBrush white(Color(255, 255, 255, 255));
  graphics.FillPath(&white, &path);
}

void DrawLyricsLine(Gdiplus::Graphics& graphics, const std::wstring& text,
                    float y, float width, int alignment, bool highlighted) {
  if (text.empty()) return;
  using namespace Gdiplus;
  float size = static_cast<float>(font_size);
  const float inset = std::min(20.0f, std::max(0.0f, (width - 80.0f) / 2));
  const float available = std::max(1.0f, width - 2 * inset);
  FontFamily family(L"Microsoft YaHei UI");
  StringFormat format(StringFormat::GenericTypographic());
  format.SetFormatFlags(StringFormatFlagsMeasureTrailingSpaces | StringFormatFlagsNoWrap);
  RectF measured;
  while (size > 12) {
    Font font(&family, size, FontStyleBold, UnitPixel);
    graphics.MeasureString(text.c_str(), static_cast<INT>(text.length()), &font,
                           PointF(0, 0), &format, &measured);
    if (measured.Width <= available) break;
    size -= 1;
  }
  Font font(&family, size, FontStyleBold, UnitPixel);
  graphics.MeasureString(text.c_str(), static_cast<INT>(text.length()), &font,
                         PointF(0, 0), &format, &measured);
  const float offset = std::min(width * static_cast<float>(std::abs(horizontal_offset)) / 100.0f,
                                std::max(0.0f, (available - measured.Width) / 2));
  const float center_x = (width - measured.Width) / 2;
  const float x = alignment < 0 ? center_x - offset : alignment > 0
      ? center_x + offset : center_x;
  const GraphicsState line_state = graphics.Save();
  graphics.SetClip(RectF(inset, y - 4, available, static_cast<float>(font_size * 1.7 + 8)), CombineModeIntersect);
  SolidBrush shadow(Color(190, 0, 0, 0)), normal(ColorOf(text_color)), active(ColorOf(highlight_color));
  graphics.DrawString(text.c_str(), static_cast<INT>(text.length()), &font, PointF(x + 1, y + 2), &format, &shadow);
  graphics.DrawString(text.c_str(), static_cast<INT>(text.length()), &font, PointF(x, y), &format, &normal);
  if (!highlighted) {
    graphics.Restore(line_state);
    return;
  }
  for (const auto& segment : lyrics_segments) {
    if (segment.start < 0 || segment.length <= 0 || segment.start + segment.length > static_cast<int>(text.size()) || segment.progress <= 0) continue;
    RectF prefix, word;
    if (segment.start > 0) graphics.MeasureString(text.c_str(), segment.start, &font, PointF(0, 0), &format, &prefix);
    graphics.MeasureString(text.c_str() + segment.start, segment.length, &font, PointF(0, 0), &format, &word);
    GraphicsState state = graphics.Save();
    graphics.SetClip(RectF(x + prefix.Width, y - 4, word.Width * static_cast<float>(std::min(1.0, segment.progress)), size * 1.7f), CombineModeIntersect);
    graphics.DrawString(text.c_str(), static_cast<INT>(text.length()), &font, PointF(x, y), &format, &active);
    graphics.Restore(state);
  }
  graphics.Restore(line_state);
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
    if (lyrics_hovering && !lyrics_locked) {
      SolidBrush hover_bg(Color(46, 0, 0, 0));
      graphics.FillRectangle(&hover_bg, 0, 0, width, height);
      Pen outline(Color(190, 255, 255, 255), 2.0f);
      graphics.DrawRectangle(&outline, 1, 1, width - 2, height - 2);
    }
    const float row = static_cast<float>(font_size * 1.45);
    const bool double_line = line_count == 2 && lyrics_line_index.has_value();
    const int count = double_line ? 2 : 1;
    const float top = 36 + (static_cast<float>(height) - 36 - row * static_cast<float>(count)) / 2;
    if (double_line && horizontal_offset != 0) {
      const bool current_on_top = *lyrics_line_index % 2 == 0;
      const bool current_on_left = current_on_top == (horizontal_offset > 0);
      DrawLyricsLine(graphics, lyrics_text, current_on_top ? top : top + row,
                     static_cast<float>(width), current_on_left ? -1 : 1, true);
      DrawLyricsLine(graphics, lyrics_next, current_on_top ? top + row : top,
                     static_cast<float>(width), current_on_left ? 1 : -1, false);
    } else if (double_line) {
      DrawLyricsLine(graphics, lyrics_text, top, static_cast<float>(width), 0, true);
      DrawLyricsLine(graphics, lyrics_next, top + row, static_cast<float>(width), 0, false);
    } else {
      DrawLyricsLine(graphics, lyrics_text, top, static_cast<float>(width), 0, true);
    }
    SolidBrush button_bg(Color(150, 0, 0, 0));
    Pen button_pen(Color(255, 255, 255, 255), 1.8f);
    const bool show_controls = lyrics_hovering && !lyrics_locked;
    if (show_controls) {
      const int x = LyricsControlX(LyricsControl::lock, width);
      graphics.FillEllipse(&button_bg, x + 2, 6, 24, 24);
      graphics.DrawRectangle(&button_pen, x + 9, 17, 10, 8);
      graphics.DrawArc(&button_pen, x + 10, 10, 8, 11, 180, 180);
      graphics.DrawLine(&button_pen, x + 10, 15, x + 10, 17);
      graphics.DrawLine(&button_pen, x + 18, 15, x + 18, 17);
    }
    if (lyrics_locked && lyrics_unlock_visible) {
      const int x = LyricsControlX(LyricsControl::lock, width);
      graphics.DrawRectangle(&button_pen, x + 9, 17, 10, 8);
      graphics.DrawArc(&button_pen, x + 11, 9, 8, 12, 180, 145);
      graphics.DrawLine(&button_pen, x + 11, 15, x + 11, 17);
    }
    if (show_controls) {
      const int close_x = LyricsControlX(LyricsControl::close, width);
      graphics.FillEllipse(&button_bg, close_x + 2, 6, 24, 24);
      graphics.DrawLine(&button_pen, close_x + 9, 13, close_x + 19, 23);
      graphics.DrawLine(&button_pen, close_x + 19, 13, close_x + 9, 23);
      for (auto control : {LyricsControl::smaller, LyricsControl::larger}) {
        const int x = LyricsControlX(control, width);
        graphics.FillEllipse(&button_bg, x + 2, 6, 24, 24);
        DrawFontSizeIcon(graphics, x, control == LyricsControl::larger);
      }
      const int settings_x = LyricsControlX(LyricsControl::settings, width);
      graphics.FillEllipse(&button_bg, settings_x + 2, 6, 24, 24);
      graphics.DrawEllipse(&button_pen, settings_x + 9, 13, 10, 10);
      for (int i = 0; i < 8; ++i) {
        const double angle = i * 3.141592653589793 / 4;
        graphics.DrawLine(&button_pen,
            static_cast<float>(settings_x + 14 + 5 * std::cos(angle)), static_cast<float>(18 + 5 * std::sin(angle)),
            static_cast<float>(settings_x + 14 + 8 * std::cos(angle)), static_cast<float>(18 + 8 * std::sin(angle)));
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

std::optional<LyricsControl> pressed_lyrics_control;

bool InsideLyrics(HWND window, POINT p) {
  RECT client = {};
  return GetClientRect(window, &client) && PtInRect(&client, p);
}

LyricsControl LyricsControlAt(HWND window, POINT p) {
  RECT client = {};
  GetClientRect(window, &client);
  return HitLyricsControl(p.x, p.y, client.right);
}

LRESULT CALLBACK LyricsWindowProc(HWND window, UINT message, WPARAM wparam, LPARAM lparam) {
  switch (message) {
    case WM_MOUSEACTIVATE:
      return lyrics_locked ? MA_ACTIVATE : MA_NOACTIVATE;
    case WM_ACTIVATE:
      if (LOWORD(wparam) == WA_INACTIVE && lyrics_unlock_visible) {
        lyrics_unlock_visible = false;
        RenderLyrics();
      }
      break;
    case WM_SETCURSOR: {
      POINT cursor;
      if (GetCursorPos(&cursor) && ScreenToClient(window, &cursor)) {
        const bool button = LyricsControlAt(window, cursor) != LyricsControl::none;
        SetCursor(LoadCursor(nullptr, lyrics_locked || button ? IDC_HAND : IDC_SIZEALL));
        return TRUE;
      }
      break;
    }
    case WM_MOUSEMOVE: {
      if (!lyrics_hovering && InsideLyrics(window, {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)})) {
        TRACKMOUSEEVENT tracking = {sizeof(TRACKMOUSEEVENT), TME_LEAVE, window, 0};
        TrackMouseEvent(&tracking);
        lyrics_hovering = true;
        RenderLyrics();
      }
      return 0;
    }
    case WM_MOUSELEAVE:
      lyrics_hovering = false;
      lyrics_unlock_visible = false;
      RenderLyrics();
      return 0;
    case WM_NCHITTEST:
      // Keep the toolbar and lyrics in one client area, even before hover.
      return HTCLIENT;
    case WM_LBUTTONDOWN: {
      POINT p = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      const auto control = LyricsControlAt(window, p);
      if (!lyrics_locked && control == LyricsControl::none) {
        ClientToScreen(window, &p);
        return DefWindowProc(window, WM_NCLBUTTONDOWN, HTCAPTION, MAKELPARAM(p.x, p.y));
      }
      pressed_lyrics_control = control;
      SetCapture(window);
      return 0;
    }
    case WM_CAPTURECHANGED:
      pressed_lyrics_control.reset();
      return 0;
    case WM_LBUTTONUP: {
      const auto pressed = pressed_lyrics_control;
      if (GetCapture() == window) ReleaseCapture();
      const POINT p = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      if (!pressed || !InsideLyrics(window, p)) return 0;
      const auto control = LyricsControlAt(window, p);
      if (*pressed != control) return 0;
      if (lyrics_locked) {
        if (lyrics_unlock_visible && control == LyricsControl::lock) {
          lyrics_locked = false;
          lyrics_unlock_visible = false;
          if (lyrics_channel) lyrics_channel->InvokeMethod("lockChanged", std::make_unique<Value>(false));
        } else {
          lyrics_unlock_visible = true;
        }
        RenderLyrics();
      } else if (control == LyricsControl::lock) {
        lyrics_locked = true;
        lyrics_unlock_visible = false;
        if (lyrics_channel) lyrics_channel->InvokeMethod("lockChanged", std::make_unique<Value>(true));
        RenderLyrics();
      } else if (control == LyricsControl::close) {
        ShowWindow(window, SW_HIDE);
        if (lyrics_channel) lyrics_channel->InvokeMethod("closed", std::make_unique<Value>());
      } else if (control == LyricsControl::smaller || control == LyricsControl::larger) {
        if (lyrics_channel) lyrics_channel->InvokeMethod("changeFontSize", std::make_unique<Value>(static_cast<int32_t>(control == LyricsControl::smaller ? -1 : 1)));
      } else if (control == LyricsControl::settings) {
        if (main_window) {
          ShowWindow(main_window, IsIconic(main_window) ? SW_RESTORE : SW_SHOW);
          SetForegroundWindow(main_window);
        }
        if (lyrics_channel) lyrics_channel->InvokeMethod("openSettings", std::make_unique<Value>());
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
  const int height = std::max(72, static_cast<int>(font_size * line_count * 1.45 + 44));
  SetWindowPos(lyrics_window, HWND_TOPMOST, r.left, r.top, r.right - r.left, height, SWP_NOACTIVATE);
  RenderLyrics();
}
void ShowLyricsWindow() {
  if (!lyrics_window) {
    WNDCLASSW wc = {}; wc.lpfnWndProc = LyricsWindowProc; wc.hInstance = GetModuleHandle(nullptr);
    wc.lpszClassName = L"RengarDesktopLyrics"; wc.hCursor = LoadCursor(nullptr, IDC_SIZEALL);
    RegisterClassW(&wc);
    MONITORINFO monitor = {sizeof(MONITORINFO)};
    GetMonitorInfo(MonitorFromWindow(main_window, MONITOR_DEFAULTTONEAREST), &monitor);
    const RECT& work = monitor.rcWork;
    const int width = static_cast<int>((monitor.rcMonitor.right - monitor.rcMonitor.left) * 0.8);
    lyrics_window = CreateWindowExW(WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_TOPMOST,
        wc.lpszClassName, L"桌面歌词", WS_POPUP, work.left + (work.right - work.left - width) / 2,
        work.bottom - 180, width, 110, nullptr, nullptr, wc.hInstance, nullptr);
  }
  if (lyrics_window) {
    ResizeLyrics();
    ShowWindow(lyrics_window, SW_SHOWNOACTIVATE);
  }
}
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

void QueueSourceFile(const std::string& path) {
  if (std::find(source_files.begin(), source_files.end(), path) == source_files.end()) {
    source_files.push_back(path);
    if (source_channel) source_channel->InvokeMethod("available", nullptr);
  }
}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }
  main_window = GetHandle();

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
  source_channel = std::make_unique<flutter::MethodChannel<Value>>(
      flutter_controller_->engine()->messenger(), "rengar_music/source_files",
      &flutter::StandardMethodCodec::GetInstance());
  source_channel->SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() != "take") {
      result->NotImplemented();
    } else if (source_files.empty()) {
      result->Success();
    } else {
      result->Success(Value(source_files.front()));
      source_files.pop_front();
    }
  });

  desktop_close_channel = std::make_unique<flutter::MethodChannel<Value>>(
      flutter_controller_->engine()->messenger(), "rengar_music/desktop_close",
      &flutter::StandardMethodCodec::GetInstance());
  desktop_close_channel->SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() == "minimize") {
      if (main_window) ShowWindow(main_window, tray_icon_available ? SW_HIDE : SW_MINIMIZE);
      result->Success();
    } else if (call.method_name() == "quit") {
      quit_requested = true;
      if (main_window) PostMessage(main_window, WM_CLOSE, 0, 0);
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
  tray_channel = std::make_unique<flutter::MethodChannel<Value>>(
      flutter_controller_->engine()->messenger(), "rengar_music/windows_tray",
      &flutter::StandardMethodCodec::GetInstance());
  tray_channel->SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() != "setState") {
      result->NotImplemented();
      return;
    }
    const auto* state = call.arguments() ? std::get_if<Map>(call.arguments()) : nullptr;
    tray_has_song = BoolField(state, "hasSong");
    tray_playing = BoolField(state, "isPlaying");
    tray_favorite = BoolField(state, "isFavorite");
    tray_lyrics_visible = BoolField(state, "lyricsVisible");
    tray_lyrics_available = BoolField(state, "lyricsAvailable");
    result->Success();
  });
  taskbar_created_message = RegisterWindowMessageW(L"TaskbarCreated");
  AddTrayIcon(main_window);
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
      lyrics_unlock_visible = false;
    } else if (call.method_name() == "setStyle") {
      const auto* args = std::get_if<Map>(call.arguments());
      text_color = static_cast<int>(static_cast<int64_t>(Number(Field(args, "textColor"), 0xffffffff)) & 0xffffff);
      highlight_color = static_cast<int>(static_cast<int64_t>(Number(Field(args, "highlightColor"), 0xff56caff)) & 0xffffff);
      background_color = static_cast<int>(static_cast<int64_t>(Number(Field(args, "backgroundColor"), 0xff000000)) & 0xffffff);
      background_opacity = std::clamp(Number(Field(args, "backgroundOpacity"), 0), 0.0, 1.0);
      font_size = std::clamp(Number(Field(args, "fontSize"), 28), 16.0, 48.0);
      line_count = Number(Field(args, "lineCount"), 2) == 1 ? 1 : 2;
      horizontal_offset = std::clamp(Number(Field(args, "horizontalOffsetPercent"), 0), -50.0, 50.0);
      const bool locked = BoolField(args, "locked");
      if (lyrics_locked != locked) lyrics_unlock_visible = false;
      lyrics_locked = locked;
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
  window_chrome_channel = std::make_unique<flutter::MethodChannel<Value>>(
      flutter_controller_->engine()->messenger(), "rengar_music/window_chrome",
      &flutter::StandardMethodCodec::GetInstance());
  window_chrome_channel->SetMethodCallHandler([](const auto& call, auto result) {
    if (!main_window) {
      result->Error("window_unavailable", "窗口尚未创建");
      return;
    }
    if (call.method_name() == "isMaximized") {
      result->Success(Value(IsZoomed(main_window) != FALSE));
      return;
    }
    if (call.method_name() == "startDrag") {
      ReleaseCapture();
      POINT cursor;
      GetCursorPos(&cursor);
      SendMessage(main_window, WM_NCLBUTTONDOWN, HTCAPTION,
                  MAKELPARAM(cursor.x, cursor.y));
      result->Success();
      return;
    }
    if (call.method_name() == "minimize") {
      ShowWindow(main_window, SW_MINIMIZE);
      result->Success();
      return;
    }
    if (call.method_name() == "toggleMaximize") {
      ShowWindow(main_window, IsZoomed(main_window) ? SW_RESTORE : SW_MAXIMIZE);
      result->Success();
      return;
    }
    if (call.method_name() == "close") {
      PostMessage(main_window, WM_CLOSE, 0, 0);
      result->Success();
      return;
    }
    if (call.method_name() != "setCaptionStyle") {
      result->NotImplemented();
      return;
    }
    const auto* args = std::get_if<Map>(call.arguments());
    const COLORREF surface_color =
        ColorFromArgb(Field(args, "surfaceColor"), 0xfffff7ff);
    const COLORREF caption_text_color =
        ColorFromArgb(Field(args, "textColor"), 0xff1d1b20);
    const BOOL is_dark = Number(Field(args, "isDark"), 0) != 0;
    DwmSetWindowAttribute(main_window, DWMWA_USE_IMMERSIVE_DARK_MODE,
                          &is_dark, sizeof(is_dark));
    DwmSetWindowAttribute(main_window, DWMWA_CAPTION_COLOR, &surface_color,
                          sizeof(surface_color));
    DwmSetWindowAttribute(main_window, DWMWA_BORDER_COLOR, &surface_color,
                          sizeof(surface_color));
    DwmSetWindowAttribute(main_window, DWMWA_TEXT_COLOR, &caption_text_color,
                          sizeof(caption_text_color));
    result->Success();
  });
  update_channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "rengar_music/app_update",
      &flutter::StandardMethodCodec::GetInstance());
  update_channel->SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() == "getAppVersion") {
#if defined(FLUTTER_VERSION_MAJOR) && defined(FLUTTER_VERSION_MINOR) && defined(FLUTTER_VERSION_PATCH)
      const std::string version =
          std::to_string(FLUTTER_VERSION_MAJOR) + "." +
          std::to_string(FLUTTER_VERSION_MINOR) + "." +
          std::to_string(FLUTTER_VERSION_PATCH);
#elif defined(FLUTTER_VERSION)
      const std::string version = FLUTTER_VERSION;
#else
      const std::string version = "";
#endif
#if defined(FLUTTER_VERSION_BUILD)
      const std::string build_number = std::to_string(FLUTTER_VERSION_BUILD);
#else
      const std::string build_number = "";
#endif
      Map response;
      response[Value("version")] = Value(version);
      response[Value("buildNumber")] = Value(build_number);
      result->Success(Value(response));
      return;
    }
    const auto* args = std::get_if<Map>(call.arguments());
    if (call.method_name() == "installUpdate") {
      const auto* path_value = Field(args, "path");
      const auto* path = path_value ? std::get_if<std::string>(path_value) : nullptr;
      if (!path || path->empty()) {
        result->Error("invalid_path", "安装包路径无效");
        return;
      }
      const std::wstring wide_path = LyricsUtf16(*path);
      const DWORD attrs = GetFileAttributesW(wide_path.c_str());
      if (attrs == INVALID_FILE_ATTRIBUTES || (attrs & FILE_ATTRIBUTE_DIRECTORY) != 0) {
        result->Error("invalid_file", "安装包不存在");
        return;
      }
      std::wstring directory(32768, L'\0');
      const DWORD length = GetModuleFileNameW(nullptr, directory.data(),
                                              static_cast<DWORD>(directory.size()));
      if (!length || length >= directory.size()) {
        result->Error("invalid_directory", "无法确定当前安装目录");
        return;
      }
      directory.resize(length);
      directory = std::filesystem::path(directory).parent_path().wstring();
      const std::wstring options =
          L"/SP- /VERYSILENT /NORESTART /NOCLOSEAPPLICATIONS /NORESTARTAPPLICATIONS "
          L"/RENGARUPDATE=1 /DIR=\"" + directory + L"\"";
      const auto launched = reinterpret_cast<INT_PTR>(
          ShellExecuteW(main_window, L"open", wide_path.c_str(), options.c_str(), nullptr, SW_SHOWNORMAL));
      if (launched <= 32) {
        result->Error("install_failed", "无法启动安装程序");
        return;
      }
      Map response;
      response[Value("status")] = Value("started");
      response[Value("shouldExit")] = Value(true);
      result->Success(Value(response));
      return;
    }
    if (call.method_name() == "revealFile") {
      const auto* path_value = Field(args, "path");
      const auto* path = path_value ? std::get_if<std::string>(path_value) : nullptr;
      if (!path || path->empty()) {
        result->Error("invalid_path", "文件路径无效");
        return;
      }
      const std::wstring wide_path = LyricsUtf16(*path);
      const std::wstring params = L"/select,\"" + wide_path + L"\"";
      ShellExecuteW(main_window, L"open", L"explorer.exe", params.c_str(), nullptr, SW_SHOWNORMAL);
      result->Success();
      return;
    }
    if (call.method_name() == "openUrl") {
      const auto* url_value = Field(args, "url");
      const auto* url = url_value ? std::get_if<std::string>(url_value) : nullptr;
      if (!url || (url->rfind("https://", 0) != 0 && url->rfind("http://", 0) != 0)) {
        result->Error("invalid_url", "不支持的链接地址");
        return;
      }
      const std::wstring wide_url = LyricsUtf16(*url);
      const auto opened = reinterpret_cast<INT_PTR>(
          ShellExecuteW(main_window, L"open", wide_url.c_str(), nullptr, nullptr, SW_SHOWNORMAL));
      if (opened <= 32) {
        result->Error("open_url_failed", "无法打开链接");
        return;
      }
      result->Success();
      return;
    }
    result->NotImplemented();
  });
  HWND flutter_view = flutter_controller_->view()->GetNativeWindow();
  SetChildContent(flutter_view);
  DragAcceptFiles(GetHandle(), TRUE);
  SetWindowSubclass(flutter_view, FlutterViewSubclassProc, 1, 0);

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
  if (main_window) {
    NOTIFYICONDATAW icon = {};
    icon.cbSize = sizeof(icon);
    icon.hWnd = main_window;
    icon.uID = 1;
    Shell_NotifyIconW(NIM_DELETE, &icon);
  }
  main_window = nullptr;
  if (lyrics_window) DestroyWindow(lyrics_window);
  lyrics_channel.reset();
  window_chrome_channel.reset();
  update_channel.reset();
  source_channel.reset();
  tray_channel.reset();
  desktop_close_channel.reset();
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
  if (message == WM_DROPFILES) {
    const auto drop = reinterpret_cast<HDROP>(wparam);
    const UINT count = DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
    for (UINT i = 0; i < count; ++i) {
      const UINT length = DragQueryFileW(drop, i, nullptr, 0);
      if (length <= 3 || length >= 32767) continue;
      std::vector<wchar_t> path(length + 1);
      if (DragQueryFileW(drop, i, path.data(), length + 1) == length &&
          _wcsicmp(path.data() + length - 3, L".js") == 0) {
        QueueSourceFile(Utf8FromUtf16(path.data()));
      }
    }
    DragFinish(drop);
    return 0;
  }
  if (message == WM_COPYDATA) {
    const auto* data = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
    if (!data || data->dwData != kSourceFileMessage || !data->lpData ||
        data->cbData <= 3 || data->cbData > 131072) return FALSE;
    std::string path(static_cast<const char*>(data->lpData), data->cbData);
    if (path.find('\0') != std::string::npos ||
        _stricmp(path.c_str() + path.size() - 3, ".js") != 0) return FALSE;
    QueueSourceFile(path);
    ShowWindow(hwnd, IsIconic(hwnd) ? SW_RESTORE : SW_SHOW);
    SetForegroundWindow(hwnd);
    return TRUE;
  }
  if (message == WM_CLOSE && !quit_requested && desktop_close_channel) {
    desktop_close_channel->InvokeMethod("requestClose", nullptr);
    return 0;
  }
  if (taskbar_created_message && message == taskbar_created_message) {
    AddTrayIcon(hwnd);
    return 0;
  }
  if (message == kTrayMessage) {
    if (lparam == WM_LBUTTONUP) {
      ShowWindow(hwnd, IsIconic(hwnd) ? SW_RESTORE : SW_SHOW);
      SetForegroundWindow(hwnd);
    } else if (lparam == WM_RBUTTONUP || lparam == WM_LBUTTONDBLCLK) {
      ShowTrayMenu(hwnd);
    }
    return 0;
  }
  if (message == WM_SIZE && wparam != SIZE_MINIMIZED && window_chrome_channel) {
    window_chrome_channel->InvokeMethod(
        "maximizedChanged", std::make_unique<Value>(wparam == SIZE_MAXIMIZED));
  }
  if (message == WM_NCCALCSIZE && wparam) {
    if (IsZoomed(hwnd)) {
      auto params = reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam);
      MONITORINFO monitor_info = {sizeof(MONITORINFO)};
      const HMONITOR monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
      if (GetMonitorInfo(monitor, &monitor_info)) {
        params->rgrc[0] = monitor_info.rcWork;
      }
    }
    return 0;
  }

  if (message == WM_NCHITTEST) {
    const LRESULT hit = HitTestCustomFrame(hwnd, lparam);
    if (IsResizeHit(hit)) return hit;
  }

  LRESULT dwm_result = 0;
  if (DwmDefWindowProc(hwnd, message, wparam, lparam, &dwm_result)) {
    return dwm_result;
  }

  if (message == WM_NCHITTEST) {
    return HitTestCustomFrame(hwnd, lparam);
  }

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
