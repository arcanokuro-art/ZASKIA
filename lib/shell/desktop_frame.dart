import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../localization/strings.dart';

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
    if (Platform.isLinux || Platform.isWindows) _initialize();
  }
  Future<void> _initialize() async {
    try {
      final supported = await _channel.invokeMethod<bool>('initialize') ?? false;
      if (mounted) setState(() => _enabled = supported);
    } on MissingPluginException { /* Native runner keeps its title bar. */ }
  }
  Future<void> _act(String action) async {
    await _channel.invokeMethod<void>(action);
  }
  @override
  Widget build(BuildContext context) {
    if (!_enabled) return widget.child;
    final colors = Theme.of(context).colorScheme;
    final frame = Column(children: [
      Material(color: colors.surfaceContainer, child: SizedBox(height: 38,
        child: Row(children: [
          Expanded(child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) => _act('drag'),
            onDoubleTap: () => _act('maximize'),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Align(alignment: Alignment.centerLeft,
                child: Text('ZASKIA', style: TextStyle(fontSize: 12,
                  letterSpacing: 1.2, color: colors.onSurfaceVariant)))),
          )),
          IconButton(tooltip: S.t('Minimizar'), iconSize: 17,
            onPressed: () => _act('minimize'), icon: const Icon(Icons.remove)),
          IconButton(tooltip: S.t('Maximizar o restaurar'), iconSize: 15,
            onPressed: () => _act('maximize'), icon: const Icon(Icons.crop_square)),
          IconButton(tooltip: S.t('Cerrar'), iconSize: 18,
            onPressed: () => _act('close'), icon: const Icon(Icons.close)),
          const SizedBox(width: 4),
        ]))),
      Expanded(child: widget.child),
    ]);
    if (!Platform.isLinux) return frame;
    return LayoutBuilder(builder: (context, size) => Listener(
      onPointerDown: (event) {
        final edge = _resizeEdge(event.localPosition, size.biggest);
        if (edge != null) _channel.invokeMethod<void>('resize', edge);
      },
      child: frame,
    ));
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
