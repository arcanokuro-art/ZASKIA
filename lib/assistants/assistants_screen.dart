import '../widgets/form_label.dart';
import '../localization/strings.dart';
import 'package:flutter/material.dart';
import 'assistant_store.dart';
class AssistantsScreen extends StatefulWidget {
  const AssistantsScreen({super.key,this.store});
  final AssistantStore? store;
  @override State<AssistantsScreen> createState()=>_AssistantsScreenState();
}
class _AssistantsScreenState extends State<AssistantsScreen>{
  late final AssistantStore store=widget.store??AssistantStore();
  List<AssistantProfile>? profiles;String error='';
  @override void initState(){super.initState();_load();}
  Future<void> _load()async{try{final items=await store.list();if(mounted)setState(()=>profiles=items);}catch(_){if(mounted)setState(()=>error='No se pudieron abrir los asistentes.');}}
  Future<void> _edit([AssistantProfile? original])async{
    final name=TextEditingController(text:original?.name??'');final instructions=TextEditingController(text:original?.instructions??'');
    var temp=original?.temperature??0.7;
    final result=await showDialog<AssistantProfile>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>AlertDialog(
      title:Text(S.t(original==null?'Crear asistente':'Editar asistente')),
      content:SizedBox(width:520,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        FormLabel(label:S.t('Nombre'),child:TextField(controller:name,maxLength:80,decoration:const InputDecoration(border:OutlineInputBorder()))),
        FormLabel(label:S.t('Instrucciones'),child:TextField(controller:instructions,maxLength:8000,minLines:4,maxLines:8,decoration:const InputDecoration(border:OutlineInputBorder()))),
        Text('Creatividad: ${temp.toStringAsFixed(1)}'),Slider(value:temp,min:0,max:2,divisions:20,onChanged:(v)=>update(()=>temp=v)),
      ]))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(S.t('Cancelar'))),
      FilledButton(onPressed:(){if(name.text.trim().isNotEmpty)Navigator.pop(ctx,AssistantProfile(original?.id??'custom-${DateTime.now().microsecondsSinceEpoch}',name.text.trim(),instructions.text.trim(),temperature:temp));},child:Text(S.t('Guardar')))])));
    name.dispose();instructions.dispose();if(result==null)return;
    await _save([for(final p in profiles!)if(p.id!=result.id)p,result]);
  }
  Future<void> _save(List<AssistantProfile> values)async{try{await store.save(values);if(mounted)setState(()=>profiles=values);}catch(_){if(mounted)setState(()=>error='No se guardaron los cambios. Reintenta.');}}
  Future<void> _delete(AssistantProfile item)async{
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(S.t('¿Eliminar asistente?')),content:const Text('Las conversaciones conservan la copia del asistente que tenían asignada.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(S.t('Cancelar'))),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(S.t('Eliminar')))]));
    if(yes==true)await _save(profiles!.where((p)=>p.id!=item.id).toList());
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(S.t('Asistentes')),actions:[IconButton(tooltip:S.t('Crear asistente'),onPressed:profiles==null?null:()=>_edit(),icon:const Icon(Icons.add))]),
    body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:840),child:ListView(padding:const EdgeInsets.all(24),children:[
      Text(S.t('Elige cómo quieres trabajar'),style:TextStyle(fontSize:24,fontWeight:FontWeight.w600)),const SizedBox(height:8),
      const Text('Un asistente configura las instrucciones de la IA seleccionada. No descarga otro modelo. Su configuración se guarda en esta conversación.'),
      if(error.isNotEmpty)Text(error),if(profiles==null&&error.isEmpty)const LinearProgressIndicator(),
      for(final p in profiles??<AssistantProfile>[])Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(S.t(p.name),style:Theme.of(context).textTheme.titleMedium),const SizedBox(height:8),Text(p.instructions,maxLines:3,overflow:TextOverflow.ellipsis),
        const SizedBox(height:12),Wrap(spacing:8,runSpacing:8,children:[FilledButton(onPressed:()=>Navigator.pop(context,p),child:Text(S.t('Usar'))),
          TextButton(onPressed:()=>_edit(p),child:Text(S.t('Editar'))),TextButton(onPressed:()=>_delete(p),child:Text(S.t('Eliminar')))]),
      ]))),
      TextButton(onPressed:()=>Navigator.pop(context,const AssistantProfile('none','Sin asistente','')),child:Text(S.t('Conversar sin asistente'))),
    ]))));
}
