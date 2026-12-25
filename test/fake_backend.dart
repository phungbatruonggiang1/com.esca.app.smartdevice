import 'dart:async';

import 'package:esca_smartdevice/backend.dart';
import 'package:esca_smartdevice/kit/kit.dart';

final t0 = DateTime.now().subtract(const Duration(seconds: 2));

class FakeIotBackend implements IotBackend {
  final calls = <String>[];
  final props$ = StreamController<(String, String, Object?)>.broadcast();
  final states$ = StreamController<(String, String)>.broadcast();
  final fired$ = StreamController<(String, bool, String)>.broadcast();
  bool deny = false;
  List<Device> devs = [
    Device(id: 'tank', name: 'Tank level', profile: 'modbus-level', transport: 'modbus', state: 'online', params: const {'port': 'rs485', 'unit': 7},
        props: [Prop(name: 'level', unit: '%', value: 64, ts: t0)]),
    Device(id: 'pump1', name: 'Pump relay 1', profile: 'dio-output', transport: 'gpio', state: 'online', params: const {'line': 'dio.out3'},
        props: [Prop(name: 'on', type: 'bool', value: true, ts: t0, writable: true)], commands: const [CommandSpec('set', {'on': 'bool'})]),
    const Device(id: 'pump2', name: 'Pump relay 2', profile: 'modbus-relay-4ch', transport: 'modbus', state: 'offline', params: {'port': 'rs485', 'unit': 12},
        props: [Prop(name: 'ch1', type: 'bool')], commands: [CommandSpec('set', {'channel': 'int', 'on': 'bool'})]),
    Device(id: 'line2', name: 'Line 2 temperature', profile: 'ble-thermometer', transport: 'ble', state: 'online',
        props: [Prop(name: 'temperature', unit: '°C', value: 23.4, ts: t0)]),
  ];
  List<RuleInfo> rls = const [RuleInfo('refill', 'Refill tank', true, 'ok')];
  Map<String, Map<String, Object?>> specs = {
    'refill': {'name': 'Refill tank', 'when': 'tank.level < 40', 'device': 'pump1', 'command': 'set', 'args': {'on': true}},
  };
  List<Activity> acts = [Activity(DateTime(2026, 11, 23, 14, 42), 'refused', 'heater relay.on · by user', 'board at L2')];

  @override
  Future<List<String>> profiles() async => const ['ble-thermometer', 'dio-input', 'dio-output', 'i2c-tmp102', 'modbus-relay-4ch', 'modbus-th-sensor', 'mqtt-switch'];
  @override
  Future<Map<String, Object?>?> profile(String name) async => null;
  @override
  Future<List<Device>> devices() async => devs;
  @override
  Future<String> addDevice(Map<String, Object?> spec) async {
    calls.add('add $spec');
    return 'new-1';
  }

  @override
  Future<void> removeDevice(String id) async => calls.add('remove $id');
  @override
  Future<Object?> read(String id, String prop) async => 64;
  @override
  Future<void> command(String id, String cmd, Map<String, Object?> args) async {
    calls.add('command $id $cmd $args');
    if (deny) throw const EscaCallException('vn.sparc.esca.Error.Denied', 'actuators are blocked at L2');
  }

  @override
  Stream<(String, String, Object?)> get propertyChanges => props$.stream;
  @override
  Stream<(String, String)> get stateChanges => states$.stream;
  @override
  Stream<(String, bool, String)> get rulesFired => fired$.stream;
  @override
  Future<List<RuleInfo>> rules() async => rls;
  @override
  Future<String> setRule(Map<String, Object?> spec) async {
    calls.add('rule $spec');
    rls = [...rls, RuleInfo('r2', '${spec['name']}', true, '')];
    return 'r2';
  }

  @override
  Future<void> removeRule(String id) async => calls.add('remove rule $id');
  @override
  Future<void> enableRule(String id, bool on) async => calls.add('enable $id $on');
  @override
  Future<List<PortInfo>> ports() async => const [
        PortInfo('can0', 'can', 'can0', {'state': 'up', 'errors': 2}),
        PortInfo('rs485', 'serial', '/dev/ttyTHS1', {'state': 'open', 'errors': 0}),
      ];
  @override
  Future<void> canSend(String port, int id, List<int> data) async => calls.add('can $port $id $data');
  @override
  Future<List<Activity>> activity() async => acts;
  @override
  Future<void> addActivity(Activity a) async => acts = [a, ...acts];
  @override
  Future<List<(DateTime, double)>> history(String device, String prop, Duration span) async =>
      [for (var i = 0; i < 48; i++) (DateTime.now().subtract(Duration(minutes: 30 * i)), 38.0 + (i * 7) % 54)];
  @override
  Future<void> keep(String device, String prop, double v) async {}
  @override
  Future<Map<String, Map<String, Object?>>> ruleSpecs() async => specs;
  @override
  Future<void> saveRuleSpecs(Map<String, Map<String, Object?>> s) async => specs = s;
  @override
  Future<void> dispose() async {}
}
