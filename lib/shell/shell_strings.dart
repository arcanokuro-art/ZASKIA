import '../localization/strings.dart';
import '../settings/app_settings.dart';

class ShellStrings {
  static String t(String key) => values[AppSettings.instance.get<String>('language')]?[key] ?? S.t(key);
  static const values = <String, Map<String, String>>{
  "en": {
    "Archivo": "File",
    "Edición": "Edit",
    "Ver": "View",
    "Ayuda": "Help",
    "Agente": "Agent",
    "Mostrar u ocultar panel lateral": "Toggle sidebar",
    "Pantalla completa": "Fullscreen",
    "Deshacer": "Undo",
    "Rehacer": "Redo",
    "Cortar": "Cut",
    "Copiar": "Copy",
    "Pegar": "Paste",
    "Seleccionar todo": "Select all"
  },
  "fr": {
    "Archivo": "Fichier",
    "Edición": "Édition",
    "Ver": "Affichage",
    "Ayuda": "Aide",
    "Agente": "Agent",
    "Mostrar u ocultar panel lateral": "Afficher ou masquer le panneau latéral",
    "Pantalla completa": "Plein écran",
    "Deshacer": "Annuler",
    "Rehacer": "Rétablir",
    "Cortar": "Couper",
    "Copiar": "Copier",
    "Pegar": "Coller",
    "Seleccionar todo": "Tout sélectionner"
  },
  "zh": {
    "Archivo": "文件",
    "Edición": "编辑",
    "Ver": "视图",
    "Ayuda": "帮助",
    "Agente": "智能体",
    "Mostrar u ocultar panel lateral": "显示或隐藏侧边栏",
    "Pantalla completa": "全屏",
    "Deshacer": "撤销",
    "Rehacer": "重做",
    "Cortar": "剪切",
    "Copiar": "复制",
    "Pegar": "粘贴",
    "Seleccionar todo": "全选"
  },
  "ja": {
    "Archivo": "ファイル",
    "Edición": "編集",
    "Ver": "表示",
    "Ayuda": "ヘルプ",
    "Agente": "エージェント",
    "Mostrar u ocultar panel lateral": "サイドバーの表示を切り替え",
    "Pantalla completa": "全画面表示",
    "Deshacer": "元に戻す",
    "Rehacer": "やり直す",
    "Cortar": "切り取り",
    "Copiar": "コピー",
    "Pegar": "貼り付け",
    "Seleccionar todo": "すべて選択"
  },
  "ko": {
    "Archivo": "파일",
    "Edición": "편집",
    "Ver": "보기",
    "Ayuda": "도움말",
    "Agente": "에이전트",
    "Mostrar u ocultar panel lateral": "사이드바 표시 전환",
    "Pantalla completa": "전체 화면",
    "Deshacer": "실행 취소",
    "Rehacer": "다시 실행",
    "Cortar": "잘라내기",
    "Copiar": "복사",
    "Pegar": "붙여넣기",
    "Seleccionar todo": "모두 선택"
  }
};
}
