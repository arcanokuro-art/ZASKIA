import 'dart:io';
import '../core/rust_core.dart';
import 'package:flutter/material.dart';
import '../localization/strings.dart';
import '../storage/download_manager.dart';
import 'model_runtime.dart';

/// Deletes only the explicitly confirmed file, never its directory or siblings.
Future<bool> deleteLocalModel(BuildContext context, ModelRuntime runtime, File file, {DownloadManager? downloads}) async {
  if (runtime.isBusy) throw StateError('Espera a que termine la respuesta.');
  final manager = downloads ?? DownloadManager.instance;
  final inspected=await RustCore.call({'op':'modelStorage.inspect','path':file.absolute.path}) as Map;
  final path=inspected['path'] as String;
  final bytes=(inspected['bytes'] as num).toInt();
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
  final snapshot=manager.tasks.toList();
  late Map plan;
  try {
    plan=await RustCore.call({'op':'modelStorage.deletePlan','path':path,
      'rows':snapshot.map((task)=>task.state).toList(),'selected':runtime.localPath}) as Map;
  } on CoreException catch(error) {
    if(error.code=='model_download_active')throw StateError('Descarga activa');
    rethrow;
  }
  final matching=(plan['matching'] as List).cast<int>().map((index)=>snapshot[index]).toList();
  if(plan['unload']==true)await runtime.unloadLocal();
  await RustCore.call({'op':'modelStorage.delete','path':path,'receipt':inspected['receipt']});
  for (final task in matching) {
    await manager.remove(task);
  }
  return true;
}
