import 'package:shared_preferences/shared_preferences.dart';

/// What the home screen remembers between runs: the tools opened last (for
/// the Recent row), which tools were ever opened (ticks on "Start here"),
/// and whether "Start here" was closed.
class HomeMemory {
  HomeMemory(this._preferences);

  static const recentCount = 4;

  /// The beginner path: phone-only tools, so nothing else is needed.
  static const startHereToolIds = ['tcp', 'mqtt', 'ble'];

  final SharedPreferences _preferences;

  List<String> get recentToolIds => _preferences.getStringList('home.recent') ?? const [];

  Set<String> get openedToolIds => (_preferences.getStringList('home.opened') ?? const []).toSet();

  bool get isStartHereClosed => _preferences.getBool('home.startHereClosed') ?? false;

  bool get isStartHereDone => startHereToolIds.every(openedToolIds.contains);

  Future<void> rememberOpened(String toolId) async {
    final recent = [toolId, ...recentToolIds.where((id) => id != toolId)].take(recentCount).toList();
    await _preferences.setStringList('home.recent', recent);
    await _preferences.setStringList('home.opened', {...openedToolIds, toolId}.toList());
  }

  Future<void> closeStartHere() => _preferences.setBool('home.startHereClosed', true);
}
