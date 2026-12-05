import 'package:flutter/material.dart';
import 'shell_strings.dart';
import 'workspace_commands.dart';

/// Desktop menus expose only operations implemented by ZASKIA.
class DesktopMenus extends StatefulWidget {
  const DesktopMenus({super.key, required this.onWindow});
  final ValueChanged<String> onWindow;
  @override
  State<DesktopMenus> createState() => _DesktopMenusState();
}
class _DesktopMenusState extends State<DesktopMenus> {
  final _controllers = <String, MenuController>{};
  final _focusNodes = <String, FocusNode>{};
  String? _opened;
  Widget _menu(String title, List<Widget> children) {
    final controller = _controllers.putIfAbsent(title, MenuController.new);
    final focus = _focusNodes.putIfAbsent(title, FocusNode.new);
    return MenuAnchor(controller: controller, childFocusNode: focus,
      style: const MenuStyle(alignment: AlignmentDirectional.bottomStart),
      onOpen: () { debugPrint('ZASKIA menu opened: $title'); _opened = title; },
      onClose: () { debugPrint('ZASKIA menu closed: $title'); if (_opened == title) _opened = null; },
      menuChildren: children,
      builder: (context, controller, child) => MouseRegion(
        onEnter: (_) {
          if (_opened != null && _opened != title) {
            _controllers[_opened]?.close();
            controller.open();
          }
        },
        child: TextButton(focusNode: focus,
          style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.onSurface,
            shape: const RoundedRectangleBorder(), padding: const EdgeInsets.symmetric(horizontal: 14)),
          onPressed: () {
            debugPrint('ZASKIA menu pressed: $title; open=${controller.isOpen}');
            if (controller.isOpen) { controller.close(); }
            else { _controllers[_opened]?.close(); controller.open(); }
          },
          child: Text(ShellStrings.t(title)),
        ),
      ),
    );
  }
  BuildContext? _editingContext;
  void _rememberEditor() {
    final focus = FocusManager.instance.primaryFocus?.context;
    if (focus?.findAncestorStateOfType<EditableTextState>() != null) _editingContext = focus;
  }
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_rememberEditor);
  }
  @override
  void dispose() {
    FocusManager.instance.removeListener(_rememberEditor);
    for (final focus in _focusNodes.values) { focus.dispose(); }
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final commands = WorkspaceCommands.instance;
    Widget item(String text, WorkspaceCommand command, {String? shortcut}) => MenuItemButton(
      onPressed: () => commands.run(command),
      trailingIcon: shortcut == null ? null : Text(shortcut,
        style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      child: Text(ShellStrings.t(text)));
    return Row(mainAxisSize: MainAxisSize.min, children: [
      _menu('Archivo', [
        item('Nuevo chat', WorkspaceCommand.newChat, shortcut: 'Ctrl+N'),
        item('Importar conversación', WorkspaceCommand.importChat),
        item('Exportar conversación', WorkspaceCommand.exportChat),
        const Divider(),
        item('Configuración', WorkspaceCommand.settings, shortcut: 'Ctrl+,'),
        const Divider(),
        MenuItemButton(onPressed: () => widget.onWindow('close'), child: Text(ShellStrings.t('Cerrar'))),
      ]),
      _menu('Edición', [
        for (final edit in <(String, Intent)>[
          ('Deshacer', const UndoTextIntent(SelectionChangedCause.keyboard)),
          ('Rehacer', const RedoTextIntent(SelectionChangedCause.keyboard)),
          ('Cortar', const CopySelectionTextIntent.cut(SelectionChangedCause.keyboard)),
          ('Copiar', CopySelectionTextIntent.copy),
          ('Pegar', const PasteTextIntent(SelectionChangedCause.keyboard)),
          ('Seleccionar todo', const SelectAllTextIntent(SelectionChangedCause.keyboard)),
        ]) MenuItemButton(onPressed: () {
          final focus = _editingContext;
          if (focus != null && focus.mounted) Actions.maybeInvoke(focus, edit.$2);
        }, child: Text(ShellStrings.t(edit.$1))),
        const Divider(), item('Buscar en conversación', WorkspaceCommand.search, shortcut: 'Ctrl+F'),
      ]),
      _menu('Ver', [
        item('Mostrar u ocultar panel lateral', WorkspaceCommand.sidebar, shortcut: 'Ctrl+Shift+S'),
        item('Documentos y contexto', WorkspaceCommand.references),
        item('Inicio', WorkspaceCommand.home), item('Modo Agente', WorkspaceCommand.agent),
        const Divider(),
        MenuItemButton(onPressed: () => widget.onWindow('fullscreen'),
          trailingIcon: const Text('F11'), child: Text(ShellStrings.t('Pantalla completa'))),
      ]),
      _menu('Ayuda', [item('Ayuda', WorkspaceCommand.help)]),
    ]);
  }
}
