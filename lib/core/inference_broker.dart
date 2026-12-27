import 'dart:async';
import '../runtime/model_runtime.dart';
import 'cancellation.dart';
import 'rust_core.dart';

/// Transport adapter; Rust owns per-runtime FIFO tickets and cancellation state.
class InferenceBroker {
  InferenceBroker(this.runtime)
      : _scope = RustCore.callSync({'op': 'broker.scope'}) as String;
  final ModelRuntime runtime;
  final String _scope;
  static final _instances = Expando<InferenceBroker>();
  static InferenceBroker of(ModelRuntime runtime) =>
      _instances[runtime] ??= InferenceBroker(runtime);
  int pending = 0;
  Stream<Map<String, dynamic>> stream(Map<String, dynamic> request,
      {Cancellation? cancellation}) async* {
    final token = cancellation ?? Cancellation();
    token.check();
    String? ticket;
    void Function()? unsubscribe;
    var acquired = false;
    pending++;
    try {
      ticket = RustCore.callSync({'op': 'broker.enqueue', 'scope': _scope}) as String;
      final turn = ticket;
      unsubscribe = token.listen(() {
        try {
          RustCore.callSync({'op': 'broker.cancel', 'scope': _scope, 'ticket': turn});
        } finally {
          if (acquired) runtime.stop();
        }
      });
      while (true) {
        token.check();
        final state = await Future.any([
          RustCore.call({'op': 'broker.wait', 'scope': _scope, 'ticket': turn}),
          token.whenCancelled.then<dynamic>((_) => 'cancelled'),
        ]);
        token.check();
        if (state == 'active') break;
        if (state == 'cancelled') throw TaskCancelled();
      }
      acquired = true;
      await for (final event in runtime.stream('/api/chat', request)) {
        token.check();
        yield event;
      }
      token.check();
    } finally {
      unsubscribe?.call();
      pending--;
      if (ticket != null) {
        RustCore.callSync({'op': 'broker.release', 'scope': _scope, 'ticket': ticket});
      }
    }
  }
}
