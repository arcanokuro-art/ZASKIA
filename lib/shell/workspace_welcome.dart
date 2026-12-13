import 'package:flutter/material.dart';
import '../localization/strings.dart';

/// One composition surface is used both before and after the first message.
class WorkspaceWelcome extends StatelessWidget {
  const WorkspaceWelcome({super.key, required this.composer});
  final Widget composer;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, size) =>
    SingleChildScrollView(child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: size.maxHeight),
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 28), child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: Text(
            S.t('¿En qué te ayudo?'), textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontSize: 28, fontWeight: FontWeight.w500))),
          const SizedBox(height: 18),
          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 688), child: composer),
          SizedBox(height: size.maxHeight > 420 ? 100 : 0),
        ],
      )),
    )),
  );
}
