import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:protocol_lab/app/ht_tokens.dart';
import 'package:protocol_lab/app/theme.dart';
import 'package:protocol_lab/core/log/session_log.dart';
import 'package:protocol_lab/core/ui/tool_scaffold.dart';

// HT ecosystem spec §10.2: status colors come only from the shared tokens.
void main() {
  test('no color codes in the app outside the shared token file', () {
    final colorCode = RegExp(r'Color\(0x|Colors\.(green|red|amber|yellow)');
    final offenders = [
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') && !file.path.endsWith('ht_tokens.dart'))
          for (final (index, line) in file.readAsLinesSync().indexed)
            if (colorCode.hasMatch(line)) '${file.path}:${index + 1}: ${line.trim()}',
    ];
    expect(offenders, isEmpty);
  });

  test('the theme uses the shared tokens in light and dark', () {
    expect(lightTheme.extension<StatusColors>()!.shared, same(htLight));
    expect(darkTheme.extension<StatusColors>()!.shared, same(htDark));
  });

  for (final (isConnected, key, icon, color) in [
    (true, 'link-connected', Icons.circle, htLight.connectionConnected),
    (false, 'link-offline', Icons.circle_outlined, htLight.connectionOffline),
  ]) {
    testWidgets('connection dot when ${isConnected ? 'connected' : 'offline'}: never a health color', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: lightTheme,
          home: ToolScaffold(
            toolId: 'tcp',
            title: 'TCP',
            log: SessionLog(),
            configure: const SizedBox(),
            talk: const SizedBox(),
            status: isConnected ? 'connected' : 'not connected',
            isConnected: isConnected,
          ),
        ),
      );
      final dot = tester.widget<Icon>(find.byKey(ValueKey(key)));
      expect(dot.icon, icon);
      expect(dot.color, color);
      expect(dot.color, isNot(htLight.healthFault));
    });
  }
}
