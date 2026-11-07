import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'accessibility_preferences.dart';
import '../../core/domain/enums.dart';
import '../auth/presentation/providers/session_provider.dart';

class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(accessibilityProvider);
    final profile = ref.watch(sessionProvider).valueOrNull?.profile;
    return Scaffold(
        appBar: AppBar(title: const Text('Más')),
        body: Center(
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(padding: const EdgeInsets.all(20), children: [
                  Text('Tu AgeCare',
                      style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 16),
                  Card(
                      child: Column(children: [
                    ListTile(
                        leading: const Icon(Icons.person_outline),
                        title: const Text('Mi cuenta'),
                        subtitle: const Text('Perfil, correo y sesión'),
                        onTap: () => context.push('/account')),
                    ListTile(
                        leading: const Icon(Icons.group_outlined),
                        title: const Text('Mis círculos'),
                        subtitle:
                            const Text('Elegir a la persona que acompañas'),
                        onTap: () => context.go('/shell')),
                  ])),
                  const SizedBox(height: 20),
                  ListTile(
                      leading: const Icon(Icons.notifications_outlined),
                      title: const Text('Avisos'),
                      subtitle:
                          const Text('Novedades y actividades de tus círculos'),
                      onTap: () => context.push('/notifications')),
                  if ([RoleType.family, RoleType.caregiver].contains(profile))
                    ListTile(
                        leading: const Icon(Icons.volunteer_activism_outlined),
                        title: const Text('Cuidadoras y cuidadores'),
                        subtitle:
                            const Text('Perfiles de servicios y consultas'),
                        onTap: () => context.push('/marketplace')),
                  Text('Accesibilidad',
                      style: Theme.of(context).textTheme.titleLarge),
                  const Text(
                      'Estas preferencias se guardan en este dispositivo. Se respeta un tamaño de texto mayor elegido en el sistema.'),
                  const SizedBox(height: 12),
                  const Text('Tamaño del texto'),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final scale in [1.0, 1.25, 1.5, 2.0])
                      ChoiceChip(
                          key: Key('text-scale-$scale'),
                          label: Text('${(scale * 100).round()} %'),
                          selected: prefs.scale == scale,
                          onSelected: (_) => ref
                              .read(accessibilityProvider.notifier)
                              .update(scale: scale))
                  ]),
                  SwitchListTile(
                      key: const Key('high-contrast'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Mayor contraste'),
                      subtitle: const Text('Refuerza los textos y contornos.'),
                      value: prefs.highContrast,
                      onChanged: (v) => ref
                          .read(accessibilityProvider.notifier)
                          .update(contrast: v)),
                  if (prefs.error != null)
                    Semantics(liveRegion: true, child: Text(prefs.error!)),
                  const Divider(height: 32),
                  Text('Acerca de AgeCare',
                      style: Theme.of(context).textTheme.titleLarge),
                  const Text(
                      'Un espacio para organizar el cuidado y mantener conectado al círculo de apoyo.'),
                  const SizedBox(height: 12),
                  const Text(
                      'AgeCare organiza información e indicaciones registradas. No prescribe tratamientos ni reemplaza a los profesionales de salud.'),
                  if (const bool.fromEnvironment('MOBILE_QA')) ...[
                    const SizedBox(height: 16),
                    const Card(
                        child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                                'AgeCare QA · Entorno de pruebas con cuentas y datos de demostración.'))),
                  ],
                ]))));
  }
}
