// GENERATED from HT_ecosystem design/tokens.json v0.1.0. Do not edit: change the source.
import 'dart:ui' show Color;

class HtColors {
  const HtColors({
    required this.healthOk,
    required this.healthWarning,
    required this.healthFault,
    required this.healthUnknown,
    required this.activityIdle,
    required this.activityWorking,
    required this.activityNeedsYou,
    required this.activityDone,
    required this.connectionConnected,
    required this.connectionOffline,
    required this.actionStop,
  });

  final Color healthOk;
  final Color healthWarning;
  final Color healthFault;
  final Color healthUnknown;
  final Color activityIdle;
  final Color activityWorking;
  final Color activityNeedsYou;
  final Color activityDone;
  final Color connectionConnected;
  final Color connectionOffline;
  final Color actionStop;
}

const HtColors htLight = HtColors(
  healthOk: Color(0xFF23935A),
  healthWarning: Color(0xFFC98A0B),
  healthFault: Color(0xFFD4482F),
  healthUnknown: Color(0xFF7D8696),
  activityIdle: Color(0xFF7D8696),
  activityWorking: Color(0xFF1E88E5),
  activityNeedsYou: Color(0xFFC98A0B),
  activityDone: Color(0xFF23935A),
  connectionConnected: Color(0xFF00897B),
  connectionOffline: Color(0xFF7D8696),
  actionStop: Color(0xFFC62828),
);

const HtColors htDark = HtColors(
  healthOk: Color(0xFF46C785),
  healthWarning: Color(0xFFF0B53C),
  healthFault: Color(0xFFFF6B52),
  healthUnknown: Color(0xFF8A93A4),
  activityIdle: Color(0xFF8A93A4),
  activityWorking: Color(0xFF64B5F6),
  activityNeedsYou: Color(0xFFF0B53C),
  activityDone: Color(0xFF46C785),
  connectionConnected: Color(0xFF4DB6AC),
  connectionOffline: Color(0xFF8A93A4),
  actionStop: Color(0xFFE53935),
);
