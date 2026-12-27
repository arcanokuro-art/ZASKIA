import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaskia/storage/resumable_transfer.dart';
import 'package:zaskia/storage/download_manager.dart';
import 'package:zaskia/settings/app_settings.dart';

void main() {
  test(
    'resumes a validated range and verifies the completed SHA-256',
    () async {
      final root = await Directory.systemTemp.createTemp();
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/model.part');
      await file.writeAsString('GGUF');
      final bytes = utf8.encode('GGUF-model-data');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((r) async {
        expect(r.headers.value('range'), 'bytes=4-');
        r.response.statusCode = 206;
        r.response.headers.set(
          'content-range',
          'bytes 4-${bytes.length - 1}/${bytes.length}',
        );
        r.response.add(bytes.sublist(4));
        await r.response.close();
      });
      await ResumableTransfer().fetch(
        Uri.parse('http://127.0.0.1:${server.port}'),
        file,
        expectedSize: bytes.length,
        sha: sha256.convert(bytes).toString(),
        gguf: true,
      );
      expect(await file.readAsBytes(), bytes);
    },
  );
  test('ignored range restarts and does not concatenate old bytes', () async {
    final root = await Directory.systemTemp.createTemp();
    addTearDown(() => root.delete(recursive: true));
    final f = File('${root.path}/part');
    await f.writeAsString('GGUF');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((r) async {
      r.response.write('GGUF-hello');
      await r.response.close();
    });
    await ResumableTransfer().fetch(
      Uri.parse('http://127.0.0.1:${server.port}'),
      f,
      gguf: true,
    );
    expect(await f.readAsString(), 'GGUF-hello');
  });
  test(
    'wrong hash deletes corrupt partial and mismatched ranges cannot append',
    () async {
      final root = await Directory.systemTemp.createTemp();
      addTearDown(() => root.delete(recursive: true));
      final f = File('${root.path}/part');
      await f.writeAsString('GGUF');
      await expectLater(
        ResumableTransfer().fetch(
          Uri.parse('http://127.0.0.1:1'),
          f,
          expectedSize: 4,
          sha: '0' * 64,
        ),
        throwsFormatException,
      );
      expect(await f.exists(), false);
      await f.writeAsString('GGUF');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((r) async {
        r.response.statusCode = 206;
        r.response.headers.set('content-range', 'bytes 0-3/8');
        r.response.write('oops');
        await r.response.close();
      });
      await expectLater(
        ResumableTransfer().fetch(
          Uri.parse('http://127.0.0.1:${server.port}'),
          f,
          expectedSize: 8,
        ),
        throwsFormatException,
      );
      expect(await f.readAsString(), 'GGUF');
    },
  );
  test(
    'known insufficient disk space rejects transfer without writing bytes',
    () async {
      final root = await Directory.systemTemp.createTemp();
      addTearDown(() => root.delete(recursive: true));
      final f = File('${root.path}/part');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((r) async {
        r.response.contentLength = 8;
        r.response.write('GGUFtest');
        await r.response.close();
      });
      await expectLater(
        ResumableTransfer(availableBytes: (_) async => 0).fetch(
          Uri.parse('http://127.0.0.1:${server.port}'),
          f,
          expectedSize: 8,
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(await f.exists(), false);
    },
  );
  test(
    'invalid catalog digest or size preserves an existing partial',
    () async {
      final root = await Directory.systemTemp.createTemp();
      addTearDown(() => root.delete(recursive: true));
      final file = await File('${root.path}/model.part').writeAsString('GGUF');
      for (final sha in ['', 'x' * 64, 'ab']) {
        await expectLater(
          ResumableTransfer().fetch(
            Uri.parse('http://127.0.0.1:1'),
            file,
            expectedSize: 4,
            sha: sha,
          ),
          throwsFormatException,
        );
        expect(await file.readAsString(), 'GGUF');
      }
      await expectLater(
        ResumableTransfer().fetch(
          Uri.parse('http://127.0.0.1:1'),
          file,
          expectedSize: -1,
        ),
        throwsFormatException,
      );
      expect(await file.readAsString(), 'GGUF');
    },
  );
  test('invalid range end, length and encoding never append bytes', () async {
    final root = await Directory.systemTemp.createTemp();
    addTearDown(() => root.delete(recursive: true));
    final file = await File('${root.path}/model.part').writeAsString('GGUF');
    for (final headers in [
      {'content-range': 'bytes 4-8/8'},
      {'content-range': 'bytes 4-6/8'},
      {'content-range': 'bytes 4-7/8', 'content-length': '3'},
      {'content-range': 'bytes 4-7/8', 'content-encoding': 'gzip'},
    ]) {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.statusCode = 206;
        headers.forEach(request.response.headers.set);
        request.response.add(
          utf8.encode(headers['content-length'] == '3' ? 'abc' : 'data'),
        );
        await request.response.close();
      });
      await expectLater(
        ResumableTransfer().fetch(
          Uri.parse('http://127.0.0.1:${server.port}'),
          file,
          expectedSize: 8,
        ),
        throwsFormatException,
      );
      expect(await file.readAsString(), 'GGUF');
    }
  });
  test(
    'pause while checking disk space preserves the partial and can resume',
    () async {
      final root = await Directory.systemTemp.createTemp();
      addTearDown(() => root.delete(recursive: true));
      final file = await File('${root.path}/model.part').writeAsString('GGUF');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.write('GGUFdata');
        await request.response.close();
      });
      late ResumableTransfer transfer;
      transfer = ResumableTransfer(
        availableBytes: (_) async {
          transfer.stop();
          return 100000000;
        },
      );
      final url = Uri.parse('http://127.0.0.1:${server.port}');
      await expectLater(
        transfer.fetch(url, file, expectedSize: 8),
        throwsA(isA<HttpException>()),
      );
      expect(await file.readAsString(), 'GGUF');
      await ResumableTransfer().fetch(url, file, expectedSize: 8, gguf: true);
      expect(await file.readAsString(), 'GGUFdata');
    },
  );
  test('zero-length response creates a completed empty partial', () async {
    final root = await Directory.systemTemp.createTemp();
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/model.part');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.contentLength = 0;
      await request.response.close();
    });
    await ResumableTransfer().fetch(
      Uri.parse('http://127.0.0.1:${server.port}'),
      file,
      expectedSize: 0,
    );
    expect(await file.exists(), true);
    expect(await file.length(), 0);
    await file.writeAsString('Oversized partial');
    await ResumableTransfer().fetch(
      Uri.parse('http://127.0.0.1:${server.port}'),
      file,
      expectedSize: 0,
    );
    expect(await file.length(), 0);
  });
  test(
    'one transfer cannot replace its active client or clear cancellation',
    () async {
      final root = await Directory.systemTemp.createTemp();
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/model.part');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final started = Completer<void>();
      final release = Completer<void>();
      server.listen((request) async {
        started.complete();
        await release.future;
        try {
          await request.response.close();
        } catch (_) {}
      });
      final transfer = ResumableTransfer();
      final url = Uri.parse('http://127.0.0.1:${server.port}');
      final first = transfer.fetch(url, file);
      final firstRejected = expectLater(first, throwsA(isA<HttpException>()));
      await started.future;
      try {
        await expectLater(
          transfer.fetch(url, File('${root.path}/other.part')),
          throwsStateError,
        );
        transfer.stop();
        await firstRejected;
        expect(await File('${root.path}/other.part').exists(), false);
      } finally {
        release.complete();
      }
    },
  );
  test('oversized chunk preserves partial and its original validation error',
      () async {
    final root = await Directory.systemTemp.createTemp();
    addTearDown(() => root.delete(recursive: true));
    final file = await File('${root.path}/model.part').writeAsString('GGUF');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.statusCode = 206;
      request.response.headers.set('content-range', 'bytes 4-7/8');
      request.response.write('more-than-four');
      await request.response.close();
    });
    await expectLater(
        ResumableTransfer().fetch(
            Uri.parse('http://127.0.0.1:${server.port}'), file,
            expectedSize: 8),
        throwsA(isA<FormatException>()
            .having((e) => e.message, 'message', 'Tamaño excedido.')));
    expect(await file.readAsString(), 'GGUF');
  });
  test('file write failures reach the caller without losing the directory',
      () async {
    final root = await Directory.systemTemp.createTemp();
    addTearDown(() => root.delete(recursive: true));
    final target = await Directory('${root.path}/existing').create();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.write('GGUFdata');
      await request.response.close();
    });
    await expectLater(
        ResumableTransfer().fetch(
            Uri.parse('http://127.0.0.1:${server.port}'), File(target.path),
            expectedSize: 8),
        throwsA(isA<FileSystemException>()));
    expect(await target.exists(), true);
  });
  test('throwing progress releases the native writer before retry', () async {
    final root = await Directory.systemTemp.createTemp();
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/model.part');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final release = Completer<void>();
    var first = true;
    addTearDown(() async {
      if (!release.isCompleted) release.complete();
      await server.close(force: true);
    });
    server.listen((request) async {
      try {
        if (first) {
          first = false;
          request.response.bufferOutput = false;
          request.response.contentLength = 8;
          request.response.write('GGUF');
          await request.response.flush();
          await release.future;
          request.response.write('data');
        } else {
          request.response.statusCode = 206;
          request.response.headers.set('content-range', 'bytes 4-7/8');
          request.response.write('data');
        }
        await request.response.close();
      } on IOException catch (_) {}
    });
    final url = Uri.parse('http://127.0.0.1:${server.port}');
    final transfer = ResumableTransfer();
    await expectLater(
        transfer.fetch(url, file, expectedSize: 8, progress: (n, total) {
          if (n >= 4) throw StateError('progress callback');
        }),
        throwsStateError);
    expect(await file.readAsString(), 'GGUF');
    await transfer.fetch(url, file, expectedSize: 8, gguf: true);
    expect(await file.readAsString(), 'GGUFdata');
    release.complete();
  });
  test(
    'persisted queue restores unfinished files paused and rejects traversal',
    () async {
      final root = await Directory.systemTemp.createTemp();
      addTearDown(() => root.delete(recursive: true));
      final state = File('${root.path}/queue.json');
      final settings = AppSettings(file: File('${root.path}/settings.json'));
      await settings.set('allowNetwork', false);
      final manager = DownloadManager(
        stateFile: state,
        settings: settings,
        root: root,
      );
      addTearDown(manager.dispose);
      await manager.enqueue('org/model', 'a' * 40, {
        'rfilename': 'part/model.gguf',
      });
      final restored = DownloadManager(
        stateFile: state,
        settings: settings,
        root: root,
      );
      addTearDown(restored.dispose);
      await restored.initialize();
      expect(restored.tasks.single.paused, true);
      expect(restored.activeCount, 0);
      await expectLater(
        manager.enqueue('org/model', 'a' * 40, {'rfilename': '../secret'}),
        throwsFormatException,
      );
      await manager.flush();
      await restored.flush();
    },
  );
  test(
    'simultaneous enqueue and settings changes preserve restored records',
    () async {
      final root = await Directory.systemTemp.createTemp('zaskia-queue-init-');
      addTearDown(() => root.delete(recursive: true));
      final state = File('${root.path}/queue.json');
      final settings = AppSettings(file: File('${root.path}/settings.json'));
      await settings.set('allowNetwork', false);
      final previous = {
        'repo': 'org/previous',
        'revision': 'a' * 40,
        'metadata': {'rfilename': 'model.gguf'},
        'destination': '${root.path}/previous.gguf',
        'finished': false,
        'received': 0,
        'status': 'Descargando…',
        'total': null,
        'error': '',
      };
      final rejected = {
        ...previous,
        'metadata': {'rfilename': '../outside'},
      };
      await state.writeAsString(jsonEncode([previous, rejected]));
      final manager = DownloadManager(
        stateFile: state,
        settings: settings,
        root: root,
      );
      addTearDown(manager.dispose);
      await settings.set('theme', 'dark');
      await Future.wait([
        manager.enqueue('org/one', 'b' * 40, {'rfilename': 'one.gguf'}),
        manager.enqueue('org/two', 'c' * 40, {'rfilename': 'two.gguf'}),
      ]);
      await manager.flush();
      expect(manager.tasks.length, 3);
      expect(manager.activeCount, 0);
      expect(manager.tasks.every((t) => t.paused), true);
      expect(manager.persistenceError, isNotNull);
      final rows = jsonDecode(await state.readAsString()) as List;
      expect(rows.length, 4);
      expect(rows.any((r) => r['metadata']['rfilename'] == '../outside'), true);
      final restored = DownloadManager(
        stateFile: state,
        settings: settings,
        root: root,
      );
      addTearDown(restored.dispose);
      await restored.initialize();
      expect(restored.tasks.length, 3);
      expect(restored.tasks.every((t) => t.paused), true);
    },
  );

  test(
    'failed queue save retains the original file and does not leave an uncommitted task',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'zaskia-queue-failure-',
      );
      addTearDown(() => root.delete(recursive: true));
      final blocked = await File(
        '${root.path}/blocked',
      ).writeAsString('Conservar');
      final settings = AppSettings(file: File('${root.path}/settings.json'));
      await settings.set('allowNetwork', false);
      final manager = DownloadManager(
        stateFile: File('${blocked.path}/queue.json'),
        settings: settings,
        root: root,
      );
      addTearDown(manager.dispose);
      await expectLater(
        manager.enqueue('org/model', 'a' * 40, {'rfilename': 'model.gguf'}),
        throwsA(anything),
      );
      await manager.flush();
      expect(manager.tasks, isEmpty);
      expect(manager.persistenceError, isNotNull);
      expect(await blocked.readAsString(), 'Conservar');
    },
  );
}
