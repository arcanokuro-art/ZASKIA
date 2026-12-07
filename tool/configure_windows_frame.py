"""Install desktop controls in the generated Windows Flutter runner."""
from pathlib import Path
p = Path('windows/runner/flutter_window.cpp')
s = p.read_text()
assert 'zaskia/window' not in s
s = '#include <flutter/method_channel.h>\n#include <flutter/standard_method_codec.h>\n' + s
anchor = 'RegisterPlugins(flutter_controller_->engine());'
assert anchor in s, 'Unsupported Flutter Windows runner'
s = s.replace(anchor, anchor + r'''
  flutter::MethodChannel<flutter::EncodableValue> window_channel(
      flutter_controller_->engine()->messenger(), "zaskia/window",
      &flutter::StandardMethodCodec::GetInstance());
  window_channel.SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        const HWND window = GetHandle();
        const auto& method = call.method_name();
        if (method == "initialize") {
          SetWindowLongPtr(window, GWL_STYLE,
              GetWindowLongPtr(window, GWL_STYLE) & ~WS_CAPTION);
          SetWindowPos(window, nullptr, 0, 0, 0, 0,
              SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_FRAMECHANGED);
          result->Success(flutter::EncodableValue(true));
          return;
        } else if (method == "minimize") {
          ShowWindow(window, SW_MINIMIZE);
        } else if (method == "maximize") {
          ShowWindow(window, IsZoomed(window) ? SW_RESTORE : SW_MAXIMIZE);
        } else if (method == "fullscreen") {
          // Preserve the previous style and bounds when entering borderless fullscreen.
          static bool fullscreen = false;
          static WINDOWPLACEMENT previous = {sizeof(WINDOWPLACEMENT)};
          static LONG_PTR style = 0;
          if (!fullscreen) {
            MONITORINFO monitor = {sizeof(MONITORINFO)};
            GetWindowPlacement(window, &previous);
            GetMonitorInfo(MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST), &monitor);
            style = GetWindowLongPtr(window, GWL_STYLE);
            SetWindowLongPtr(window, GWL_STYLE, style & ~WS_OVERLAPPEDWINDOW);
            SetWindowPos(window, HWND_TOP, monitor.rcMonitor.left, monitor.rcMonitor.top,
                monitor.rcMonitor.right - monitor.rcMonitor.left,
                monitor.rcMonitor.bottom - monitor.rcMonitor.top, SWP_FRAMECHANGED);
          } else {
            SetWindowLongPtr(window, GWL_STYLE, style);
            SetWindowPlacement(window, &previous);
            SetWindowPos(window, nullptr, 0, 0, 0, 0,
                SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_FRAMECHANGED);
          }
          fullscreen = !fullscreen;
        } else if (method == "drag") {
          ReleaseCapture();
          SendMessage(window, WM_NCLBUTTONDOWN, HTCAPTION, 0);
        } else if (method == "close") {
          PostMessage(window, WM_CLOSE, 0, 0);
        } else {
          result->NotImplemented();
          return;
        }
        result->Success();
      });
''')
p.write_text(s)
