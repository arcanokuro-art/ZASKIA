import '../core/app_files.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../diagnostics/device_info.dart';
import '../diagnostics/diagnostic_log.dart';
import '../localization/strings.dart';
import '../updates/update_service.dart';

enum SettingsHelpTopic {
  center('Centro de ayuda'), problems('Solucionar problemas'), releases('Notas de la versión'),
  shortcuts('Atajos de teclado'), report('Informar de un error'), about('Acerca de ZASKIA');
  const SettingsHelpTopic(this.label);
  final String label;
}

Future<void> showSettingsHelp(BuildContext context,SettingsHelpTopic topic,{required Future<void> Function(String) openUrl})async{
  if(topic==SettingsHelpTopic.releases){await openUrl(UpdateService.releases);return;}
  if(topic==SettingsHelpTopic.about){
    showAboutDialog(context:context,applicationName:'ZASKIA',applicationVersion:UpdateService.version,applicationLegalese:'Zaskar Startup');return;
  }
  var body=switch(topic){
    SettingsHelpTopic.center=>'Elige un modelo en Mis IA para conversar. En Modo Agente, describe una tarea y revisa cada permiso antes de permitir cambios en tus archivos.',
    SettingsHelpTopic.problems=>'Si una IA no carga, comprueba la memoria disponible y prueba un contexto menor. Para motores externos, revisa la dirección y que el servidor esté iniciado. Puedes consultar el registro en Diagnóstico.',
    SettingsHelpTopic.shortcuts=>'Ctrl+Enter envía el mensaje. Shift+Enter añade una línea. Puedes configurar el comportamiento de Enter en Conversación.',
    _=>'',
  };
  if(topic==SettingsHelpTopic.report){
    Map<String,String> device={};String log='';
    try{device=await DeviceInfo.read();log=await DiagnosticLog.read();}catch(_){log=S.t('No se pudo completar la operación.');}
    body='ZASKIA ${UpdateService.version}\n${device.entries.map((e)=>'${e.key}: ${e.value}').join('\n')}\n$log';
    if(!context.mounted)return;
  }
  if(!context.mounted)return;
  await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
    title:Text(S.t(topic.label)),content:SizedBox(width:620,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
      if(topic==SettingsHelpTopic.report)...[Text(S.t('Revisa el diagnóstico antes de exportarlo. Nada se envía automáticamente.')),const SizedBox(height:16)],
      SelectableText(topic==SettingsHelpTopic.report?body:S.t(body)),
    ]))),actions:[
      if(topic==SettingsHelpTopic.report)TextButton(onPressed:()async{
        try{
          final bytes=Uint8List.fromList(utf8.encode(body));
          final path=await FilePicker.platform.saveFile(fileName:'ZASKIA-diagnostico.txt',bytes:bytes);
          if(path!=null&&!Platform.isAndroid&&!Platform.isIOS)await AppFiles.writeBytes(path,bytes);
        }catch(_){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(S.t('No se pudo completar la operación.'))));}
      },child:Text(S.t('Exportar diagnóstico'))),
      if(topic==SettingsHelpTopic.report)TextButton(onPressed:()=>openUrl('https://github.com/arcanokuro-art/ZASKIA/issues/new'),child:Text(S.t('Abrir reporte en GitHub'))),
      TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(S.t('Cerrar'))),
    ],
  ));
}
