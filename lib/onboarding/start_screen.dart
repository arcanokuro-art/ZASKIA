import 'package:flutter/material.dart';
import '../workspace/projects_screen.dart';

/// First-use guidance lives on Home, without a separate setup wall.
class StartScreen extends StatelessWidget {
  const StartScreen({super.key});
  @override Widget build(BuildContext context)=>const ProjectsScreen();
}
