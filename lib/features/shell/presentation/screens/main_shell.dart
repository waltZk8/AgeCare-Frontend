import 'package:flutter/material.dart';
import 'dashboard_screen.dart';

/// Inicio móvil conectado. Los módulos se habilitan al completar su integración.
class MainShell extends StatelessWidget {
  final bool showCircleList;
  const MainShell({super.key, this.showCircleList = false});
  @override
  Widget build(BuildContext context) =>
      DashboardScreen(showCircleList: showCircleList);
}
