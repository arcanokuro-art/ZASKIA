import 'package:flutter/material.dart';
import '../localization/strings.dart';
import '../media/media_screen.dart';

class MediaEntryScreen extends StatelessWidget {
  const MediaEntryScreen({super.key,required this.kind,this.initialPrompt='',this.initialImage});
  final String kind,initialPrompt;
  final String? initialImage;
  @override Widget build(BuildContext context){
    final name={'image':'Imágenes','voice':'Voz','music':'Música','video':'Video'}[kind]??'Imágenes';
    return Scaffold(appBar:AppBar(title:Text(S.t(name))),body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:640),child:ListView(shrinkWrap:true,padding:const EdgeInsets.all(28),children:[
      const Icon(Icons.auto_awesome_outlined,size:40),const SizedBox(height:20),
      Text(S.t('Esta tarea necesita preparación adicional'),textAlign:TextAlign.center,style:Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height:16),
      Text(S.t(kind=='voice'?'Para generar voz o transcribir necesitas un servicio de voz compatible y su IA instalada.':'Para crear imágenes, música o video necesitas un servicio de creación compatible y sus IA instaladas.')),
      const SizedBox(height:12),
      Text(S.t('Esta parte todavía requiere configuración avanzada. ZASKIA no ha comprobado que esté lista en tu equipo.')),
      const SizedBox(height:24),
      FilledButton(onPressed:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>MediaScreen(initialKind:kind,initialPrompt:initialPrompt,initialImage:initialImage))),child:Text(S.t('Revisar preparación avanzada'))),
      TextButton(onPressed:()=>Navigator.pop(context),child:Text(S.t('Volver al inicio'))),
    ]))));
  }
}
