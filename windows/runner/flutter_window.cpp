#include "flutter_window.h"

#include <commdlg.h>
#include <dwmapi.h>
#include <flutter/standard_method_codec.h>
#include <roapi.h>
#include <windows.security.credentials.ui.h>
#include <winstring.h>
#include <UserConsentVerifierInterop.h>

#include <atomic>
#include <cstring>
#include <optional>
#include <string>
#include <vector>

#include "flutter/generated_plugin_registrant.h"

namespace {

constexpr UINT kWmAppLockAvailabilityResult = WM_APP + 101;
constexpr UINT kWmAppLockAuthResult = WM_APP + 102;

using AvailabilityEnum =
    ABI::Windows::Security::Credentials::UI::UserConsentVerifierAvailability;
using VerificationEnum =
    ABI::Windows::Security::Credentials::UI::UserConsentVerificationResult;
using AvailabilityAsyncOp =
    __FIAsyncOperation_1_Windows__CSecurity__CCredentials__CUI__CUserConsentVerifierAvailability;
using VerificationAsyncOp =
    __FIAsyncOperation_1_Windows__CSecurity__CCredentials__CUI__CUserConsentVerificationResult;
using AvailabilityCompletedHandler =
    __FIAsyncOperationCompletedHandler_1_Windows__CSecurity__CCredentials__CUI__CUserConsentVerifierAvailability;
using VerificationCompletedHandler =
    __FIAsyncOperationCompletedHandler_1_Windows__CSecurity__CCredentials__CUI__CUserConsentVerificationResult;

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return {};
  int size_needed = WideCharToMultiByte(CP_UTF8, 0, wide.c_str(),
                                        static_cast<int>(wide.size()), nullptr,
                                        0, nullptr, nullptr);
  if (size_needed <= 0) return {};
  std::string result(size_needed, '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide.c_str(), static_cast<int>(wide.size()),
                      result.data(), size_needed, nullptr, nullptr);
  return result;
}

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return {};
  int size_needed = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                                        static_cast<int>(utf8.size()), nullptr,
                                        0);
  if (size_needed <= 0) return {};
  std::wstring result(size_needed, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), static_cast<int>(utf8.size()),
                      result.data(), size_needed);
  return result;
}

bool ReadWindowsAccentColor(uint32_t* out_argb) {
  if (!out_argb) return false;
  DWORD abgr = 0;
  DWORD data_size = sizeof(abgr);
  LONG reg_status = RegGetValueW(
      HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\DWM", L"AccentColor",
      RRF_RT_REG_DWORD, nullptr, &abgr, &data_size);
  if (reg_status == ERROR_SUCCESS && abgr != 0) {
    uint32_t r = abgr & 0xFFu;
    uint32_t g = (abgr >> 8) & 0xFFu;
    uint32_t b = (abgr >> 16) & 0xFFu;
    *out_argb = 0xFF000000u | (r << 16) | (g << 8) | b;
    return true;
  }

  DWORD colorization = 0;
  BOOL opaque = FALSE;
  if (SUCCEEDED(DwmGetColorizationColor(&colorization, &opaque))) {
    *out_argb =
        0xFF000000u | (static_cast<uint32_t>(colorization) & 0x00FFFFFFu);
    return true;
  }
  return false;
}

template <typename OpT, typename HandlerT, typename EnumT, UINT MessageId>
class WinRtAsyncCallback final : public HandlerT {
 public:
  WinRtAsyncCallback(HWND hwnd, uint64_t request_id)
      : hwnd_(hwnd), request_id_(request_id) {}

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,
                                           void** ppv_object) override {
    if (!ppv_object) return E_POINTER;
    if (riid == IID_IUnknown || riid == __uuidof(HandlerT)) {
      *ppv_object = static_cast<HandlerT*>(this);
      AddRef();
      return S_OK;
    }
    *ppv_object = nullptr;
    return E_NOINTERFACE;
  }

  ULONG STDMETHODCALLTYPE AddRef() override {
    return ref_count_.fetch_add(1, std::memory_order_relaxed) + 1;
  }

  ULONG STDMETHODCALLTYPE Release() override {
    ULONG count = ref_count_.fetch_sub(1, std::memory_order_acq_rel) - 1;
    if (count == 0) {
      delete this;
    }
    return count;
  }

  HRESULT STDMETHODCALLTYPE Invoke(OpT* async_info, AsyncStatus status) override {
    LPARAM code = -1;
    if (async_info && status == AsyncStatus::Completed) {
      EnumT value{};
      if (SUCCEEDED(async_info->GetResults(&value))) {
        code = static_cast<LPARAM>(value);
      }
    }
    if (hwnd_ && IsWindow(hwnd_)) {
      PostMessageW(hwnd_, MessageId, static_cast<WPARAM>(request_id_), code);
    }
    return S_OK;
  }

 private:
  std::atomic<ULONG> ref_count_{1};
  HWND hwnd_;
  uint64_t request_id_;
};

const char* MapVerificationErrorCode(LPARAM code) {
  switch (code) {
    case ABI::Windows::Security::Credentials::UI::
        UserConsentVerificationResult_Canceled:
      return "cancelled";
    case ABI::Windows::Security::Credentials::UI::
        UserConsentVerificationResult_DeviceNotPresent:
      return "device_not_present";
    case ABI::Windows::Security::Credentials::UI::
        UserConsentVerificationResult_NotConfiguredForUser:
      return "not_configured";
    case ABI::Windows::Security::Credentials::UI::
        UserConsentVerificationResult_DisabledByPolicy:
      return "disabled";
    case ABI::Windows::Security::Credentials::UI::
        UserConsentVerificationResult_DeviceBusy:
      return "busy";
    case ABI::Windows::Security::Credentials::UI::
        UserConsentVerificationResult_RetriesExhausted:
      return "retries_exhausted";
    default:
      return "failed";
  }
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

void FlutterWindow::SetupMethodChannels() {
  auto* messenger = flutter_controller_->engine()->messenger();
  const auto* codec = &flutter::StandardMethodCodec::GetInstance();

  image_picker_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, "hedone/image_picker", codec);
  image_picker_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() != "pickImage") {
          result->NotImplemented();
          return;
        }
        wchar_t file_buffer[4096] = {0};
        OPENFILENAMEW ofn = {};
        ofn.lStructSize = sizeof(ofn);
        ofn.hwndOwner = GetHandle();
        ofn.lpstrFilter =
            L"Image Files (*.png;*.jpg;*.jpeg;*.webp;*.gif;*.bmp)\0"
            L"*.png;*.jpg;*.jpeg;*.webp;*.gif;*.bmp\0All Files (*.*)\0*.*\0\0";
        ofn.lpstrFile = file_buffer;
        ofn.nMaxFile = static_cast<DWORD>(std::size(file_buffer));
        ofn.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR;

        if (GetOpenFileNameW(&ofn)) {
          std::wstring wide_path(file_buffer);
          size_t sep = wide_path.find_last_of(L"\\/");
          std::wstring wide_name =
              sep == std::wstring::npos ? wide_path : wide_path.substr(sep + 1);
          flutter::EncodableMap payload;
          payload[flutter::EncodableValue("path")] =
              flutter::EncodableValue(WideToUtf8(wide_path));
          payload[flutter::EncodableValue("name")] =
              flutter::EncodableValue(WideToUtf8(wide_name));
          result->Success(flutter::EncodableValue(payload));
        } else {
          result->Success(flutter::EncodableValue());
        }
      });

  system_theme_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, "hedone/system_theme", codec);
  system_theme_channel_->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
             result) {
        if (call.method_name() != "getSystemAccentColor") {
          result->NotImplemented();
          return;
        }
        uint32_t argb = 0;
        flutter::EncodableMap payload;
        if (ReadWindowsAccentColor(&argb)) {
          payload[flutter::EncodableValue("supported")] =
              flutter::EncodableValue(true);
          payload[flutter::EncodableValue("seedColor")] =
              flutter::EncodableValue(static_cast<int64_t>(argb));
        } else {
          payload[flutter::EncodableValue("supported")] =
              flutter::EncodableValue(false);
          payload[flutter::EncodableValue("seedColor")] =
              flutter::EncodableValue();
        }
        result->Success(flutter::EncodableValue(payload));
      });

  app_lock_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, "hedone/app_lock", codec);
  app_lock_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "canAuthenticate") {
          RoInitialize(RO_INIT_SINGLETHREADED);
          HSTRING class_id = nullptr;
          HRESULT hr = WindowsCreateString(
              RuntimeClass_Windows_Security_Credentials_UI_UserConsentVerifier,
              static_cast<UINT32>(wcslen(
                  RuntimeClass_Windows_Security_Credentials_UI_UserConsentVerifier)),
              &class_id);
          ABI::Windows::Security::Credentials::UI::IUserConsentVerifierStatics*
              statics = nullptr;
          if (SUCCEEDED(hr) && class_id) {
            hr = RoGetActivationFactory(class_id, IID_PPV_ARGS(&statics));
          }
          if (class_id) WindowsDeleteString(class_id);

          AvailabilityAsyncOp* op = nullptr;
          if (SUCCEEDED(hr) && statics) {
            hr = statics->CheckAvailabilityAsync(&op);
          }
          if (SUCCEEDED(hr) && op) {
            uint64_t req_id = next_lock_request_id_++;
            auto* cb = new WinRtAsyncCallback<AvailabilityAsyncOp,
                                              AvailabilityCompletedHandler,
                                              AvailabilityEnum,
                                              kWmAppLockAvailabilityResult>(
                GetHandle(), req_id);
            pending_lock_results_[req_id] = std::move(result);
            hr = op->put_Completed(cb);
            cb->Release();
            if (FAILED(hr)) {
              auto it = pending_lock_results_.find(req_id);
              if (it != pending_lock_results_.end()) {
                it->second->Success(flutter::EncodableValue(false));
                pending_lock_results_.erase(it);
              }
            }
          } else {
            result->Success(flutter::EncodableValue(false));
          }
          if (op) op->Release();
          if (statics) statics->Release();
          return;
        }

        if (call.method_name() == "authenticate") {
          std::wstring message = L"Verify your identity to unlock Hedone";
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("subtitle"));
            if (it != args->end()) {
              if (const auto* s = std::get_if<std::string>(&it->second);
                  s && !s->empty()) {
                message = Utf8ToWide(*s);
              }
            }
          }

          RoInitialize(RO_INIT_SINGLETHREADED);
          HSTRING class_id = nullptr;
          HSTRING prompt_msg = nullptr;
          HRESULT hr = WindowsCreateString(
              RuntimeClass_Windows_Security_Credentials_UI_UserConsentVerifier,
              static_cast<UINT32>(wcslen(
                  RuntimeClass_Windows_Security_Credentials_UI_UserConsentVerifier)),
              &class_id);
          IUserConsentVerifierInterop* interop = nullptr;
          if (SUCCEEDED(hr) && class_id) {
            hr = RoGetActivationFactory(class_id, IID_PPV_ARGS(&interop));
          }
          if (SUCCEEDED(hr)) {
            hr = WindowsCreateString(
                message.c_str(), static_cast<UINT32>(message.size()),
                &prompt_msg);
          }

          VerificationAsyncOp* op = nullptr;
          if (SUCCEEDED(hr) && interop && prompt_msg) {
            hr = interop->RequestVerificationForWindowAsync(
                GetHandle(), prompt_msg, IID_PPV_ARGS(&op));
          }
          if (SUCCEEDED(hr) && op) {
            uint64_t req_id = next_lock_request_id_++;
            auto* cb = new WinRtAsyncCallback<VerificationAsyncOp,
                                              VerificationCompletedHandler,
                                              VerificationEnum,
                                              kWmAppLockAuthResult>(
                GetHandle(), req_id);
            pending_lock_results_[req_id] = std::move(result);
            hr = op->put_Completed(cb);
            cb->Release();
            if (FAILED(hr)) {
              auto it = pending_lock_results_.find(req_id);
              if (it != pending_lock_results_.end()) {
                flutter::EncodableMap payload;
                payload[flutter::EncodableValue("authenticated")] =
                    flutter::EncodableValue(false);
                payload[flutter::EncodableValue("errorCode")] =
                    flutter::EncodableValue("failed");
                it->second->Success(flutter::EncodableValue(payload));
                pending_lock_results_.erase(it);
              }
            }
          } else {
            flutter::EncodableMap payload;
            payload[flutter::EncodableValue("authenticated")] =
                flutter::EncodableValue(false);
            payload[flutter::EncodableValue("errorCode")] =
                flutter::EncodableValue("unsupported");
            result->Success(flutter::EncodableValue(payload));
          }
          if (op) op->Release();
          if (interop) interop->Release();
          if (prompt_msg) WindowsDeleteString(prompt_msg);
          if (class_id) WindowsDeleteString(class_id);
          return;
        }

        result->NotImplemented();
      });
}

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
  SetupMethodChannels();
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
  pending_lock_results_.clear();
  image_picker_channel_.reset();
  system_theme_channel_.reset();
  app_lock_channel_.reset();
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
      if (flutter_controller_ && flutter_controller_->engine()) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;

    case WM_DWMCOLORIZATIONCOLORCHANGED:
      if (system_theme_channel_) {
        uint32_t argb = 0;
        if (ReadWindowsAccentColor(&argb)) {
          auto value = std::make_unique<flutter::EncodableValue>(
              static_cast<int64_t>(argb));
          system_theme_channel_->InvokeMethod("onAccentColorChanged",
                                              std::move(value));
        }
      }
      break;

    case kWmAppLockAvailabilityResult: {
      uint64_t req_id = static_cast<uint64_t>(wparam);
      auto it = pending_lock_results_.find(req_id);
      if (it != pending_lock_results_.end()) {
        bool available =
            lparam == ABI::Windows::Security::Credentials::UI::
                          UserConsentVerifierAvailability_Available;
        it->second->Success(flutter::EncodableValue(available));
        pending_lock_results_.erase(it);
      }
      return 0;
    }

    case kWmAppLockAuthResult: {
      uint64_t req_id = static_cast<uint64_t>(wparam);
      auto it = pending_lock_results_.find(req_id);
      if (it != pending_lock_results_.end()) {
        flutter::EncodableMap payload;
        if (lparam == ABI::Windows::Security::Credentials::UI::
                          UserConsentVerificationResult_Verified) {
          payload[flutter::EncodableValue("authenticated")] =
              flutter::EncodableValue(true);
        } else {
          payload[flutter::EncodableValue("authenticated")] =
              flutter::EncodableValue(false);
          payload[flutter::EncodableValue("errorCode")] =
              flutter::EncodableValue(MapVerificationErrorCode(lparam));
        }
        it->second->Success(flutter::EncodableValue(payload));
        pending_lock_results_.erase(it);
      }
      return 0;
    }
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
