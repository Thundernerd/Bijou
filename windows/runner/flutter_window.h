#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/encodable_value.h>

#include <memory>
#include <string>
#include <vector>

#include "gamepads.h"
#include "win32_window.h"

class FlutterWindow : public Win32Window {
 public:
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  flutter::DartProject project_;

  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Helper processes go in a kill-on-close job object, so they die however VyseTV ends.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> process_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> fonts_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> folders_channel_;
  std::unique_ptr<Gamepads> gamepads_;
  HANDLE kill_job_ = nullptr;

  // While resizing, Windows shows the window background where the picture lags; unpainted, it
  // flashed white. One brush per window class so neither deletes the other's.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> window_channel_;
  HBRUSH top_brush_ = nullptr;
  HBRUSH view_brush_ = nullptr;
  int dark_frame_ = -1;  // -1: Windows' own setting, else the app's (0 light, 1 dark)
  void SetBackground(COLORREF color);
  void ApplyDarkFrame();
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
