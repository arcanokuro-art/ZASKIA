import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'shell_strings.dart';
import 'desktop_menus.dart';
import 'workspace_commands.dart';

/// Uses the runner's window channel; unsupported platforms retain native chrome.
class DesktopFrame extends StatefulWidget {
  const DesktopFrame({super.key, required this.child});
  final Widget child;
  @override
  State<DesktopFrame> createState() => _DesktopFrameState();
}
class _DesktopFrameState extends State<DesktopFrame> {
  static const _channel = MethodChannel('zaskia/window');
  bool _enabled = false;
  @override
  void initState() {
    super.initState();
    if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) _initialize();
  }
  Future<void> _initialize() async {
    try {
      final supported = await _channel.invokeMethod<bool>('initialize') ?? false;
      if (mounted) setState(() => _enabled = supported);
    } on MissingPluginException { /* Native runner keeps its title bar. */ }
  }
  Future<void> _act(String action) async {
    try { await _channel.invokeMethod<void>(action); }
    on PlatformException catch (error) {
      if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(error.message ?? error.code)));
    }
  }
  @override
  Widget build(BuildContext context) {
    if (!_enabled) return widget.child;
    final colors = Theme.of(context).colorScheme;
    final frame = Column(children: [
      Material(color: colors.surfaceContainer, child: SizedBox(height: 38,
        child: Row(children: [
          IconButton(tooltip: ShellStrings.t('Mostrar u ocultar panel lateral'), iconSize: 18,
            onPressed: () => WorkspaceCommands.instance.run(WorkspaceCommand.sidebar),
            icon: const Icon(Icons.view_sidebar_outlined)),
          if (MediaQuery.sizeOf(context).width >= 600)
            DesktopMenus(onWindow: _act),
          Expanded(child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) => _act('drag'),
            onDoubleTap: () => _act('maximize'),
            child: const SizedBox.expand(),
          )),
          IconButton(tooltip: ShellStrings.t('Minimizar'), iconSize: 17,
            onPressed: () => _act('minimize'), icon: const Icon(Icons.remove)),
          IconButton(tooltip: ShellStrings.t('Maximizar o restaurar'), iconSize: 15,
            onPressed: () => _act('maximize'), icon: const Icon(Icons.crop_square)),
          IconButton(tooltip: ShellStrings.t('Cerrar'), iconSize: 18,
            onPressed: () => _act('close'), icon: const Icon(Icons.close)),
          const SizedBox(width: 4),
        ]))),
      Expanded(child: widget.child),
    ]);
    final bindings = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.keyN, control: true): () => WorkspaceCommands.instance.run(WorkspaceCommand.newChat),
      const SingleActivator(LogicalKeyboardKey.comma, control: true): () => WorkspaceCommands.instance.run(WorkspaceCommand.settings),
      const SingleActivator(LogicalKeyboardKey.keyF, control: true): () => WorkspaceCommands.instance.run(WorkspaceCommand.search),
      const SingleActivator(LogicalKeyboardKey.keyS, control: true, shift: true): () => WorkspaceCommands.instance.run(WorkspaceCommand.sidebar),
      const SingleActivator(LogicalKeyboardKey.f11): () => _act('fullscreen'),
      const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): () => WorkspaceCommands.instance.run(WorkspaceCommand.back),
    };
    final content = !Platform.isLinux ? frame : LayoutBuilder(builder: (context, size) => Listener(
      onPointerDown: (event) {
        final edge = _resizeEdge(event.localPosition, size.biggest);
        // Reserve a narrow resize band; never intercept the control buttons.
        if (edge != null && !(event.localPosition.dy < 38 && event.localPosition.dx >= size.maxWidth - 140)) _channel.invokeMethod<void>('resize', edge);
      },
      child: frame,
    ));
    // Pop-up menu entries are siblings of the frame inside Overlay; shortcuts
    // must enclose that Overlay to remain available while a menu has focus.
    return CallbackShortcuts(bindings: bindings, child: Overlay.wrap(child: content));
  }
}

// GTK's resize edge ordering. Only the outer five logical pixels initiate resize.
int? _resizeEdge(Offset point, Size size) {
  final left = point.dx < 5, right = point.dx >= size.width - 5;
  final top = point.dy < 5, bottom = point.dy >= size.height - 5;
  if (top) return left ? 0 : right ? 2 : 1;
  if (bottom) return left ? 5 : right ? 7 : 6;
  return left ? 3 : right ? 4 : null;
}
