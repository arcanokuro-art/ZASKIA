import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../core/rust_core.dart';
import '../localization/strings.dart';
import '../widgets/form_label.dart';
import 'model_info.dart';
import 'model_runtime.dart';

/// Presentation only. Rust inspects packages and talks to local providers.
class LocalEnginesScreen extends StatefulWidget {
  const LocalEnginesScreen({super.key,required this.runtime});
  final ModelRuntime runtime;
  @override
  State<LocalEnginesScreen> createState()=>_LocalEnginesScreenState();
}
class _LocalEnginesScreenState extends State<LocalEnginesScreen> {
  final _address=TextEditingController(text:'http://127.0.0.1:8000/v1');
  final _key=TextEditingController();
  String _kind='vllm';
  bool _busy=false;
  String _status='';
  List<String> _models=[];
  ModelInfo? _package;
  @override
  void initState(){
    super.initState();
    if(widget.runtime.usesLocalProvider){_kind=widget.runtime.providerKind;_address.text=widget.runtime.address;}
  }
  @override
  void dispose(){_address.dispose();_key.dispose();super.dispose();}
  Future<void> _run(Future<void> Function() action)async{
    if(_busy)return;
    setState((){_busy=true;_status='';});
    try{await action();}
    catch(e){if(mounted)setState(()=>_status=e is CoreException?'No se pudo completar la operación local. Revisa el motor, sus requisitos y la clave.':'No se pudo abrir el modelo o conectar el motor.');}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!_busy,child:Scaffold(
    appBar:AppBar(title:Text(S.t('Motores locales de texto'))),
    body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:800),child:ListView(padding:const EdgeInsets.all(24),children:[
      Text(S.t('GGUF usa el motor integrado. Otros formatos necesitan un motor compatible iniciado en este equipo.')),
      const SizedBox(height:12),
      Text(S.t('Reconocer los metadatos no garantiza que el modelo pueda ejecutarse.')),
      const SizedBox(height:16),
      OutlinedButton.icon(onPressed:_busy?null:()=>_run(()async{
        final path=await FilePicker.platform.getDirectoryPath();if(path==null)return;
        final info=await ModelInfo.inspectPath(path);
        if(mounted)setState(()=>_package=info);
      }),icon:const Icon(Icons.folder_open),label:Text(S.t('Revisar carpeta del modelo'))),
      if(_package case final info?)Padding(padding:const EdgeInsets.symmetric(vertical:16),child:SelectableText('${info.format} · ${info.size}\n${info.engine}\n${info.path}\n${info.metadata.entries.map((e)=>'${S.t(e.key)}: ${S.t(e.value)}').join('\n')}')),
      const Divider(height:32),
      FormLabel(label:S.t('Motor'),child:DropdownButtonFormField<String>(value:_kind,isExpanded:true,
        items:[DropdownMenuItem(value:'openai_local',child:Text(S.t('Servidor local compatible'))),const DropdownMenuItem(value:'vllm',child:Text('vLLM · AWQ / GPTQ')),DropdownMenuItem(value:'exllamav2',child:Text('ExLlamaV2 · EXL2')),DropdownMenuItem(value:'exllamav3',child:Text('ExLlamaV3 · EXL3')),DropdownMenuItem(value:'mlx',child:Text('MLX LM · MLX'))],
        onChanged:_busy?null:(value){if(value!=null)setState((){_kind=value;_models=[];});})),
      const SizedBox(height:16),
      FormLabel(label:S.t('Dirección local del motor'),child:TextField(controller:_address,enabled:!_busy,decoration:const InputDecoration(border:OutlineInputBorder()))),
      const SizedBox(height:16),
      FormLabel(label:S.t('Clave del motor (opcional)'),child:TextField(controller:_key,enabled:!_busy,obscureText:true,autocorrect:false,enableSuggestions:false,decoration:const InputDecoration(border:OutlineInputBorder()))),
      const SizedBox(height:8),Text(S.t('La clave se conserva solo durante esta sesión.')),
      const SizedBox(height:12),Text(S.t('Solo conexiones al propio equipo. No se descargan modelos ni se instalan motores al conectar.')),
      const SizedBox(height:16),
      FilledButton(onPressed:_busy?null:()=>_run(()async{
        final ids=await widget.runtime.connectLocalProvider(_kind,_address.text.trim(),apiKey:_key.text);
        if(mounted)setState((){_models=ids;_status=ids.isEmpty?'El motor no informa modelos disponibles.':'Selecciona un modelo servido por el motor.';});
      }),child:Text(S.t('Conectar y actualizar'))),
      if(_busy)const Padding(padding:EdgeInsets.only(top:12),child:LinearProgressIndicator()),
      if(_status.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:16),child:Text(S.t(_status))),
      for(final id in _models)RadioListTile<String>(title:Text(id),value:id,groupValue:widget.runtime.usesLocalProvider?widget.runtime.model:null,onChanged:_busy?null:(value)=>_run(()async{
        if(value==null)return;
        widget.runtime.model=value;await widget.runtime.save();
        if(mounted)setState(()=>_status='Modelo seleccionado para el chat y el agente.');
      })),
    ]))),
  ));
}
