// El emoji temático lo propone Gemini en el servidor: aquí se comprueba que la
// app acepte un único emoji y rechace texto, varios emojis o cadenas largas.
import 'package:agecare_app/features/news/news_feed.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('acepta un solo emoji, incluidas secuencias compuestas', () {
    for (final value in [
      '🌻',
      '🎉',
      '👩🏽‍🔬', // Profesión con tono de piel y unión por ZWJ.
      '👨‍👩‍👧', // Familia unida por ZWJ.
      '🇨🇱', // Par de indicadores regionales.
      '3️⃣', // Secuencia con teclado numérico.
      '🏳️‍🌈', // Bandera con etiqueta y unión.
      '❤️',
    ]) {
      expect(isNewsEmoji(value), isTrue, reason: value);
    }
  });

  test('rechaza texto, mezclas, varios emojis y cadenas largas', () {
    for (final value in [
      '',
      ' ',
      'hola',
      'a🌻',
      '🌻 ',
      '🌻🎉',
      '🌻a',
      ':)',
      '<b>🌻</b>',
      '1',
      'C',
      '🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻🌻',
    ]) {
      expect(isNewsEmoji(value), isFalse, reason: '"$value"');
    }
  });

  test('el feed conserva el emoji válido y descarta el inválido', () {
    Map<String, Object?> item(Object? emoji) => {
          'id': 'n1',
          'title': 'Noticia ficticia',
          'summary': 'Resumen ficticio',
          'source_name': 'Fuente ficticia',
          'source_url': 'https://example.invalid/nota',
          'published_at': '2026-11-24T12:00:00Z',
          'category': 'comunidad',
          'emoji': emoji,
        };
    expect(NewsItem.parseFeed([item('🌻')]).single.emoji, '🌻');
    for (final invalid in <Object?>[null, 42, '', 'hola', '🌻🎉']) {
      expect(NewsItem.parseFeed([item(invalid)]).single.emoji, isNull,
          reason: '$invalid');
    }
  });
}
