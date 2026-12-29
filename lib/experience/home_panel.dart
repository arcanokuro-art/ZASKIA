import '../branding/brand.dart';
import 'package:flutter/material.dart';
import '../localization/strings.dart';

/// A quiet, responsive entry surface; advanced creation stays in its own section.
class HomePanel extends StatelessWidget {
  const HomePanel({super.key, required this.ready, required this.modelName,
    required this.onChooseAi, required this.onConverse, required this.onMedia});
  final bool ready;
  final String modelName;
  final VoidCallback onChooseAi, onConverse;
  final ValueChanged<String> onMedia;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(builder: (context, size) => SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(28, size.maxHeight > 400 ? 100 : 28, 28, 24),
      child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 600),
        child: Column(children: [
          const BrandIcon(size: 48), const SizedBox(height: 20),
          Text(S.t('¿En qué te ayudo?'), textAlign: TextAlign.center,
            style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.6)),
          const SizedBox(height: 14),
          Text(ready ? modelName : S.t('Prepara tu primera conversación'),
            textAlign: TextAlign.center, style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 20),
          if (!ready) FilledButton.icon(onPressed: onConverse,
            icon: const Icon(Icons.add, size: 18), label: Text(S.t('Elegir una IA'))),
          if (ready) TextButton(onPressed: onChooseAi, child: Text(S.t('Cambiar IA'))),
          const SizedBox(height: 28),
          Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: [
            for (final item in const <(String, String, IconData)>[
              ('image', 'Imágenes', Icons.image_outlined), ('voice', 'Voz', Icons.mic_none),
              ('music', 'Música', Icons.music_note_outlined), ('video', 'Video', Icons.movie_outlined)])
              Tooltip(message: S.t('Preparación adicional'), child: OutlinedButton.icon(
                onPressed: () => onMedia(item.$1), icon: Icon(item.$3, size: 17),
                label: Text(S.t(item.$2)), style: OutlinedButton.styleFrom(
                  foregroundColor: theme.colorScheme.onSurface,
                  side: BorderSide(color: theme.dividerColor)))),
          ]),
        ]))),
    ));
  }
}
