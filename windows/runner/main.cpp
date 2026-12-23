#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <cstring>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  // Keep the handle for the lifetime of the process, including window startup.
  HANDLE instance_marker = CreateMutexW(nullptr, FALSE, L"Local\\RengarMusic.Source");
  const bool running = instance_marker && GetLastError() == ERROR_ALREADY_EXISTS;
  if (command_line_arguments.size() == 1) {
    auto& path = command_line_arguments.front();
    if (path.size() > 3 && _stricmp(path.c_str() + path.size() - 3, ".js") == 0) {
      if (running) {
        HWND target = nullptr;
        for (int i = 0; i < 100 && !target; ++i) {
          target = FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"RengarMusic");
          if (!target) Sleep(50);
        }
        if (target) {
          DWORD pid = 0;
          GetWindowThreadProcessId(target, &pid);
          AllowSetForegroundWindow(pid);
          COPYDATASTRUCT data{kSourceFileMessage, static_cast<DWORD>(path.size()), path.data()};
          DWORD_PTR accepted = 0;
          SendMessageTimeoutW(target, WM_COPYDATA, 0, reinterpret_cast<LPARAM>(&data),
                              SMTO_ABORTIFHUNG, 5000, &accepted);
          return accepted ? EXIT_SUCCESS : EXIT_FAILURE;
        }
      }
      QueueSourceFile(path);
      command_line_arguments.clear();
    }
  }

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"RengarMusic", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
