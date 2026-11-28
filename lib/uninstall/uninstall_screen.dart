import 'dart:io';
import 'package:flutter/material.dart';
import '../runtime/model_runtime.dart';
import '../engines/engine_manager.dart';
import '../storage/download_manager.dart';
import '../storage/backup_service.dart';
import 'uninstall_service.dart';

class UninstallScreen extends StatefulWidget {
  const UninstallScreen({super.key,required this.runtime});
  final ModelRuntime runtime;
  @override
  State<UninstallScreen> createState()=>_UninstallScreenState();
}
class _UninstallScreenState extends State<UninstallScreen>{
  late final Future<UninstallPlan> plan=UninstallPlan.discover();
  bool agreed=false,busy=false;
  String error='';
  Future<void> remove(UninstallPlan target)async{
    setState((){busy=true;error='';});
    try{
      // Debian authorization precedes any destructive data cleanup.
      if(Platform.isLinux)await UninstallService.removeLinuxPackage();
      await BackupService.stop();
      DownloadManager.instance.pauseAll();
      while(DownloadManager.instance.activeCount>0){await Future<void>.delayed(const Duration(milliseconds:100));}
      await DownloadManager.instance.flush();
      await EngineManager.instance.stopAll();
      while(EngineManager.instance.busy){await Future<void>.delayed(const Duration(milliseconds:100));}
      widget.runtime.stop();
      await widget.runtime.releaseMemory();
      await target.erase();
      if(Platform.isAndroid){
        await UninstallService.requestAndroidRemoval();
        // Do not allow stale in-memory settings to recreate deleted data.
        exit(0);
      }
      exit(0);
    }catch(e){if(mounted)setState((){error=e.toString();busy=false;});}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!busy,child:Scaffold(
    appBar:AppBar(title:const Text('Desinstalar ZASKIA')),
    body:FutureBuilder<UninstallPlan>(future:plan,builder:(context,snapshot){
      if(snapshot.hasError)return Padding(padding:const EdgeInsets.all(24),child:Text('No se pudo preparar la limpieza: ${snapshot.error}'));
      if(!snapshot.hasData)return const Center(child:CircularProgressIndicator());
      final target=snapshot.data!;
      return ListView(padding:const EdgeInsets.all(24),children:[
        const Text('Desinstalar ZASKIA y borrar sus datos',style:TextStyle(fontSize:24,fontWeight:FontWeight.bold)),
        const SizedBox(height:16),
        const Text('Se borrarán permanentemente las conversaciones, adjuntos internos, ajustes, memoria, registros, caché, motores administrados, respaldos automáticos reconocidos y modelos de las rutas indicadas. Esta acción no se puede deshacer.'),
        const SizedBox(height:12),
        const Text('Las carpetas compartidas, archivos originales importados, exportaciones, respaldos guardados fuera de la app y servicios instalados por separado no se eliminan automáticamente. Revísalos por separado si también quieres borrarlos.'),
        const SizedBox(height:12),
        Text(Platform.isAndroid?'Primero se borrarán los datos indicados y después Android pedirá confirmar la desinstalación. Si cancelas la confirmación de Android, los datos ya estarán borrados. No elijas conservar datos.':'Debian pedirá tu autorización para quitar el paquete. Si cancelas esa autorización, los datos se conservarán. Después se limpiarán las rutas indicadas y ZASKIA se cerrará.'),
        const SizedBox(height:16),
        const Text('Rutas que se eliminarán:',style:TextStyle(fontWeight:FontWeight.bold)),
        for(final path in target.paths)ListTile(dense:true,leading:const Icon(Icons.folder_delete_outlined),title:SelectableText(path)),
        CheckboxListTile(value:agreed,onChanged:busy?null:(v)=>setState(()=>agreed=v??false),title:const Text('Entiendo que perderé estos datos permanentemente.')),
        if(error.isNotEmpty)SelectableText(error,style:TextStyle(color:Theme.of(context).colorScheme.error)),
        FilledButton.icon(onPressed:agreed&&!busy?()=>remove(target):null,icon:const Icon(Icons.delete_forever),label:Text(busy?'Desinstalando…':'Desinstalar y borrar datos')),
      ]);
    }),
  ));
}
