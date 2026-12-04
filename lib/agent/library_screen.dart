import '../widgets/form_label.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../localization/strings.dart';
import 'agent_library.dart';
import 'task_store.dart';

class AgentLibraryScreen extends StatefulWidget {
  const AgentLibraryScreen({super.key,required this.library,required this.project});
  final AgentLibrary library;
  final String project;
  @override State<AgentLibraryScreen> createState()=>_AgentLibraryScreenState();
}
class _AgentLibraryScreenState extends State<AgentLibraryScreen> {
  String? _error;
  Future<void> _guard(Future<void> Function() fn)async{
    try{await fn();if(mounted)setState(()=>_error=null);}
    catch(_){if(mounted)setState(()=>_error='No se pudo guardar. Revisa el formato y el espacio disponible.');}
  }
  Future<void> _edit([AgentSkill? skill])async{
    final name=TextEditingController(text:skill?.name??'');final text=TextEditingController(text:skill?.instructions??'');
    final accepted=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(S.t('Habilidad')),
      content:SizedBox(width:560,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        FormLabel(label:S.t('Nombre'),child:TextField(controller:name,maxLength:80,decoration:const InputDecoration(border:OutlineInputBorder()))),
        FormLabel(label:S.t('Instrucciones'),child:TextField(controller:text,maxLength:4000,maxLines:8,decoration:const InputDecoration(border:OutlineInputBorder()))),
        Text(S.t('Las habilidades no pueden conceder permisos ni ejecutar código por sí solas.')),
      ]))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(S.t('Cancelar'))),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(S.t('Guardar')))]));
    if(accepted==true){await _guard(()async{
      final updated=AgentSkill.parse({'id':skill?.id??TaskStore(Directory('.')).newId(),'name':name.text.trim(),'instructions':text.text,'enabled':skill?.enabled??true});
      if(skill!=null)widget.library.skills.remove(skill);widget.library.skills.add(updated);await widget.library.save();
    });}name.dispose();text.dispose();
  }
  Future<void> _memory()async{
    final c=TextEditingController(text:widget.library.memory[widget.project]??'');
    final accepted=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(S.t('Memoria del proyecto')),
      content:SizedBox(width:560,child:TextField(controller:c,maxLength:4000,maxLines:8)),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(S.t('Cancelar'))),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(S.t('Guardar')))]));
    if(accepted==true)await _guard(()async{widget.library.memory[widget.project]=c.text;await widget.library.save();});c.dispose();
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(S.t('Habilidades y memoria'))),body:ListView(padding:const EdgeInsets.all(24),children:[
    if(_error!=null)Text(S.t(_error!)),
    TextButton(onPressed:()=>_guard(()async{final bytes=Uint8List.fromList(utf8.encode(jsonEncode({'format':'ZASKIA-MEMORY-1','text':widget.library.memory[widget.project]??''})));final path=await FilePicker.platform.saveFile(fileName:'ZASKIA-memory.json',bytes:bytes);if(path!=null&&!Platform.isAndroid&&!Platform.isIOS)await File(path).writeAsBytes(bytes);}),child:Text(S.t('Exportar memoria del proyecto'))),
    ListTile(title:Text(S.t('Memoria del proyecto')),subtitle:Text(S.t('Solo se guarda lo que escribas aquí. Puedes editarlo o borrarlo.')),onTap:_memory),
    Wrap(spacing:8,runSpacing:8,children:[FilledButton.icon(onPressed:()=>_edit(),icon:const Icon(Icons.add),label:Text(S.t('Nueva habilidad'))),
      TextButton(onPressed:()=>_guard(()async{final files=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['json']);final path=files?.files.single.path;if(path==null)return;final file=File(path);if(await file.length()>16000)throw const FormatException();await widget.library.importSkill(await file.readAsString());}),child:Text(S.t('Importar habilidad')))]),
    for(final skill in widget.library.skills)ListTile(title:Text(skill.name),subtitle:Text(skill.instructions,maxLines:2,overflow:TextOverflow.ellipsis),
      leading:Switch(value:skill.enabled,onChanged:(enabled)=>_guard(()async{final i=widget.library.skills.indexOf(skill);widget.library.skills[i]=AgentSkill(skill.id,skill.name,skill.instructions,enabled:enabled);await widget.library.save();})),
      onTap:()=>_edit(skill),trailing:PopupMenuButton<String>(onSelected:(action)=>_guard(()async{
        if(action=='export'){final bytes=Uint8List.fromList(utf8.encode(widget.library.exportSkill(skill)));final path=await FilePicker.platform.saveFile(fileName:'ZASKIA-skill.json',bytes:bytes);if(path!=null&&!Platform.isAndroid&&!Platform.isIOS)await File(path).writeAsBytes(bytes);}
        else{final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(S.t('¿Eliminar habilidad?')),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(S.t('Cancelar'))),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(S.t('Eliminar')))]));if(yes==true){widget.library.skills.remove(skill);await widget.library.save();}}
      }),itemBuilder:(_)=>[PopupMenuItem(value:'export',child:Text(S.t('Exportar'))),PopupMenuItem(value:'delete',child:Text(S.t('Eliminar')))])),
  ]));
}
