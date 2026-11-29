import 'package:agecare_app/core/reminders/reminder_service.dart';

class MemoryReminders implements ReminderStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async {
    value = v;
  }
}

class FakeReminderPort implements ReminderPort {
  bool granted = true, probed = false;
  int cleared = 0, calls = 0;
  int? failAt;
  final scheduled = <int, DateTime>{};
  @override
  Future<bool> permission() async => granted;
  @override
  Future<bool> allowed() async => granted;
  @override
  Future<void> schedule(int id, DateTime utc) async {
    calls++;
    if (calls == failAt) throw StateError('Fallo de prueba');
    scheduled[id] = utc;
  }

  @override
  Future<void> cancel(int id) async {
    scheduled.remove(id);
    if (id == 1) probed = false;
  }

  @override
  Future<void> cancelAll() async {
    scheduled.clear();
    probed = false;
    cleared++;
  }

  @override
  Future<void> probe() async {
    probed = true;
  }

  @override
  Future<int> activeCount() async => probed ? 1 : 0;

  @override
  Future<Set<int>> pendingIds() async => scheduled.keys.toSet();
}
