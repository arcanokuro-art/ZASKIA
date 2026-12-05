import '../branding/brand.dart';
import '../localization/strings.dart';
import 'package:flutter/material.dart';
import '../workspace/project_store.dart';
import '../workspace/local_search.dart';
import 'conversation_menu.dart';
import '../shell/workspace_rail.dart';

/// Compact application rail plus a dedicated conversation browser.
class ChatNavigation extends StatelessWidget {
  const ChatNavigation({super.key,required this.onNewChat,required this.onOpenPage,
    required this.projects,required this.activeId,required this.onSelect,
    required this.onAction,this.homeSelected=false,this.agentSelected=false});
  final bool homeSelected;
  final bool agentSelected;
  final VoidCallback onNewChat;
  final ValueChanged<String> onOpenPage;
  final List<Project> projects;
  final String? activeId;
  final ValueChanged<Project> onSelect;
  final void Function(Project,ConversationAction) onAction;

  Future<void> _search(BuildContext context)async{
    final selected=await showSearch<Project?>(context:context,
      delegate:_HistorySearch(projects:projects,label:S.t('Buscar conversaciones')));
    if(selected!=null)onSelect(selected);
  }
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final open = projects.where((project) => !project.archived).toList();
    final folders = open.map((project) => project.folder).nonNulls.toSet();
    final archived = projects.where((project) => project.archived).toList();
    return Row(children: [
      WorkspaceRail(onOpen: onOpenPage, agent: agentSelected),
      Expanded(child: DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        border: Border(right: BorderSide(color: theme.dividerColor)),
      ),
      child: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 10, 12),
            child: Row(children: [
              const Expanded(child: Align(alignment: Alignment.centerLeft, child: BrandWordmark(width: 104))),
              IconButton(
                tooltip: S.t('Buscar conversaciones'),
                onPressed: () => _search(context),
                icon: const Icon(Icons.search_rounded),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: FilledButton.tonalIcon(
              onPressed: onNewChat,
              icon: const Icon(Icons.add),
              label: Text(S.t('Nuevo chat')),
            ),
          ),
          Expanded(child: ListView(
            padding: const EdgeInsets.fromLTRB(10, 14, 10, 16),
            children: [
              if (folders.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                  child: Text(S.t('Proyectos'), style: theme.textTheme.labelMedium),
                ),
                for (final folder in folders)
                  ExpansionTile(
                    key: PageStorageKey(folder),
                    leading: const Icon(Icons.folder_outlined, size: 18),
                    title: Text(folder),
                    initiallyExpanded: open.any((p) => p.id == activeId && p.folder == folder),
                    children: [
                      for (final project in open.where((p) => p.folder == folder))
                        _conversation(context, project),
                    ],
                  ),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
                child: Text(S.t('Conversaciones'), style: theme.textTheme.labelMedium),
              ),
              for (final project in open.where((p) => p.folder == null))
                _conversation(context, project),
              if (archived.isNotEmpty)
                ExpansionTile(
                  leading: const Icon(Icons.archive_outlined, size: 18),
                  title: Text(S.t('Archivados')),
                  children: [for (final project in archived) _conversation(context, project)],
                ),
            ],
          )),
        ]),
      ),
    )),
    ]);
  }
  Widget _conversation(BuildContext context,Project project)=>ListTile(
    dense:true,contentPadding:const EdgeInsets.only(left:10,right:2),
    selected:project.id==activeId&&!homeSelected&&!agentSelected,
    selectedTileColor:Theme.of(context).colorScheme.surfaceContainerHighest,
    shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(8)),
    leading:project.locked?const Icon(Icons.lock_outline,size:15):project.pinned?const Icon(Icons.push_pin_outlined,size:15):null,
    title:Text(project.name,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:14)),
    onTap:()=>onSelect(project),trailing:ConversationMenu(project:project,onAction:(action)=>onAction(project,action)));
}
class _HistorySearch extends SearchDelegate<Project?>{
  _HistorySearch({required this.projects,required String label}):super(searchFieldLabel:label);
  final List<Project> projects;
  @override List<Widget> buildActions(BuildContext context)=>[IconButton(tooltip:S.t('Limpiar'),onPressed:(){query='';},icon:const Icon(Icons.close))];
  @override Widget buildLeading(BuildContext context)=>IconButton(tooltip:S.t('Volver'),onPressed:()=>close(context,null),icon:const Icon(Icons.arrow_back));
  Widget _results(BuildContext context){
    final matches=projects.where((p)=>LocalSearch.contains(p.name, query.trim())).toList();
    if(matches.isEmpty)return Center(child:Text(S.t('No se encontraron conversaciones.')));
    return ListView(children:[for(final p in matches)ListTile(
      leading:Icon(p.locked?Icons.lock_outline:p.archived?Icons.archive_outlined:Icons.chat_bubble_outline),
      title:Text(p.name),onTap:()=>close(context,p))]);
  }
  @override Widget buildResults(BuildContext context)=>_results(context);
  @override Widget buildSuggestions(BuildContext context)=>_results(context);
}
