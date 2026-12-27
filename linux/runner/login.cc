#include "login.h"

#include <webkit2/webkit2.h>
#include <cstring>

namespace {
struct Login {
  GtkWindow* parent;
  GtkWidget* window = nullptr;
  FlMethodCall* pending = nullptr;
  guint64 generation = 0;
};

struct Lookup {
  Login* login;
  guint64 generation;
};

void finish(Login* state, const gchar* value) {
  if (!state->pending) return;
  auto* request = state->pending;
  state->pending = nullptr;
  auto* window = state->window;
  state->window = nullptr;
  if (window) gtk_widget_destroy(window);
  g_autoptr(FlValue) result = value ? fl_value_new_string(value) : fl_value_new_null();
  fl_method_call_respond_success(request, result, nullptr);
  g_object_unref(request);
}

void checked(GObject* object, GAsyncResult* result, gpointer data) {
  auto* query = static_cast<Lookup*>(data);
  GList* cookies = webkit_cookie_manager_get_cookies_finish(
      WEBKIT_COOKIE_MANAGER(object), result, nullptr);
  if (query->login->generation == query->generation && query->login->pending) {
    for (auto* i = cookies; i; i = i->next) {
      auto* c = static_cast<SoupCookie*>(i->data);
      const char* domain = soup_cookie_get_domain(c);
      const char* value = soup_cookie_get_value(c);
      if (g_strcmp0(soup_cookie_get_name(c), "refreshToken") == 0 &&
          soup_cookie_get_secure(c) && soup_cookie_get_http_only(c) &&
          (g_strcmp0(domain, "cloud.sdu.dk") == 0 ||
           g_strcmp0(domain, ".cloud.sdu.dk") == 0) && value && *value) {
        finish(query->login, value);
        break;
      }
    }
  }
  g_list_free_full(cookies, [](gpointer c) { soup_cookie_free(static_cast<SoupCookie*>(c)); });
  delete query;
}

void changed(WebKitCookieManager* manager, gpointer data) {
  auto* state = static_cast<Login*>(data);
  if (!state->pending) return;
  webkit_cookie_manager_get_cookies(manager, "https://cloud.sdu.dk/auth/refresh",
      nullptr, checked, new Lookup{state, state->generation});
}

void closed(GtkWidget* widget, gpointer data) {
  auto* state = static_cast<Login*>(data);
  if (state->window == widget) {
    state->window = nullptr;
    finish(state, nullptr);
  }
}

gboolean policy(WebKitWebView*, WebKitPolicyDecision* decision,
                WebKitPolicyDecisionType type, gpointer) {
  if (type != WEBKIT_POLICY_DECISION_TYPE_NAVIGATION_ACTION &&
      type != WEBKIT_POLICY_DECISION_TYPE_NEW_WINDOW_ACTION) return FALSE;
  auto* action = webkit_navigation_policy_decision_get_navigation_action(
      WEBKIT_NAVIGATION_POLICY_DECISION(decision));
  auto* request = webkit_navigation_action_get_request(action);
  if (!g_str_has_prefix(webkit_uri_request_get_uri(request), "https://")) {
    webkit_policy_decision_ignore(decision);
    return TRUE;
  }
  return FALSE;
}

void loaded(WebKitWebView* web, WebKitLoadEvent event, gpointer) {
  auto* window = gtk_widget_get_toplevel(GTK_WIDGET(web));
  if (!GTK_IS_WINDOW(window) || event != WEBKIT_LOAD_COMMITTED) return;
  g_autoptr(GUri) uri = g_uri_parse(webkit_web_view_get_uri(web), G_URI_FLAGS_NONE, nullptr);
  if (uri && g_uri_get_host(uri))
    gtk_window_set_title(GTK_WINDOW(window), g_uri_get_host(uri));
}

void call(FlMethodChannel*, FlMethodCall* method, gpointer data) {
  auto* state = static_cast<Login*>(data);
  const char* name = fl_method_call_get_name(method);
  const bool job = strcmp(name, "jobWeb") == 0;
  if (job || strcmp(name, "start") == 0) {
    const char* url = "https://cloud.sdu.dk/";
    if (job) {
      auto* arg = fl_method_call_get_args(method);
      if (!arg || fl_value_get_type(arg) != FL_VALUE_TYPE_STRING ||
          !g_str_has_prefix(fl_value_get_string(arg), "https://")) {
        fl_method_call_respond_error(method, "invalid", "Invalid interface", nullptr, nullptr);
        return;
      }
      url = fl_value_get_string(arg);
    } else if (state->pending) {
      fl_method_call_respond_error(method, "busy", "Sign-in in progress", nullptr, nullptr);
      return;
    }
    auto* window = gtk_window_new(GTK_WINDOW_TOPLEVEL);

    gtk_window_set_transient_for(GTK_WINDOW(window), state->parent);
    gtk_window_set_destroy_with_parent(GTK_WINDOW(window), TRUE);
    gtk_window_set_default_size(GTK_WINDOW(window), 850, 740);
    gtk_window_set_title(GTK_WINDOW(window), "cloud.sdu.dk");
    auto* web = WEBKIT_WEB_VIEW(g_object_new(WEBKIT_TYPE_WEB_VIEW, "is-ephemeral", TRUE, nullptr));
    if (!job) {
      state->pending = FL_METHOD_CALL(g_object_ref(method));
      state->generation++;
      state->window = window;
      auto* manager = webkit_website_data_manager_get_cookie_manager(
          webkit_web_view_get_website_data_manager(web));
      g_signal_connect(manager, "changed", G_CALLBACK(changed), state);
      g_signal_connect(window, "destroy", G_CALLBACK(closed), state);
    }
    g_signal_connect(web, "decide-policy", G_CALLBACK(policy), state);
    g_signal_connect(web, "load-changed", G_CALLBACK(loaded), state);
    gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(web));
    gtk_widget_show_all(window);
    webkit_web_view_load_uri(web, url);
    if (job) fl_method_call_respond_success(method, nullptr, nullptr);
    return;
  }
  if (strcmp(name, "cancel") == 0) finish(state, nullptr);
  else if (strcmp(name, "raise") == 0) {
    if (state->window) gtk_window_present(GTK_WINDOW(state->window));
  } else {
    fl_method_call_respond_not_implemented(method, nullptr);
    return;
  }
  fl_method_call_respond_success(method, nullptr, nullptr);
}
}  // namespace

void install_login(FlView* view, GtkWindow* parent) {
  static Login state{parent};
  state.parent = parent;
  auto* messenger = fl_engine_get_binary_messenger(fl_view_get_engine(view));
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(
      messenger, "ucloud/login", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, call, &state, nullptr);
}
