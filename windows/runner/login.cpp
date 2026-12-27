#include "login.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <shlobj.h>
#include <wrl.h>
#pragma warning(push, 0)
#include <WebView2.h>
#pragma warning(pop)
#include <memory>
#include <string>
#include "utils.h"

namespace {
using Microsoft::WRL::Callback;
using Microsoft::WRL::ComPtr;
using Value = flutter::EncodableValue;
using Reply = flutter::MethodResult<Value>;
constexpr wchar_t kWindow[] = L"UCloudInstitutionalLogin";
HWND panel = nullptr;
std::unique_ptr<Reply> pending;
ComPtr<ICoreWebView2Controller> controller;
ComPtr<ICoreWebView2CookieManager> cookies;
unsigned long long generation = 0;
bool checking = false;
std::wstring job_url;

void Finish(const std::string& value = {}, bool failed = false) {
  if (!pending && !panel && !controller) return;
  job_url.clear();
  auto reply = std::move(pending);
  ++generation;
  checking = false;
  cookies.Reset();
  if (controller) controller->Close();
  controller.Reset();
  HWND window = panel;
  panel = nullptr;
  if (window) DestroyWindow(window);
  if (!reply) return;
  if (failed) reply->Error("runtime", "WebView2 is unavailable");
  else if (value.empty()) reply->Success();
  else reply->Success(Value(value));
}

void Check() {
  if (!cookies || checking || !pending) return;
  checking = true;
  const auto id = generation;
  HRESULT hr = cookies->GetCookies(L"https://cloud.sdu.dk/auth/refresh",
    Callback<ICoreWebView2GetCookiesCompletedHandler>(
      [id](HRESULT result, ICoreWebView2CookieList* list) -> HRESULT {
        if (id != generation) return S_OK;
        checking = false;
        UINT count = 0;
        if (FAILED(result) || !list || FAILED(list->get_Count(&count))) return S_OK;
        for (UINT i = 0; i < count; ++i) {
          ComPtr<ICoreWebView2Cookie> item;
          if (FAILED(list->GetValueAtIndex(i, &item)) || !item) continue;
          BOOL secure = FALSE, http_only = FALSE;
          LPWSTR name = nullptr, domain = nullptr, value = nullptr;
          item->get_IsSecure(&secure);
          item->get_IsHttpOnly(&http_only);
          item->get_Name(&name);
          item->get_Domain(&domain);
          if (secure && http_only && name && domain && !wcscmp(name, L"refreshToken") &&
              (!wcscmp(domain, L"cloud.sdu.dk") || !wcscmp(domain, L".cloud.sdu.dk"))) {
            item->get_Value(&value);
          }
          std::string token = value ? Utf8FromUtf16(value) : "";
          CoTaskMemFree(name);
          CoTaskMemFree(value);
          CoTaskMemFree(domain);
          if (!token.empty()) { Finish(token); break; }
        }
        return S_OK;
      }).Get());
  if (FAILED(hr)) Finish({}, true);
}

void Resize() {
  RECT bounds{};
  if (controller && GetClientRect(panel, &bounds)) controller->put_Bounds(bounds);
}

LRESULT CALLBACK WindowProc(HWND hwnd, UINT msg, WPARAM w, LPARAM l) {
  if (hwnd == panel) {
    if (msg == WM_CLOSE) { Finish(); return 0; }
    if (msg == WM_SIZE) Resize();
    if (msg == WM_TIMER) { Check(); return 0; }
    if (msg == WM_DESTROY) { panel = nullptr; Finish(); }
  }
  return DefWindowProc(hwnd, msg, w, l);
}

HRESULT Ready(HRESULT result, ICoreWebView2Controller* control) {
  ComPtr<ICoreWebView2> web;
  ComPtr<ICoreWebView2_2> newer;
  if (FAILED(result) || !control || FAILED(control->get_CoreWebView2(&web)) ||
      (job_url.empty() && (FAILED(web.As(&newer)) || FAILED(newer->get_CookieManager(&cookies))))) {
    Finish({}, true);
    return S_OK;
  }
  controller = control;
  Resize();
  ComPtr<ICoreWebView2Settings> settings;
  ComPtr<ICoreWebView2Settings4> privacy;
  if (FAILED(web->get_Settings(&settings)) || FAILED(settings.As(&privacy)) ||
      FAILED(privacy->put_IsPasswordAutosaveEnabled(FALSE)) ||
      FAILED(privacy->put_IsGeneralAutofillEnabled(FALSE))) {
    Finish({}, true);
    return S_OK;
  }
  settings->put_AreDevToolsEnabled(FALSE);
  EventRegistrationToken event{};
  HRESULT hr = web->add_NavigationStarting(
    Callback<ICoreWebView2NavigationStartingEventHandler>(
      [](ICoreWebView2*, ICoreWebView2NavigationStartingEventArgs* args) -> HRESULT {
        LPWSTR uri = nullptr;
        args->get_Uri(&uri);
        if (!uri || wcsncmp(uri, L"https://", 8) != 0) args->put_Cancel(TRUE);
        else {
          std::wstring origin(uri);
          origin.resize(origin.find_first_of(L"/?#", 8) == std::wstring::npos
              ? origin.size() : origin.find_first_of(L"/?#", 8));
          SetWindowText(panel, origin.c_str());
        }
        CoTaskMemFree(uri);
        return S_OK;
      }).Get(), &event);
  if (SUCCEEDED(hr)) hr = web->add_NewWindowRequested(
    Callback<ICoreWebView2NewWindowRequestedEventHandler>(
      [](ICoreWebView2* sender, ICoreWebView2NewWindowRequestedEventArgs* args) -> HRESULT {
        args->put_Handled(TRUE);
        LPWSTR uri = nullptr;
        args->get_Uri(&uri);
        if (uri && !wcsncmp(uri, L"https://", 8)) sender->Navigate(uri);
        CoTaskMemFree(uri);
        return S_OK;
      }).Get(), &event);
  if (FAILED(hr) || (job_url.empty() && !SetTimer(panel, 1, 500, nullptr)) ||
      FAILED(web->Navigate(job_url.empty() ? L"https://cloud.sdu.dk/" : job_url.c_str()))) {
    Finish({}, true);
  } else if (!job_url.empty() && pending) {
    auto reply = std::move(pending);
    reply->Success();
  }
  return S_OK;
}

void Start(HWND owner) {
  WNDCLASS wc{};
  wc.lpfnWndProc = WindowProc;
  wc.hInstance = GetModuleHandle(nullptr);
  wc.lpszClassName = kWindow;
  wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
  RegisterClass(&wc);
  panel = CreateWindow(kWindow, job_url.empty() ? L"cloud.sdu.dk" : L"UCloud web interface", WS_OVERLAPPEDWINDOW | WS_VISIBLE,
      CW_USEDEFAULT, CW_USEDEFAULT, 950, 800, owner, nullptr, wc.hInstance, nullptr);
  LPWSTR local = nullptr;
  if (!panel || FAILED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &local))) {
    Finish({}, true);
    return;
  }
  const auto id = ++generation;
  const std::wstring folder = std::wstring(local) + LR"(\DFM-UCloud-WebView2)" + (job_url.empty() ? L"" : L"-Jobs");
  CoTaskMemFree(local);
  HRESULT hr = CreateCoreWebView2EnvironmentWithOptions(nullptr, folder.c_str(), nullptr,
    Callback<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler>(
      [id](HRESULT result, ICoreWebView2Environment* environment) -> HRESULT {
        if (id != generation) return S_OK;
        ComPtr<ICoreWebView2Environment10> env;
        ComPtr<ICoreWebView2ControllerOptions> options;
        if (FAILED(result) || !environment || FAILED(environment->QueryInterface(IID_PPV_ARGS(&env))) ||
            FAILED(env->CreateCoreWebView2ControllerOptions(&options)) ||
            FAILED(options->put_IsInPrivateModeEnabled(TRUE)) ||
            FAILED(env->CreateCoreWebView2ControllerWithOptions(panel, options.Get(),
              Callback<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler>(
                [id](HRESULT status, ICoreWebView2Controller* control) -> HRESULT {
                  if (id == generation) return Ready(status, control);
                  if (control) control->Close();
                  return S_OK;
                }).Get()))) Finish({}, true);
        return S_OK;
      }).Get());
  if (FAILED(hr)) Finish({}, true);
}
}  // namespace

void CancelLogin() { Finish(); }

void InstallLogin(flutter::BinaryMessenger* messenger, HWND owner) {
  flutter::MethodChannel<Value> channel(messenger, "ucloud/login",
      &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler([owner](const auto& call, std::unique_ptr<Reply> reply) {
    if (call.method_name() == "start" || call.method_name() == "jobWeb") {
      if (pending || panel) { reply->Error("busy", "Close the browser first"); return; }
      if (call.method_name() == "jobWeb") {
        const auto* url = std::get_if<std::string>(call.arguments());
        if (!url || url->compare(0, 8, "https://") != 0 ||
            url->find_first_of("\r\n") != std::string::npos) {
          reply->Error("invalid", "Invalid interface");
          return;
        }
        // Dart Uri.toString supplies an ASCII, percent-encoded URL.
        job_url.assign(url->begin(), url->end());
      }
      pending = std::move(reply);
      Start(owner);
    } else if (call.method_name() == "cancel") {
      if (job_url.empty()) Finish();
      reply->Success();
    } else if (call.method_name() == "raise") {
      if (panel) { ShowWindow(panel, SW_RESTORE); SetForegroundWindow(panel); }
      reply->Success();
    } else reply->NotImplemented();
  });
}
