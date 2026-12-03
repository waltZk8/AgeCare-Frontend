import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/storage/device_storage.dart';
import 'package:agecare_app/features/auth/domain/user_model.dart';
import 'package:agecare_app/features/console/console_flags.dart';
import 'package:agecare_app/features/patients/domain/patient_member_model.dart';
import 'package:agecare_app/features/shell/presentation/screens/placeholder_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('UserModel', () {
    const base = {
      'user_id': 'u-1',
      'full_name': 'Persona de Prueba',
      'email': 'persona@example.invalid',
    };

    test('fromJson lee user_id y aplica español como idioma por defecto', () {
      final user = UserModel.fromJson(base);
      expect(user.id, 'u-1');
      expect(user.fullName, 'Persona de Prueba');
      expect(user.email, 'persona@example.invalid');
      expect(user.phone, isNull);
      expect(user.avatarUrl, isNull);
      expect(user.locale, 'es');
    });

    test('fromJson acepta id cuando falta user_id y prefiere user_id', () {
      final soloId = UserModel.fromJson({
        'id': 'u-2',
        'full_name': 'Otra',
        'email': 'otra@example.invalid',
      });
      expect(soloId.id, 'u-2');
      final ambos = UserModel.fromJson({...base, 'id': 'u-9'});
      expect(ambos.id, 'u-1');
    });

    test('fromJson conserva teléfono, avatar e idioma', () {
      final user = UserModel.fromJson({
        ...base,
        'phone': '+56 9 0000 0000',
        'avatar_url': 'https://example.invalid/a.png',
        'locale': 'en',
      });
      expect(user.phone, '+56 9 0000 0000');
      expect(user.avatarUrl, 'https://example.invalid/a.png');
      expect(user.locale, 'en');
    });

    test('fromJson falla si falta un campo obligatorio', () {
      expect(() => UserModel.fromJson({'user_id': 'u-1', 'email': 'a@b.c'}),
          throwsA(isA<TypeError>()));
    });

    test('toJson y fromJson son inversos', () {
      const user = UserModel(
          id: 'u-1',
          fullName: 'Persona',
          email: 'p@example.invalid',
          phone: '123',
          avatarUrl: 'https://example.invalid/a.png',
          locale: 'en');
      expect(user.toJson(), {
        'user_id': 'u-1',
        'full_name': 'Persona',
        'email': 'p@example.invalid',
        'phone': '123',
        'avatar_url': 'https://example.invalid/a.png',
        'locale': 'en',
      });
      expect(UserModel.fromJson(user.toJson()), user);
    });

    test('copyWith cambia solo lo pedido y nunca el id ni el correo', () {
      const user = UserModel(
          id: 'u-1', fullName: 'Persona', email: 'p@example.invalid');
      final copy = user.copyWith(fullName: 'Nuevo Nombre', phone: '555');
      expect(copy.fullName, 'Nuevo Nombre');
      expect(copy.phone, '555');
      expect(copy.id, 'u-1');
      expect(copy.email, 'p@example.invalid');
      expect(copy.locale, 'es');
      expect(user.fullName, 'Persona');
      expect(user.copyWith(locale: 'pt').locale, 'pt');
      expect(user.copyWith(avatarUrl: 'x').avatarUrl, 'x');
      expect(user.copyWith(), user);
    });

    test('igualdad y hashCode dependen de todos los campos', () {
      const a = UserModel(id: '1', fullName: 'A', email: 'a@x.invalid');
      const b = UserModel(id: '1', fullName: 'A', email: 'a@x.invalid');
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a == a, isTrue);
      expect(a, isNot(a.copyWith(fullName: 'B')));
      expect(a, isNot(a.copyWith(phone: '1')));
      expect(a, isNot(a.copyWith(avatarUrl: 'u')));
      expect(a, isNot(a.copyWith(locale: 'en')));
      expect(a, isNot(const UserModel(id: '2', fullName: 'A', email: 'a@x.invalid')));
      expect(a, isNot(const UserModel(id: '1', fullName: 'A', email: 'z@x.invalid')));
      // ignore: unrelated_type_equality_checks
      expect(a == 'texto', isFalse);
      expect({a: 1}.containsKey(b), isTrue);
    });
  });

  group('PatientMemberModel', () {
    test('fromJson traduce el rol y el indicador de titular', () {
      final member = PatientMemberModel.fromJson({
        'patient_id': 'p-1',
        'user_id': 'u-1',
        'role': 'caregiver',
        'is_owner': true,
      });
      expect(member.patientId, 'p-1');
      expect(member.userId, 'u-1');
      expect(member.role, RoleType.caregiver);
      expect(member.isOwner, isTrue);
    });

    test('is_owner ausente o nulo significa que no es titular', () {
      for (final extra in [
        <String, dynamic>{},
        {'is_owner': null},
      ]) {
        final member = PatientMemberModel.fromJson({
          'patient_id': 'p-1',
          'user_id': 'u-1',
          'role': 'elder',
          ...extra,
        });
        expect(member.isOwner, isFalse);
        expect(member.role, RoleType.elder);
      }
    });

    test('cada rol del servidor se reconoce', () {
      for (final role in RoleType.values) {
        final member = PatientMemberModel.fromJson({
          'patient_id': 'p',
          'user_id': 'u',
          'role': role.apiValue,
        });
        expect(member.role, role);
      }
    });

    test('un rol desconocido se rechaza en vez de asumirse', () {
      expect(
          () => PatientMemberModel.fromJson({
                'patient_id': 'p',
                'user_id': 'u',
                'role': 'administrador',
              }),
          throwsA(isA<FormatException>()));
    });

    test('faltan campos obligatorios: falla', () {
      expect(
          () => PatientMemberModel.fromJson(
              {'user_id': 'u', 'role': 'family'}),
          throwsA(isA<TypeError>()));
    });
  });

  group('PlaceholderTab', () {
    testWidgets('muestra el título, el ícono y el aviso de próximo sprint',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(
          home: PlaceholderTab(title: 'Salud', icon: Icons.favorite)));
      expect(find.text('Salud'), findsOneWidget);
      expect(find.text('Salud llega en un próximo sprint'), findsOneWidget);
      expect(find.byIcon(Icons.favorite), findsOneWidget);
      expect(
          find.descendant(
              of: find.byType(AppBar), matching: find.text('Salud')),
          findsOneWidget);
      final icon = tester.widget<Icon>(find.byIcon(Icons.favorite));
      expect(icon.size, 48);
    });

    testWidgets('cambia el texto según el título recibido', (tester) async {
      await tester.pumpWidget(const MaterialApp(
          home: PlaceholderTab(title: 'Marketplace', icon: Icons.store)));
      expect(find.text('Marketplace llega en un próximo sprint'),
          findsOneWidget);
      expect(find.byIcon(Icons.store), findsOneWidget);
    });
  });

  test('las pantallas de consola están activas por defecto', () {
    // Solo se desactivan compilando con ENABLE_CONSOLE_PILOT=false.
    expect(consoleScreensEnabled, isTrue);
  });

  group('deviceStorage', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    test('guarda, lee y borra valores por clave', () async {
      expect(await deviceStorage.read(key: 'k'), isNull);
      await deviceStorage.write(key: 'k', value: 'valor');
      expect(await deviceStorage.read(key: 'k'), 'valor');
      await deviceStorage.write(key: 'otra', value: 'x');
      await deviceStorage.delete(key: 'k');
      expect(await deviceStorage.read(key: 'k'), isNull);
      expect(await deviceStorage.read(key: 'otra'), 'x');
    });

    test('usa almacenamiento cifrado con el archivo compartido de Android',
        () {
      final options = deviceStorage.aOptions.toMap();
      expect(options['encryptedSharedPreferences'], 'true');
      expect(options['sharedPreferencesName'], 'agecare_photo_picker');
    });
  });
}
