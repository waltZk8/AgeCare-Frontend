// Keep individual notices even when controls are missing: those must fail QA.
List<Map> helpNotices(List<dynamic> rows) =>
    rows.cast<Map>().where((row) => row['summary'] != true).toList();
