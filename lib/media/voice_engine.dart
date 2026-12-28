import 'dart:io';
import 'engine_http.dart';
import 'media_protocol.dart';

class VoiceEngine {
  VoiceEngine(this.http);
  final EngineHttp http;
  Future<List<String>> models() async =>
      (MediaProtocol.call('voiceModels', {'response': await http.json('GET', '/v1/models')}) as List).cast<String>();
  Future<File> speak(String text, String model, String voice, File destination) async {
    final body = MediaProtocol.call('speech', {'text': text, 'model': model, 'voice': voice});
    return http.download('POST', '/v1/audio/speech', destination, body: body, rejectJson: true);
  }
  Future<String> transcribe(File file, String model) async {
    final fields = Map<String, String>.from(MediaProtocol.call('transcriptionFields', {'model': model}) as Map);
    final response = await http.upload('/v1/audio/transcriptions', fields, 'file', file);
    return MediaProtocol.call('transcription', {'response': response}) as String;
  }
}
