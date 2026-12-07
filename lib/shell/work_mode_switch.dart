import 'package:flutter/material.dart';
import 'shell_strings.dart';

class WorkModeSwitch extends StatelessWidget {
  const WorkModeSwitch({super.key, required this.agent, required this.onChanged});
  final bool agent;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(width: 220, child: Container(
      key: const ValueKey('work-mode-switch'),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(24)),
      child: Row(children: [
        for (final value in [false, true])
          Expanded(child: Tooltip(message: ShellStrings.t(value ? 'Modo Agente' : 'Modo Chat'),
            child: Semantics(selected: agent == value, child: TextButton(
              onPressed: onChanged == null ? null : () => onChanged!(value),
              style: TextButton.styleFrom(
                foregroundColor: colors.onSurface,
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                backgroundColor: agent == value ? colors.surface : Colors.transparent,
                shape: const StadiumBorder()),
              child: Text(value ? ShellStrings.t('Agente') : 'Chat', maxLines: 1,
                overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
            )))),
      ]),
    ));
  }
}
