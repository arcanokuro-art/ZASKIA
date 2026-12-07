import '../core/rust_core.dart';
import 'dart:convert';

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
  static String markdown(String name,List<Map<String,dynamic>> messages)=>'# $name\n\n${messages.map((m)=>'## Usuario\n\n${m['text']}\n\n## ZASKIA\n\n${m['answer']??''}\n').join('\n')}';
  static List<Map<String,dynamic>> parse(String text){
    final data=jsonDecode(text);
    final messages=data is Map?data['messages']:null;
    if(messages is! List||messages.length>10000)throw const FormatException('Conversación JSON no válida.');
    return messages.map((m){if(m is! Map||m['text'] is! String||m['answer'] is! String)throw const FormatException('Mensaje no válido.');
      // Imports never read arbitrary filesystem paths contained in a JSON file.
      return <String,dynamic>{'text':m['text'],'answer':m['answer'],'attachments':<dynamic>[],'mode':'chat','note':'',
        'status':m['status'] is String?m['status']:'imported'};}).toList();
  }
}
