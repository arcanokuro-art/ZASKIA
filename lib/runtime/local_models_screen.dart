import 'delete_local_model.dart';
import '../hardware/hardware_snapshot.dart';
import 'model_compatibility.dart';
import '../localization/strings.dart';
import '../settings/app_settings.dart';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'downloaded_models.dart';
import 'model_runtime.dart';
import 'model_info.dart';

class LocalModelsScreen extends StatefulWidget {
  const LocalModelsScreen({super.key, required this.runtime});
  final ModelRuntime runtime;
  @override
  State<LocalModelsScreen> createState() => _LocalModelsScreenState();
}

class _LocalModelsScreenState extends State<LocalModelsScreen> {
  final _library = DownloadedModels();
  List<File> _files = [];
  bool _busy = false;
  Map<String, ModelInfo> _details = {};
  Map<String,ModelCompatibility> _compatibility={};
  List<Map<String, dynamic>> _remote = [];
  String? _remoteStatus;
  String _status = 'Selecciona un GGUF de texto para ejecutarlo en este dispositivo.';

  @override
  void initState() {
    super.initState();
    _run(_refresh);
  }

  Future<void> _refresh() async {
    final files = await _library.list(includeExternal:true);
    final hardware=await HardwareProbe.read();
    final compatibility=<String,ModelCompatibility>{};
    final details = <String, ModelInfo>{};
    for (final file in files) {
      try {
        details[file.path] = await ModelInfo.inspect(file);
        compatibility[file.path]=ModelCompatibility.assess(details[file.path]!,hardware,context:AppSettings.instance.get<int>('context'));
      } on Exception {
        // A download or import may have changed since the scan.
      }
    }
    var remote = <Map<String, dynamic>>[];
    String? remoteStatus;
    if (widget.runtime.address.isNotEmpty) {
      try {
        remote = await widget.runtime.models();
      } catch (_) {
        remoteStatus = 'No se pudo consultar el motor conectado.';
      }
    }
    if (mounted) setState(() {
      _files = files;
      _details = details;
      _compatibility=compatibility;
      _remote = remote;
      _remoteStatus = remoteStatus;
    });
  }

  Future<void> _run(Future<void> Function() operation) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await operation();
    } catch (error) {
      if (mounted) setState(() => _status = 'No se pudo cargar o importar. Revisa el formato, la compatibilidad del modelo y la memoria disponible.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showDetails(File file) async {
    final info = _details[file.path];
    if (info == null) return;
    await showDialog<void>(context: context, builder: (context) => AlertDialog(
      title: Text(_library.name(file)),
      content: SizedBox(width: 560, child: SingleChildScrollView(
        child: SelectableText([
          '${S.t('Ubicación')}\n${info.path}',
          '${S.t('Tamaño')}\n${info.size} · ${info.bytes} bytes',
          '${S.t('Formato')}\n${S.t(info.format)}',
          '${S.t('Capacidades')}\n${S.t(info.capabilities)}',
          '${S.t('Motor')}\n${S.t(info.engine)}',
          if(_compatibility[file.path]!=null)...[
            S.t(_compatibility[file.path]!.reason),
            '${S.t('RAM estimada')}: ${ModelCompatibility.bytes(_compatibility[file.path]!.estimatedBytes)}',
            '${S.t('RAM disponible')}: ${ModelCompatibility.bytes(_compatibility[file.path]!.availableBytes)}',
            S.t('Estimación orientativa, no garantiza que el modelo cargue.'),
          ],
          for (final entry in info.metadata.entries) '${S.t(entry.key)}\n${entry.key=='Lectura'?S.t(entry.value):entry.value}',
        ].join('\n\n')),
      )),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(S.t('Cerrar')))],
    ));
  }

  Future<void> _showRemote(Map<String, dynamic> model) async {
    final name = model['name'] as String;
    final info = await widget.runtime.request('/api/show', method: 'POST', body: {'model': name});
    if (!mounted) return;
    await showDialog<void>(context: context, builder: (context) => AlertDialog(
      title: Text(name),
      content: SingleChildScrollView(child: SelectableText([
        '${S.t('Ubicación')}\nMotor Ollama: ${widget.runtime.address}\n${S.t('La API no informa la ruta física.')}',
        '${S.t('Tamaño')}\n${((model['size'] as num? ?? 0) / 1000000000).toStringAsFixed(2)} GB',
        '${S.t('Formato')}\n${info['details']?['format'] ?? 'No informado'}',
        '${S.t('Arquitectura')}\n${info['details']?['family'] ?? 'No informada'}',
        '${S.t('Cuantización')}\n${info['details']?['quantization_level'] ?? 'No informada'}',
        '${S.t('Capacidades')}\n${(info['capabilities'] as List? ?? []).join(', ')}',
        '${S.t('Motor')}\n${S.t('Ollama conectado')}',
      ].join('\n\n'))),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(S.t('Cerrar')))],
    ));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(S.t('Biblioteca de modelos'))),
    body: ListView(padding: const EdgeInsets.all(24), children: [
      Text(S.t(_status)),
      SizedBox(height: 12),
      Text('GGUF · CPU · ${S.t('Contexto configurado')}: ${AppSettings.instance.get<int>('context')}'),
      if (_busy) LinearProgressIndicator(),
      Wrap(spacing: 8, children: [
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _run(() async {
            final selected = await FilePicker.platform.pickFiles();
            final path = selected?.files.single.path;
            if (path == null) return;
            await _library.import(path);
            await _refresh();
            if (mounted) setState(() => _status = 'Modelo importado. Selecciona Cargar para usarlo.');
          }),
          icon: Icon(Icons.file_open_outlined),
          label: Text(S.t('Importar GGUF')),
        ),
        TextButton(onPressed: _busy ? null : () => _run(_refresh), child: Text(S.t('Actualizar'))),
        TextButton(
          onPressed: _busy ? null : () => _run(() async {
            await widget.runtime.unloadLocal();
            if (mounted) setState(() => _status = 'Modelo liberado de la memoria.');
          }),
          child: Text(S.t('Liberar memoria')),
        ),
      ]),
      if (_files.isEmpty && !_busy)
        ListTile(title: Text(S.t('Descarga un GGUF desde Hugging Face o importa uno.'))),
      if (_files.isNotEmpty) ListTile(title: Text(S.t('En este dispositivo'))),
      for (final file in _files)
        ListTile(
          onTap: () => _showDetails(file),
          title: Text(_library.name(file)),
          subtitle: Text([
            '${_details[file.path]?.size ?? S.t('Tamaño pendiente')} · ${_details[file.path]?.format ?? 'GGUF'}',
            !_library.singleFile(file) ? S.t('Modelo dividido: requiere todos sus componentes')
              : widget.runtime.localPath == file.path && widget.runtime.useLocal
                ? S.t('Seleccionado para el chat') : S.t('Disponible en el dispositivo'),
            S.t(_details[file.path]?.capabilities ?? 'Capacidades por comprobar'),
            if(_compatibility[file.path]!=null)S.t(_compatibility[file.path]!.reason),
          ].join('\n')),
          trailing: Row(mainAxisSize:MainAxisSize.min,children:[
            IconButton(tooltip:S.t('Eliminar del equipo'),icon:const Icon(Icons.delete_outline),onPressed:_busy?null:()=>_run(()async{
              if(await deleteLocalModel(context,widget.runtime,file)){await _refresh();if(mounted)setState(()=>_status='IA eliminada del equipo.');}
            })),
            FilledButton(
            onPressed: _busy || !_library.singleFile(file) || !file.path.toLowerCase().endsWith('.gguf') || _compatibility[file.path]?.blocked==true ? null : () => _run(() async {
              final check=_compatibility[file.path];
              if(check?.state=='warning'){
                final accepted=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(S.t('Revisar memoria antes de cargar')),content:Text(S.t(check!.reason)),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(S.t('Cancelar'))),TextButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(S.t('Intentar cargar')))]));
                if(accepted!=true||!mounted)return;
              }
              setState(() => _status = S.f('Cargando {name}…',{'name':_library.name(file)}));
              await widget.runtime.selectLocal(file.path);
              if (mounted) setState(() => _status = 'Listo. Regresa al chat para conversar sin conexión.');
            }),
            child: Text(S.t('Cargar')),
          ),]),
        ),
      if (_remoteStatus != null) ListTile(title: Text(S.t(_remoteStatus!))),
      if (_remote.isNotEmpty) ...[
        Divider(),
        ListTile(title: Text(S.t('En el motor conectado')),
          subtitle: Text(widget.runtime.address)),
        for (final model in _remote)
          ListTile(
            leading: Icon(Icons.computer_outlined),
            title: Text(model['name'] as String),
            subtitle: Text('${((model['size'] as num? ?? 0) / 1000000000).toStringAsFixed(2)} GB · Ollama'),
            trailing: Icon(Icons.info_outline),
            onTap: _busy ? null : () => _run(() => _showRemote(model)),
          ),
      ],
    ]),
  );
}
