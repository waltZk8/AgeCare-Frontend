import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as data;
import 'package:timezone/timezone.dart' as tz;

final careClockProvider = Provider.autoDispose<DateTime>((ref) {
  final now = DateTime.now();
  final timer = Timer(
      Duration(milliseconds: 60000 - now.second * 1000 - now.millisecond),
      ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return now;
});

final _santiago = (() {
  data.initializeTimeZones();
  return tz.getLocation('America/Santiago');
})();

DateTime santiagoCivilTime(DateTime instant) =>
    tz.TZDateTime.from(instant, _santiago);

enum CareUrgency {
  late('Atrasado', Icons.priority_high, Color(0xff851535), Color(0xffffdde5)),
  soon('Pronto', Icons.schedule, Color(0xff684100), Color(0xffffe5a8)),
  later(
      'Programado', Icons.event_outlined, Color(0xff173e74), Color(0xffdfebff)),
  done('Hecho', Icons.check_circle_outline, Color(0xff155532),
      Color(0xffd9f5e1));

  const CareUrgency(this.label, this.icon, this.ink, this.fill);
  final String label;
  final IconData icon;
  final Color ink, fill;
}

/// Dates and times are Santiago civil values from the circle API.
class CareTiming extends ConsumerWidget {
  final String date;
  final String? time;
  final bool done, medication;
  const CareTiming(
      {super.key,
      required this.date,
      this.time,
      this.done = false,
      this.medication = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = tz.TZDateTime.from(ref.watch(careClockProvider), _santiago);
    final day = DateTime.tryParse('${date}T00:00:00Z');
    if (day == null) return const SizedBox.shrink();
    final CareUrgency state;
    String? label;
    if (done) {
      state = CareUrgency.done;
    } else if (time == null) {
      final days =
          day.difference(DateTime.utc(now.year, now.month, now.day)).inDays;
      state = days <= 1
          ? CareUrgency.late
          : days <= 7
              ? CareUrgency.soon
              : CareUrgency.later;
      label = switch (days) {
        0 => 'Hoy',
        1 => 'Mañana',
        < 0 => 'Fecha pasada',
        _ => 'En $days días',
      };
    } else {
      final parts = time!.split(':');
      if (parts.length < 2) return const SizedBox.shrink();
      final hour = int.tryParse(parts[0]), minute = int.tryParse(parts[1]);
      if (hour == null ||
          hour < 0 ||
          hour > 23 ||
          minute == null ||
          minute < 0 ||
          minute > 59) {
        return const SizedBox.shrink();
      }
      final due =
          tz.TZDateTime(_santiago, day.year, day.month, day.day, hour, minute);
      final diff = due.difference(now);
      state = diff.isNegative
          ? CareUrgency.late
          : diff < const Duration(hours: 1)
              ? CareUrgency.soon
              : CareUrgency.later;
      label = '${state.label} · $time';
    }
    final strong = medication && state == CareUrgency.late;
    final invert = (Theme.of(context).brightness == Brightness.dark) != strong;
    final fg = invert ? state.fill : state.ink;
    return Align(
        alignment: AlignmentDirectional.centerStart,
        child: DecoratedBox(
            decoration: BoxDecoration(
                color: invert ? state.ink : state.fill,
                borderRadius: BorderRadius.circular(8),
                border: strong ? Border.all(color: fg, width: 2) : null),
            child: Padding(
                padding: EdgeInsets.all(strong ? 10 : 6),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(state.icon, size: strong ? 26 : 20, color: fg),
                  const SizedBox(width: 6),
                  Flexible(
                      child: Text(label ?? state.label,
                          style: TextStyle(
                              color: fg,
                              fontWeight:
                                  strong ? FontWeight.bold : FontWeight.w600))),
                ]))));
  }
}
