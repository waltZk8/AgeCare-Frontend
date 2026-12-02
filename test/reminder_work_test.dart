import 'dart:async';

import 'package:agecare_app/core/reminders/reminder_work.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('un cambio durante la consulta deja una única sucesora confirmada',
      () async {
    var waiting = false; // The first query is running and has no successor.
    var appended = 0;
    final registrationReturned = Completer<void>();
    Future<void> hint() => enqueueReminderSuccessor(
          hasWaitingWork: () async => waiting,
          append: () async {
            appended++;
            registrationReturned.complete();
          },
        );

    var confirmed = false;
    final duringQuery = hint().then((_) => confirmed = true);
    await registrationReturned.future;
    expect(confirmed, isFalse);
    waiting = true;
    await duringQuery;
    await Future.wait([hint(), hint(), hint()]);
    expect(appended, 1);
  });
}
