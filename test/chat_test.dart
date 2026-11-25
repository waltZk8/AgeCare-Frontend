import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:agecare_app/features/chat/data/chat_media_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/features/chat/data/chat_repository.dart';
import 'package:agecare_app/features/chat/presentation/chat_controller.dart';
import 'package:agecare_app/features/chat/presentation/chat_panel.dart';
import 'package:agecare_app/features/photos/photos_panel.dart';

ChatMessage message(String id) => ChatMessage(
    id: id,
    author: 'Familia QA',
    text: 'Mensaje $id',
    role: RoleType.family,
    createdAt: DateTime(2026, 11, 2, 10),
    isMine: false);

class FakeChat implements ChatRepository {
  ChatPage page = ChatPage([message('uno')], canSend: true);
  Object? loadError;
  Future<ChatPage> Function(CancelToken)? deferred;
  Future<void> Function(String, String)? sendAction;
  final sends = <(String, String)>[];
  CancelToken? lastCancel;
  @override
  Future<ChatPage> load(String patientId, int page, CancelToken cancel) async {
    lastCancel = cancel;
    if (loadError != null) throw loadError!;
    return deferred != null ? deferred!(cancel) : this.page;
  }

  @override
  Future<void> send(String patientId, String text, String clientId,
      CancelToken cancel) async {
    sends.add((text, clientId));
    await sendAction?.call(text, clientId);
  }

  @override
  Future<List<CircleMember>> members(
          String patientId, CancelToken cancel) async =>
      [];
}

class _PhotoMedia implements ChatMediaRepository {
  final content = Completer<Uint8List>();
  @override
  Future<Uint8List> load(String patientId, String messageId, String mime,
          CancelToken cancel) =>
      content.future;

  final ids = <String>[];
  @override
  Future<void> sendPhoto(
      String patientId, String clientId, Uint8List bytes, CancelToken cancel,
      {ProgressCallback? progress}) async {
    ids.add(clientId);
    progress?.call(bytes.length, bytes.length);
    if (ids.length == 1) throw ApiException.network();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('la miniatura del mensaje indica carga y se amplía al tocarla',
      (t) async {
    final media = _PhotoMedia();
    final repo = FakeChat()
      ..page = ChatPage([
        ChatMessage(
            id: 'foto',
            author: 'QA',
            text: '',
            role: RoleType.family,
            isMine: true,
            createdAt: DateTime(2026),
            attachmentKind: 'image',
            canViewAttachment: true)
      ], canSend: true);
    await t.pumpWidget(ProviderScope(
        overrides: [
          chatMediaRepositoryProvider.overrideWithValue(media),
          chatRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
            home: Scaffold(
                body: ChatPanel(
                    patientId: 'qa',
                    onAccessLost: () {},
                    onDraftChanged: (_) {})))));
    await t.pump();
    await t.pump();
    final preview = find.byKey(const ValueKey('preview-foto'));
    expect(
        find.descendant(
            of: preview, matching: find.byType(LinearProgressIndicator)),
        findsOneWidget);
    final loadingSize = t.getSize(preview);
    media.content.complete(base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFElEQVR4nGNUrG1nwAaYsIoOWgkA6UABNdrOqTwAAAAASUVORK5CYII='));
    await t.pumpAndSettle();
    final image = find.descendant(
        of: preview,
        matching: find.bySemanticsLabel('Foto adjunta del círculo'));
    await t.ensureVisible(preview);
    await t.pumpAndSettle();
    for (final size in [t.getSize(image), loadingSize]) {
      expect(size.width, inInclusiveRange(160, 280));
      expect(size.height, inInclusiveRange(120, 220));
    }
    final touchableImage = image.hitTestable();
    expect(touchableImage, findsOneWidget);
    await t.tap(touchableImage);
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Foto del círculo'), findsOneWidget);
    await t.tap(find.text('Cerrar'));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('foto de chat reintenta el mismo mensaje y confirma el envío',
      (t) async {
    final repo = FakeChat();
    final media = _PhotoMedia();
    await t.pumpWidget(ProviderScope(
        overrides: [
          chatRepositoryProvider.overrideWithValue(repo),
          chatMediaRepositoryProvider.overrideWithValue(media),
          photoPickerProvider.overrideWithValue(({destination}) async =>
              base64Decode(
                  'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFElEQVR4nGNUrG1nwAaYsIoOWgkA6UABNdrOqTwAAAAASUVORK5CYII=')),
        ],
        child: MaterialApp(
            home: Scaffold(
                body: ChatPanel(
                    patientId: 'qa',
                    allowPhoto: true,
                    onAccessLost: () {},
                    onDraftChanged: (_) {})))));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('chat-photo')));
    await t.pumpAndSettle();
    for (var attempt = 0; attempt < 2; attempt++) {
      final send = find.text(attempt == 0 ? 'Enviar foto' : 'Reintentar envío');
      await t.ensureVisible(send);
      await t.tap(send);
      await t.pumpAndSettle();
      if (attempt == 0) {
        expect(find.text(ApiException.network().message), findsOneWidget);
      }
    }
    expect(media.ids, hasLength(2));
    expect(media.ids.first, media.ids.last);
    expect(find.text('Foto enviada.'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('una nota de relevo queda limpia hasta que se escribe contenido',
      (t) async {
    final repo = FakeChat();
    var dirty = false;
    await t.pumpWidget(ProviderScope(
      overrides: [chatRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
          home: Scaffold(
              body: ChatPanel(
        patientId: 'qa',
        initialTemplate: 'Nota de relevo: ',
        onAccessLost: () {},
        onDraftChanged: (value) => dirty = value,
      ))),
    ));
    await t.pumpAndSettle();
    final draft = find.byKey(const Key('chat-draft'));
    expect(t.widget<TextField>(draft).controller!.text, isEmpty);
    expect(dirty, false);
    await t.enterText(draft, 'Turno sin novedades');
    expect(dirty, true);
    await t.tap(find.byKey(const Key('chat-send')));
    await t.pumpAndSettle();
    expect(repo.sends.single.$1, 'Nota de relevo: Turno sin novedades');
    expect(dirty, false);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('adjuntar una foto abre un borrador y permite descartarlo',
      (tester) async {
    final repo = FakeChat();
    var dirty = false;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        chatRepositoryProvider.overrideWithValue(repo),
        photoPickerProvider.overrideWithValue(({destination}) async => base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFElEQVR4nGNUrG1nwAaYsIoOWgkA6UABNdrOqTwAAAAASUVORK5CYII=')),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: ChatPanel(
            patientId: 'qa',
            allowPhoto: true,
            onAccessLost: () {},
            onDraftChanged: (value) => dirty = value,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('chat-photo')));
    await tester.pumpAndSettle();
    expect(find.text('Enviar foto'), findsOneWidget);
    expect(dirty, true);
    expect(repo.sends, isEmpty);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chat-draft')), findsOneWidget);
    expect(dirty, false);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
      'chat permite escribir con texto al 200 por ciento y teclado abierto',
      (tester) async {
    tester.view.physicalSize = const Size(420, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = FakeChat();
    await tester.pumpWidget(ProviderScope(
        overrides: [chatRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(2),
                    viewInsets: const EdgeInsets.only(bottom: 300)),
                child: child!),
            home: Scaffold(
                body: ChatPanel(
                    patientId: 'a',
                    onAccessLost: () {},
                    onDraftChanged: (_) {})))));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('chat-draft')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  test('reintento después de respuesta perdida usa mismo contenido y UUID',
      () async {
    final repo = FakeChat();
    final c =
        ChatController(repository: repo, patientId: 'a', onAccessLost: () {});
    addTearDown(c.dispose);
    await c.load();
    repo.sendAction = (_, id) async {
      throw ApiException.network();
    };
    expect(await c.send('  Hola  '), false);
    expect(c.hasPendingSend, true);
    repo.sendAction = null;
    expect(await c.send('otro texto'), true);
    expect(repo.sends[0], repo.sends[1]);
    expect(repo.sends[0].$1, 'Hola');
    expect(
        repo.sends[0].$2,
        matches(RegExp(
            r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
    expect(c.hasPendingSend, false);
  });
  test('403 retira el historial y el permiso de enviar inmediatamente',
      () async {
    final repo = FakeChat();
    var revoked = 0;
    final c = ChatController(
        repository: repo, patientId: 'a', onAccessLost: () => revoked++);
    addTearDown(c.dispose);
    await c.load();
    expect(c.messages, isNotEmpty);
    repo.loadError = const ApiException(
        statusCode: 403, code: 'FORBIDDEN', message: 'Sin acceso');
    await c.load();
    expect(c.messages, isEmpty);
    expect(c.denied, true);
    expect(c.canSend, false);
    expect(revoked, 1);
    expect(await c.send('No permitido'), false);
    expect(repo.sends, isEmpty);
  });
  test('sin red conserva historial señalizado y bloquea envío hasta revalidar',
      () async {
    final repo = FakeChat();
    final c =
        ChatController(repository: repo, patientId: 'a', onAccessLost: () {});
    addTearDown(c.dispose);
    await c.load();
    repo.loadError = ApiException.network();
    await c.load();
    expect(c.messages.single.id, 'uno');
    expect(c.denied, false);
    expect(c.error, isNotNull);
    expect(c.canSend, false);
    repo.loadError = null;
    await c.load();
    expect(c.canSend, true);
    expect(c.error, isNull);
  });
  test(
      'respuesta tardía tras cerrar pantalla no cambia el historial y cancela consulta',
      () async {
    final repo = FakeChat();
    final wait = Completer<ChatPage>();
    repo.deferred = (_) => wait.future;
    final c =
        ChatController(repository: repo, patientId: 'a', onAccessLost: () {});
    final pending = c.load();
    c.dispose();
    wait.complete(ChatPage([message('tardio')], canSend: true));
    await pending;
    expect(c.messages, isEmpty);
    expect(repo.lastCancel!.isCancelled, true);
  });
  test('dos pulsaciones durante el mismo envío producen una sola escritura',
      () async {
    final repo = FakeChat();
    final wait = Completer<void>();
    repo.sendAction = (_, id) => wait.future;
    final c =
        ChatController(repository: repo, patientId: 'a', onAccessLost: () {});
    addTearDown(c.dispose);
    await c.load();
    final pending = c.send('Único');
    expect(await c.send('Único'), false);
    wait.complete();
    await pending;
    expect(repo.sends, hasLength(1));
  });
  test(
      'solo lectura respeta permiso del servidor y paginación reemplaza la página',
      () async {
    final repo = FakeChat();
    repo.page = ChatPage([message('antiguo')], canSend: false);
    final c =
        ChatController(repository: repo, patientId: 'a', onAccessLost: () {});
    addTearDown(c.dispose);
    await c.load();
    expect(await c.send('No permitido'), false);
    expect(repo.sends, isEmpty);
    repo.page = ChatPage([message('otra-pagina')], canSend: false);
    await c.load(requestedPage: 2);
    expect(c.messages.map((m) => m.id), ['otra-pagina']);
    expect(c.page, 2);
  });
  testWidgets('perfil de solo lectura ve historial sin formulario de envío',
      (tester) async {
    final repo = FakeChat();
    repo.page = ChatPage([message('visible')], canSend: false);
    await tester.pumpWidget(ProviderScope(
        overrides: [chatRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
            home: Scaffold(
                body: ChatPanel(
                    patientId: 'a',
                    onAccessLost: () {},
                    onDraftChanged: (_) {})))));
    await tester.pumpAndSettle();
    expect(find.text('Mensaje visible'), findsOneWidget);
    expect(find.text('Tu permiso en este círculo es de solo lectura.'),
        findsOneWidget);
    expect(find.byKey(const Key('chat-draft')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
