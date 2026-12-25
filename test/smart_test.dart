import 'dart:io';

import 'package:esca_smartdevice/backend.dart';
import 'package:esca_smartdevice/controller.dart';
import 'package:esca_smartdevice/kit/kit.dart';
import 'package:esca_smartdevice/main.dart';
import 'package:esca_smartdevice/smart_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_backend.dart';

Future<(IotController, FakeIotBackend)> openApp(WidgetTester tester, {STab tab = STab.devices, EscaStatus status = const EscaStatus()}) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final b = FakeIotBackend();
  final c = IotController(b);
  await c.start();
  await tester.pumpWidget(SmartApp(controller: c, status: FixedStatusSource(status), ready: Future.value(), initial: tab));
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 200));
  return (c, b);
}

Future<void> settle(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
}

void main() {
  test('GetDevice becomes a device with its values and commands', () {
    final d = DBusIotBackend.deviceFrom(const {
      'id': 'pump1',
      'name': 'Pump relay 1',
      'profile': 'dio-output',
      'transport': 'gpio',
      'state': 'online',
      'params': '{"line": "dio.out3"}',
      'properties': '{"on": {"type": "bool", "unit": "", "access": "rw", "value": true, "ts": 1700000000000}}',
      'commands': '[{"name": "set", "args": {"on": "bool"}}]',
    });
    expect(d.kind, 'DIO out3');
    expect(d.switchable, isTrue);
    expect(d.main!.text, 'On');
    expect(const Prop(name: 'level', unit: '%', value: 64.5).text, '64.5 %');
    expect(const Prop(name: 'co2', unit: 'ppm', value: 612).text, '612 ppm');
  });

  testWidgets('devices: every device with its value, filtered by kind', (tester) async {
    await openApp(tester);
    expect(find.text('Tank level'), findsOneWidget);
    expect(find.text('64 %'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
    expect(find.text('3 online · 1 offline'), findsOneWidget);
    await tester.tap(find.text('BLE 1'));
    await tester.pump();
    expect(find.text('Tank level'), findsNothing);
    expect(find.text('23.4 °C'), findsOneWidget);
  });

  testWidgets('live values update the cards', (tester) async {
    final (c, b) = await openApp(tester);
    b.props$.add(('tank', 'level', 58));
    await tester.pump();
    expect(find.text('58 %'), findsOneWidget);
    b.states$.add(('line2', 'offline'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Offline'), findsNWidgets(2));
    expect(c.activity.first.kind, 'alert');
  });

  testWidgets('detail: values today, linked rule, remove asks first', (tester) async {
    final (c, b) = await openApp(tester);
    await tester.tap(find.text('Tank level'));
    await settle(tester);
    expect(find.text('MIN TODAY'), findsOneWidget);
    expect(find.text('Rule "Refill tank"'), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, -300));
    await tester.pump();
    await tester.tap(find.text('Remove'));
    await settle(tester);
    expect(find.text('Remove Tank level?'), findsOneWidget);
    await tester.tap(find.text('Remove').last);
    await settle(tester);
    expect(b.calls, contains('remove tank'));
  });

  testWidgets('add: a Modbus device with its address', (tester) async {
    final (c, b) = await openApp(tester);
    await tester.tap(find.text('+ Add device'));
    await settle(tester);
    expect(find.text('Modbus RTU settings'), findsOneWidget);
    await tester.enterText(find.descendant(of: find.widgetWithText(EscaField, 'Name'), matching: find.byType(TextFormField)), 'Cabin sensor');
    await tester.enterText(find.descendant(of: find.widgetWithText(EscaField, 'Address'), matching: find.byType(TextFormField)), '9');
    await tester.tap(find.text('Add'));
    await settle(tester);
    expect(b.calls.single, 'add {profile: modbus-relay-4ch, name: Cabin sensor, port: rs485, unit: 9, baud: 9600}');
  });

  testWidgets('control: a switch asks first, then goes through esca-iotd', (tester) async {
    final (c, b) = await openApp(tester, tab: STab.control);
    expect(find.text('Board L0 · controls allowed'), findsOneWidget);
    expect(find.text('Not reachable'), findsOneWidget);
    await tester.tap(find.byType(EscaSwitch).first);
    await settle(tester);
    expect(find.text('Turn off Pump relay 1?'), findsOneWidget);
    await tester.tap(find.text('Turn off').last);
    await settle(tester);
    expect(b.calls, contains('command pump1 set {on: false}'));
    expect(c.activity.first.text, 'Pump relay 1 off · by you');
  });

  testWidgets('control: a refusal is said and logged', (tester) async {
    final (c, b) = await openApp(tester, tab: STab.control, status: const EscaStatus(level: GuardLevel(2)));
    b.deny = true;
    expect(find.text('Blocked at L2 and above'), findsWidgets);
    await tester.tap(find.byType(EscaSwitch).first);
    await settle(tester);
    await tester.tap(find.text('Turn off').last);
    await settle(tester);
    expect(find.text('Command refused'), findsOneWidget);
    expect(find.text('actuators are blocked at L2'), findsOneWidget);
    expect(c.activity.first.kind, 'refused');
  });

  testWidgets('rules: listed in words, a new one saved', (tester) async {
    final (c, b) = await openApp(tester, tab: STab.rules);
    expect(find.text('if tank.level < 40 then Pump relay 1 on'), findsOneWidget);
    await tester.tap(find.text('Refill tank'));
    await settle(tester);
    await tester.enterText(find.descendant(of: find.widgetWithText(EscaField, 'Value'), matching: find.byType(TextFormField)), '35');
    await tester.tap(find.text('Save rule'));
    await settle(tester);
    expect(b.calls.last, startsWith('rule {id: refill, name: Refill tank, when: tank.level < 35'));
    await tester.tap(find.byType(EscaSwitch).first);
    await settle(tester);
    expect(b.calls, contains('enable refill false'));
  });

  testWidgets('activity and ports', (tester) async {
    await openApp(tester, tab: STab.activity);
    expect(find.text('Refused'), findsWidgets);
    expect(find.text('heater relay.on · by user'), findsOneWidget);
    await tester.tap(find.text('Ports'));
    await settle(tester);
    expect(find.text('CAN · can0'), findsOneWidget);
    expect(find.text('SERIAL · rs485'), findsOneWidget);
  });

  test('files: activity, values and rules', () async {
    final dir = Directory.systemTemp.createTempSync('sd');
    addTearDown(() => dir.deleteSync(recursive: true));
    final b = DBusIotBackend.forFiles(dir.path);
    await b.addActivity(Activity(DateTime(2026), 'command', 'x', 'OK'));
    expect((await b.activity()).single.text, 'x');
    await b.saveRuleSpecs({'r': {'when': 'a.b > 1'}});
    expect((await b.ruleSpecs())['r']!['when'], 'a.b > 1');
  });
}
