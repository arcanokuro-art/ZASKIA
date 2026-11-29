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
      title:Text(original==null?'Crear asistente':'Editar asistente'),
      content:SizedBox(width:520,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:name,maxLength:80,decoration:const InputDecoration(labelText:'Nombre')),
        TextField(controller:instructions,maxLength:8000,minLines:4,maxLines:8,decoration:const InputDecoration(labelText:'Instrucciones')),
        Text('Creatividad: ${temp.toStringAsFixed(1)}'),Slider(value:temp,min:0,max:2,divisions:20,onChanged:(v)=>update(()=>temp=v)),
      ]))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancelar')),
      FilledButton(onPressed:(){if(name.text.trim().isNotEmpty)Navigator.pop(ctx,AssistantProfile(original?.id??'custom-${DateTime.now().microsecondsSinceEpoch}',name.text.trim(),instructions.text.trim(),temperature:temp));},child:const Text('Guardar'))])));
    name.dispose();instructions.dispose();if(result==null)return;
    await _save([for(final p in profiles!)if(p.id!=result.id)p,result]);
  }
  Future<void> _save(List<AssistantProfile> values)async{try{await store.save(values);if(mounted)setState(()=>profiles=values);}catch(_){if(mounted)setState(()=>error='No se guardaron los cambios. Reintenta.');}}
  Future<void> _delete(AssistantProfile item)async{
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('¿Eliminar asistente?'),content:const Text('Las conversaciones conservan la copia del asistente que tenían asignada.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Eliminar'))]));
    if(yes==true)await _save(profiles!.where((p)=>p.id!=item.id).toList());
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Asistentes'),actions:[IconButton(tooltip:'Crear asistente',onPressed:profiles==null?null:()=>_edit(),icon:const Icon(Icons.add))]),
    body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:840),child:ListView(padding:const EdgeInsets.all(24),children:[
      const Text('Elige cómo quieres trabajar',style:TextStyle(fontSize:24,fontWeight:FontWeight.w600)),const SizedBox(height:8),
      const Text('Un asistente configura las instrucciones de la IA seleccionada. No descarga otro modelo. Su configuración se guarda en esta conversación.'),
      if(error.isNotEmpty)Text(error),if(profiles==null&&error.isEmpty)const LinearProgressIndicator(),
      for(final p in profiles??<AssistantProfile>[])Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(p.name,style:Theme.of(context).textTheme.titleMedium),const SizedBox(height:8),Text(p.instructions,maxLines:3,overflow:TextOverflow.ellipsis),
        const SizedBox(height:12),Wrap(spacing:8,children:[FilledButton(onPressed:()=>Navigator.pop(context,p),child:const Text('Usar')),
          TextButton(onPressed:()=>_edit(p),child:const Text('Editar')),TextButton(onPressed:()=>_delete(p),child:const Text('Eliminar'))]),
      ]))),
      TextButton(onPressed:()=>Navigator.pop(context,const AssistantProfile('none','Sin asistente','')),child:const Text('Conversar sin asistente')),
    ]))));
}
