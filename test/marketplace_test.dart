import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/features/marketplace/market_controller.dart';
import 'package:agecare_app/features/marketplace/market_screen.dart';
import 'package:agecare_app/features/photos/photos_panel.dart';

class FakeMarket implements MarketRepository {
  Object? failure;
  Future<Map<String, dynamic>>? delayed;
  Map<String, dynamic> result = {
    'items': [],
    'version': 3,
    'status': 'responded',
    'can_accept': true
  };
  final writes = <(String, String, Map<String, dynamic>)>[];
  final reads = <(String, Map<String, dynamic>)>[];
  CancelToken? token;
  @override
  Future<Map<String, dynamic>> read(
      String path, Map<String, dynamic> query, CancelToken cancel) async {
    reads.add((path, query));
    token = cancel;
    return delayed ?? Future.value(result);
  }

  @override
  Future<Map<String, dynamic>> write(String method, String path,
      Map<String, dynamic> data, CancelToken cancel) async {
    writes.add((method, path, Map.from(data)));
    if (failure != null) throw failure!;
    return {'inquiry_id': 'conversation'};
  }
}

class FamilySession extends SessionController {
  @override
  Future<SessionUser?> build() async => const SessionUser(
      id: 'family',
      fullName: 'Familiar QA',
      email: 'fake@example.com',
      profile: RoleType.family,
      emailVerified: true);
}

class CaregiverSession extends SessionController {
  @override
  Future<SessionUser?> build() async => const SessionUser(
      id: 'caregiver',
      fullName: 'Cuidador QA',
      email: 'caregiver@example.com',
      profile: RoleType.caregiver,
      emailVerified: true);
}

void main() {
  testWidgets('foto de cuidador conserva selección al volver desde galería',
      (t) async {
    final repo = FakeMarket();
    final picker = Completer<Uint8List?>();
    await t.pumpWidget(ProviderScope(
      overrides: [
        sessionProvider.overrideWith(CaregiverSession.new),
        marketRepositoryProvider.overrideWithValue(repo),
        photoPickerProvider.overrideWithValue(({destination}) => picker.future),
      ],
      child: const MaterialApp(home: MarketScreen()),
    ));
    await t.pumpAndSettle();
    await t.tap(find.text('Añadir foto de perfil'));
    await t.pumpAndSettle();
    await t.tap(find.text('Elegir de galería'));
    await t.pump();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    picker.complete(base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFElEQVR4nGNUrG1nwAaYsIoOWgkA6UABNdrOqTwAAAAASUVORK5CYII='));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(repo.reads.where((call) => call.$1 == '/profile'), hasLength(1));
    expect(repo.writes, isEmpty);
    await t.ensureVisible(find.byType(CheckboxListTile));
    await t.tap(find.byType(CheckboxListTile));
    await t.pumpAndSettle();
    await t.ensureVisible(find.widgetWithText(FilledButton, 'Guardar foto'));
    await t.tap(find.widgetWithText(FilledButton, 'Guardar foto'));
    await t.pumpAndSettle();
    expect(repo.writes.single.$1, 'PUT');
    expect(repo.writes.single.$2, '/profile/assets/avatar');
    expect(repo.writes.single.$3['media_type'], 'image/png');
  });
  testWidgets(
      'el compositor conserva Enviar visible con teclado a 320 px y texto al 200 %',
      (t) async {
    t.view.physicalSize = const Size(320, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final repo = FakeMarket()
      ..result = {
        'items': [
          {
            'caregiver_id': 'qa',
            'display_name': 'Perfil ficticio',
            'services': 'QA'
          }
        ]
      };
    await t.pumpWidget(ProviderScope(
        overrides: [
          sessionProvider.overrideWith(FamilySession.new),
          marketRepositoryProvider.overrideWithValue(repo)
        ],
        child: MaterialApp(
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                    textScaler: const TextScaler.linear(2),
                    viewInsets: const EdgeInsets.only(bottom: 300)),
                child: child!),
            home: const MarketScreen())));
    await t.pumpAndSettle();
    final listing = find.byKey(const Key('listing-qa'));
    await t.scrollUntilVisible(listing, 150,
        scrollable: find.byType(Scrollable).first);
    await Scrollable.ensureVisible(t.element(listing), alignment: .5);
    await t.pumpAndSettle();
    await t.tap(listing);
    await t.pumpAndSettle();
    final contact = find.byKey(const Key('contact-qa'));
    await t.scrollUntilVisible(contact, 150,
        scrollable: find.byType(Scrollable).first);
    await Scrollable.ensureVisible(t.element(contact), alignment: .5);
    await t.pumpAndSettle();
    await t.tap(contact);
    await t.pumpAndSettle();
    await t.enterText(
        find.byKey(const Key('market-message')), 'Consulta de prueba');
    await t.pumpAndSettle();
    expect(find.text('Cuidadoras'), findsNothing);
    expect(find.text('Artículos'), findsNothing);
    expect(find.byKey(const Key('market-send')).hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  test(
      'respuesta perdida conserva el UUID y contenido del mensaje al reintentar',
      () async {
    final repo = FakeMarket();
    final c = MarketController(repo, caregiver: false);
    addTearDown(c.dispose);
    c.compose('caregiver');
    repo.failure = ApiException.network();
    expect(await c.send('Mensaje ficticio'), false);
    expect(c.pending, isNotNull);
    repo.failure = null;
    expect(await c.send('Otro texto que no debe enviarse'), true);
    expect(repo.writes[0].$3, repo.writes[1].$3);
    expect(repo.writes[1].$3['text'], 'Mensaje ficticio');
    expect(c.view, MarketView.conversation);
    expect(c.pending, isNull);
  });
  test('409 conserva versión y exige recargar antes de repetir una edición',
      () async {
    final repo = FakeMarket();
    final c = MarketController(repo, caregiver: true);
    addTearDown(c.dispose);
    await c.load();
    repo.failure = const ApiException(
        statusCode: 409, code: 'PROFILE_CHANGED', message: 'Perfil cambiado');
    expect(await c.saveProfile({'version': 3}), false);
    expect(await c.saveProfile({'version': 3}), false);
    expect(repo.writes, hasLength(1));
    expect(c.stale, true);
    expect(repo.writes.single.$3['version'], 3);
  });
  test('retiro de permiso limpia conversación y reintento pendiente', () async {
    final repo = FakeMarket();
    final c = MarketController(repo, caregiver: false);
    addTearDown(c.dispose);
    c.compose('caregiver');
    repo.failure = const ApiException(
        statusCode: 403, code: 'FORBIDDEN', message: 'Sin permiso');
    await c.send('Prueba');
    expect(c.denied, true);
    expect(c.data, isNull);
    expect(c.pending, isNull);
    expect(c.caregiverId, isNull);
  });
  test('consulta cerrada no envía y aceptar exige permiso del servidor',
      () async {
    final repo = FakeMarket();
    final c = MarketController(repo, caregiver: false);
    addTearDown(c.dispose);
    repo.result = {
      'items': [],
      'status': 'discarded',
      'can_accept': false,
      'version': 5
    };
    await c.openInquiry('conversation');
    expect(await c.send('No enviar'), false);
    expect(await c.changeState('accepted'), false);
    expect(repo.writes, isEmpty);
  });
  test(
      'página siguiente y búsqueda se envían sin reemplazar el perfil de cuidador',
      () async {
    final repo = FakeMarket();
    final c = MarketController(repo, caregiver: false);
    addTearDown(c.dispose);
    await c.load(requestedPage: 2, search: 'Ñuñoa');
    expect(repo.reads.single.$2, {'page': 2, 'q': 'Ñuñoa'});
    expect(await c.saveProfile({'published': true}), false);
    expect(repo.writes, isEmpty);
  });
  test('respuesta tardía no repone datos al cerrar cuenta o pantalla',
      () async {
    final repo = FakeMarket();
    final response = Completer<Map<String, dynamic>>();
    repo.delayed = response.future;
    final c = MarketController(repo, caregiver: false);
    final loading = c.load();
    c.dispose();
    response.complete({
      'items': [
        {'display_name': 'Dato privado'}
      ]
    });
    await loading;
    expect(c.data, isNull);
    expect(repo.token!.isCancelled, true);
  });
  testWidgets(
      'perfil valida campos a 320 px con texto al 200 % y guarda la versión',
      (t) async {
    t.view.physicalSize = const Size(320, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    Map<String, dynamic>? sent;
    await t.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!),
        home: Scaffold(
            body: SingleChildScrollView(
                child: MarketProfileForm(
                    initial: const {'version': 7},
                    busy: false,
                    onDirty: () {},
                    onSave: (d) async {
                      sent = d;
                    })))));
    await t.pumpAndSettle();
    final save = find.byKey(const Key('market-profile-save'));
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    await Scrollable.ensureVisible(t.element(save), alignment: .5);
    await t.pumpAndSettle();
    await t.tap(save);
    await t.pumpAndSettle();
    expect(sent, isNull);
    for (final entry in {
      'display_name': 'Persona QA',
      'commune': 'Santiago',
      'introduction': 'Perfil ficticio de prueba',
      'services': 'Acompañamiento',
      'availability': 'A convenir',
      'years_experience': '2'
    }.entries) {
      final field = find.byKey(Key('market-profile-${entry.key}'));
      await t.ensureVisible(field);
      await t.enterText(field, entry.value);
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    await Scrollable.ensureVisible(t.element(save), alignment: .5);
    await t.pumpAndSettle();
    await t.tap(save);
    await t.pumpAndSettle();
    expect(sent!['version'], 7);
    expect(sent!['published'], false);
    expect(sent!['years_experience'], 2);
    expect(t.takeException(), isNull);
  });
}
