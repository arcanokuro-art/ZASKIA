import '../localization/strings.dart';
import 'package:flutter/material.dart';
import '../workspace/project_store.dart';
import 'conversation_menu.dart';

/// Compact application rail plus a dedicated conversation browser.
class ChatNavigation extends StatelessWidget {
  const ChatNavigation({super.key,required this.onNewChat,required this.onOpenPage,
    required this.projects,required this.activeId,required this.onSelect,
    required this.onAction,this.homeSelected=false});
  final bool homeSelected;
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
  Widget _destination(BuildContext context,String title,IconData icon){
    final colors=Theme.of(context).colorScheme;
    final selected=title=='Inicio'&&homeSelected;
    return Padding(padding:const EdgeInsets.symmetric(vertical:3,horizontal:5),child:Tooltip(
      message:S.t(title),child:Material(color:selected?colors.surfaceContainerHighest:Colors.transparent,
      borderRadius:BorderRadius.circular(10),child:InkWell(borderRadius:BorderRadius.circular(10),
      onTap:()=>onOpenPage(title),child:Padding(padding:const EdgeInsets.symmetric(vertical:10),
      child:Column(children:[Icon(icon,size:21,color:selected?colors.onSurface:colors.onSurfaceVariant),
        const SizedBox(height:5),Text(S.t(title),maxLines:1,overflow:TextOverflow.ellipsis,
        style:TextStyle(fontSize:10,fontWeight:selected?FontWeight.w600:FontWeight.w400,color:colors.onSurfaceVariant))]))))));
  }
  @override Widget build(BuildContext context){
    final colors=Theme.of(context).colorScheme;
    return ColoredBox(color:colors.surfaceContainer,child:SafeArea(child:Row(children:[
      SizedBox(width:68,child:Column(children:[
        const Padding(padding:EdgeInsets.symmetric(vertical:20),child:Text('Z',style:TextStyle(fontWeight:FontWeight.w900,fontSize:26,fontStyle:FontStyle.italic))),
        Expanded(child:SingleChildScrollView(child:Column(children:[
          _destination(context,'Inicio',Icons.home_outlined),
          _destination(context,'Mis IA',Icons.auto_awesome_outlined),
          _destination(context,'Descargas',Icons.downloading_outlined),
        ]))),
        _destination(context,'Ajustes',Icons.tune_rounded),
        const SizedBox(height:10),
      ])),
      VerticalDivider(width:1,thickness:1,color:colors.outline.withValues(alpha:0.12)),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Padding(padding:const EdgeInsets.fromLTRB(16,18,8,12),child:Row(children:[
          Expanded(child:Text('ZASKIA',style:Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight:FontWeight.w700,letterSpacing:0.8))),
          IconButton(tooltip:S.t('Buscar conversaciones'),onPressed:()=>_search(context),icon:const Icon(Icons.search_rounded,size:20)),
        ])),
        Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:OutlinedButton.icon(
          onPressed:onNewChat,icon:const Icon(Icons.edit_square,size:17),label:Text(S.t('Nuevo chat')),
          style:OutlinedButton.styleFrom(alignment:Alignment.centerLeft,padding:const EdgeInsets.symmetric(horizontal:12,vertical:15),
            backgroundColor:colors.surface,side:BorderSide(color:colors.outline.withValues(alpha:0.18)),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(10))))),
        Padding(padding:const EdgeInsets.fromLTRB(16,24,12,8),child:Text(S.t('Conversaciones'),style:TextStyle(fontSize:11,fontWeight:FontWeight.w600,color:colors.onSurfaceVariant))),
        Expanded(child:ListView(padding:const EdgeInsets.fromLTRB(8,0,8,16),children:[
          for(final project in projects.where((p)=>!p.archived&&p.folder==null))_conversation(context,project),
          for(final folder in projects.where((p)=>!p.archived).map((p)=>p.folder).nonNulls.toSet())
            ExpansionTile(key:PageStorageKey(folder),leading:const Icon(Icons.folder_outlined,size:18),title:Text(folder),
              initiallyExpanded:projects.any((p)=>p.id==activeId&&p.folder==folder),
              children:[for(final p in projects.where((p)=>!p.archived&&p.folder==folder))_conversation(context,p)]),
          if(projects.any((p)=>p.archived))ExpansionTile(leading:const Icon(Icons.archive_outlined,size:18),title:Text(S.t('Archivados')),
            children:[for(final p in projects.where((p)=>p.archived))_conversation(context,p)]),
        ])),
      ])),
    ])));
  }
  Widget _conversation(BuildContext context,Project project)=>ListTile(
    dense:true,contentPadding:const EdgeInsets.only(left:10,right:2),
    selected:project.id==activeId&&!homeSelected,
    selectedTileColor:Theme.of(context).colorScheme.surfaceContainerHighest,
    shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(8)),
    leading:project.locked?const Icon(Icons.lock_outline,size:15):project.pinned?const Icon(Icons.push_pin_outlined,size:15):null,
    title:Text(project.name,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:13)),
    onTap:()=>onSelect(project),trailing:ConversationMenu(project:project,onAction:(action)=>onAction(project,action)));
}
class _HistorySearch extends SearchDelegate<Project?>{
  _HistorySearch({required this.projects,required String label}):super(searchFieldLabel:label);
  final List<Project> projects;
  @override List<Widget> buildActions(BuildContext context)=>[IconButton(tooltip:S.t('Limpiar'),onPressed:(){query='';},icon:const Icon(Icons.close))];
  @override Widget buildLeading(BuildContext context)=>IconButton(tooltip:S.t('Volver'),onPressed:()=>close(context,null),icon:const Icon(Icons.arrow_back));
  Widget _results(BuildContext context){
    final matches=projects.where((p)=>p.name.toLowerCase().contains(query.trim().toLowerCase())).toList();
    if(matches.isEmpty)return Center(child:Text(S.t('No se encontraron conversaciones.')));
    return ListView(children:[for(final p in matches)ListTile(
      leading:Icon(p.locked?Icons.lock_outline:p.archived?Icons.archive_outlined:Icons.chat_bubble_outline),
      title:Text(p.name),onTap:()=>close(context,p))]);
  }
  @override Widget buildResults(BuildContext context)=>_results(context);
  @override Widget buildSuggestions(BuildContext context)=>_results(context);
}
