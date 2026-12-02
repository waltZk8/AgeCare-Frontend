import '../../../elder_pairing/family_connect.dart';
import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/domain/enums.dart';
import '../../../../core/network/api_exception.dart';
import '../../../auth/domain/session_user.dart';
import '../../../auth/presentation/providers/session_provider.dart';
import '../../../patients/presentation/providers/patients_providers.dart';
import '../../../patients/presentation/screens/patient_workspace_screen.dart';
import '../../../notifications/phone_setup_screen.dart';
import '../../../patients/presentation/screens/wellbeing_today.dart';

class DashboardScreen extends ConsumerWidget {
  final bool showCircleList;
  const DashboardScreen({super.key, this.showCircleList = false});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider).valueOrNull;
    final patients = ref.watch(myPatientsProvider);
    final page = ref.watch(patientPageProvider);
    final memberships = patients.asData?.value;
    final noticeCircle = memberships
        ?.where((circle) => receivesPhoneNotices(circle.role))
        .firstOrNull;
    if (user?.profile == RoleType.elder &&
        !showCircleList &&
        page == 1 &&
        memberships?.length == 1) {
      final circleId = memberships!.single.id;
      return PatientWorkspaceScreen(
          key: ValueKey(circleId), patientId: circleId);
    }
    final background = SectionTone.circle.background(context);
    final compactTitle = MediaQuery.sizeOf(context).width < 480 &&
        MediaQuery.textScalerOf(context).scale(22) > 30;
    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
          backgroundColor: background,
          title: Text(showCircleList
              ? 'Mis círculos'
              : (compactTitle ? 'Inicio' : 'AgeCare · Inicio')),
          actions: [
            IconButton(
                tooltip: 'Avisos',
                onPressed: () => context.push('/notifications'),
                icon: const Icon(Icons.notifications_outlined)),
            IconButton(
                tooltip: 'Más y accesibilidad',
                onPressed: () => context.push('/more'),
                icon: const Icon(Icons.more_horiz)),
            IconButton(
                tooltip: 'Mi cuenta',
                onPressed: () => context.push('/account'),
                icon: const Icon(Icons.person_outline)),
          ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: 0,
        onDestinationSelected: (index) {
          if (index == 1) context.push('/more');
        },
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.home_outlined), label: 'Inicio'),
          NavigationDestination(icon: Icon(Icons.more_horiz), label: 'Más'),
        ],
      ),
      body: SafeArea(
          child: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(myPatientsProvider);
          await ref.read(myPatientsProvider.future);
        },
        child: ListView(padding: const EdgeInsets.all(20), children: [
          if (user != null) ...[
            Text('Hola, ${user.fullName}',
                style: Theme.of(context).textTheme.headlineSmall),
            Text('Perfil ${user.profile.label}'),
            const SizedBox(height: 20),
          ],
          PhoneNoticeSummary(
              patient: noticeCircle?.id, circleName: noticeCircle?.fullName),
          Card(
              color: SectionTone.circle.tint(context),
              child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          const Icon(Icons.groups_outlined),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text('Mis círculos de cuidado',
                                style: Theme.of(context).textTheme.titleLarge),
                          ),
                        ]),
                        const SizedBox(height: 8),
                        const Text(
                            'Aquí aparecen los círculos a los que tienes acceso. Si te enviaron un código, puedes aceptar la invitación.'),
                      ]))),
          const SizedBox(height: 12),
          patients.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => Column(children: [
              Text(error is ApiException
                  ? error.message
                  : 'No pudimos consultar tus círculos. Intenta de nuevo.'),
              TextButton(
                  onPressed: () => ref.invalidate(myPatientsProvider),
                  child: const Text('Reintentar')),
            ]),
            data: (items) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!showCircleList &&
                      user?.profile == RoleType.family &&
                      items.any((p) => [
                            RoleType.family,
                            RoleType.caregiver,
                            RoleType.doctor
                          ].contains(p.role)))
                    WellbeingToday(
                        key: ValueKey(user?.id),
                        patients: items
                            .where((p) => [
                                  RoleType.family,
                                  RoleType.caregiver,
                                  RoleType.doctor
                                ].contains(p.role))
                            .toList()),
                  if (items.isEmpty)
                    Text(page == 1
                        ? user?.profile == RoleType.family
                            ? 'Todavía no tienes círculos. Crea uno o acepta una invitación.'
                            : 'Todavía no perteneces a un círculo. Pide al familiar responsable que te invite al correo de esta cuenta.'
                        : 'No hay más círculos en esta página.'),
                  for (final patient in items)
                    Card(
                        color: SectionTone.circle.tint(context),
                        child: ListTile(
                          key: Key('patient-${patient.id}'),
                          title: Text(patient.fullName),
                          subtitle: Text([
                            if (patient.age != null) '${patient.age} años',
                            patient.role?.label ?? 'Integrante'
                          ].join(' · ')),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => context.push('/patients/${patient.id}'),
                        )),
                  if (page > 1 || items.length == 20)
                    Wrap(
                        spacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          TextButton(
                              onPressed: page > 1
                                  ? () => ref
                                      .read(patientPageProvider.notifier)
                                      .state--
                                  : null,
                              child: const Text('Anterior')),
                          Text('Página $page'),
                          TextButton(
                              onPressed: items.length == 20
                                  ? () => ref
                                      .read(patientPageProvider.notifier)
                                      .state++
                                  : null,
                              child: const Text('Siguiente')),
                        ]),
                ]),
          ),
          const SizedBox(height: 20),
          if (user?.profile == RoleType.family)
            ElevatedButton(
                key: const Key('create-patient'),
                onPressed: () => context.push('/patients/create'),
                child: const Text('Crear círculo')),
          const SizedBox(height: 12),
          if (user?.profile == RoleType.family && user?.emailVerified == true)
            OutlinedButton.icon(
                onPressed: () => context.push(familyConnectPath),
                icon: const Icon(Icons.qr_code_scanner),
                label:
                    const Text('Agregar a mi familiar mayor (escanear su QR)')),
          OutlinedButton(
              onPressed: () => context.push('/invitation'),
              child: const Text('Aceptar una invitación')),
          if (user?.profile == RoleType.family ||
              user?.profile == RoleType.caregiver) ...[
            const SizedBox(height: 16),
            Card(
              color: SectionTone.photos.tint(context),
              child: ListTile(
                leading: const Icon(Icons.volunteer_activism_outlined),
                title: const Text('Cuidadoras y cuidadores'),
                subtitle: const Text('Buscar apoyo y ver mis consultas'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/marketplace'),
              ),
            ),
          ],
        ]),
      )),
    );
  }
}
