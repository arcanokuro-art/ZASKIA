import 'dart:async';
import '../runtime/model_runtime.dart';
import 'cancellation.dart';

/// FIFO ownership over the existing runtime, shared by Chat and Agent.
/// A queued cancellation never stops another client's active generation.
class InferenceBroker {
  InferenceBroker(this.runtime);
  final ModelRuntime runtime;
  static final _instances = Expando<InferenceBroker>();
  static InferenceBroker of(ModelRuntime runtime) =>
      _instances[runtime] ??= InferenceBroker(runtime);
  Future<void> _tail = Future.value();
  int pending = 0;
  Stream<Map<String, dynamic>> stream(Map<String, dynamic> request,
      {Cancellation? cancellation}) async* {
    final token = cancellation ?? Cancellation();
    final previous = _tail;
    final turn = Completer<void>();
    _tail = turn.future;
    pending++;
    void Function()? unsubscribe;
    var acquired=false;
    try {
      // Cancelled entries still release in FIFO order, without overtaking an owner.
      await Future.any([previous,token.whenCancelled]);
      token.check();
      acquired=true;
      unsubscribe = token.listen(runtime.stop);
      await for (final event in runtime.stream('/api/chat', request)) {
        token.check();
        yield event;
      }
      token.check();
    } finally {
      unsubscribe?.call();
      pending--;
      if(acquired){turn.complete();}else{unawaited(previous.then((_)=>turn.complete()));}
    }
  }
}
