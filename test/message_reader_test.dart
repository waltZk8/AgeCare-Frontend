import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/features/chat/presentation/message_reader.dart';
import 'package:agecare_app/features/news/news_speaker.dart';

class Voice implements NewsSpeaker {
  bool available = true;
  int pauses = 0, stops = 0;
  final spoken = <String>[];
  @override
  Future<bool> initialize() async => available;
  @override
  Future<void> speak(String text) async {
    spoken.add(text);
  }

  @override
  Future<void> pause() async {
    pauses++;
  }

  @override
  Future<void> stop() async {
    stops++;
  }
}

void main() {
  testWidgets('L1 escuchar, pausar, repetir y detener sin salir del mensaje',
      (t) async {
    final voice = Voice();
    final reader = MessageReader(voice);
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: MessageReadControls(reader: reader, id: 'm', text: 'Hola'))));
    await t.tap(find.text('Escuchar mensaje'));
    await t.pumpAndSettle();
    expect(voice.spoken, ['Hola']);
    await t.tap(find.text('Pausar lectura'));
    await t.pumpAndSettle();
    expect(voice.pauses, 1);
    await t.tap(find.text('Escuchar de nuevo'));
    await t.pumpAndSettle();
    expect(voice.spoken.length, 2);
    await t.tap(find.text('Detener lectura'));
    await t.pumpAndSettle();
    expect(reader.active, isNull);
    reader.dispose();
  });
  testWidgets('L1 sin voz instalada muestra salida veraz', (t) async {
    final reader = MessageReader(Voice()..available = false);
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: MessageReadControls(reader: reader, id: 'm', text: 'Hola'))));
    await t.tap(find.text('Escuchar mensaje'));
    await t.pumpAndSettle();
    expect(find.textContaining('No pudimos leer'), findsOneWidget);
    expect(find.text('Escuchar mensaje'), findsOneWidget);
    reader.dispose();
  });
}
