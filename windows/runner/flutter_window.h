#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <cstdint>
#include <memory>
#include <unordered_map>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void SetupMethodChannels();

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Native method channels (`hedone/image_picker`, `hedone/system_theme`, `hedone/app_lock`).
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      image_picker_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      system_theme_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      app_lock_channel_;

  uint64_t next_lock_request_id_ = 1;
  std::unordered_map<uint64_t,
                     std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>>
      pending_lock_results_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
