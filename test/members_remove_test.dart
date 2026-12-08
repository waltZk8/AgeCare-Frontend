// La familia titular saca integrantes; el resto no ve la opción.
import 'package:agecare_app/features/chat/data/chat_repository.dart';
import 'package:agecare_app/features/chat/presentation/chat_panel.dart';
import 'package:agecare_app/features/chat/presentation/members_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'chat_test.dart' show FakeChat;

class _Circle extends FakeChat {
  _Circle(this.items);
  List<Map<String, dynamic>> items;
  @override
  Future<List<CircleMember>> members(String patientId, cancel) async =>
      items.map(CircleMember.fromJson).toList();
}

void main() {
  Map<String, dynamic> person(String name, String role, {String? id}) => {
        'full_name': name,
        'role': role,
        'is_owner': false,
        if (id != null) 'member_id': id
      };

  Future<void> show(
      WidgetTester t, _Circle circle, List<String> removed) async {
    await t.pumpWidget(ProviderScope(
        overrides: [
          chatRepositoryProvider.overrideWithValue(circle),
          removeMemberProvider.overrideWithValue((patient, member, _) async {
            removed.add('$patient/$member');
            circle.items = [];
          }),
        ],
        child: MaterialApp(
            home: Scaffold(
                body: MembersPanel(patientId: 'qa', onAccessLost: () {})))));
    await t.pumpAndSettle();
  }

  testWidgets('confirma antes de sacar y actualiza la lista', (t) async {
    final removed = <String>[];
    await show(
        t, _Circle([person('Cuidadora QA', 'caregiver', id: 'm-1')]), removed);
    await t.tap(find.byKey(const Key('remove-member-m-1')));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    expect(removed, isEmpty);
    await t.tap(find.byKey(const Key('remove-member-m-1')));
    await t.pumpAndSettle();
    await t.tap(find.text('Sacar del círculo'));
    await t.pumpAndSettle();
    expect(removed, ['qa/m-1']);
    expect(find.text('Cuidadora QA'), findsNothing);
  });

  testWidgets('sin permiso no aparece la opción', (t) async {
    await show(t, _Circle([person('Médico QA', 'doctor')]), []);
    expect(find.text('Médico QA'), findsOneWidget);
    expect(find.byIcon(Icons.person_remove_outlined), findsNothing);
  });
}
