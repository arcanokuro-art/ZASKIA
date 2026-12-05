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
// The window manager owns the mouse grab during native moves/resizes. Deliver
// the missing release back to Flutter before a later click starts a new sequence.
struct ZaskiaPointerBridge {
  GdkEvent* press = nullptr;
  bool transferred = false;
  ~ZaskiaPointerBridge() { if (press) gdk_event_free(press); }
};

static void zaskia_release_pointer(GtkWidget* receiver, ZaskiaPointerBridge* bridge) {
  if (!bridge->transferred || !bridge->press) return;
  bridge->transferred = false;
  GdkEvent* release = gdk_event_copy(bridge->press);
  release->type = GDK_BUTTON_RELEASE;
  release->button.state &= ~GDK_BUTTON1_MASK;
  release->button.time = gtk_get_current_event_time();
  gboolean handled = FALSE;
  g_signal_emit_by_name(receiver, "button-release-event", &release->button, &handled);
  gdk_event_free(release);
}

static gboolean zaskia_pointer_event(GtkWidget* receiver, GdkEvent* event, gpointer data) {
  auto* bridge = static_cast<ZaskiaPointerBridge*>(data);
  if (event->type == GDK_ENTER_NOTIFY && bridge->transferred) {
    GdkModifierType buttons;
    GdkDevice* pointer = gdk_seat_get_pointer(gdk_display_get_default_seat(
        gtk_widget_get_display(receiver)));
    gdk_device_get_state(pointer, gtk_widget_get_window(receiver), nullptr, &buttons);
    if (!(buttons & GDK_BUTTON1_MASK)) zaskia_release_pointer(receiver, bridge);
  }
  if (event->type == GDK_BUTTON_PRESS && event->button.button == 1) {
    zaskia_release_pointer(receiver, bridge);
    if (bridge->press) gdk_event_free(bridge->press);
    bridge->press = gdk_event_copy(event);
  }
  return FALSE;
}

static void zaskia_bind_pointer(GtkWidget* widget, gpointer data) {
  if (GTK_IS_EVENT_BOX(widget)) {
    // The generic event runs before GTK dispatches the button-specific signal.
    g_signal_connect(widget, "event", G_CALLBACK(zaskia_pointer_event), data);
  }
  if (GTK_IS_CONTAINER(widget))
    gtk_container_foreach(GTK_CONTAINER(widget), zaskia_bind_pointer, data);
}

static void zaskia_window_call(FlMethodChannel*, FlMethodCall* call, gpointer data) {
  GtkWindow* window = GTK_WINDOW(data);
  auto* pointer_bridge = static_cast<ZaskiaPointerBridge*>(
      g_object_get_data(G_OBJECT(window), "zaskia-pointer-bridge"));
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
    if (pointer_bridge) pointer_bridge->transferred = true;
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
        if (pointer_bridge) pointer_bridge->transferred = true;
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
  auto* pointer_bridge = new ZaskiaPointerBridge();
  g_object_set_data_full(G_OBJECT(window), "zaskia-pointer-bridge", pointer_bridge,
      [](gpointer value) { delete static_cast<ZaskiaPointerBridge*>(value); });
  zaskia_bind_pointer(GTK_WIDGET(view), pointer_bridge);
  g_autoptr(FlStandardMethodCodec) window_codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) window_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)), "zaskia/window",
      FL_METHOD_CODEC(window_codec));
  fl_method_channel_set_method_call_handler(window_channel, zaskia_window_call,
      g_object_ref(window), g_object_unref);
''')
p.write_text(s)
