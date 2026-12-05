import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    return MenuBar(style: const MenuStyle(
      elevation: WidgetStatePropertyAll(0),
      backgroundColor: WidgetStatePropertyAll(Colors.transparent),
      padding: WidgetStatePropertyAll(EdgeInsets.zero),
    ), children: [
      SubmenuButton(menuChildren: [
        item('Nuevo chat', WorkspaceCommand.newChat, shortcut: 'Ctrl+N'),
        item('Importar conversación', WorkspaceCommand.importChat),
        item('Exportar conversación', WorkspaceCommand.exportChat),
        const Divider(),
        item('Configuración', WorkspaceCommand.settings, shortcut: 'Ctrl+,'),
        const Divider(),
        MenuItemButton(onPressed: () => widget.onWindow('close'), child: Text(ShellStrings.t('Cerrar'))),
      ], child: Text(ShellStrings.t('Archivo'))),
      SubmenuButton(menuChildren: [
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
      ], child: Text(ShellStrings.t('Edición'))),
      SubmenuButton(menuChildren: [
        item('Mostrar u ocultar panel lateral', WorkspaceCommand.sidebar, shortcut: 'Ctrl+Shift+S'),
        item('Documentos y contexto', WorkspaceCommand.references),
        item('Inicio', WorkspaceCommand.home), item('Modo Agente', WorkspaceCommand.agent),
        const Divider(),
        MenuItemButton(onPressed: () => widget.onWindow('fullscreen'),
          trailingIcon: const Text('F11'), child: Text(ShellStrings.t('Pantalla completa'))),
      ], child: Text(ShellStrings.t('Ver'))),
      SubmenuButton(menuChildren: [item('Ayuda', WorkspaceCommand.help)], child: Text(ShellStrings.t('Ayuda'))),
    ]);
  }
}
