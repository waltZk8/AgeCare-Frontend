import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/utils/care_urgency.dart';
import '../assistant/ask_about_button.dart';

String vitalLabel(String kind) => switch (kind) {
      'heart_rate' => 'Ritmo cardíaco',
      'spo2' => 'Saturación de oxígeno',
      'steps' => 'Pasos',
      'sleep' || 'sleep_duration' => 'Sueño',
      _ => 'Medición ($kind)',
    };

String vitalSourceLabel(Object? source) => switch (source) {
      'manual' => 'Origen: entrada manual',
      'wearable' => 'Origen: reloj',
      'simulator' => 'Origen: simulador',
      _ => 'Origen sin informar',
    };

enum _Sign {
  pulse('heart_rate', 'Pulso', 'lpm', Color(0xffe5484d), Icons.favorite,
      '60–100 lpm en reposo'),
  oxygen('spo2', 'Oxígeno', '%', Color(0xff0b7fd6), Icons.water_drop_rounded,
      '95–100 %'),
  sleep('sleep', 'Sueño', 'h', Color(0xff5b5bd6), Icons.nightlight_round,
      '7–8 h de sueño desde los 65 años'),
  steps('steps', 'Pasos', 'pasos', Color(0xff0f8f7f),
      Icons.directions_walk_rounded, null);

  const _Sign(this.key, this.label, this.unit, this.color, this.icon, this.ref);
  final String key, label, unit;
  final Color color;
  final IconData icon;
  final String? ref;
}

String _number(num value) => value == value.round()
    ? value.round().toString()
    : value.toStringAsFixed(1).replaceFirst('.', ',');

String vitalUnit(String kind, Object? unit) =>
    kind == 'heart_rate' && unit == 'bpm' ? 'lpm' : unit?.toString() ?? '';

String vitalNumber(num value) => _number(value);

String _hour(BuildContext context, DateTime at) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
        TimeOfDay.fromDateTime(at),
        alwaysUse24HourFormat: true);

String vitalMeasuredLabel(BuildContext context, DateTime at, {DateTime? now}) {
  final measured = santiagoCivilTime(at);
  return DateUtils.isSameDay(measured, santiagoCivilTime(now ?? DateTime.now()))
      ? 'Medido hoy ${_hour(context, measured)}'
      : 'Medido ${MaterialLocalizations.of(context).formatCompactDate(measured)}';
}

Map? vitalSummaryToday(Map? signSummary) {
  final day = (signSummary?['days'] as List?)?.whereType<Map>().lastOrNull;
  final date = day?['date'];
  if (date is! String) return null;
  final civilDate = DateTime.tryParse(date);
  return DateUtils.isSameDay(civilDate, santiagoCivilTime(DateTime.now()))
      ? day
      : null;
}

String? _rangeLabel(bool? outside, {required bool? configured}) =>
    switch ((configured, outside)) {
      (false, true) => 'Fuera de la referencia general',
      (_, true) => 'Fuera de rango',
      (true, false) => 'En rango',
      _ => null,
    };

({Color accent, Color surface, ShapeBorder shape}) _tone(
    BuildContext context, Color color,
    {bool empty = false}) {
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final highContrast = MediaQuery.highContrastOf(context);
  final dark = theme.brightness == Brightness.dark;
  final accent = highContrast
      ? scheme.onSurface
      : Color.lerp(
          color, dark ? Colors.white : Colors.black, dark ? .34 : .24)!;
  return (
    accent: accent,
    surface: empty || highContrast
        ? scheme.surfaceContainerHigh
        : Color.alphaBlend(
            color.withValues(alpha: dark ? .17 : .10), scheme.surface),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(24),
      side: BorderSide(
          width: highContrast ? 2 : 1,
          color:
              highContrast ? scheme.onSurface : accent.withValues(alpha: .36)),
    ),
  );
}

String _sleepDuration(num minutes) =>
    '${minutes.round() ~/ 60} h ${minutes.round() % 60} min';

String _sleepRating(num minutes) => switch (minutes) {
      < 360 => 'Poco descanso',
      < 420 => 'Descanso regular',
      <= 540 => 'Buen descanso',
      _ => 'Más de lo habitual',
    };

class _SleepDetails extends StatelessWidget {
  const _SleepDetails(
      {required this.minutes, required this.stages, this.compact = false});
  final num minutes;
  final Map? stages;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final phases = [
      for (final (name, label, color) in const [
        ('deep', 'Profundo', Color(0xff5542b8)),
        ('light', 'Ligero', Color(0xff7189e6)),
        ('rem', 'REM', Color(0xff017f83)),
        ('awake', 'Despierto', Color(0xffd5903d)),
      ])
        if (stages?[name] case final num value when value.isFinite && value > 0)
          (label, color, value),
    ];
    final labels = [
      for (final (label, _, value) in phases)
        '$label · ${_sleepDuration(value)}'
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(_sleepRating(minutes)),
      if (phases.isNotEmpty) ...[
        const SizedBox(height: 6),
        Semantics(
          label: 'Fases registradas. ${labels.join('. ')}',
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Row(children: [
              for (final (_, color, value) in phases)
                Expanded(
                    flex: math.max(1, (value * 60).round()),
                    child:
                        SizedBox(height: 9, child: ColoredBox(color: color))),
            ]),
          ),
        ),
        if (compact)
          const Text('Fases registradas', style: TextStyle(fontSize: 14))
        else
          Wrap(spacing: 10, runSpacing: 2, children: [
            for (var i = 0; i < phases.length; i++)
              Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(Icons.circle, color: phases[i].$2, size: 8),
                    Text(labels[i]),
                  ]),
          ]),
      ],
    ]);
  }
}

class VitalCardGrid extends StatelessWidget {
  const VitalCardGrid(
      {super.key,
      required this.cards,
      this.columns = true,
      this.minimumWidth = 540});
  final List<Widget> cards;
  final bool columns;
  final double minimumWidth;

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (_, constraints) {
        if (!columns ||
            constraints.maxWidth < minimumWidth ||
            MediaQuery.textScalerOf(context).scale(16) > 21) {
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch, children: cards);
        }
        return Column(children: [
          for (var i = 0; i < cards.length; i += 2)
            IntrinsicHeight(
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                  Expanded(child: cards[i]),
                  const SizedBox(width: 10),
                  Expanded(
                      child: i + 1 < cards.length
                          ? cards[i + 1]
                          : const SizedBox()),
                ])),
        ]);
      });
}

class VitalReadingCard extends StatelessWidget {
  const VitalReadingCard(
      {super.key,
      required this.reading,
      this.patientId,
      this.configuredThreshold,
      this.stepsSummary,
      this.preview = false});
  final Map<String, dynamic> reading;
  final String? patientId;
  final bool? configuredThreshold;
  final Map? stepsSummary;
  final bool preview;

  @override
  Widget build(BuildContext context) {
    final kind = reading['type'].toString();
    final sign = _Sign.values
        .where((sign) =>
            sign.key == kind || sign == _Sign.sleep && kind == 'sleep_duration')
        .firstOrNull;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dailySteps = stepsSummary;
    final today = vitalSummaryToday(dailySteps);
    final raw = dailySteps == null ? reading['value'] : today?['total'];
    final value = raw is num && raw.isFinite ? raw : null;
    final tone = _tone(context, sign?.color ?? scheme.primary);
    final unit =
        dailySteps == null ? vitalUnit(kind, reading['unit']) : 'pasos hoy';
    final label = vitalLabel(kind);
    final source = vitalSourceLabel(
        dailySteps == null ? reading['source'] : today?['source']);
    final status = dailySteps == null
        ? _rangeLabel(reading['out_of_range'] as bool?,
            configured: configuredThreshold)
        : null;
    final measuredAt = dailySteps == null
        ? reading['measured_at']
        : value == null
            ? null
            : (dailySteps['today_samples'] as List?)
                ?.whereType<Map>()
                .lastOrNull?['measured_at'];
    final at = DateTime.tryParse(measuredAt?.toString() ?? '')?.toLocal();
    return Card(
      margin: const EdgeInsets.only(top: 8),
      elevation: 0,
      color: tone.surface,
      shape: tone.shape,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            if (sign != null)
              _VitalMark(
                  sign: sign,
                  color: tone.accent,
                  value: value,
                  compact: true,
                  animate: false)
            else
              Icon(Icons.monitor_heart_outlined, color: tone.accent),
            const SizedBox(width: 8),
            Expanded(child: Text(label, style: theme.textTheme.titleMedium)),
          ]),
          if (value != null)
            Text.rich(TextSpan(children: [
              TextSpan(
                  text: sign == _Sign.sleep
                      ? _sleepDuration(value)
                      : vitalNumber(value),
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w900,
                  )),
              if (unit.isNotEmpty && sign != _Sign.sleep)
                TextSpan(text: ' $unit'),
            ]))
          else
            Text(today?['complete'] == false
                ? 'Total no disponible'
                : 'Todavía no hay datos'),
          if (dailySteps == null || value != null)
            Text('$source. Sin verificación clínica.'),
          if (sign == _Sign.sleep && value != null)
            _SleepDetails(
                minutes: value, stages: reading['sleep_stages'] as Map?),
          if (at != null)
            Text(preview
                ? vitalMeasuredLabel(context, at)
                : 'Hora del teléfono: ${MaterialLocalizations.of(context).formatFullDate(at)} ${_hour(context, at)}'),
          if (status != null)
            Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Icon(
                      reading['out_of_range'] == true
                          ? Icons.warning_amber_rounded
                          : Icons.check_circle_outline,
                      color: reading['out_of_range'] == true
                          ? scheme.error
                          : scheme.onSurface),
                  Text(status,
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ]),
          if (patientId != null)
            AskAboutButton(
                patientId: patientId!,
                kind: 'vital',
                id: reading['reading_id'],
                label: label),
        ]),
      ),
    );
  }
}

class VitalsDashboard extends StatelessWidget {
  const VitalsDashboard({
    super.key,
    required this.patientId,
    required this.isElder,
    required this.summary,
    required this.items,
    this.atHome = false,
    this.legacy = false,
  });

  final String patientId;
  final bool isElder, atHome, legacy;
  final Map<String, dynamic> summary;
  final Iterable<Map<String, dynamic>> items;

  @override
  Widget build(BuildContext context) {
    final latest = {
      for (final row in items)
        (row['type'] == 'sleep_duration' ? 'sleep' : row['type']): row,
    };
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: isElder ? 580 : 760),
        child: LayoutBuilder(
            builder: (context, constraints) => VitalCardGrid(
                  columns: atHome,
                  minimumWidth: 308,
                  cards: [
                    for (final sign in _Sign.values)
                      _SignCard(
                        key: ValueKey('vital-dashboard-${sign.key}'),
                        sign: sign,
                        patient: patientId,
                        elder: isElder,
                        atHome: atHome,
                        legacy: legacy,
                        compact: constraints.maxWidth < 440,
                        reading: latest[sign.key],
                        summary: summary[sign.key] as Map<String, dynamic>? ??
                            const {},
                      ),
                  ],
                )),
      ),
    );
  }
}

class _SignCard extends StatelessWidget {
  const _SignCard({
    super.key,
    required this.sign,
    required this.patient,
    required this.elder,
    required this.atHome,
    required this.legacy,
    required this.compact,
    required this.reading,
    required this.summary,
  });

  final _Sign sign;
  final String patient;
  final bool elder, compact, atHome, legacy;
  final Map<String, dynamic>? reading;
  final Map<String, dynamic> summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final days = (summary['days'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .toList() ??
        [];
    final today = vitalSummaryToday(summary);
    final samples = today == null
        ? const <Map<String, dynamic>>[]
        : (summary['today_samples'] as List?)
                ?.whereType<Map<String, dynamic>>()
                .toList() ??
            [];
    final stepTotal = sign == _Sign.steps && !legacy;
    final raw = stepTotal ? (today?['total']) : reading?['value'];
    final value = raw is num && raw.isFinite ? raw : null;
    final threshold = summary['threshold'] as Map<String, dynamic>?;
    final min = threshold?['min'] as num?;
    final max = threshold?['max'] as num?;
    final reference = min != null && max != null
        ? '${atHome ? 'Ideal' : 'Ideal del círculo'}: ${_number(min)}–${_number(max)} ${sign.unit}'
        : sign.ref == null
            ? null
            : '${atHome ? 'Referencia' : 'Referencia general'}: ${atHome && sign == _Sign.sleep ? '7–8 h desde los 65 años' : sign.ref}';
    final outside = reading?['out_of_range'] as bool?;
    final status = _rangeLabel(outside,
        configured: legacy ? null : min != null && max != null);
    final tone = _tone(context, sign.color, empty: value == null && !atHome);
    final accent = tone.accent;
    final body = theme.textTheme.bodyLarge?.copyWith(fontSize: elder ? 20 : 16);
    final instant = DateTime.tryParse(reading?['measured_at'] as String? ?? '');
    final at = instant == null ? null : santiagoCivilTime(instant);
    final local = MaterialLocalizations.of(context);
    // El total de pasos puede corresponder a un origen distinto a la última muestra individual.
    final summarizedAt = stepTotal
        ? DateTime.tryParse(samples.lastOrNull?['measured_at'] as String? ?? '')
            ?.toLocal()
        : at;
    final source = stepTotal ? (today?['source']) : reading?['source'];
    final largeText =
        compact && MediaQuery.textScalerOf(context).scale(36) >= 54;
    final wideValue =
        atHome || (value != null && (largeText || sign == _Sign.sleep));
    final keepPercentTogether = atHome && sign == _Sign.oxygen;
    final measurement = value != null
        ? Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            children: [
              Text(sign == _Sign.sleep ? _sleepDuration(value) : _number(value),
                  style: TextStyle(
                      fontSize: atHome
                          ? sign == _Sign.sleep
                              ? 24
                              : 32
                          : elder
                              ? 36
                              : 38,
                      height: 1.2,
                      fontWeight: FontWeight.w900)),
              if (sign != _Sign.sleep)
                Text(stepTotal ? 'pasos hoy' : sign.unit),
            ],
          )
        : Text(switch (sign) {
            _Sign.sleep => 'Aún no hay registros de sueño',
            _Sign.steps when today?['complete'] == false =>
              'Total no disponible',
            _ => 'Todavía no hay datos',
          });

    return Card(
      color: tone.surface,
      elevation: 0,
      margin: const EdgeInsets.only(top: 12),
      shape: tone.shape,
      child: Padding(
        padding:
            EdgeInsets.symmetric(horizontal: largeText ? 12 : 16, vertical: 16),
        child: DefaultTextStyle.merge(
          style: body!.copyWith(color: scheme.onSurface, height: 1.35),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _VitalMark(
                      sign: sign, color: accent, value: value, compact: atHome),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(sign.label,
                              style: TextStyle(
                                  fontSize: atHome
                                      ? 18
                                      : elder
                                          ? 22
                                          : 20,
                                  fontWeight: FontWeight.w800)),
                        ),
                        if (!wideValue) ...[
                          const SizedBox(height: 4),
                          measurement,
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              if (wideValue) ...[
                if (atHome) const SizedBox(height: 4),
                measurement,
              ],
              if (reference != null) ...[
                const SizedBox(height: 10),
                Text(
                    keepPercentTogether
                        ? reference
                            .replaceAll('–', '–\u2060')
                            .replaceAll(' %', '\u00a0%')
                        : reference,
                    semanticsLabel: keepPercentTogether ? reference : null,
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: atHome ? 15 : null)),
              ],
              if (value != null) ...[
                const SizedBox(height: 8),
                Text(
                    atHome
                        ? vitalSourceLabel(source)
                        : '${vitalSourceLabel(source)}. Sin verificación clínica.',
                    style: atHome ? const TextStyle(fontSize: 14) : null),
                if ((elder || sign == _Sign.sleep) && summarizedAt != null) ...[
                  const SizedBox(height: 8),
                  Text(vitalMeasuredLabel(context, summarizedAt),
                      style: atHome ? const TextStyle(fontSize: 15) : null),
                ],
                if (sign == _Sign.sleep)
                  _SleepDetails(
                      minutes: value,
                      stages: reading?['sleep_stages'] as Map?,
                      compact: atHome),
                if (status != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Icon(
                            outside == true
                                ? Icons.warning_amber_rounded
                                : Icons.check_circle_outline,
                            color: outside == true
                                ? scheme.error
                                : scheme.onSurface),
                        Text(status,
                            style:
                                const TextStyle(fontWeight: FontWeight.w800)),
                      ],
                    ),
                  ),
              ],
              if (!elder &&
                  sign == _Sign.sleep &&
                  days.any((day) => day['total'] != null))
                _Chart(
                    title: 'Sueño de los últimos 7 días',
                    rows: days,
                    field: 'total',
                    color: accent,
                    unit: 'min'),
              if (!elder && sign != _Sign.sleep) ...[
                if (at != null) ...[
                  const SizedBox(height: 8),
                  Text('Última muestra: ${local.formatFullDate(at)} '
                      '${_hour(context, at)}'),
                  if (reading?['source'] != source)
                    Text(vitalSourceLabel(reading?['source'])),
                ],
                if (today?['min'] case final num low
                    when sign != _Sign.steps) ...[
                  const SizedBox(height: 12),
                  const Text('Resumen de hoy',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                  Wrap(spacing: 16, runSpacing: 4, children: [
                    Text('Mínimo ${_number(low)} ${sign.unit}'),
                    Text(
                        'Máximo ${_number(today!['max'] as num)} ${sign.unit}'),
                    Text(
                        'Promedio ${_number(today['average'] as num)} ${sign.unit}'),
                  ]),
                ],
                if (sign == _Sign.pulse && samples.isNotEmpty)
                  _Chart(
                    key: const Key('vital-chart-heart_rate'),
                    title: 'Pulso de hoy',
                    rows: samples,
                    field: 'value',
                    color: accent,
                    unit: sign.unit,
                  ),
                if (days.any((day) =>
                    day[sign == _Sign.steps ? 'total' : 'average'] != null))
                  _Chart(
                    title: sign == _Sign.steps
                        ? 'Pasos de los últimos 7 días'
                        : 'Promedios de los últimos 7 días',
                    rows: days,
                    field: sign == _Sign.steps ? 'total' : 'average',
                    color: accent,
                    unit: sign.unit,
                  ),
                if (today?['complete'] == false) ...[
                  const SizedBox(height: 8),
                  const Text(
                      'El día supera el límite del resumen. Revisa el historial.'),
                ],
              ],
              if (!elder && reading != null)
                AskAboutButton(
                    patientId: patient,
                    kind: 'vital',
                    id: reading!['reading_id'],
                    label: vitalLabel(sign.key)),
            ],
          ),
        ),
      ),
    );
  }
}

class _VitalMark extends StatefulWidget {
  const _VitalMark(
      {required this.sign,
      required this.color,
      required this.value,
      this.compact = false,
      this.animate = true});
  final _Sign sign;
  final Color color;
  final num? value;
  final bool compact, animate;

  @override
  State<_VitalMark> createState() => _VitalMarkState();
}

class _VitalMarkState extends State<_VitalMark>
    with SingleTickerProviderStateMixin {
  late final _beat = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1500));
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _beat.stop();
      _beat.value = 0;
    } else if (!_started &&
        widget.animate &&
        widget.sign == _Sign.pulse &&
        widget.value != null) {
      _started = true;
      _beat.forward();
    }
  }

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final icon = Icon(widget.sign.icon, color: widget.color, size: 35);
    final mark = SizedBox.square(
      dimension: 74,
      child: CustomPaint(
        painter: _MarkPainter(widget.sign, widget.color, widget.value),
        child: Center(
          child: AnimatedBuilder(
            animation: _beat,
            child: icon,
            builder: (_, child) => Transform.scale(
              scale: 1 + .15 * math.pow(math.sin(_beat.value * 3 * math.pi), 2),
              child: child,
            ),
          ),
        ),
      ),
    );
    return ExcludeSemantics(
        child: widget.compact
            ? SizedBox.square(dimension: 52, child: FittedBox(child: mark))
            : mark);
  }
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.sign, this.color, this.value);
  final _Sign sign;
  final Color color;
  final num? value;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final halo = Rect.fromCircle(center: center, radius: 36);
    canvas.drawCircle(
        center,
        36,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: .29),
              color.withValues(alpha: .03)
            ],
          ).createShader(halo));
    canvas.drawCircle(
        center,
        25,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = color.withValues(alpha: .20));
    if (sign == _Sign.sleep) {
      final star = Paint()..color = color;
      for (final (x, y) in [(54.0, 16.0), (17.0, 24.0), (56.0, 56.0)]) {
        final shape = Path()
          ..moveTo(x, y - 5)
          ..quadraticBezierTo(x + 1, y - 1, x + 5, y)
          ..quadraticBezierTo(x + 1, y + 1, x, y + 5)
          ..quadraticBezierTo(x - 1, y + 1, x - 5, y)
          ..quadraticBezierTo(x - 1, y - 1, x, y - 5)
          ..close();
        canvas.drawPath(shape, star);
      }
    }
    final reading = value;
    if (reading == null || (sign != _Sign.pulse && sign != _Sign.oxygen)) {
      return;
    }
    final ring = Rect.fromCircle(center: center, radius: 32);
    final pulse = sign == _Sign.pulse;
    final sweep = pulse ? math.pi * 1.55 : math.pi * 2;
    final start = pulse ? math.pi * .725 : -math.pi / 2;
    final paint = Paint()
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke
      ..color = color.withValues(alpha: .24);
    canvas.drawArc(ring, start, sweep, false, paint);
    canvas.drawArc(
        ring,
        start,
        sweep * (reading / (pulse ? 240 : 100)).clamp(0, 1),
        false,
        paint..color = color);
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.sign != sign || old.color != color || old.value != value;
}

class _Chart extends StatelessWidget {
  const _Chart(
      {super.key,
      required this.title,
      required this.rows,
      required this.field,
      required this.color,
      required this.unit});
  final String title, field, unit;
  final List<Map<String, dynamic>> rows;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final bars = field == 'total';
    final daily = field != 'value';
    final values = [for (final row in rows) row[field] as num?];
    final instants = daily
        ? <int>[]
        : [
            for (final row in rows)
              DateTime.parse(row['measured_at'] as String)
                  .millisecondsSinceEpoch,
          ];
    final labels = [
      if (daily)
        for (final row in rows)
          '${row['date']}: ${row[field] == null ? 'sin datos' : '${_number(row[field] as num)} $unit'}'
              '${row['source'] == null ? '' : '. ${vitalSourceLabel(row['source'])}'}',
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Semantics(
            label: daily
                ? labels.join('. ')
                : '${values.length} muestras reales en orden de medición',
            child: SizedBox(
              height: 72,
              width: double.infinity,
              child: CustomPaint(
                  painter: _ChartPainter(values, instants, color, bars: bars)),
            ),
          ),
          if (bars && values.lastOrNull != null)
            const Text('La barra marcada corresponde a hoy.'),
        ],
      ),
    );
  }
}

class _ChartPainter extends CustomPainter {
  const _ChartPainter(this.values, this.instants, this.color,
      {required this.bars});
  final List<num?> values;
  final List<int> instants;
  final Color color;
  final bool bars;

  @override
  void paint(Canvas canvas, Size size) {
    final actual = values.whereType<num>();
    if (actual.isEmpty) return;
    final high = actual.reduce(math.max);
    final low = bars ? 0 : actual.reduce(math.min);
    final bottom = size.height - 5;
    final top = 5.0;
    final paint = Paint()
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(0, bottom), Offset(size.width, bottom),
        Paint()..color = color.withValues(alpha: .28));
    Offset? previous;
    for (var i = 0; i < values.length; i++) {
      final value = values[i];
      if (value == null) {
        previous = null;
        continue;
      }
      final y = high == low
          ? (bars ? bottom : size.height / 2)
          : bottom - (value - low) / (high - low) * (bottom - top);
      if (bars) {
        final slot = size.width / values.length;
        final rect = Rect.fromLTWH(
            slot * (i + .17), y, slot * .66, math.max(bottom - y, 2));
        final bar = RRect.fromRectAndRadius(rect, const Radius.circular(5));
        final today = i == values.length - 1;
        canvas.drawRRect(
            bar, paint..color = today ? color : color.withValues(alpha: .55));
        if (today) {
          canvas.drawCircle(Offset(rect.center.dx, math.max(2, y - 4)), 2,
              paint..color = color);
        }
      } else {
        final ratio = instants.isNotEmpty && instants.first != instants.last
            ? (instants[i] - instants.first) / (instants.last - instants.first)
            : values.length == 1
                ? .5
                : i / (values.length - 1);
        final point = Offset(5 + ratio * (size.width - 10), y);
        if (previous != null) {
          canvas.drawLine(previous, point, paint..color = color);
        }
        canvas.drawCircle(point, 2.6, paint..color = color);
        previous = point;
      }
    }
  }

  @override
  bool shouldRepaint(_ChartPainter old) =>
      old.values != values ||
      old.instants != instants ||
      old.color != color ||
      old.bars != bars;
}
