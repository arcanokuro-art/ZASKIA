import '../runtime/local_engines_screen.dart';
import '../runtime/delete_local_model.dart';
import '../runtime/model_catalog.dart';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../localization/strings.dart';
import '../runtime/model_runtime.dart';
import '../runtime/downloaded_models.dart';
import '../runtime/model_info.dart';
import '../runtime/model_compatibility.dart';
import '../runtime/local_models_screen.dart';
import '../runtime/models_screen.dart';
import '../hardware/hardware_snapshot.dart';
import '../onboarding/starter_catalog.dart';
import '../settings/app_settings.dart';
import '../storage/download_manager.dart';
import '../storage/downloads_screen.dart';

String friendlyAiName(String value)=>value
  .replaceAll(RegExp(r'\.gguf$',caseSensitive:false),'')
  .replaceAll(RegExp(r'[-_](?:q[2-8](?:_[a-z0-9]+)*|f16|f32|bf16)$',caseSensitive:false),'')
  .replaceAll(RegExp(r'[_-]+'),' ').trim();

class MyAiScreen extends StatefulWidget {
  const MyAiScreen({super.key,required this.runtime,this.files,this.probe});
  final ModelRuntime runtime;
  final Future<List<File>> Function()? files;
  final Future<HardwareSnapshot> Function()? probe;
  @override State<MyAiScreen> createState()=>_MyAiScreenState();
}
class _MyAiScreenState extends State<MyAiScreen> {
  final _downloads=DownloadManager.instance;
  final _library=DownloadedModels();
  List<ModelInfo> _files=[];
  HardwareSnapshot? _hardware;
  bool _busy=false,_discover=false,_initialized=false;
  String _status='';
  final _catalog=ModelCatalog();
  bool _refreshing=false;
  @override void initState(){super.initState();_refresh();}
  Future<void> _refresh()async{
    if(_refreshing)return;_refreshing=true;
    try{
      if(widget.files==null&&!_initialized){
        final cached=await _catalog.cached();
        if(mounted&&cached.isNotEmpty)setState((){_files=cached;_initialized=true;});
      }
      _hardware=await (widget.probe??HardwareProbe.read)();
      if(widget.files!=null){
        final details=<ModelInfo>[];
        for(final file in await widget.files!()){try{details.add(await ModelInfo.inspect(file));}catch(_){}}
        if(mounted)setState((){_files=details;if(!_initialized)_discover=details.isEmpty;_initialized=true;});
      }else{
        List<ModelInfo> finalDetails=[];
        await for(final details in _catalog.refresh()){
          finalDetails=details;
          if(!mounted)break;
          setState((){_files={for(final m in _files)m.path:m,for(final m in details)m.path:m}.values.toList();if(!_initialized&&details.isEmpty)_discover=true;_initialized=true;});
        }
        if(mounted)setState(()=>_files=finalDetails);
      }
    }catch(_){if(mounted)setState((){_initialized=true;_status='No se pudo abrir tu biblioteca. Inténtalo de nuevo.';});}
    finally{_refreshing=false;}
  }
  Future<void> _run(Future<void> Function() operation)async{
    if(_busy)return;setState((){_busy=true;_status='';});
    try{await operation();}catch(_){if(mounted)setState(()=>_status='No se pudo preparar la IA. Revisa su compatibilidad, el espacio disponible y la conexión.');}
    finally{if(mounted){await _refresh();if(mounted)setState(()=>_busy=false);}}
  }
  Future<bool> _confirm(String title,String text)async=>await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(S.t(title)),content:Text(text),actions:[
    TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(S.t('Cancelar'))),
    FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(S.t('Continuar'))),
  ]))??false;
  Future<void> _use(String path)async=>_run(()async{
    final hardware=_hardware??await HardwareProbe.read();
    final info=await ModelInfo.inspect(File(path));
    final check=ModelCompatibility.assess(info,hardware,context:AppSettings.instance.get<int>('context'));
    if(check.blocked){if(mounted)setState(()=>_status=S.t(check.reason));return;}
    if(check.state=='warning'||check.state=='unknown'){
      if(!mounted||!await _confirm('Comprobar antes de usar',S.t(check.reason)))return;
    }
    if(!mounted)return;setState(()=>_status='Preparando tu IA…');
    await widget.runtime.selectLocal(path);
    if(mounted)Navigator.pop(context,true);
  });
  Future<void> _download(StarterModel model)async=>_run(()async{
    final data=await StarterCatalog.resolve(model,allowNetwork:AppSettings.instance.get<bool>('allowNetwork'));
    final metadata=Map<String,dynamic>.from(data['metadata'] as Map);
    final bytes=(metadata['size'] as num? ?? (metadata['lfs'] as Map?)?['size'] as num?)?.toInt();
    final estimate=bytes==null?null:ModelCompatibility.estimateMemory(bytes,AppSettings.instance.get<int>('context'));
    final free=_hardware?.availableMemory;
    final warning=free!=null&&estimate!=null&&estimate>free*0.8?'\n\n${S.t('Podría necesitar más memoria de la disponible.')}':'';
    if(!mounted||!await _confirm('Descargar esta IA','${friendlyAiName(model.name.split(' · ').first)}\n${S.t('Espacio de descarga')}: ${ModelCompatibility.bytes(bytes)}\n${S.t('Licencia')}: ${data['license']}$warning'))return;
    await _downloads.enqueue(model.repo,data['revision'] as String,metadata);
    if(mounted)setState(()=>_status='La descarga comenzó. Cuando termine, pulsa Usar.');
  });
  Future<void> _import()async=>_run(()async{
    final picked=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['gguf']);
    final path=picked?.files.single.path;if(path==null)return;
    await _library.import(path);if(mounted)setState((){_discover=false;_status='IA añadida. Pulsa Usar para prepararla.';});
  });
  ModelDownload? _task(StarterModel model)=>_downloads.tasks.reversed.where((t)=>t.repo==model.repo&&t.name==model.filename).firstOrNull;
  Widget _downloadCard(StarterModel model){
    final task=_task(model);
    final complete=task?.status=='Guardado'&&File(task!.destination).existsSync();
    final active=task!=null&&!task.finished&&!task.paused;
    final selected=complete&&widget.runtime.useLocal&&widget.runtime.localPath==task.destination;
    return _card(title:model.name.split(' · ').first,description:'Para conversar, escribir y resolver dudas.',status:selected?'Seleccionada':complete?'Descargada':task?.paused==true?'Descarga pausada':active?'Descargando…':'Disponible para descargar',children:[
      if(task==null)Text('${S.t('Descarga aproximada')}: ${ModelCompatibility.bytes(model.approximateBytes)}',style:Theme.of(context).textTheme.bodySmall),
      if(active)Padding(padding:const EdgeInsets.symmetric(vertical:12),child:LinearProgressIndicator(value:task.progress)),
      if(task?.status=='Error')Text(S.t('La descarga se interrumpió. Puedes reintentar.')),
      Wrap(spacing:8,children:[
        FilledButton(onPressed:_busy||active?null:complete?()=>_use(task.destination):task?.paused==true||task?.status=='Error'?(){_downloads.resume(task!);}:()=>_download(model),child:Text(S.t(_busy?'Preparando…':complete?'Usar':task?.paused==true?'Continuar descarga':task?.status=='Error'?'Reintentar':'Descargar'))),
        if(active)TextButton(onPressed:()=>_downloads.pause(task),child:Text(S.t('Pausar'))),
      ]),
    ]);
  }
  Widget _card({required String title,required String description,required String status,required List<Widget> children})=>Container(
    margin:const EdgeInsets.only(bottom:16),padding:const EdgeInsets.all(20),
    decoration:BoxDecoration(border:Border.all(color:Theme.of(context).colorScheme.outline.withValues(alpha:0.2)),borderRadius:BorderRadius.circular(20)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(title,style:Theme.of(context).textTheme.titleMedium),const SizedBox(height:6),Text(S.t(description)),
      const SizedBox(height:10),Text(S.t(status),style:Theme.of(context).textTheme.labelMedium),const SizedBox(height:14),...children,
    ]));
  @override Widget build(BuildContext context)=>AnimatedBuilder(animation:_downloads,builder:(context,_)=>PopScope(canPop:!_busy,child:Scaffold(
    appBar:AppBar(title:Text(S.t('Mis IA')),actions:[IconButton(tooltip:S.t('Actualizar'),onPressed:_busy?null:_refresh,icon:const Icon(Icons.refresh))]),
    body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:800),child:ListView(padding:const EdgeInsets.all(24),children:[
      Text(S.t('Elige tu IA. ZASKIA la prepara al pulsar Usar.'),style:Theme.of(context).textTheme.titleLarge),
      const SizedBox(height:8),Text(S.t('Puedes descargar una de las sugerencias o añadir una que ya tengas.')),
      const SizedBox(height:20),Wrap(spacing:8,children:[
        ChoiceChip(label:Text(S.t('En mi equipo')),selected:!_discover,onSelected:_busy?null:(_)=>setState(()=>_discover=false)),
        ChoiceChip(label:Text(S.t('Descubrir IA')),selected:_discover,onSelected:_busy?null:(_)=>setState(()=>_discover=true)),
      ]),const SizedBox(height:20),
      if(_busy)const LinearProgressIndicator(),
      if(_status.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:12),child:Text(S.t(_status))),
      if(widget.runtime.ready&&!widget.runtime.useLocal)_card(title:friendlyAiName(widget.runtime.selectedName),description:'IA de tu servicio conectado.',status:'Seleccionada',children:[
        FilledButton(onPressed:_busy?null:()=>_run(()async{
          final models=await widget.runtime.models();
          if(!models.any((m)=>m['name']==widget.runtime.model))throw StateError('IA no disponible');
          if(mounted)Navigator.pop(context,true);
        }),child:Text(S.t('Usar'))),
      ]),
      if(_discover)...[
        Text(S.t('Estas sugerencias son para conversar. El tamaño y la licencia se revisan antes de descargar.')),
        const SizedBox(height:16),
        for(final model in StarterCatalog.models)_downloadCard(model),
      ]else...[
        if(!_initialized)Padding(padding:const EdgeInsets.all(20),child:Text(S.t('Buscando tus IA…'))),
        if(_initialized&&_files.isEmpty)Padding(padding:const EdgeInsets.all(20),child:Column(children:[
          const Icon(Icons.chat_bubble_outline,size:32),const SizedBox(height:12),Text(S.t('Todavía no has añadido una IA.')),
          TextButton(onPressed:()=>setState(()=>_discover=true),child:Text(S.t('Descubrir IA'))),
        ])),
        for(final info in _files)Builder(builder:(context){
          final text=info.path.toLowerCase().endsWith('.gguf');
          final check=_hardware==null?null:ModelCompatibility.assess(info,_hardware!,context:AppSettings.instance.get<int>('context'));
          final selected=widget.runtime.useLocal&&widget.runtime.localPath==info.path;
          return _card(title:friendlyAiName(info.metadata['Nombre del modelo']??File(info.path).uri.pathSegments.last),description:info.capabilities.startsWith('Texto')?'Para conversar y escribir.':'Esta IA necesita una preparación diferente.',status:check?.blocked==true?'Necesita revisión':selected?'Seleccionada':check?.state=='warning'?'Podría necesitar más memoria':'Descargada',children:[
            Text('${S.t('Espacio ocupado')}: ${info.size}',style:Theme.of(context).textTheme.bodySmall),
            SelectableText(File(info.path).uri.pathSegments.last,style:Theme.of(context).textTheme.bodySmall),
            const SizedBox(height:12),
            if(text&&check?.blocked!=true)FilledButton(onPressed:_busy?null:()=>_use(info.path),child:Text(S.t('Usar'))),
            TextButton.icon(onPressed:_busy?null:()=>_run(()async{
              if(await deleteLocalModel(context,widget.runtime,File(info.path))&&mounted)setState(()=>_status='IA eliminada del equipo.');
            }),icon:const Icon(Icons.delete_outline),label:Text(S.t('Eliminar del equipo'))),
            TextButton(onPressed:_busy?null:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>LocalModelsScreen(runtime:widget.runtime))).then((_){if(mounted)_refresh();}),child:Text(S.t('Detalles avanzados'))),
          ]);
        }),
      ],
      ListTile(leading:const Icon(Icons.dns_outlined),title:Text(S.t('Motores locales de texto')),subtitle:const Text('EXL2 · EXL3 · MLX · AWQ · GPTQ'),trailing:const Icon(Icons.chevron_right),onTap:_busy?null:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>LocalEnginesScreen(runtime:widget.runtime))).then((_){if(mounted)setState((){});})),
      const SizedBox(height:12),
      OutlinedButton.icon(onPressed:_busy?null:_import,icon:const Icon(Icons.add),label:Text(S.t('Añadir desde un archivo'))),
      TextButton(onPressed:_busy?null:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>const DownloadsScreen())),child:Text(S.t('Ver descargas'))),
      ExpansionTile(title:Text(S.t('Opciones avanzadas')),children:[
        ListTile(title:Text(S.t('Más IA y servicios')),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>ModelsScreen(runtime:widget.runtime))).then((_){if(mounted)_refresh();})),
        ListTile(title:Text(S.t('Biblioteca completa y compatibilidad')),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>LocalModelsScreen(runtime:widget.runtime))).then((_){if(mounted)_refresh();})),
      ]),
    ]))),
  )));
}
