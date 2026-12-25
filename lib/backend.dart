// What Smart Device reads and asks for, behind an interface so its screens
// can be tested without the bus.
//
//   Iot1   ListProfiles, ListDevices, GetDevice, AddDevice, RemoveDevice,
//          Read, Command (checked by esca-guardd), ListRules, SetRule,
//          RemoveRule, EnableRule; PropertyChanged, DeviceStateChanged,
//          RuleFired, Event
//   Bus1   ListPorts, CanSend
//   Log1   refused commands (guard, kind "deny")

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';

import 'kit/kit.dart';

@immutable
class Prop {
  const Prop({required this.name, this.type = 'float', this.unit = '', this.writable = false, this.value, this.ts, this.stale = false});

  final String name, type, unit;
  final bool writable;
  final Object? value;
  final DateTime? ts;
  final bool stale;

  String get text {
    final v = value;
    if (v == null) return '—';
    if (v is bool || type == 'bool') return v == true || v == 1 ? 'On' : 'Off';
    if (v is num) {
      final s = v is int || v == v.roundToDouble() && v.abs() > 100 ? '${v.round()}' : v.toStringAsFixed(v.abs() < 10 ? 2 : 1);
      return unit.isEmpty ? s : '$s $unit';
    }
    return '$v';
  }

  Prop withValue(Object? v, DateTime t) => Prop(name: name, type: type, unit: unit, writable: writable, value: v, ts: t, stale: false);
}

@immutable
class CommandSpec {
  const CommandSpec(this.name, this.args);

  final String name;

  /// Argument name → type (bool, int, float, string).
  final Map<String, String> args;
}

@immutable
class Device {
  const Device({
    required this.id,
    required this.name,
    required this.profile,
    this.label = '',
    this.transport = '',
    this.state = 'unknown',
    this.params = const {},
    this.props = const [],
    this.commands = const [],
  });

  final String id, name, profile, label, transport, state;
  final Map<String, Object?> params;
  final List<Prop> props;
  final List<CommandSpec> commands;

  bool get online => state == 'online' || state == 'ok';

  /// A device with a "set on" command: a switch on the control panel.
  bool get switchable => commands.any((c) => c.name == 'set' && c.args.containsKey('on'));

  Prop? get main => props.isEmpty ? null : props.first;

  /// "Modbus", "DIO 3", "BLE"…
  String get kind => switch (transport) {
        'modbus' => 'Modbus',
        'gpio' => params['line'] == null ? 'DIO' : 'DIO ${'${params['line']}'.split('.').last}',
        'i2c' => 'I2C',
        'ble' => 'BLE',
        'can' => 'CAN',
        'mqtt-local' || 'mqtt' => 'MQTT',
        'serial' => 'UART',
        _ => transport.toUpperCase(),
      };

  /// How it is reached, in one line.
  String get where {
    final p = params;
    return switch (transport) {
      'modbus' => '${p['port'] ?? 'RS-485'} · address ${p['unit'] ?? p['addr'] ?? '?'}',
      'i2c' => 'bus ${p['bus'] ?? p['port'] ?? '?'}, ${p['addr'] ?? ''}',
      'gpio' => '${p['line'] ?? ''}',
      'ble' => '${p['address'] ?? p['addr'] ?? ''}',
      'mqtt-local' || 'mqtt' => '${p['topic'] ?? ''}',
      _ => p.entries.take(2).map((e) => '${e.key} ${e.value}').join(' · '),
    };
  }

  Device copyWith({String? state, List<Prop>? props}) => Device(
      id: id, name: name, profile: profile, label: label, transport: transport, state: state ?? this.state, params: params, props: props ?? this.props, commands: commands);
}

@immutable
class RuleInfo {
  const RuleInfo(this.id, this.name, this.enabled, this.lastResult, {this.spec});

  final String id, name;
  final bool enabled;
  final String lastResult;

  /// The rule as last saved here (when, device, command…), if known.
  final Map<String, Object?>? spec;
}

@immutable
class PortInfo {
  const PortInfo(this.name, this.kind, this.device, this.info);

  final String name, kind, device;
  final Map<String, Object?> info;

  String get state => info['state'] as String? ?? 'unknown';
}

/// One line of the activity (SD6).
@immutable
class Activity {
  const Activity(this.time, this.kind, this.text, this.detail);

  factory Activity.fromJson(Map<String, Object?> j) =>
      Activity(DateTime.fromMillisecondsSinceEpoch((j['t'] as num).toInt()), j['k'] as String? ?? '', j['x'] as String? ?? '', j['d'] as String? ?? '');

  final DateTime time;

  /// command, refused, rule, alert
  final String kind;
  final String text, detail;

  Map<String, Object?> toJson() => {'t': time.millisecondsSinceEpoch, 'k': kind, 'x': text, 'd': detail};
}

abstract interface class IotBackend {
  Future<List<String>> profiles();
  Future<Map<String, Object?>?> profile(String name);
  Future<List<Device>> devices();
  Future<String> addDevice(Map<String, Object?> spec);
  Future<void> removeDevice(String id);
  Future<Object?> read(String id, String prop);
  Future<void> command(String id, String cmd, Map<String, Object?> args);
  Stream<(String, String, Object?)> get propertyChanges;
  Stream<(String, String)> get stateChanges;
  Stream<(String, bool, String)> get rulesFired;

  Future<List<RuleInfo>> rules();
  Future<String> setRule(Map<String, Object?> spec);
  Future<void> removeRule(String id);
  Future<void> enableRule(String id, bool on);

  Future<List<PortInfo>> ports();
  Future<void> canSend(String port, int id, List<int> data);

  Future<List<Activity>> activity();
  Future<void> addActivity(Activity a);

  /// Values kept for the device history: one per property per minute.
  Future<List<(DateTime, double)>> history(String device, String prop, Duration span);
  Future<void> keep(String device, String prop, double v);

  Future<Map<String, Map<String, Object?>>> ruleSpecs();
  Future<void> saveRuleSpecs(Map<String, Map<String, Object?>> s);
  Future<void> dispose();
}

/// The profiles' JSON, where esca-iotd reads them, for the add wizard.
const profileDirs = ['/usr/share/esca/iot/profiles', '/etc/esca/iot/profiles'];

class DBusIotBackend implements IotBackend {
  DBusIotBackend(DBusClient c, {String? dir})
      : _client = c,
        dir = dir ?? _dir();

  DBusIotBackend.forFiles(this.dir) : _client = null;

  final DBusClient? _client;
  DBusClient get _c => _client!;
  final String dir;
  static const _iot = 'vn.sparc.esca.Iot1';
  static const _bus = 'vn.sparc.esca.Bus1';

  static String _dir() {
    final env = Platform.environment;
    return '${env['XDG_DATA_HOME'] ?? '${env['HOME'] ?? '/tmp'}/.local/share'}/esca/smartdevice';
  }

  @override
  Future<List<String>> profiles() async =>
      ((await escaCall(_c, _iot, 'ListProfiles', const [])).first as DBusArray).children.map((v) => v.asString()).toList();

  @override
  Future<Map<String, Object?>?> profile(String name) async {
    for (final d in profileDirs.reversed) {
      try {
        return (jsonDecode(await File('$d/$name.json').readAsString()) as Map).cast<String, Object?>();
      } catch (_) {}
    }
    return null;
  }

  @override
  Future<List<Device>> devices() async {
    final r = await escaCall(_c, _iot, 'ListDevices', const []);
    final out = <Device>[];
    for (final d in (r.first as DBusArray).children) {
      if (d is! DBusStruct) continue;
      final id = d.children[0].asString();
      final info = await escaTry(_c, _iot, 'GetDevice', [DBusString(id)]);
      if (info == null) {
        out.add(Device(id: id, name: d.children[1].asString(), profile: d.children[2].asString(), state: d.children[3].asString()));
        continue;
      }
      out.add(deviceFrom(escaDict(info.first)));
    }
    return out;
  }

  /// GetDevice's a{sv} (with JSON texts for params, properties, commands).
  static Device deviceFrom(Map<String, Object?> m) {
    Object? json(String k) {
      try {
        return jsonDecode(m[k] as String? ?? 'null');
      } catch (_) {
        return null;
      }
    }

    final props = <Prop>[];
    final pj = json('properties');
    if (pj is Map) {
      for (final e in pj.entries) {
        final p = (e.value as Map).cast<String, Object?>();
        props.add(Prop(
          name: '${e.key}',
          type: p['type'] as String? ?? 'float',
          unit: p['unit'] as String? ?? '',
          writable: p['access'] == 'rw',
          value: p['value'],
          ts: p['ts'] == null ? null : DateTime.fromMillisecondsSinceEpoch((p['ts'] as num).toInt()),
          stale: p['stale'] == true,
        ));
      }
    }
    final cmds = <CommandSpec>[];
    final cj = json('commands');
    if (cj is List) {
      for (final c in cj) {
        final args = (c as Map)['args'];
        cmds.add(CommandSpec(c['name'] as String? ?? '', args is Map ? args.map((k, v) => MapEntry('$k', '$v')) : const {}));
      }
    }
    return Device(
      id: m['id'] as String? ?? '',
      name: m['name'] as String? ?? '',
      profile: m['profile'] as String? ?? '',
      label: m['label'] as String? ?? '',
      transport: m['transport'] as String? ?? '',
      state: m['state'] as String? ?? 'unknown',
      params: (json('params') as Map?)?.cast<String, Object?>() ?? const {},
      props: props,
      commands: cmds,
    );
  }

  @override
  Future<String> addDevice(Map<String, Object?> spec) async => (await escaCall(_c, _iot, 'AddDevice', [
        DBusDict.stringVariant({for (final e in spec.entries) e.key: _variant(e.value)}),
      ]))
          .first
          .asString();

  static DBusValue _variant(Object? v) => switch (v) {
        final bool b => DBusBoolean(b),
        final int i => DBusInt32(i),
        final double d => DBusDouble(d),
        _ => DBusString('$v'),
      };

  @override
  Future<void> removeDevice(String id) async {
    await escaCall(_c, _iot, 'RemoveDevice', [DBusString(id)]);
  }

  @override
  Future<Object?> read(String id, String prop) async =>
      escaPlain((await escaCall(_c, _iot, 'Read', [DBusString(id), DBusString(prop)], timeout: const Duration(seconds: 10))).first);

  @override
  Future<void> command(String id, String cmd, Map<String, Object?> args) async {
    await escaCall(_c, _iot, 'Command', [DBusString(id), DBusString(cmd), DBusDict.stringVariant({for (final e in args.entries) e.key: _variant(e.value)})],
        timeout: const Duration(seconds: 30));
  }

  @override
  Stream<(String, String, Object?)> get propertyChanges =>
      escaSignals(_c, _iot, 'PropertyChanged').map((s) => (s.values[0].asString(), s.values[1].asString(), escaPlain(s.values[2])));

  @override
  Stream<(String, String)> get stateChanges => escaSignals(_c, _iot, 'DeviceStateChanged').map((s) => (s.values[0].asString(), s.values[1].asString()));

  @override
  Stream<(String, bool, String)> get rulesFired =>
      escaSignals(_c, _iot, 'RuleFired').map((s) => (s.values[0].asString(), s.values[1].asBoolean(), s.values[2].asString()));

  @override
  Future<List<RuleInfo>> rules() async {
    final r = await escaCall(_c, _iot, 'ListRules', const []);
    return [
      for (final x in (r.first as DBusArray).children)
        if (x is DBusStruct) RuleInfo(x.children[0].asString(), x.children[1].asString(), x.children[2].asBoolean(), x.children[3].asString()),
    ];
  }

  @override
  Future<String> setRule(Map<String, Object?> spec) async => (await escaCall(_c, _iot, 'SetRule', [
        DBusDict.stringVariant({
          for (final e in spec.entries)
            if (e.value != null) e.key: e.key == 'args' ? DBusString(jsonEncode(e.value)) : _variant(e.value),
        }),
      ]))
          .first
          .asString();

  @override
  Future<void> removeRule(String id) async {
    await escaCall(_c, _iot, 'RemoveRule', [DBusString(id)]);
  }

  @override
  Future<void> enableRule(String id, bool on) async {
    await escaCall(_c, _iot, 'EnableRule', [DBusString(id), DBusBoolean(on)]);
  }

  @override
  Future<List<PortInfo>> ports() async {
    final r = await escaTry(_c, _bus, 'ListPorts');
    if (r == null) return const [];
    return [
      for (final p in (r.first as DBusArray).children)
        if (p is DBusStruct) PortInfo(p.children[0].asString(), p.children[1].asString(), p.children[2].asString(), escaDict(p.children[3])),
    ];
  }

  @override
  Future<void> canSend(String port, int id, List<int> data) async {
    await escaCall(_c, _bus, 'CanSend', [DBusString(port), DBusUint32(id), DBusArray.byte(data)]);
  }

  File get _activity => File('$dir/activity.jsonl');
  File get _values => File('$dir/values.jsonl');
  File get _rules => File('$dir/rules.json');

  @override
  Future<List<Activity>> activity() async {
    final out = <Activity>[];
    try {
      for (final l in await _activity.readAsLines()) {
        if (l.isNotEmpty) out.add(Activity.fromJson((jsonDecode(l) as Map).cast<String, Object?>()));
      }
    } catch (_) {}
    // Commands the guard refused, from the event log.
    if (_client != null) {
      final r = await escaTry(_c, 'vn.sparc.esca.Log1', 'Query', [
        DBusDict.stringVariant({'kind': const DBusString('deny'), 'limit': const DBusUint32(100)}),
      ]);
      if (r != null) {
        for (final e in (r.first as DBusArray).children) {
          if (e is! DBusStruct) continue;
          Map<String, Object?> d = const {};
          try {
            d = (jsonDecode(e.children[4].asString()) as Map).cast<String, Object?>();
          } catch (_) {}
          out.add(Activity(DateTime.fromMillisecondsSinceEpoch(e.children[1].asUint64()), 'refused',
              '${d['target'] ?? ''} ${d['action'] ?? ''} · by ${d['caller'] ?? '?'}'.trim(), '${d['reason'] ?? 'esca-guardd'}'));
        }
      }
    }
    out.sort((a, b) => b.time.compareTo(a.time));
    return out;
  }

  @override
  Future<void> addActivity(Activity a) async {
    await _activity.parent.create(recursive: true);
    await _activity.writeAsString('${jsonEncode(a.toJson())}\n', mode: FileMode.append);
  }

  final _minute = <String, (DateTime, double)>{};

  @override
  Future<void> keep(String device, String prop, double v) async {
    final now = DateTime.now();
    final m = DateTime(now.year, now.month, now.day, now.hour, now.minute);
    final key = '$device.$prop';
    final last = _minute[key];
    if (last != null && last.$1 != m) {
      await _values.parent.create(recursive: true);
      await _values.writeAsString('${jsonEncode({'t': last.$1.millisecondsSinceEpoch, 'k': key, 'v': last.$2})}\n', mode: FileMode.append);
    }
    _minute[key] = (m, v);
  }

  @override
  Future<List<(DateTime, double)>> history(String device, String prop, Duration span) async {
    final from = DateTime.now().subtract(span);
    final key = '$device.$prop';
    final out = <(DateTime, double)>[];
    try {
      for (final l in await _values.readAsLines()) {
        if (l.isEmpty || !l.contains(key)) continue;
        final j = jsonDecode(l) as Map;
        if (j['k'] != key) continue;
        final t = DateTime.fromMillisecondsSinceEpoch((j['t'] as num).toInt());
        if (t.isAfter(from)) out.add((t, (j['v'] as num).toDouble()));
      }
    } catch (_) {}
    return out;
  }

  @override
  Future<Map<String, Map<String, Object?>>> ruleSpecs() async {
    try {
      return (jsonDecode(await _rules.readAsString()) as Map).map((k, v) => MapEntry('$k', (v as Map).cast<String, Object?>()));
    } catch (_) {
      return {};
    }
  }

  @override
  Future<void> saveRuleSpecs(Map<String, Map<String, Object?>> s) async {
    await _rules.parent.create(recursive: true);
    await _rules.writeAsString(jsonEncode(s));
  }

  @override
  Future<void> dispose() async => _client?.close();
}
