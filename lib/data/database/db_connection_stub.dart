import 'package:drift/drift.dart';

QueryExecutor openConnection() {
  throw UnsupportedError(
    'Native SQLite database is only supported on IO platforms.',
  );
}
