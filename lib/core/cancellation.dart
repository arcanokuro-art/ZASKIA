import 'dart:async';

class TaskCancelled implements Exception {}

class Cancellation {
  bool _cancelled = false;
  final _done = Completer<void>();
  final _listeners = <void Function()>[];
  bool get cancelled => _cancelled;
  Future<void> get whenCancelled => _done.future;
  void check() { if (_cancelled) throw TaskCancelled(); }
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _done.complete();
    for (final listener in List.of(_listeners)) { listener(); }
    _listeners.clear();
  }
  void Function() listen(void Function() listener) {
    if (_cancelled) { listener(); return () {}; }
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }
}
