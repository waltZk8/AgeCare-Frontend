import 'dart:async';
import 'dart:typed_data';
import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/chat/presentation/chat_panel.dart';
import 'package:agecare_app/features/notifications/notifications_screen.dart';
import 'package:agecare_app/features/patients/domain/patient_model.dart';
import 'package:agecare_app/features/patients/presentation/providers/patients_providers.dart';
import 'package:agecare_app/features/patients/presentation/screens/patient_workspace_screen.dart';
import 'package:agecare_app/features/photos/photos_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'chat_test.dart' show FakeChat;
import 'photos_test.dart' show PhotosFake, png;

class _FamilySession extends SessionController {
  @override
  Future<SessionUser?> build() async => SessionUser(
      id: 'qa-family',
      fullName: 'Familia QA',
      email: 'qa@example.invalid',
      profile: RoleType.family,
      emailVerified: true);
}

void main() {
  testWidgets('volver del selector mantiene la galería y revalida el permiso',
      (t) async {
    final picker = Completer<Uint8List?>();
    final patient = PatientModel(
        id: 'qa',
        fullName: 'Persona QA',
        birthDate: DateTime(1950),
        role: RoleType.family);
    var detailReads = 0;
    await t.pumpWidget(ProviderScope(
        overrides: [
          sessionProvider.overrideWith(_FamilySession.new),
          patientDetailProvider('qa').overrideWith((_) async {
            detailReads++;
            return patient;
          }),
          myPatientsProvider.overrideWith((_) async => [patient]),
          noticesFeedProvider
              .overrideWith((_) async => {'items': [], 'unread': 0}),
          chatRepositoryProvider.overrideWithValue(FakeChat()),
          photoRepositoryProvider.overrideWithValue(PhotosFake()),
          photoPickerProvider
              .overrideWithValue(({destination}) => picker.future),
        ],
        child: const MaterialApp(
            home: PatientWorkspaceScreen(
                patientId: 'qa', initialSection: 'chat'))));
    await t.pumpAndSettle();
    final photos = find.byKey(const Key('communication-photos'));
    expect(photos.hitTestable(), findsOneWidget);
    await t.tap(photos);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('photos-pick')));
    await t.pump();
    final readsBefore = detailReads;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    picker.complete(png);
    await t.pumpAndSettle();
    expect(detailReads, readsBefore);
    expect(find.byKey(const Key('photos-share')), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
