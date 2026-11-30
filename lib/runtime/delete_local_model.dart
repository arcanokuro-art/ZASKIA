import 'dart:io';
import 'package:flutter/material.dart';
import '../localization/strings.dart';
import '../storage/download_manager.dart';
import 'model_runtime.dart';

/// Deletes only the explicitly confirmed file, never its directory or siblings.
Future<bool> deleteLocalModel(BuildContext context, ModelRuntime runtime, File file, {DownloadManager? downloads}) async {
  if (runtime.isBusy) throw StateError('Espera a que termine la respuesta.');
  final manager = downloads ?? DownloadManager.instance;
  final path = await file.resolveSymbolicLinks();
  final target = File(path);
  final bytes = await target.length();
  if (!context.mounted) return false;
  final accepted = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
    title: Text(S.t('¿Eliminar esta IA del equipo?')),
    content: SingleChildScrollView(child: SelectableText(
      '${file.uri.pathSegments.last}\n\n$path\n\n'
      '${S.t('Tamaño')}: ${(bytes / 1000000000).toStringAsFixed(2)} GB\n\n'
      '${S.t('Se borrará este archivo del disco. Para volver a usarlo tendrás que descargarlo o importarlo. Tus conversaciones se conservarán.')}')),
    actions: [
      TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(S.t('Cancelar'))),
      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(S.t('Eliminar del equipo'))),
    ],
  ));
  if (accepted != true) return false;
  if (runtime.isBusy) throw StateError('Espera a que termine la respuesta.');
  await manager.initialize();
  final matching = <ModelDownload>[];
  for (final task in manager.tasks) {
    if (task.destination.isEmpty) continue;
    String destination;
    try { destination = await File(task.destination).resolveSymbolicLinks(); }
    on FileSystemException { destination = File(task.destination).absolute.path; }
    if (destination != path) continue;
    if (!task.finished || task.running) throw StateError('Descarga activa');
    matching.add(task);
  }
  if (runtime.localPath.isNotEmpty) {
    String selected;
    try { selected = await File(runtime.localPath).resolveSymbolicLinks(); }
    on FileSystemException { selected = File(runtime.localPath).absolute.path; }
    if (selected == path) await runtime.unloadLocal();
  }
  await target.delete();
  for (final task in matching) {
    await manager.remove(task);
  }
  return true;
}
