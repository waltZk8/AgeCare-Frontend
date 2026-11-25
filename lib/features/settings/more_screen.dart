import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'accessibility_preferences.dart';
import '../../core/domain/enums.dart';
import '../auth/presentation/providers/session_provider.dart';

class MoreScreen extends ConsumerWidget {
  final bool embedded;
  final VoidCallback? onCircle;
  final VoidCallback? onAgenda;
  final bool showPreferences;
  const MoreScreen(
      {super.key,
      this.embedded = false,
      this.onCircle,
      this.onAgenda,
      this.showPreferences = false});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(accessibilityProvider);
    final user = ref.watch(sessionProvider).valueOrNull;
    final profile = user?.profile;
    final background = SectionTone.circle.background(context);
    final body = Material(
        color: background,
        child: Center(
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(padding: const EdgeInsets.all(20), children: [
                  Text(showPreferences ? '⚙️  Configuración' : 'Más',
                      style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 16),
                  if (!showPreferences) ...[
                    Text('Cuenta y círculo',
                        style: Theme.of(context).textTheme.titleSmall),
                    Card(
                        color: SectionTone.circle.tint(context),
                        child: Column(children: [
                          ListTile(
                              leading: const Icon(Icons.person_outline),
                              title: const Text('Mi perfil'),
                              subtitle: Text(user?.isAssisted == true
                                  ? 'Perfil y sesión'
                                  : 'Perfil, correo y sesión'),
                              onTap: () => context.push('/account')),
                          ListTile(
                              leading: const Icon(Icons.group_outlined),
                              title: Text(
                                  embedded ? 'Mi círculo' : 'Mis círculos'),
                              subtitle: const Text('Integrantes y acceso'),
                              onTap: onCircle ??
                                  () => context.go('/shell?circles=1')),
                          if (onAgenda != null)
                            ListTile(
                              key: const Key('settings-agenda'),
                              leading:
                                  const Icon(Icons.calendar_month_outlined),
                              title: const Text('Agenda'),
                              subtitle: const Text('Actividades de tu círculo'),
                              onTap: onAgenda,
                            ),
                          if (user?.isAssisted != true)
                            ListTile(
                              leading:
                                  const Icon(Icons.mark_email_unread_outlined),
                              title: const Text('Aceptar invitación'),
                              subtitle: const Text(
                                  'Revisar un código o enlace recibido'),
                              onTap: () => context.push('/invitation'),
                            ),
                        ])),
                    Card(
                      color: SectionTone.chat.tint(context),
                      child: ListTile(
                        leading: const Icon(Icons.tune_outlined),
                        title: const Text('Configuración'),
                        subtitle:
                            const Text('Colores, modo oscuro y accesibilidad'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.push('/settings'),
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (const bool.fromEnvironment('ENABLE_CONSOLE_PILOT'))
                      ListTile(
                        leading: const Icon(Icons.description_outlined),
                        title: const Text('Términos de uso'),
                        onTap: () => context.push('/terms'),
                      ),
                    if (const bool.fromEnvironment('ENABLE_CONSOLE_PILOT'))
                      ListTile(
                        leading: const Icon(Icons.support_agent),
                        title: const Text('Soporte'),
                        onTap: () => context.push('/support'),
                      ),
                    ListTile(
                        leading: const Icon(Icons.notifications_outlined),
                        title: const Text('Avisos'),
                        subtitle:
                            const Text('Bandeja de novedades de tus círculos'),
                        onTap: () => context.push('/notifications')),
                    if ([RoleType.family, RoleType.caregiver].contains(profile))
                      ListTile(
                          leading:
                              const Icon(Icons.volunteer_activism_outlined),
                          title: const Text('Cuidadoras y cuidadores'),
                          subtitle:
                              const Text('Perfiles de servicios y consultas'),
                          onTap: () => context.push('/marketplace')),
                  ] else ...[
                    const SizedBox(height: 16),
                    Text('🎨  Apariencia',
                        style: Theme.of(context).textTheme.titleLarge),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final accent in AgeCareAccent.values)
                        ChoiceChip(
                          label: Text(accent.label),
                          selected: prefs.accent == accent,
                          onSelected: (_) => ref
                              .read(accessibilityProvider.notifier)
                              .update(accent: accent),
                        ),
                    ]),
                    SwitchListTile(
                      key: const Key('appearance-dark'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Modo oscuro'),
                      value: prefs.darkMode,
                      onChanged: (v) => ref
                          .read(accessibilityProvider.notifier)
                          .update(darkMode: v),
                    ),
                    const Divider(height: 32),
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
                        subtitle:
                            const Text('Refuerza los textos y contornos.'),
                        value: prefs.highContrast,
                        onChanged: (v) => ref
                            .read(accessibilityProvider.notifier)
                            .update(contrast: v)),
                    if (prefs.error != null)
                      Semantics(liveRegion: true, child: Text(prefs.error!)),
                  ],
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
    return embedded
        ? body
        : Scaffold(
            backgroundColor: background,
            appBar: AppBar(
                backgroundColor: background,
                title: Text(showPreferences ? 'Configuración' : 'Más')),
            body: body,
          );
  }
}
