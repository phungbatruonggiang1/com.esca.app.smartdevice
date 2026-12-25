// The state of Smart Device: the devices with their live values, rules,
// activity and ports.

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'backend.dart';
import 'kit/kit.dart';

/// Rule conditions as the editor writes them: "tank.level < 40".
const ruleOps = ['<', '<=', '==', '>=', '>'];

String opWords(String op) => switch (op) { '<' => 'is below', '<=' => 'is at most', '==' => 'is', '>=' => 'is at least', '>' => 'is above', _ => op };

class IotController extends ChangeNotifier {
  IotController(this.backend);

  final IotBackend backend;

  List<Device> devices = const [];
  List<RuleInfo> rules = const [];
  List<Activity> activity = const [];
  List<PortInfo> ports = const [];
  List<String> profiles = const [];
  Map<String, Map<String, Object?>> ruleSpecs = {};
  bool connected = true;
  String? error;
  final _subs = <StreamSubscription<Object?>>[];
  bool _disposed = false;

  /// Commands being carried out: device id → what.
  final Map<String, String> busy = {};

  Device? byId(String id) => devices.where((d) => d.id == id).firstOrNull;

  Future<void> start() async {
    await reload();
    ruleSpecs = await backend.ruleSpecs();
    _subs.add(backend.propertyChanges.listen((p) {
      final (id, prop, v) = p;
      final now = DateTime.now();
      devices = [
        for (final d in devices)
          d.id == id ? d.copyWith(state: d.state == 'unknown' ? 'online' : d.state, props: [for (final x in d.props) x.name == prop ? x.withValue(v, now) : x]) : d,
      ];
      final n = v is num ? v.toDouble() : (v is bool ? (v ? 1.0 : 0.0) : null);
      if (n != null) unawaited(backend.keep(id, prop, n).catchError((_) {}));
      _changed();
    }, onError: (_) {}));
    _subs.add(backend.stateChanges.listen((s) {
      final (id, state) = s;
      final before = byId(id)?.state;
      devices = [for (final d in devices) d.id == id ? d.copyWith(state: state) : d];
      if (state == 'offline' && before != 'offline') {
        unawaited(_log(Activity(DateTime.now(), 'alert', '${byId(id)?.name ?? id} offline', byId(id)?.where ?? 'esca-iotd')));
      }
      _changed();
    }, onError: (_) {}));
    _subs.add(backend.rulesFired.listen((r) {
      final (id, ok, why) = r;
      final rule = rules.where((x) => x.id == id).firstOrNull;
      unawaited(_log(Activity(DateTime.now(), ok ? 'rule' : 'refused', '${rule?.name ?? id}${ok ? '' : ' · not run'}', ok ? 'rule' : why)));
    }, onError: (_) {}));
    _changed();
  }

  Future<void> reload() async {
    try {
      devices = await backend.devices();
      rules = await backend.rules();
      profiles = await backend.profiles();
      connected = true;
      error = null;
    } catch (e) {
      connected = false;
      error = '$e';
    }
    ports = await backend.ports();
    activity = await backend.activity();
    _changed();
  }

  Future<void> _log(Activity a) async {
    activity = [a, ...activity];
    _changed();
    await backend.addActivity(a).catchError((_) {});
  }

  /// Switches a device through esca-iotd; esca-guardd decides.
  Future<void> setOn(Device d, bool on, {int? channel}) async {
    busy[d.id] = on ? 'Turning on…' : 'Turning off…';
    _changed();
    try {
      await backend.command(d.id, 'set', {'on': on, if (channel != null) 'channel': channel});
      await _log(Activity(DateTime.now(), 'command', '${d.name} ${on ? 'on' : 'off'} · by you', 'OK'));
    } on EscaCallException catch (e) {
      await _log(Activity(DateTime.now(), e.denied ? 'refused' : 'command', '${d.name} ${on ? 'on' : 'off'} · by you',
          e.denied ? e.message : 'failed · ${e.message}'));
      rethrow;
    } finally {
      busy.remove(d.id);
      _changed();
    }
  }

  Future<String> add(Map<String, Object?> spec) async {
    final id = await backend.addDevice(spec);
    await _log(Activity(DateTime.now(), 'command', 'Added ${spec['name'] ?? id}', spec['profile'] as String? ?? ''));
    await reload();
    return id;
  }

  Future<void> remove(Device d) async {
    await backend.removeDevice(d.id);
    await _log(Activity(DateTime.now(), 'command', 'Removed ${d.name}', d.profile));
    await reload();
  }

  Future<void> saveRule(Map<String, Object?> spec) async {
    final id = await backend.setRule(spec);
    ruleSpecs = {...ruleSpecs, id: spec};
    await backend.saveRuleSpecs(ruleSpecs);
    rules = await backend.rules();
    _changed();
  }

  Future<void> enableRule(RuleInfo r, bool on) async {
    await backend.enableRule(r.id, on);
    rules = await backend.rules();
    _changed();
  }

  Future<void> removeRule(RuleInfo r) async {
    await backend.removeRule(r.id);
    ruleSpecs = {...ruleSpecs}..remove(r.id);
    await backend.saveRuleSpecs(ruleSpecs);
    rules = await backend.rules();
    _changed();
  }

  /// "level < 40 % → pump 1 on", from what the editor saved.
  String ruleSummary(RuleInfo r) {
    final s = ruleSpecs[r.id];
    if (s == null) return r.lastResult.isEmpty ? '' : 'last: ${r.lastResult}';
    final target = byId('${s['device']}')?.name ?? '${s['device']}';
    final args = s['args'] is Map ? (s['args'] as Map) : const {};
    final what = s['command'] == 'set' && args.containsKey('on') ? (args['on'] == true ? 'on' : 'off') : '${s['command']}';
    return 'if ${s['when']} then $target $what';
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
