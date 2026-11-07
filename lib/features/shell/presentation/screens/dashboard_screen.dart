import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/domain/enums.dart';
import '../../../../core/network/api_exception.dart';
import '../../../auth/domain/session_user.dart';
import '../../../auth/presentation/providers/session_provider.dart';
import '../../../patients/presentation/providers/patients_providers.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider).valueOrNull;
    final patients = ref.watch(myPatientsProvider);
    final page = ref.watch(patientPageProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Mi círculo de cuidado'), actions: [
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
          Card(
              child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Cuidar empieza por estar presentes',
                            style: Theme.of(context).textTheme.titleLarge),
                        const SizedBox(height: 8),
                        const Text(
                            'Elige tu círculo para consultar actividades, medicamentos, fotografías y mensajes.'),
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
                  if (items.isEmpty)
                    Text(page == 1
                        ? user?.profile == RoleType.family
                            ? 'Todavía no tienes fichas. Puedes crear una o aceptar una invitación.'
                            : 'Todavía no perteneces a un círculo. Pide al familiar responsable que te invite al correo de esta cuenta.'
                        : 'No hay más fichas en esta página.'),
                  for (final patient in items)
                    Card(
                        child: ListTile(
                      key: Key('patient-${patient.id}'),
                      title: Text(patient.fullName),
                      subtitle: Text(
                          '${patient.age} años · ${patient.role?.label ?? "Integrante"}'),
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
                child: const Text('Crear ficha de adulto mayor')),
          const SizedBox(height: 12),
          OutlinedButton(
              onPressed: () => context.push('/invitation'),
              child: const Text('Aceptar una invitación')),
        ]),
      )),
    );
  }
}
