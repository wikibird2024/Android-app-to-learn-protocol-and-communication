import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:protocol_lab/app/app.dart';
import 'package:protocol_lab/core/settings/tool_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _openQrTool(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({'tool.mqtt.last': '{"clientId":"keep-me"}'});
  final store = await SharedPreferences.getInstance();
  await tester.pumpWidget(ProviderScope(overrides: [sharedPreferencesProvider.overrideWithValue(store)], child: const ProtocolLabApp()));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('tile-qr')));
  await tester.pumpAndSettle();
}

Future<void> _paste(WidgetTester tester, String text) async {
  await tester.enterText(find.widgetWithText(TextField, 'Or paste the text'), text);
  await tester.tap(find.byKey(const ValueKey('qr-decode')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a pasted mqtt:// link opens MQTT filled in; Back returns to QR', (tester) async {
    await _openQrTool(tester);
    await _paste(tester, 'mqtt://broker.lan:1884');
    expect(find.text('link'), findsOneWidget, reason: 'moved to the Talk tab');
    await tester.tap(find.byKey(const ValueKey('qr-open-mqtt')));
    await tester.pumpAndSettle();
    expect(find.text('MQTT'), findsWidgets);
    expect(find.widgetWithText(TextField, 'broker.lan'), findsOneWidget);
    expect(find.widgetWithText(TextField, '1884'), findsOneWidget);
    final saved = (await SharedPreferences.getInstance()).getString('tool.mqtt.last')!;
    expect(saved, contains('keep-me'), reason: 'other saved MQTT settings stay');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('QR codes'), findsWidgets);
  });

  testWidgets('a Matter code is shown, with no tool to open', (tester) async {
    await _openQrTool(tester);
    await _paste(tester, 'MT:Y.K9042C00KA0648G00');
    expect(find.text('Matter pairing code'), findsOneWidget);
    expect(find.textContaining('discriminator 3840'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
  });
}
