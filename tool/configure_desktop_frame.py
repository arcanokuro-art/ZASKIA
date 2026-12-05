"""Install the Linux window channel into Flutter's generated GTK runner.
No engine or runtime code is changed. Run after `flutter create`.
"""
from pathlib import Path
p = Path('linux/runner/my_application.cc')
s = p.read_text()
if 'zaskia/window' in s:
    raise SystemExit('window channel already installed')
marker = 'static void my_application_activate(GApplication* application) {'
assert marker in s, 'Unsupported Flutter runner: activate marker changed'
handler = r'''
static void zaskia_window_call(FlMethodChannel*, FlMethodCall* call, gpointer data) {
  GtkWindow* window = GTK_WINDOW(data);
  const gchar* method = fl_method_call_get_name(call);
  if (g_strcmp0(method, "initialize") == 0) {
    gtk_window_set_decorated(window, FALSE);
    g_autoptr(FlValue) value = fl_value_new_bool(TRUE);
    g_autoptr(FlMethodResponse) response = FL_METHOD_RESPONSE(fl_method_success_response_new(value));
    fl_method_call_respond(call, response, nullptr);
    return;
  } else if (g_strcmp0(method, "minimize") == 0) {
    // Dispatch outside Flutter's pointer callback; GTK/Wayland can then finish
    // the current input sequence before the compositor changes window state.
    g_idle_add_full(G_PRIORITY_DEFAULT_IDLE, [](gpointer value) -> gboolean {
      gtk_window_iconify(GTK_WINDOW(value));
      return G_SOURCE_REMOVE;
    }, g_object_ref(window), g_object_unref);
  } else if (g_strcmp0(method, "maximize") == 0) {
    GdkWindow* native = gtk_widget_get_window(GTK_WIDGET(window));
    if (native && (gdk_window_get_state(native) & GDK_WINDOW_STATE_MAXIMIZED))
      gtk_window_unmaximize(window);
    else gtk_window_maximize(window);
  } else if (g_strcmp0(method, "fullscreen") == 0) {
    GdkWindow* native = gtk_widget_get_window(GTK_WIDGET(window));
    if (native && (gdk_window_get_state(native) & GDK_WINDOW_STATE_FULLSCREEN))
      gtk_window_unfullscreen(window);
    else gtk_window_fullscreen(window);
  } else if (g_strcmp0(method, "drag") == 0) {
    GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(window));
    GdkDevice* pointer = gdk_seat_get_pointer(gdk_display_get_default_seat(display));
    gint x, y;
    gdk_device_get_position(pointer, nullptr, &x, &y);
    gtk_window_begin_move_drag(window, 1, x, y, GDK_CURRENT_TIME);
  } else if (g_strcmp0(method, "resize") == 0) {
    FlValue* edge = fl_method_call_get_args(call);
    if (edge && fl_value_get_type(edge) == FL_VALUE_TYPE_INT &&
        fl_value_get_int(edge) >= 0 && fl_value_get_int(edge) <= 7) {
      GdkWindow* native = gtk_widget_get_window(GTK_WIDGET(window));
      if (native && !(gdk_window_get_state(native) & GDK_WINDOW_STATE_MAXIMIZED)) {
        GdkDevice* pointer = gdk_seat_get_pointer(gdk_display_get_default_seat(
            gtk_widget_get_display(GTK_WIDGET(window))));
        gint x, y;
        gdk_device_get_position(pointer, nullptr, &x, &y);
        gtk_window_begin_resize_drag(window, static_cast<GdkWindowEdge>(fl_value_get_int(edge)),
            1, x, y, GDK_CURRENT_TIME);
      }
    }
  } else if (g_strcmp0(method, "close") == 0) {
    g_idle_add_full(G_PRIORITY_DEFAULT_IDLE, [](gpointer value) -> gboolean {
      gtk_window_close(GTK_WINDOW(value));
      return G_SOURCE_REMOVE;
    }, g_object_ref(window), g_object_unref);
  } else {
    g_autoptr(FlMethodResponse) response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
    fl_method_call_respond(call, response, nullptr);
    return;
  }
  g_autoptr(FlMethodResponse) response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  fl_method_call_respond(call, response, nullptr);
}

'''
s = s.replace(marker, handler + marker)
# Disable the generated GTK header before adding our own Flutter title surface.
s = s.replace('gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));', '// ZASKIA uses its Flutter title surface.')
anchor = 'fl_register_plugins(FL_PLUGIN_REGISTRY(view));'
assert anchor in s, 'Unsupported Flutter runner: plugin marker changed'
s = s.replace(anchor, anchor + r'''
  g_autoptr(FlStandardMethodCodec) window_codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) window_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)), "zaskia/window",
      FL_METHOD_CODEC(window_codec));
  fl_method_channel_set_method_call_handler(window_channel, zaskia_window_call,
      g_object_ref(window), g_object_unref);
''')
p.write_text(s)
