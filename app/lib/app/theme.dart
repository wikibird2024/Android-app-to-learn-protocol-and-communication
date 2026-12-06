import 'package:flutter/material.dart';

import 'ht_tokens.dart';

const _seedColor = Colors.indigo;

final lightTheme = _theme(Brightness.light);
final darkTheme = _theme(Brightness.dark);

ThemeData _theme(Brightness brightness) {
  final colors = ColorScheme.fromSeed(seedColor: _seedColor, brightness: brightness);
  final isDark = brightness == Brightness.dark;
  return ThemeData(
    colorScheme: colors,
    extensions: [StatusColors(shared: isDark ? htDark : htLight, sent: colors.primary, received: colors.tertiary, note: colors.outline)],
  );
}

/// What a color means, the same on every screen. Status (health,
/// connection, Stop) comes from the HT ecosystem's shared tokens
/// (`ht_tokens.dart`, spec §10), never a color picked here. Sent lines use
/// primary and received tertiary (like a serial terminal's two colors).
/// Errors in text use the theme's own `colorScheme.error`.
class StatusColors extends ThemeExtension<StatusColors> {
  const StatusColors({required this.shared, required this.sent, required this.received, required this.note});

  final HtColors shared;
  final Color sent;
  final Color received;
  final Color note;

  static StatusColors of(BuildContext context) => Theme.of(context).extension<StatusColors>()!;

  @override
  StatusColors copyWith({HtColors? shared, Color? sent, Color? received, Color? note}) =>
      StatusColors(shared: shared ?? this.shared, sent: sent ?? this.sent, received: received ?? this.received, note: note ?? this.note);

  // Token colors switch at the halfway point (light ↔ dark), the rest blend.
  @override
  StatusColors lerp(StatusColors? other, double t) => other == null
      ? this
      : StatusColors(
          shared: t < 0.5 ? shared : other.shared,
          sent: Color.lerp(sent, other.sent, t)!,
          received: Color.lerp(received, other.received, t)!,
          note: Color.lerp(note, other.note, t)!,
        );
}

/// Hex, frames and terminals: fixed width so columns line up. JetBrains
/// Mono ships in the app, so every phone shows the same glyphs (0 vs O).
const monospace = TextStyle(fontFamily: 'JetBrainsMono', fontFamilyFallback: ['monospace'], fontSize: 13);
