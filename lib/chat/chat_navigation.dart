import '../localization/strings.dart';
import 'package:flutter/material.dart';

import '../workspace/project_store.dart';
import 'conversation_menu.dart';

class ChatNavigation extends StatelessWidget {
  const ChatNavigation({
    super.key,
    required this.onNewChat,
    required this.onOpenPage,
    required this.projects,
    required this.activeId,
    required this.onSelect,
    required this.onAction,
    this.homeSelected=false,
  });

  final bool homeSelected;
  final VoidCallback onNewChat;
  final ValueChanged<String> onOpenPage;
  final List<Project> projects;
  final String? activeId;
  final ValueChanged<Project> onSelect;
  final void Function(Project, ConversationAction) onAction;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colors.surfaceContainer,
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
          children: [
            Padding(padding:const EdgeInsets.fromLTRB(12,4,12,20),child:Text('ZASKIA',style:Theme.of(context).textTheme.titleSmall?.copyWith(letterSpacing:1.2))),
            for(final entry in const <(String,IconData)>[('Inicio',Icons.home_outlined),('Mis IA',Icons.auto_awesome_outlined),('Descargas',Icons.download_outlined),('Ajustes',Icons.settings_outlined)])
              ListTile(leading:Icon(entry.$2,size:21),title:Text(S.t(entry.$1)),
                selected:entry.$1=='Inicio'&&homeSelected,
                selectedTileColor:colors.surfaceContainerHighest,
                shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12)),onTap:()=>onOpenPage(entry.$1)),
            const Divider(height:32),
            TextButton.icon(
              onPressed: onNewChat,
              icon: Icon(Icons.add_comment_outlined),
              label: Text(S.t('Nuevo chat')),
              style: TextButton.styleFrom(
                alignment: Alignment.centerLeft,
                minimumSize: Size(0, 48),
              ),
            ),
            if (projects.isNotEmpty) ...[
              Padding(
                padding: EdgeInsets.fromLTRB(12, 18, 12, 6),
                child: Text(S.t('Conversaciones')),
              ),
              for (final project in projects.where((item) => !item.archived && item.folder == null))
                _conversation(context, project),
              for (final folder in projects.where((item) => !item.archived)
                  .map((item) => item.folder).nonNulls.toSet())
                ExpansionTile(
                  key: PageStorageKey(folder),
                  leading: Icon(Icons.folder_outlined),
                  title: Text(folder),
                  initiallyExpanded: projects.any((item) => item.id == activeId && item.folder == folder),
                  children: [
                    for (final project in projects.where((item) => !item.archived && item.folder == folder))
                      _conversation(context, project),
                  ],
                ),
              if (projects.any((item) => item.archived))
                ExpansionTile(
                  leading: Icon(Icons.archive_outlined),
                  title: Text(S.t('Archivados')),
                  children: [
                    for (final project in projects.where((item) => item.archived))
                      _conversation(context, project),
                  ],
                ),
              Divider(height: 28),
            ] else
              SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
  Widget _conversation(BuildContext context, Project project) => ListTile(
    dense: true,
    selected: project.id == activeId && !homeSelected,
    selectedTileColor: Theme.of(context).colorScheme.surfaceContainerHighest,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    leading: project.locked ? Icon(Icons.lock_outline, size: 16)
      : project.pinned ? Icon(Icons.push_pin_outlined, size: 16) : null,
    title: Text(project.name, maxLines: 1, overflow: TextOverflow.ellipsis),
    onTap: () => onSelect(project),
    trailing: ConversationMenu(
      project: project,
      onAction: (action) => onAction(project, action),
    ),
  );
}
