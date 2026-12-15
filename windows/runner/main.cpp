#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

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
  project.set_ui_thread_policy(flutter::UIThreadPolicy::RunOnSeparateThread);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  // 创建窗口时就放到主屏工作区中央，避免先在左上角闪一下再被 Dart 层 center()
  // 移回中间。取主屏可用工作区（排除任务栏），窗口先以默认尺寸算出居中坐标，
  // Dart 层随后会应用用户保存的真实尺寸并再次居中。
  const int initialWidth = 1280;
  const int initialHeight = 720;
  RECT workArea{};
  ::SystemParametersInfo(SPI_GETWORKAREA, 0, &workArea, 0);
  const int workWidth = workArea.right - workArea.left;
  const int workHeight = workArea.bottom - workArea.top;
  const int originX = workArea.left + (workWidth > initialWidth ? (workWidth - initialWidth) / 2 : 0);
  const int originY = workArea.top + (workHeight > initialHeight ? (workHeight - initialHeight) / 2 : 0);
  Win32Window::Point origin(originX, originY);
  Win32Window::Size size(initialWidth, initialHeight);
  if (!window.Create(L"Myself Player", origin, size)) {
    return EXIT_FAILURE;
  }
  // 首帧渲染完成前先不显示窗口，彻底消除启动瞬间的闪烁。
  ::ShowWindow(window.GetHandle(), SW_HIDE);
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
