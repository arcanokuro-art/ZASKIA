import 'package:flutter/foundation.dart';

/// The menu and keyboard dispatch the same commands as the workspace buttons.
enum WorkspaceCommand { newChat, importChat, exportChat, settings, sidebar, references, search, home, agent, back, help }
class WorkspaceCommands extends ChangeNotifier {
  WorkspaceCommands._();
  static final instance = WorkspaceCommands._();
  Object? _owner;
  Map<WorkspaceCommand, VoidCallback> _handlers = {};
  void attach(Object owner, Map<WorkspaceCommand, VoidCallback> handlers) {
    _owner = owner;
    _handlers = handlers;
    notifyListeners();
  }
  void detach(Object owner) {
    if (!identical(owner, _owner)) return;
    _owner = null;
    _handlers = {};
    // Disposal may run during a build; no menu needs rebuilding until next frame.
  }
  void run(WorkspaceCommand command) => _handlers[command]?.call();
  bool get connected => _owner != null;
}
