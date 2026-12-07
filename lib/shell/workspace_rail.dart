import 'package:flutter/material.dart';
import '../branding/brand.dart';
import '../localization/strings.dart';

/// Primary destinations stay independent from the conversation browser.
class WorkspaceRail extends StatelessWidget {
  const WorkspaceRail({super.key, required this.onOpen, this.agent = false});
  final ValueChanged<String> onOpen;
  final bool agent;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget destination(String label, IconData icon, {bool selected = false}) =>
      Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: IconButton(
        tooltip: S.t(label), onPressed: () => onOpen(label),
        style: IconButton.styleFrom(
          backgroundColor: selected ? colors.surfaceContainerHighest : Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        icon: Icon(icon, size: 21)));
    return Container(width: 60, decoration: BoxDecoration(
      color: colors.surfaceContainer,
      border: Border(right: BorderSide(color: Theme.of(context).dividerColor))),
      child: SafeArea(child: Column(children: [
        const SizedBox(height: 16), const BrandIcon(size: 32),
        const SizedBox(height: 20),
        Expanded(child: SingleChildScrollView(child: Column(children: [
        destination('Inicio', Icons.chat_bubble_outline, selected: !agent),
        destination('Modo Agente', Icons.smart_toy_outlined, selected: agent),
        destination('Mis IA', Icons.hub_outlined),
        destination('Estudio multimedia', Icons.perm_media_outlined),
        destination('Asistentes', Icons.person_outline),
        destination('Descargas', Icons.downloading_outlined),
        ]))),
        destination('Ajustes', Icons.tune_rounded),
        const SizedBox(height: 12),
      ])));
  }
}
