#include "flutter_window.h"

#include <optional>
#include <string>
#include <algorithm>
#include <shlobj.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"
#include "utils.h"

namespace {
HWND lyrics_window = nullptr;
std::wstring lyrics_text = L"暂无歌词";

LRESULT CALLBACK LyricsWindowProc(HWND window, UINT message, WPARAM wparam,
                                 LPARAM lparam) {
  switch (message) {
    case WM_NCHITTEST:
      return HTCAPTION;  // Drag the overlay without activating the main window.
    case WM_PAINT: {
      PAINTSTRUCT paint;
      HDC dc = BeginPaint(window, &paint);
      RECT bounds;
      GetClientRect(window, &bounds);
      HBRUSH background = CreateSolidBrush(RGB(35, 35, 35));
      FillRect(dc, &bounds, background);
      DeleteObject(background);
      SetBkMode(dc, TRANSPARENT);
      SetTextColor(dc, RGB(255, 255, 255));
      const int height = -MulDiv(20, GetDeviceCaps(dc, LOGPIXELSY), 72);
      HFONT font = CreateFontW(height, 0, 0, 0, FW_SEMIBOLD, FALSE, FALSE,
                               FALSE, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS,
                               CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY,
                               DEFAULT_PITCH, L"Microsoft YaHei UI");
      HGDIOBJ previous = SelectObject(dc, font);
      InflateRect(&bounds, -20, -10);
      const UINT flags = DT_CENTER | DT_WORDBREAK | DT_END_ELLIPSIS | DT_NOPREFIX;
      RECT measured = bounds;
      DrawTextW(dc, lyrics_text.c_str(), -1, &measured, flags | DT_CALCRECT);
      bounds.top += std::max(0L, (bounds.bottom - bounds.top -
                                 (measured.bottom - measured.top)) / 2);
      DrawTextW(dc, lyrics_text.c_str(), -1, &bounds, flags);
      SelectObject(dc, previous);
      DeleteObject(font);
      EndPaint(window, &paint);
      return 0;
    }
    case WM_DESTROY:
      lyrics_window = nullptr;
      return 0;
  }
  return DefWindowProc(window, message, wparam, lparam);
}

void ShowLyricsWindow() {
  if (!lyrics_window) {
    WNDCLASSW wc = {};
    wc.lpfnWndProc = LyricsWindowProc;
    wc.hInstance = GetModuleHandle(nullptr);
    wc.lpszClassName = L"RengarDesktopLyrics";
    wc.hCursor = LoadCursor(nullptr, IDC_SIZEALL);
    RegisterClassW(&wc);
    RECT work;
    SystemParametersInfo(SPI_GETWORKAREA, 0, &work, 0);
    const int width = std::min(720L, work.right - work.left);
    lyrics_window = CreateWindowExW(
        WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_TOPMOST,
        wc.lpszClassName, L"桌面歌词", WS_POPUP,
        work.left + (work.right - work.left - width) / 2, work.bottom - 180,
        width, 100, nullptr, nullptr, wc.hInstance, nullptr);
    if (lyrics_window) {
      SetWindowRgn(lyrics_window, CreateRoundRectRgn(0, 0, width + 1, 101, 20, 20), TRUE);
    }
  }
  if (lyrics_window) ShowWindow(lyrics_window, SW_SHOWNOACTIVATE);
}

std::wstring LyricsUtf16(const std::string& text) {
  if (text.empty()) return L"";
  int size = MultiByteToWideChar(CP_UTF8, 0, text.data(),
                                 static_cast<int>(text.size()), nullptr, 0);
  std::wstring result(size, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()),
                      result.data(), size);
  return result;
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
  auto lyrics_channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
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
    } else if (call.method_name() == "setText") {
      const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
      if (args) {
        auto entry = args->find(flutter::EncodableValue("text"));
        if (entry != args->end()) {
          const auto* text = std::get_if<std::string>(&entry->second);
          if (text) lyrics_text = LyricsUtf16(*text);
        }
      }
      if (lyrics_window) InvalidateRect(lyrics_window, nullptr, TRUE);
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
