import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../notifications/phone_setup_screen.dart';
import 'package:go_router/go_router.dart';
import 'accessibility_preferences.dart';
import '../../core/domain/enums.dart';
import '../auth/presentation/providers/session_provider.dart';
import '../console/console_catalog.dart';
import '../console/console_content.dart';
import '../console/console_flags.dart';
import '../marketplace/caregiver_plan_screen.dart';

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
    final accountHolder = user != null && !user.isAssisted;
    final showsArticles = accountHolder &&
        [RoleType.family, RoleType.caregiver].contains(profile);
    final showsPlans = accountHolder && profile != RoleType.elder;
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
                              subtitle:
                                  const Text('Revisar un código de invitación'),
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
                    if (consoleScreensEnabled)
                      ListTile(
                        leading: const Icon(Icons.description_outlined),
                        title: const Text('Términos de uso'),
                        onTap: () => context.push('/terms'),
                      ),
                    // Aparecen solo cuando la consola publicó algo.
                    if (showsPlans &&
                        (ref
                                .watch(consoleFeedProvider(consolePlansQuery))
                                .valueOrNull
                                ?.isNotEmpty ??
                            false))
                      ListTile(
                        leading: const Icon(Icons.sell_outlined),
                        title: const Text('Planes y precios'),
                        onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                                builder: (_) => const PlansScreen())),
                      ),
                    if (showsArticles &&
                        (ref
                                .watch(
                                    consoleFeedProvider(consoleProductsQuery))
                                .valueOrNull
                                ?.isNotEmpty ??
                            false))
                      ListTile(
                        leading: const Icon(Icons.shopping_bag_outlined),
                        title: const Text('Artículos recomendados'),
                        onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                                builder: (_) => const ProductsScreen())),
                      ),
                    if (consoleScreensEnabled)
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
                    if ((receivesPhoneNotices(profile) ||
                            profile == RoleType.doctor) &&
                        user?.canUseCircle == true)
                      ListTile(
                        leading: const Icon(Icons.alarm_outlined),
                        title: const Text('Estado de avisos'),
                        subtitle: const Text('Preparar este teléfono'),
                        onTap: () => context.push(phoneSetupLocation(null)),
                      ),
                    if ([RoleType.family, RoleType.caregiver].contains(profile))
                      ListTile(
                          leading:
                              const Icon(Icons.volunteer_activism_outlined),
                          title: const Text('Cuidadoras y cuidadores'),
                          subtitle:
                              const Text('Perfiles de servicios y consultas'),
                          onTap: () => context.push('/marketplace')),
                    if (profile == RoleType.caregiver)
                      ListTile(
                          leading: const Icon(Icons.workspace_premium_outlined),
                          title: const Text('Mi plan'),
                          subtitle: const Text(
                              'Gratis y premium, sin cobros en la app'),
                          onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                  builder: (_) =>
                                      const CaregiverPlanScreen()))),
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
