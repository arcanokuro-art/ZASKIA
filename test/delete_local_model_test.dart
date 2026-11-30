import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaskia/runtime/delete_local_model.dart';
import 'package:zaskia/runtime/model_runtime.dart';
import 'package:zaskia/storage/download_manager.dart';

void main() {
  for (final confirm in [false, true]) {
    testWidgets('local deletion confirm=$confirm preserves neighboring files', (tester) async {
      final root = await Directory.systemTemp.createTemp('delete-model-test');
      addTearDown(() => root.delete(recursive: true));
      final target = await File('${root.path}/chosen.gguf').writeAsString('GGUF');
      final other = await File('${root.path}/other.gguf').writeAsString('GGUF');
      final manager = DownloadManager(stateFile: File('${root.path}/queue.json'));
      addTearDown(manager.dispose);
      final task = ModelDownload('author/model', 'a' * 40, {'rfilename':'chosen.gguf'})
        ..destination=target.path ..finished=true ..status='Guardado';
      manager.tasks.add(task);
      bool? result;
      await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Scaffold(
        body: TextButton(onPressed: () async {
          result = await deleteLocalModel(context, ModelRuntime(), target, downloads: manager);
        }, child: const Text('Delete'))))));
      await tester.tap(find.text('Delete'));
      await tester.runAsync(() async { await Future<void>.delayed(const Duration(milliseconds:50)); });
      await tester.pumpAndSettle();
      expect(find.textContaining(target.path), findsOneWidget);
      await tester.tap(find.text(confirm ? 'Eliminar del equipo' : 'Cancelar'));
      await tester.runAsync(() async { await Future<void>.delayed(const Duration(milliseconds:50)); });
      await tester.pumpAndSettle();
      expect(result, confirm);
      expect(await target.exists(), !confirm);
      expect(await other.exists(), true);
      expect(manager.tasks.contains(task), !confirm);
    });
  }
}
