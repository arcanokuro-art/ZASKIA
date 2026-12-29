import '../core/rust_core.dart';

class ChatContext {
  const ChatContext(this.messages,this.omittedTurns);
  final List<Map<String,String>> messages;
  final int omittedTurns;
  static int cost(String text)=>RustCore.callSync({'op':'context.cost','text':text}) as int;
  static ChatContext build({required String system,required List<Map<String,String>> turns,required int context,required int maxTokens,required int maxTurns}){
    try {
      final result=RustCore.callSync({'op':'context.build','system':system,'turns':turns,'context':context,'maxTokens':maxTokens,'maxTurns':maxTurns}) as Map;
      return ChatContext((result['messages'] as List).map((m)=>Map<String,String>.from(m as Map)).toList(),result['omittedTurns'] as int);
    } on CoreException catch(e) {
      if(e.code=='context_exceeded')throw const FormatException('El mensaje y las instrucciones exceden el contexto. Reduce el texto o aumenta el contexto.');
      rethrow;
    }
  }
}

class ConversationExport {
  static String markdown(String name,List<Map<String,dynamic>> messages) =>
      RustCore.callSync({'op':'conversation.markdown','name':name,'messages':messages}) as String;
  static List<Map<String,dynamic>> _messages(dynamic result) => (result as List).map((m)=>Map<String,dynamic>.from(m as Map)).toList();
  static List<Map<String,dynamic>> parse(String text) {
    try { return _messages(RustCore.callSync({'op':'conversation.parse','text':text})); }
    on CoreException catch(_) { throw const FormatException('Conversación JSON no válida.'); }
  }
  static Future<List<Map<String,dynamic>>> importFile(String path) async {
    try { return _messages(await RustCore.call({'op':'conversation.import','path':path})); }
    on CoreException catch(_) { throw const FormatException('Conversación JSON no válida.'); }
  }
}
