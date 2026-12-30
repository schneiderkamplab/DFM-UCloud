#include <flutter_linux/flutter_linux.h>
#include <libsecret/secret.h>

namespace {
// Separate Secret Service items. The general preferences plugin stores its
// entire map in a single secret and would unlock unrelated keys on a read.
const SecretSchema* schema() {
  static const SecretSchema* value = secret_schema_new(
      "dk.sdu.ucloud.SSH", SECRET_SCHEMA_NONE, "slot",
      SECRET_SCHEMA_ATTRIBUTE_STRING, nullptr);
  return value;
}

void finish(GObject*, GAsyncResult* result, gpointer data) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(data);
  g_autoptr(GError) error = nullptr;
  g_autoptr(FlValue) value = nullptr;
  const char* method = fl_method_call_get_name(call);
  bool ok = true;
  if (g_str_equal(method, "read")) {
    gchar* pem = secret_password_lookup_finish(result, &error);
    if (pem) {
      value = fl_value_new_string(pem);
      secret_password_free(pem);
    }
  } else if (g_str_equal(method, "write")) {
    ok = secret_password_store_finish(result, &error);
  } else {
    // False without an error means no matching item remained.
    secret_password_clear_finish(result, &error);
  }
  if (error || !ok) {
    fl_method_call_respond_error(call, "storage", "SSH key unavailable",
                                 nullptr, nullptr);
  } else {
    fl_method_call_respond_success(call, value, nullptr);
  }
}

void handle(FlMethodChannel*, FlMethodCall* call, gpointer) {
  auto* args = fl_method_call_get_args(call);
  auto* key = fl_value_lookup_string(args, "key");
  auto* pem = fl_value_lookup_string(args, "value");
  const auto* method = fl_method_call_get_name(call);
  if (!key || fl_value_get_type(key) != FL_VALUE_TYPE_STRING) {
    fl_method_call_respond_error(call, "invalid", "Missing key", nullptr, nullptr);
    return;
  }
  const auto* slot = fl_value_get_string(key);
  if (g_str_equal(method, "read")) {
    secret_password_lookup(schema(), nullptr, finish, g_object_ref(call),
                           "slot", slot, nullptr);
  } else if (g_str_equal(method, "write") && pem &&
             fl_value_get_type(pem) == FL_VALUE_TYPE_STRING) {
    secret_password_store(schema(), SECRET_COLLECTION_DEFAULT, "UCloud SSH key",
                          fl_value_get_string(pem), nullptr, finish,
                          g_object_ref(call), "slot", slot, nullptr);
  } else if (g_str_equal(method, "delete")) {
    secret_password_clear(schema(), nullptr, finish, g_object_ref(call),
                          "slot", slot, nullptr);
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
  }
}
}  // namespace

void install_ssh_keys(FlView* view) {
  auto* messenger = fl_engine_get_binary_messenger(fl_view_get_engine(view));
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(
      messenger, "ucloud/private-key", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, handle, nullptr, nullptr);
}
