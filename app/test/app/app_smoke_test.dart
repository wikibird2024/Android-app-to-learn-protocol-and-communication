import 'package:flutter/material.dart';

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:protocol_lab/app/app.dart';
import 'package:protocol_lab/core/settings/tool_settings.dart';
import 'package:protocol_lab/tools/tool_catalog.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpApp(WidgetTester tester, {Map<String, Object> preferences = const {}}) async {
  SharedPreferences.setMockInitialValues(preferences);
  final store = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(overrides: [sharedPreferencesProvider.overrideWithValue(store)], child: const ProtocolLabApp()),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('home groups tools by what they need, with no marks on the tiles', (tester) async {
    await _pumpApp(tester);
    expect(find.text('Phone only'), findsOneWidget);
    expect(find.text('With hardware'), findsOneWidget);
    expect(find.byType(Badge), findsNothing);
    for (final tool in toolCatalog.take(5)) {
      expect(find.byKey(ValueKey('tile-${tool.id}')), findsOneWidget, reason: tool.id);
    }
  });

  for (final (label, preferences) in [
    ('a beginner: Start here', <String, Object>{}),
    ('later: Recent', <String, Object>{'home.startHereClosed': true, 'home.recent': ['mqtt', 'i2c', 'modbus', 'serial']}),
  ]) {
    testWidgets('home fits a phone screen for $label: every usable tool is a tile, no scrolling', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400); // a common phone, 2.75 px per dp
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      await _pumpApp(tester, preferences: preferences);
      final isBeginner = preferences.isEmpty;
      expect(find.byKey(const ValueKey('home-start-here')), isBeginner ? findsOneWidget : findsNothing);
      expect(find.byKey(const ValueKey('recent-modbus')), isBeginner ? findsNothing : findsOneWidget);
      final screenHeight = tester.view.physicalSize.height / tester.view.devicePixelRatio;
      for (final tool in toolCatalog.where((tool) => tool.needs != ToolNeeds.bridgeC6 && tool.needs != ToolNeeds.learnOnly)) {
        final tile = find.byKey(ValueKey('tile-${tool.id}'));
        expect(tile, findsOneWidget, reason: tool.id);
        expect(tester.getRect(tile).bottom, lessThanOrEqualTo(screenHeight), reason: '${tool.id} is below the screen');
      }
    });
  }

  testWidgets('C6-only and notes-only tools sit under More', (tester) async {
    await _pumpApp(tester);
    expect(find.byKey(const ValueKey('tile-zigbee')), findsNothing);
    expect(find.byKey(const ValueKey('tile-lora')), findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('home-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-more')));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -1000)); // the opened list
    await tester.pumpAndSettle();
    for (final id in ['zigbee', 'thread', 'lora', 'lin']) {
      expect(find.byKey(ValueKey('tool-$id')), findsOneWidget, reason: id);
    }
  });

  testWidgets('Start here: opening a step ticks it; Hide keeps it hidden and shows Recent', (tester) async {
    await _pumpApp(tester);
    expect(find.byKey(const ValueKey('home-start-here')), findsOneWidget);
    expect(find.byKey(const ValueKey('recent-tcp')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('start-tcp')));
    await tester.pumpAndSettle();
    expect(find.text('Setup'), findsOneWidget); // the TCP tool opened
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const ValueKey('start-tcp')), matching: find.byIcon(Icons.check_circle)), findsOneWidget);
    expect(find.byKey(const ValueKey('recent-tcp')), findsNothing, reason: 'Recent waits until Start here is gone');
    await tester.tap(find.byKey(const ValueKey('home-start-here-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-start-here')), findsNothing);
    expect(find.byKey(const ValueKey('recent-tcp')), findsOneWidget);
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getBool('home.startHereClosed'), isTrue);
  });

  // Tools that start native work (BLE scan, NFC, serial list) on open are
  // left to the phone check; these open with no plugin call.
  for (final id in ['tcp', 'udp', 'mqtt', 'http', 'coap', 'mdns', 'qr', 'websocket', 'bridge', 'i2c', 'can', 'lora']) {
    testWidgets('tool $id opens and shows its tabs', (tester) async {
      await _pumpApp(tester);
      final tool = toolById(id)!;
      final row = find.byKey(ValueKey('tool-${tool.id}'));
      // Reach the tool through the home search (a scrolled row can sit under
      // a pinned group header, where a tap hits the header).
      await tester.enterText(find.descendant(of: find.byType(SearchBar), matching: find.byType(EditableText)), tool.name);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      if (id != 'lora') {
        expect(find.text('Setup'), findsOneWidget);
        await tester.tap(find.text('Learn'));
        await tester.pumpAndSettle();
      }
      expect(find.text('No notes for this tool yet.'), findsNothing, reason: 'assets/learn/$id.md missing');
    });
  }

  testWidgets('Back from the bridge returns to the bus tool that opened it', (tester) async {
    await _pumpApp(tester);
    await tester.enterText(find.descendant(of: find.byType(SearchBar), matching: find.byType(EditableText)), 'I2C');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tool-i2c')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open ESP32 bridge'));
    await tester.pumpAndSettle();
    expect(find.text('ESP32 bridge'), findsWidgets);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('I2C'), findsWidgets, reason: 'Back must return to I2C, not Home');
    expect(find.byType(SearchBar), findsNothing);
  });

  test('every tool has a Learn note', () {
    for (final tool in toolCatalog) {
      final file = File('assets/learn/${tool.id}.md');
      expect(file.existsSync() && file.readAsStringSync().trim().isNotEmpty, isTrue, reason: tool.id);
    }
  });
}
