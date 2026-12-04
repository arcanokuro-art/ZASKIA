import 'dart:io';
import 'package:path/path.dart' as p;
import '../core/cancellation.dart';

/// Capability for one user-selected directory, never supplied by model output.
/// No recursive traversal of links; OS process isolation is a separate control.
class WorkspaceAccess {
  WorkspaceAccess._(this.root);
  final String root;
  static Future<WorkspaceAccess> open(Directory directory) async {
    final root = p.normalize(await directory.resolveSymbolicLinks());
    if (root == p.rootPrefix(root)) throw const FormatException('workspace-root');
    return WorkspaceAccess._(root);
  }
  Future<String> resolve(String relative, {bool creating = false}) async {
    if (relative.contains('\u0000') || p.isAbsolute(relative) || relative.contains('\\')) {
      throw const FormatException('workspace-path');
    }
    final target = p.normalize(p.join(root, relative));
    if (target != root && !p.isWithin(root, target)) throw const FormatException('workspace-escape');
    final parts = p.split(p.relative(target, from: root));
    if (parts.any((part) => part == '.git' || part.startsWith('.zaskia-tmp-'))) {
      throw const FormatException('workspace-protected');
    }
    if (await Directory(root).resolveSymbolicLinks() != root) throw const FileSystemException('workspace-changed');
    var current = root;
    for (final part in parts.where((s) => s != '.')) {
      current = p.join(current, part);
      final type = await FileSystemEntity.type(current, followLinks: false);
      if (type == FileSystemEntityType.link) throw const FileSystemException('workspace-link');
      if (type == FileSystemEntityType.notFound && !creating) throw const FileSystemException('workspace-missing');
      if (type != FileSystemEntityType.notFound) {
        final canonical = type == FileSystemEntityType.directory
            ? await Directory(current).resolveSymbolicLinks() : await File(current).resolveSymbolicLinks();
        if (canonical != current) throw const FileSystemException('workspace-changed');
      }
    }
    return target;
  }
  Future<void> check(Cancellation token) async { token.check(); await resolve(''); token.check(); }
}
