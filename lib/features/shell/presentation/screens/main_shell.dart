import 'package:flutter/material.dart';
import 'dashboard_screen.dart';

/// Inicio móvil conectado. Los módulos se habilitan al completar su integración.
class MainShell extends StatelessWidget {
  const MainShell({super.key});
  @override
  Widget build(BuildContext context) => const DashboardScreen();
}
