#include <windows.h>
#include <dpapi.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

// Protect each private item independently inside the plugin's shared DPAPI
// preferences file. Decoding the index then yields only opaque blobs.
void InstallSshKeys(flutter::BinaryMessenger* messenger) {
  using Value = flutter::EncodableValue;
  using Reply = flutter::MethodResult<Value>;
  flutter::MethodChannel<Value> channel(messenger, "ucloud/private-key",
      &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler([](const auto& call, std::unique_ptr<Reply> reply) {
    const auto* input = std::get_if<std::vector<uint8_t>>(call.arguments());
    const bool seal = call.method_name() == "protect";
    if (!input || input->empty() || input->size() > 32768 ||
        (!seal && call.method_name() != "unprotect")) {
      reply->Error("invalid", "Invalid key");
      return;
    }
    DATA_BLOB src{static_cast<DWORD>(input->size()), const_cast<BYTE*>(input->data())};
    DATA_BLOB dest{};
    const auto ok = seal
        ? CryptProtectData(&src, L"UCloud SSH", nullptr, nullptr, nullptr,
                           CRYPTPROTECT_UI_FORBIDDEN, &dest)
        : CryptUnprotectData(&src, nullptr, nullptr, nullptr, nullptr,
                             CRYPTPROTECT_UI_FORBIDDEN, &dest);
    if (!ok) {
      reply->Error("storage", "SSH key unavailable");
      return;
    }
    reply->Success(Value(std::vector<uint8_t>(dest.pbData, dest.pbData + dest.cbData)));
    SecureZeroMemory(dest.pbData, dest.cbData);
    LocalFree(dest.pbData);
  });
}
