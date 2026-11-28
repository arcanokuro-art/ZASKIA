import 'package:flutter/material.dart';
import '../localization/strings.dart';

/// Quiet welcome surface; model preparation and media prerequisites stay explicit.
class HomePanel extends StatelessWidget {
  const HomePanel({super.key,required this.ready,required this.modelName,required this.onChooseAi,required this.onConverse,required this.onMedia});
  final bool ready;
  final String modelName;
  final VoidCallback onChooseAi,onConverse;
  final ValueChanged<String> onMedia;
  @override Widget build(BuildContext context){
    final colors=Theme.of(context).colorScheme;
    return LayoutBuilder(builder:(context,box)=>SingleChildScrollView(
      padding:EdgeInsets.fromLTRB(28,box.maxHeight>550?80:24,28,24),
      child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:620),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Container(width:48,height:48,alignment:Alignment.center,
          decoration:BoxDecoration(color:colors.onSurface,borderRadius:BorderRadius.circular(13)),
          child:Text('Z',style:TextStyle(fontSize:29,fontWeight:FontWeight.w900,fontStyle:FontStyle.italic,color:colors.surface))),
        const SizedBox(height:24),
        Text(S.t('¿En qué te ayudo?'),style:Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight:FontWeight.w600,letterSpacing:-0.7)),
        const SizedBox(height:10),
        Text(S.t('Elige una tarea. ZASKIA te mostrará el siguiente paso.'),style:TextStyle(color:colors.onSurfaceVariant,height:1.5)),
        const SizedBox(height:28),
        Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(
          color:colors.surface,border:Border.all(color:colors.outline.withValues(alpha:0.18)),borderRadius:BorderRadius.circular(12)),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Row(children:[Icon(ready?Icons.check_circle_outline:Icons.chat_bubble_outline,size:20),const SizedBox(width:10),
              Expanded(child:Text(S.t(ready?'Tu IA está seleccionada':'Prepara tu primera conversación'),style:const TextStyle(fontWeight:FontWeight.w600,fontSize:14)))]),
            const SizedBox(height:9),
            Text(ready?modelName:S.t('Elige una IA, descárgala y empieza a conversar.'),style:TextStyle(color:colors.onSurfaceVariant,fontSize:13,height:1.5)),
            const SizedBox(height:16),
            Wrap(spacing:12,runSpacing:8,children:[
              FilledButton.icon(onPressed:onConverse,icon:Icon(ready?Icons.arrow_forward:Icons.add,size:17),
                style:FilledButton.styleFrom(shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(9))),
                label:Text(S.t(ready?'Conversar':'Elegir una IA'))),
              if(ready)TextButton(onPressed:onChooseAi,child:Text(S.t('Cambiar IA'))),
            ]),
          ])),
        const SizedBox(height:28),
        Text(S.t('También puedes crear'),style:TextStyle(fontSize:12,fontWeight:FontWeight.w500,color:colors.onSurfaceVariant)),
        const SizedBox(height:12),
        LayoutBuilder(builder:(context,constraints)=>Wrap(spacing:10,runSpacing:10,children:[
          for(final item in const <(String,String,IconData)>[('image','Imágenes',Icons.image_outlined),('voice','Voz',Icons.mic_none),('music','Música',Icons.music_note_outlined),('video','Video',Icons.movie_outlined)])
            SizedBox(width:constraints.maxWidth>=520?(constraints.maxWidth-30)/4:(constraints.maxWidth-10)/2,
              child:TextButton(onPressed:()=>onMedia(item.$1),
                style:TextButton.styleFrom(backgroundColor:colors.surfaceContainer,foregroundColor:colors.onSurface,
                  padding:const EdgeInsets.symmetric(vertical:14,horizontal:8),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(10))),
                child:Column(children:[Row(mainAxisAlignment:MainAxisAlignment.center,children:[Icon(item.$3,size:17),const SizedBox(width:6),Flexible(child:Text(S.t(item.$2),style:const TextStyle(fontSize:12)))]),
                  const SizedBox(height:6),Text(S.t('Preparación adicional'),textAlign:TextAlign.center,style:TextStyle(fontSize:10,color:colors.onSurfaceVariant))]))),
        ])),
      ])))));
  }
}
