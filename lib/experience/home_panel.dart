import 'package:flutter/material.dart';
import '../localization/strings.dart';

/// Task-first landing area, shared by the empty chat and the Home destination.
class HomePanel extends StatelessWidget {
  const HomePanel({super.key,required this.ready,required this.modelName,required this.onChooseAi,required this.onConverse,required this.onMedia});
  final bool ready;
  final String modelName;
  final VoidCallback onChooseAi,onConverse;
  final ValueChanged<String> onMedia;
  @override Widget build(BuildContext context) {
    final colors=Theme.of(context).colorScheme;
    return SingleChildScrollView(padding:const EdgeInsets.fromLTRB(24,24,24,20),child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:660),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('Z',style:TextStyle(fontSize:36,fontWeight:FontWeight.w900,fontStyle:FontStyle.italic,color:colors.onSurface)),
      const SizedBox(height:12),
      Text(S.t('¿En qué te ayudo?'),style:Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight:FontWeight.w600)),
      const SizedBox(height:8),
      Text(S.t('Elige una tarea. ZASKIA te mostrará el siguiente paso.'),style:TextStyle(color:colors.onSurfaceVariant)),
      const SizedBox(height:24),
      Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(color:colors.surfaceContainer,borderRadius:BorderRadius.circular(20)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[Icon(ready?Icons.check_circle_outline:Icons.chat_bubble_outline,size:22),const SizedBox(width:10),Expanded(child:Text(S.t(ready?'Tu IA está seleccionada':'Prepara tu primera conversación'),style:Theme.of(context).textTheme.titleMedium))]),
        const SizedBox(height:10),
        Text(ready?modelName:S.t('Elige una IA, descárgala y empieza a conversar.')),
        const SizedBox(height:16),
        Wrap(spacing:12,runSpacing:8,children:[
          FilledButton.icon(onPressed:onConverse,icon:Icon(ready?Icons.arrow_forward:Icons.add),label:Text(S.t(ready?'Conversar':'Elegir una IA'))),
          if(ready)TextButton(onPressed:onChooseAi,child:Text(S.t('Cambiar IA'))),
        ]),
      ])),
      const SizedBox(height:24),
      Text(S.t('También puedes crear'),style:Theme.of(context).textTheme.titleSmall),
      const SizedBox(height:12),
      LayoutBuilder(builder:(context,box)=>Wrap(spacing:12,runSpacing:12,children:[
        for(final entry in const <(String,String,IconData)>[('image','Imágenes',Icons.image_outlined),('voice','Voz',Icons.mic_none),('music','Música',Icons.music_note_outlined),('video','Video',Icons.movie_outlined)])
          SizedBox(width:box.maxWidth>=560?(box.maxWidth-36)/4:(box.maxWidth-12)/2,child:OutlinedButton(onPressed:()=>onMedia(entry.$1),style:OutlinedButton.styleFrom(padding:const EdgeInsets.symmetric(vertical:18,horizontal:8),side:BorderSide(color:colors.outline.withValues(alpha:0.25)),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(16))),child:Column(children:[
            Icon(entry.$3,size:24),const SizedBox(height:8),Text(S.t(entry.$2)),
            const SizedBox(height:5),Text(S.t('Preparación adicional'),textAlign:TextAlign.center,style:TextStyle(fontSize:11,color:colors.onSurfaceVariant)),
          ]))),
      ])),
    ])))));
  }
}
