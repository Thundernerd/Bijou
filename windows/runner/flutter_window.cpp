#include "flutter_window.h"

#include <algorithm>
#include <optional>
#include <set>
#include <string>
#include <vector>

#include <dwmapi.h>
#include <flutter/standard_method_codec.h>
#include <shobjidl.h>

#include "flutter/generated_plugin_registrant.h"
#include "mpv/display_mode_manager.h"
#include "mpv/mpv_plugin.h"
#include "utils.h"

namespace {

// The window is shown when the app draws its first frame. Should it never draw one, this timer
// shows the window anyway (see OnCreate).
constexpr UINT_PTR kShowAnywayTimerId = 0x5651;
constexpr UINT kShowAnywayAfterMs = 15000;

int CALLBACK CollectFontFamily(const LOGFONTW* lf, const TEXTMETRICW*, DWORD, LPARAM param) {
  if (lf->lfFaceName[0] != L'@') reinterpret_cast<std::set<std::wstring>*>(param)->insert(lf->lfFaceName);
  return 1;
}

std::string Utf8(const std::wstring& w) {
  if (w.empty()) return {};
  const int n = WideCharToMultiByte(CP_UTF8, 0, w.c_str(), static_cast<int>(w.size()), nullptr, 0, nullptr, nullptr);
  std::string out(static_cast<size_t>(n), '\0');
  WideCharToMultiByte(CP_UTF8, 0, w.c_str(), static_cast<int>(w.size()), out.data(), n, nullptr, nullptr);
  return out;
}

flutter::EncodableList InstalledFontFamilies() {
  std::set<std::wstring> names;
  LOGFONTW lf = {};
  lf.lfCharSet = DEFAULT_CHARSET;
  HDC dc = GetDC(nullptr);
  EnumFontFamiliesExW(dc, &lf, CollectFontFamily, reinterpret_cast<LPARAM>(&names), 0);
  ReleaseDC(nullptr, dc);
  std::vector<std::string> sorted;
  for (const auto& n : names) sorted.push_back(Utf8(n));
  std::sort(sorted.begin(), sorted.end(), [](const std::string& a, const std::string& b) {
    return _stricmp(a.c_str(), b.c_str()) < 0;
  });
  flutter::EncodableList list;
  for (const auto& n : sorted) list.push_back(flutter::EncodableValue(n));
  return list;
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
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());

  MpvPlayerPluginRegisterWithRegistrar(flutter_controller_->engine()->GetRegistrarForPlugin("MpvPlayerPlugin"));
  MpvAudioListenerPluginRegisterWithRegistrar(
      flutter_controller_->engine()->GetRegistrarForPlugin("MpvAudioListenerPlugin"));

  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  process_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "vyse/process",
      &flutter::StandardMethodCodec::GetInstance());
  process_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (call.method_name() == "startHidden") {
          const auto* line = std::get_if<std::string>(call.arguments());
          if (!line || line->empty()) return result->Error("bad-args", "startHidden takes a command line");
          int n = MultiByteToWideChar(CP_UTF8, 0, line->data(), static_cast<int>(line->size()), nullptr, 0);
          std::vector<wchar_t> cmd(static_cast<size_t>(n) + 1, L'\0');
          MultiByteToWideChar(CP_UTF8, 0, line->data(), static_cast<int>(line->size()), cmd.data(), n);
          STARTUPINFOW si = {};
          si.cb = sizeof(si);
          si.dwFlags = STARTF_USESHOWWINDOW;
          si.wShowWindow = SW_HIDE;
          PROCESS_INFORMATION pi = {};
          // a console of its own that is never shown (its tools share it), its own process group,
          // and out of any job VyseTV was started in, so closing VyseTV doesn't end it
          DWORD flags = CREATE_NO_WINDOW | CREATE_NEW_PROCESS_GROUP | CREATE_UNICODE_ENVIRONMENT;
          BOOL ok = CreateProcessW(nullptr, cmd.data(), nullptr, nullptr, FALSE, flags | CREATE_BREAKAWAY_FROM_JOB, nullptr, nullptr, &si, &pi);
          if (!ok && GetLastError() == ERROR_ACCESS_DENIED) {
            ok = CreateProcessW(nullptr, cmd.data(), nullptr, nullptr, FALSE, flags, nullptr, nullptr, &si, &pi);
          }
          if (!ok) return result->Success(flutter::EncodableValue(false));
          CloseHandle(pi.hThread);
          CloseHandle(pi.hProcess);
          return result->Success(flutter::EncodableValue(true));
        }
        if (call.method_name() != "adopt") return result->NotImplemented();
        const auto* pid = std::get_if<int32_t>(call.arguments());
        if (!pid) return result->Error("bad-args", "adopt takes a process id");
        if (!kill_job_) {
          kill_job_ = CreateJobObjectW(nullptr, nullptr);
          if (kill_job_) {
            JOBOBJECT_EXTENDED_LIMIT_INFORMATION info = {};
            info.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
            SetInformationJobObject(kill_job_, JobObjectExtendedLimitInformation, &info, sizeof(info));
          }
        }
        bool ok = false;
        if (kill_job_) {
          HANDLE proc = OpenProcess(PROCESS_SET_QUOTA | PROCESS_TERMINATE, FALSE, static_cast<DWORD>(*pid));
          if (proc) {
            ok = AssignProcessToJobObject(kill_job_, proc) != FALSE;
            CloseHandle(proc);
          }
        }
        result->Success(flutter::EncodableValue(ok));
      });

  fonts_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "vyse/fonts",
      &flutter::StandardMethodCodec::GetInstance());
  fonts_channel_->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (call.method_name() != "families") return result->NotImplemented();
        result->Success(flutter::EncodableValue(InstalledFontFamilies()));
      });

  folders_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "vyse/folders",
      &flutter::StandardMethodCodec::GetInstance());
  folders_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        // Owned by this window so it opens in front of the app, even full screen.
        const bool pickFile = call.method_name() == "pickFile";
        if (!pickFile && call.method_name() != "pick") return result->NotImplemented();
        std::wstring title, start;
        if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
          auto text = [args](const char* key) -> std::wstring {
            auto it = args->find(flutter::EncodableValue(key));
            if (it == args->end()) return L"";
            const auto* s = std::get_if<std::string>(&it->second);
            if (!s || s->empty()) return L"";
            int n = MultiByteToWideChar(CP_UTF8, 0, s->data(), static_cast<int>(s->size()), nullptr, 0);
            std::wstring w(n, L'\0');
            MultiByteToWideChar(CP_UTF8, 0, s->data(), static_cast<int>(s->size()), w.data(), n);
            return w;
          };
          title = text("title");
          start = text("start");
        }
        IFileOpenDialog* dialog = nullptr;
        if (FAILED(CoCreateInstance(CLSID_FileOpenDialog, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dialog)))) {
          return result->Error("unavailable", "The folder picker could not be opened");
        }
        DWORD options = 0;
        dialog->GetOptions(&options);
        if (pickFile) {
          dialog->SetOptions(options | FOS_FORCEFILESYSTEM | FOS_FILEMUSTEXIST | FOS_PATHMUSTEXIST);
          const COMDLG_FILTERSPEC types[] = {
              {L"Subtitles (*.srt, *.vtt, *.ass, *.ssa, *.sub)", L"*.srt;*.vtt;*.ass;*.ssa;*.sub"},
              {L"All files", L"*.*"},
          };
          dialog->SetFileTypes(2, types);
          dialog->SetFileTypeIndex(1);
        } else {
          dialog->SetOptions(options | FOS_PICKFOLDERS | FOS_FORCEFILESYSTEM | FOS_PATHMUSTEXIST);
        }
        if (!title.empty()) dialog->SetTitle(title.c_str());
        if (!start.empty()) {
          IShellItem* folder = nullptr;
          if (SUCCEEDED(SHCreateItemFromParsingName(start.c_str(), nullptr, IID_PPV_ARGS(&folder)))) {
            dialog->SetFolder(folder);
            folder->Release();
          }
        }
        std::optional<std::string> picked;
        if (SUCCEEDED(dialog->Show(GetHandle()))) {
          IShellItem* item = nullptr;
          if (SUCCEEDED(dialog->GetResult(&item))) {
            PWSTR path = nullptr;
            if (SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH, &path)) && path) {
              picked = Utf8FromUtf16(path);
              CoTaskMemFree(path);
            }
            item->Release();
          }
        }
        dialog->Release();
        if (picked) return result->Success(flutter::EncodableValue(*picked));
        result->Success();
      });

  gamepads_ = std::make_unique<Gamepads>(flutter_controller_->engine()->messenger(), GetHandle());

  SetBackground(RGB(0, 0, 0));
  window_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "vyse/window",
      &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (call.method_name() != "background") return result->NotImplemented();
        const auto* args = call.arguments();
        int64_t argb = 0;
        if (const auto* v = args ? std::get_if<int32_t>(args) : nullptr) {
          argb = static_cast<uint32_t>(*v);
        } else if (const auto* w = args ? std::get_if<int64_t>(args) : nullptr) {
          argb = *w;
        } else {
          return result->Error("bad-args", "an ARGB colour");
        }
        SetBackground(RGB((argb >> 16) & 0xFF, (argb >> 8) & 0xFF, argb & 0xFF));
        result->Success();
      });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  // A start that never draws must not leave a windowless process behind: show the window anyway
  // after a while.
  ::SetTimer(GetHandle(), kShowAnywayTimerId, kShowAnywayAfterMs, nullptr);

  return true;
}

void FlutterWindow::OnDestroy() {
  gamepads_ = nullptr;
  fonts_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::SetBackground(COLORREF color) {
  HBRUSH top = CreateSolidBrush(color);
  HBRUSH view = CreateSolidBrush(color);
  if (!top || !view) {
    if (top) DeleteObject(top);
    if (view) DeleteObject(view);
    return;
  }
  if (HWND hwnd = GetHandle()) {
    SetClassLongPtrW(hwnd, GCLP_HBRBACKGROUND, reinterpret_cast<LONG_PTR>(top));
    InvalidateRect(hwnd, nullptr, TRUE);
  }
  if (flutter_controller_ && flutter_controller_->view()) {
    if (HWND v = flutter_controller_->view()->GetNativeWindow()) {
      SetClassLongPtrW(v, GCLP_HBRBACKGROUND, reinterpret_cast<LONG_PTR>(view));
    }
  }
  // (the classes now hold the new brushes: the old ones are this window's to delete)
  if (top_brush_) DeleteObject(top_brush_);
  if (view_brush_) DeleteObject(view_brush_);
  top_brush_ = top;
  view_brush_ = view;

  // Windows' own frame, drawn around the window while it's resized, follows the app: dark for a
  // dark app even when Windows is set to light
  const int luma = (GetRValue(color) * 299 + GetGValue(color) * 587 + GetBValue(color) * 114) / 1000;
  dark_frame_ = luma < 128 ? 1 : 0;
  ApplyDarkFrame();
}

void FlutterWindow::ApplyDarkFrame() {
  HWND hwnd = GetHandle();
  if (!hwnd || dark_frame_ < 0) return;
  BOOL dark = dark_frame_ == 1;
  DwmSetWindowAttribute(hwnd, 20 /* DWMWA_USE_IMMERSIVE_DARK_MODE */, &dark, sizeof(dark));
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // the game controllers' timer: theirs alone, before anything else sees it
  if (message == WM_TIMER && wparam == Gamepads::kTimerId) {
    if (gamepads_) gamepads_->Poll();
    return 0;
  }
  if (message == WM_TIMER && wparam == kShowAnywayTimerId) {
    ::KillTimer(hwnd, kShowAnywayTimerId);
    if (!::IsWindowVisible(hwnd)) Show();
    return 0;
  }

  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_DISPLAYCHANGE:
      // One bounded, serialized retry for a display that may have reconnected.
      mpv::DisplayModeManager::RecoverIfNeeded();
      break;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case WM_DWMCOLORIZATIONCOLORCHANGED: {
      const LRESULT done = Win32Window::MessageHandler(hwnd, message, wparam, lparam);
      ApplyDarkFrame();
      return done;
    }
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
