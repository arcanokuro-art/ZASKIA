import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaskia/runtime/delete_local_model.dart';
import 'package:zaskia/runtime/model_runtime.dart';
import 'package:zaskia/storage/download_manager.dart';

void main() {
  for (final confirm in [false, true]) {
    testWidgets('local deletion confirm=$confirm preserves neighboring files', (tester) async {
      final root = Directory.systemTemp.createTempSync('delete-model-test');
      addTearDown(() => root.deleteSync(recursive: true));
      final target = File('${root.path}/chosen.gguf')..writeAsStringSync('GGUF');
      final other = File('${root.path}/other.gguf')..writeAsStringSync('GGUF');
      final canonicalTarget=await target.resolveSymbolicLinks();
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
      for (var i=0;i<50&&find.byType(AlertDialog).evaluate().isEmpty;i++) {
        await tester.runAsync(() async { await Future<void>.delayed(const Duration(milliseconds:20)); });
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.byWidgetPredicate((w) => w is SelectableText && (w.data?.contains(canonicalTarget) ?? false)), findsOneWidget);
      await tester.tap(find.text(confirm ? 'Eliminar del equipo' : 'Cancelar'));
      await tester.runAsync(() async { await Future<void>.delayed(const Duration(milliseconds:50)); });
      await tester.pumpAndSettle();
      for (var i=0;i<100&&result==null;i++) {
        await tester.runAsync(() async { await Future<void>.delayed(const Duration(milliseconds:20)); });
        await tester.pump();
      }
      expect(result, confirm);
      expect(target.existsSync(), !confirm);
      expect(other.existsSync(), true);
      expect(manager.tasks.contains(task), !confirm);
    });
  }
}
