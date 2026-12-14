import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/utils/care_urgency.dart';
import 'package:agecare_app/features/assistant/assistant_screen.dart';
import 'package:agecare_app/features/controls/presentation/health_panel.dart';
import 'package:agecare_app/features/patients/domain/patient_model.dart';
import 'package:agecare_app/features/patients/presentation/providers/patients_providers.dart';
import 'package:agecare_app/features/vitals/vitals_panel.dart';
import 'package:agecare_app/features/vitals/vitals_dashboard.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;

import 'vitals_test.dart' show VitalsFake;

String _date(DateTime civilDay, int offset) =>
    DateTime.utc(civilDay.year, civilDay.month, civilDay.day + offset)
        .toIso8601String()
        .split('T')
        .first;

class _SummaryRepo extends VitalsFake {
  final bool empty;
  final int total;
  final bool configured, outside, simulated, historicalSimulation;
  final int? sleepMinutes;
  final bool stale;
  final String? measuredAt;
  _SummaryRepo(
      {this.empty = false,
      this.total = 930,
      this.configured = true,
      this.outside = false,
      this.simulated = false,
      this.historicalSimulation = false,
      this.measuredAt,
      this.stale = false,
      this.sleepMinutes});

  @override
  Future<Map<String, dynamic>> load(
      String p, bool history, int page, CancelToken c) async {
    final civilDay = santiagoCivilTime(DateTime.now());
    final day = _date(civilDay, stale ? -1 : 0);
    Map<String, dynamic> reading(
            String type, String id, num value, String unit) =>
        {
          'type': type,
          'reading_id': id,
          'value': value,
          'unit': unit,
          'measured_at': measuredAt ?? '${day}T18:00:00Z',
          'source': simulated ? 'simulator' : 'wearable',
          'out_of_range': type == 'heart_rate' ? outside : null,
        };
    return {
      'items': [
        if (!empty) ...[
          reading('heart_rate', 'pulse', 78, 'bpm'),
          reading('steps', 'steps', 27, 'pasos'),
          if (sleepMinutes != null)
            reading('sleep_duration', 'sleep', sleepMinutes!, 'min')
              ..['sleep_stages'] = {'deep': 90, 'rem': 60},
        ],
      ],
      'summary': {
        'heart_rate': {
          'threshold': empty || !configured ? null : {'min': 55, 'max': 95},
          'has_simulated': historicalSimulation,
          'today_samples': [
            if (!empty) ...[
              {
                'value': 62,
                'measured_at': '${day}T17:00:00Z',
                'source': 'wearable'
              },
              {
                'value': 78,
                'measured_at': '${day}T18:00:00Z',
                'source': 'wearable'
              },
            ],
          ],
          'days': [
            {
              'date': day,
              if (!empty) ...{'min': 62, 'max': 78, 'average': 70}
            },
          ],
        },
        'spo2': <String, dynamic>{},
        if (sleepMinutes != null)
          'sleep': {
            'days': [
              {'date': day, 'total': sleepMinutes}
            ],
          },
        'steps': {
          'days': [
            {
              'date': _date(civilDay, stale ? -2 : -1),
              if (!empty) ...{'total': 180, 'source': 'manual'}
            },
            {
              'date': day,
              if (!empty) ...{'total': total, 'source': 'wearable'}
            },
          ],
        },
      },
    };
  }
}

Future<void> _mount(WidgetTester t,
    {bool elder = false,
    _SummaryRepo? repo,
    bool empty = false,
    bool reduced = false,
    bool highContrast = false,
    AskAssistant? ask,
    int total = 930,
    double scale = 1,
    Brightness light = Brightness.light}) async {
  await t.pumpWidget(ProviderScope(
    overrides: [
      if (ask != null) askAssistantProvider.overrideWithValue(ask),
      patientDetailProvider('qa').overrideWith((_) async => const PatientModel(
          id: 'qa', fullName: 'Persona ficticia', birthDate: null)),
      vitalsRepositoryProvider
          .overrideWithValue(repo ?? _SummaryRepo(empty: empty, total: total))
    ],
    child: MaterialApp(
      theme: ThemeData(brightness: light, fontFamily: 'NunitoSans'),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: reduced,
            highContrast: highContrast),
        child: child!,
      ),
      home: Scaffold(
          body: HealthPanel(
        patientId: 'qa',
        role: elder ? RoleType.elder : RoleType.family,
        initialSection: 3,
        onAccessLost: () {},
        onDraftChanged: (_) {},
      )),
    ),
  ));
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await (FontLoader('NunitoSans')
          ..addFont(rootBundle.load('assets/fonts/NunitoSans.ttf')))
        .load();
  });

  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(finder, 240,
        scrollable: find.descendant(
          of: find.byType(VitalsPanel),
          matching: find.byType(Scrollable),
        ));
  }

  testWidgets('Medido hoy usa el día y la hora de Santiago con un reloj GMT',
      (t) async {
    for (final (month, expected) in [(12, '20:30'), (6, '19:30')]) {
      await t.pumpWidget(MaterialApp(home: Builder(builder: (context) {
        return Text(vitalMeasuredLabel(
            context, DateTime.utc(2026, month, 12, 23, 30),
            now: DateTime.utc(2026, month, 13, 2, 45)));
      })));
      expect(find.text('Medido hoy $expected'), findsOneWidget);
    }
  });

  for (final elder in [false, true]) {
    testWidgets('Los acumulados de ayer no se presentan como de hoy ($elder)',
        (t) async {
      await _mount(t, elder: elder, repo: _SummaryRepo(stale: true));
      expect(find.text('78'), findsOneWidget);
      expect(find.text('Resumen de hoy'), findsNothing);
      expect(find.byKey(const Key('vital-chart-heart_rate')), findsNothing);
      final steps = find.byKey(const Key('vital-dashboard-steps'));
      await scrollTo(t, steps);
      expect(
          find.descendant(of: steps, matching: find.text('930')), findsNothing);
      expect(find.descendant(of: steps, matching: find.text('pasos hoy')),
          findsNothing);
    });
  }

  testWidgets('Monitoreo envía el resumen de signos una vez al abrir',
      (t) async {
    final requests = <String>[];
    await _mount(t, ask: (patient, body, _) async {
      expect(patient, 'qa');
      requests.add(body['text'] as String);
      return {'answer': 'Resumen desde los registros'};
    });
    final button = find.widgetWithText(TextButton, 'Pedir resumen de signos');
    await scrollTo(t, button);
    await t.tap(button.hitTestable());
    await t.pumpAndSettle();
    expect(requests, ['Resumen de signos de hoy']);
    expect(find.text('Resumen desde los registros'), findsOneWidget);
    await t.binding.setSurfaceSize(const Size(640, 720));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpAndSettle();
    expect(requests, ['Resumen de signos de hoy']);
  });

  testWidgets(
      'detalle muestra el origen, el umbral y la curva de muestras reales',
      (t) async {
    await _mount(t);
    expect(find.text('Ideal del círculo: 55–95 lpm'), findsOneWidget);
    expect(find.text('En rango'), findsOneWidget);
    expect(
        find.descendant(
          of: find.byKey(const Key('vital-dashboard-heart_rate')),
          matching: find.textContaining('Origen: reloj'),
        ),
        findsOneWidget);
    expect(find.byKey(const Key('ask-about-pulse')), findsOneWidget);
    expect(find.byKey(const Key('vital-chart-heart_rate')), findsOneWidget);
    expect(find.textContaining('Promedio 70'), findsOneWidget);
    await scrollTo(t, find.byKey(const Key('vital-dashboard-steps')));
    expect(find.text('930'), findsOneWidget);
    expect(find.text('27'), findsNothing);
  });

  testWidgets('persona mayor ve tarjetas con valor e ideal sin el detalle',
      (t) async {
    await _mount(t, elder: true);
    expect(find.text('78'), findsOneWidget);
    expect(find.text('Ideal del círculo: 55–95 lpm'), findsOneWidget);
    expect(find.textContaining('Promedio'), findsNothing);
    expect(find.byKey(const Key('ask-about-pulse')), findsNothing);
    await scrollTo(t, find.byKey(const Key('vital-dashboard-steps')));
    expect(find.text('930'), findsOneWidget);
  });

  for (final (configured, outside, label) in [
    (true, true, 'Fuera de rango'),
    (false, true, 'Fuera de la referencia general'),
    (false, false, null),
  ]) {
    testWidgets('aviso de pulso con umbral: $configured, fuera: $outside',
        (t) async {
      await _mount(t,
          repo: _SummaryRepo(configured: configured, outside: outside));
      for (final text in [
        'En rango',
        'Fuera de rango',
        'Fuera de la referencia general'
      ]) {
        expect(find.text(text), text == label ? findsOneWidget : findsNothing);
      }
      final pulse = find.byKey(const Key('vital-dashboard-heart_rate'));
      expect(
          find.descendant(
              of: pulse, matching: find.byIcon(Icons.warning_amber_rounded)),
          outside ? findsOneWidget : findsNothing);
    });
  }

  testWidgets(
      'la persona mayor ve la hora de hoy o la fecha anterior en el pulso',
      (t) async {
    final now = santiagoCivilTime(DateTime.now());
    final santiago = tz.getLocation('America/Santiago');
    final today = tz.TZDateTime(santiago, now.year, now.month, now.day, 17, 29);
    final older =
        tz.TZDateTime(santiago, now.year, now.month, now.day - 2, 17, 29);
    for (final at in [today, older]) {
      await t.pumpWidget(const SizedBox());
      await _mount(t,
          elder: true,
          repo: _SummaryRepo(measuredAt: at.toUtc().toIso8601String()));
      final scope = find.byKey(const Key('vital-dashboard-heart_rate'));
      final strings = MaterialLocalizations.of(t.element(scope));
      final expected = at == today
          ? 'Medido hoy 17:29'
          : 'Medido ${strings.formatCompactDate(older)}';
      expect(find.descendant(of: scope, matching: find.text(expected)),
          findsOneWidget);
    }
  });

  for (final simulated in [true, false]) {
    testWidgets('el encabezado avisa SIMULACIÓN con muestra actual: $simulated',
        (t) async {
      await _mount(t,
          repo: _SummaryRepo(
            simulated: simulated,
            historicalSimulation: !simulated,
          ));
      final notice = t.widget<Text>(find.byKey(const Key('vitals-provenance')));
      expect(notice.data, contains('SIMULACIÓN'));
    });
  }

  testWidgets('sin muestras no inventa ceros, curvas ni sueño', (t) async {
    await _mount(t, empty: true);
    expect(find.text('Todavía no hay datos'), findsWidgets);
    expect(
        find.text('Referencia general: 60–100 lpm en reposo'), findsOneWidget);
    expect(find.text('En rango'), findsNothing);
    expect(find.byKey(const Key('vital-chart-heart_rate')), findsNothing);
    await scrollTo(t, find.text('Aún no hay registros de sueño'));
    expect(find.text('Aún no hay registros de sueño'), findsOneWidget);
    expect(find.text('0'), findsNothing);
  });

  for (final (minutes, rating) in [
    (359, 'Poco descanso'),
    (360, 'Descanso regular'),
    (420, 'Buen descanso'),
    (540, 'Buen descanso'),
    (541, 'Más de lo habitual')
  ]) {
    testWidgets('sueño $minutes min muestra $rating, fases y siete días',
        (t) async {
      await _mount(t, repo: _SummaryRepo(sleepMinutes: minutes));
      await scrollTo(t, find.byKey(const Key('vital-dashboard-sleep')));
      final sleepCard = find.byKey(const Key('vital-dashboard-sleep'));
      expect(
          find.descendant(
              of: sleepCard,
              matching: find.byKey(const Key('ask-about-sleep'))),
          findsOneWidget);
      expect(
          find.text('${minutes ~/ 60} h ${minutes % 60} min'), findsOneWidget);
      expect(find.text(rating), findsOneWidget);
      expect(find.text('Profundo · 1 h 30 min'), findsOneWidget);
      expect(find.text('Sueño de los últimos 7 días'), findsOneWidget);
    });
  }

  testWidgets('Historial conserva el nombre y usa las fichas de lectura en lpm',
      (t) async {
    await _mount(t);
    final history = find.byKey(const Key('vitals-history'));
    expect(find.descendant(of: history, matching: find.text('Historial')),
        findsOneWidget);
    await t.tap(history.hitTestable());
    await t.pumpAndSettle();
    expect(find.descendant(of: history, matching: find.text('Historial')),
        findsOneWidget);
    expect(find.text('78 lpm'), findsOneWidget);
    expect(find.byIcon(Icons.favorite), findsOneWidget);
  });

  for (final size in [const Size(320, 640), const Size(640, 320)]) {
    for (final elder in [false, true]) {
      testWidgets(
          'sin desborde a ${size.width}×${size.height}, 200 %, mayor: $elder',
          (t) async {
        await t.binding.setSurfaceSize(size);
        addTearDown(() => t.binding.setSurfaceSize(null));
        await _mount(t,
            elder: elder,
            scale: 2,
            light: Brightness.dark,
            reduced: true,
            total: 12345);
        await scrollTo(t, find.byKey(const Key('vital-dashboard-steps')));
        expect(t.takeException(), isNull);
        expect(find.byKey(const Key('vital-dashboard-steps')), findsOneWidget);
        expect(t.getSize(find.text('12345')).height, lessThan(100));
      });
    }
  }

  for (final brightness in Brightness.values) {
    for (final highContrast in [false, true]) {
      testWidgets(
          'texto con contraste AA en $brightness, alto contraste: $highContrast',
          (t) async {
        await _mount(t, light: brightness, highContrast: highContrast);
        final card = find.byKey(const Key('vital-dashboard-heart_rate'));
        final text = find.descendant(of: card, matching: find.text('78'));
        final ink = DefaultTextStyle.of(t.element(text))
            .style
            .color!
            .computeLuminance();
        final surface = t
            .widget<Card>(find.descendant(
              of: card,
              matching: find.byType(Card),
            ))
            .color!
            .computeLuminance();
        final ratio = ink > surface
            ? (ink + .05) / (surface + .05)
            : (surface + .05) / (ink + .05);
        expect(ratio, greaterThanOrEqualTo(4.5));
      });
    }
  }
}
