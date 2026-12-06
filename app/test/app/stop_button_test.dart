import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:protocol_lab/app/app.dart';
import 'package:protocol_lab/app/ht_tokens.dart';
import 'package:protocol_lab/core/settings/tool_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

// HT ecosystem spec §10.3: a screen that starts something shows Stop, in the
// shared Stop color, and Stop acts on the first tap. Covered here: Modbus
// poll. CAN monitor needs the bridge (integration suite); BLE scan needs the
// phone.
void main() {
  testWidgets('Modbus poll: Poll turns into Stop in the Stop color; one tap stops it', (tester) async {
    final server = (await tester.runAsync(() => ServerSocket.bind(InternetAddress.loopbackIPv4, 0)))!;
    server.listen((_) {}); // accepts; never answers, so no poll reply is needed
    addTearDown(() => tester.runAsync(server.close));

    SharedPreferences.setMockInitialValues({});
    final store = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(overrides: [sharedPreferencesProvider.overrideWithValue(store)], child: const ProtocolLabApp()));
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: find.byType(SearchBar), matching: find.byType(EditableText)), 'Modbus');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tool-modbus')));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'Device / gateway host'), '127.0.0.1');
    await tester.enterText(find.widgetWithText(TextField, 'Port'), '${server.port}');
    await tester.runAsync(() async {
      await tester.tap(find.text('Open'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Poll')).onPressed, isNotNull, reason: 'the link opened');

    await tester.tap(find.widgetWithText(OutlinedButton, 'Poll'));
    await tester.pumpAndSettle();
    final stop = find.widgetWithText(OutlinedButton, 'Stop');
    expect(stop, findsOneWidget);
    expect(tester.widget<OutlinedButton>(stop).style!.foregroundColor!.resolve({}), htLight.actionStop);

    await tester.tap(stop);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(OutlinedButton, 'Poll'), findsOneWidget, reason: 'one tap, no confirm');
    expect(stop, findsNothing);

    await tester.pumpWidget(const SizedBox()); // closes the tool and its socket
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  });
}
