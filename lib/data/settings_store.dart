import 'app_database.dart';

/// Reads and writes the app database's key/value settings table.
class SettingsStore {
  final AppDatabase app;

  SettingsStore(this.app);

  Future<String?> get(String key) async {
    final row = await (app.select(app.settings)..where((s) => s.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> set(String key, String value) =>
      app.into(app.settings).insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));
}
