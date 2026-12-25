// Smart Device (design board 7): Devices (SD1) with each device's detail
// (SD2) and adding one (SD3), Control (SD4), Rules (SD5), Activity (SD6) and
// Ports (SD7).

import 'dart:async';

import 'package:flutter/material.dart';

import 'backend.dart';
import 'controller.dart';
import 'kit/kit.dart';

enum STab { devices, control, rules, activity, ports }

const stabTitles = ['Devices', 'Control', 'Rules', 'Activity', 'Ports'];

String hhmm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String ago(DateTime? t, DateTime now) {
  if (t == null) return 'no value yet';
  final s = now.difference(t).inSeconds;
  if (s < 60) return 'updated ${s < 0 ? 0 : s} s ago';
  if (s < 3600) return 'updated ${s ~/ 60} min ago';
  return 'updated at ${hhmm(t)}';
}

class SmartScreen extends StatefulWidget {
  const SmartScreen({super.key, required this.c, required this.status, this.initial = STab.devices, this.now});

  final IotController c;
  final StatusSource status;
  final STab initial;
  final DateTime? now;

  @override
  State<SmartScreen> createState() => _SmartScreenState();
}

class _SmartScreenState extends State<SmartScreen> {
  late STab _tab = widget.initial;
  String? _detail;
  bool _adding = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final now = widget.now ?? DateTime.now();
    return Scaffold(
      body: EscaAppFrame(
        app: 'Smart Device',
        status: widget.status,
        now: widget.now,
        banner: ListenableBuilder(
          listenable: c,
          builder: (context, _) =>
              c.connected ? const SizedBox.shrink() : EscaReconnectBanner(service: 'the device service', onRetry: () => unawaited(c.reload())),
        ),
        child: ListenableBuilder(
          listenable: c,
          builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            EscaTabBar(
              title: 'Smart Device',
              tabs: stabTitles,
              selected: _tab.index,
              onSelect: (i) => setState(() {
                _tab = STab.values[i];
                _detail = null;
                _adding = false;
              }),
              trailing: _tab == STab.devices && !_adding ? EscaButton('+ Add device', compact: true, onPressed: () => setState(() => _adding = true)) : null,
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: switch (_tab) {
                  STab.devices when _adding => AddDevice(c: c, onDone: () => setState(() => _adding = false)),
                  STab.devices when _detail != null && c.byId(_detail!) != null =>
                    DeviceDetail(c: c, d: c.byId(_detail!)!, now: now, onBack: () => setState(() => _detail = null)),
                  STab.devices => DevicesTab(c: c, now: now, onOpen: (id) => setState(() => _detail = id)),
                  STab.control => ControlTab(c: c, status: widget.status),
                  STab.rules => RulesTab(c: c),
                  STab.activity => ActivityTab(c: c),
                  STab.ports => PortsTab(c: c),
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

PillTone kindTone(Device d) => switch (d.transport) { 'ble' => PillTone.info, _ => PillTone.ok };

// --- SD1 · Devices ------------------------------------------------------------------

class DevicesTab extends StatefulWidget {
  const DevicesTab({super.key, required this.c, required this.now, required this.onOpen});

  final IotController c;
  final DateTime now;
  final ValueChanged<String> onOpen;

  @override
  State<DevicesTab> createState() => _DevicesTabState();
}

class _DevicesTabState extends State<DevicesTab> {
  String? _kind;

  @override
  Widget build(BuildContext context) {
    final t = EscaTokens.of(context);
    final c = widget.c;
    final kinds = <String, int>{};
    for (final d in c.devices) {
      final k = d.kind.split(' ').first;
      kinds[k] = (kinds[k] ?? 0) + 1;
    }
    final shown = c.devices.where((d) => _kind == null || d.kind.startsWith(_kind!)).toList();
    final online = c.devices.where((d) => d.state != 'offline').length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        EscaTag('All ${c.devices.length}', on: _kind == null, onTap: () => setState(() => _kind = null)),
        for (final e in kinds.entries) ...[
          const SizedBox(width: 8),
          EscaTag('${e.key} ${e.value}', on: _kind == e.key, onTap: () => setState(() => _kind = e.key)),
        ],
        const Spacer(),
        EscaNote('$online online · ${c.devices.length - online} offline'),
      ]),
      const SizedBox(height: 16),
      Expanded(
        child: shown.isEmpty
            ? const Center(child: EscaNote('No device yet: + Add device', size: 15))
            : GridView.count(
                crossAxisCount: 4,
                mainAxisSpacing: 14,
                crossAxisSpacing: 14,
                childAspectRatio: 1.55,
                children: [
                  for (final d in shown)
                    Opacity(
                      opacity: d.state == 'offline' ? 0.6 : 1,
                      child: Material(
                        color: t.card,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: t.line)),
                        child: InkWell(
                          onTap: () => widget.onOpen(d.id),
                          borderRadius: BorderRadius.circular(14),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Row(children: [
                                Expanded(child: Text(d.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
                                d.state == 'offline' ? const EscaPill('Offline', tone: PillTone.critical) : EscaPill(d.kind, tone: kindTone(d)),
                              ]),
                              const Spacer(),
                              Text(d.state == 'offline' ? '—' : (d.main?.text ?? '—'),
                                  style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
                              const SizedBox(height: 4),
                              Text(d.state == 'offline' ? '${d.where} · no answer' : ago(d.main?.ts, widget.now),
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: t.muted)),
                            ]),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
      ),
    ]);
  }
}

// --- SD2 · Device detail --------------------------------------------------------------

class DeviceDetail extends StatefulWidget {
  const DeviceDetail({super.key, required this.c, required this.d, required this.now, required this.onBack});

  final IotController c;
  final Device d;
  final DateTime now;
  final VoidCallback onBack;

  @override
  State<DeviceDetail> createState() => _DeviceDetailState();
}

class _DeviceDetailState extends State<DeviceDetail> {
  List<(DateTime, double)> _h = const [];

  @override
  void initState() {
    super.initState();
    final p = widget.d.main;
    if (p != null) {
      widget.c.backend.history(widget.d.id, p.name, const Duration(hours: 24)).then((h) {
        if (mounted) setState(() => _h = h);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final c = widget.c;
    final p = d.main;
    final vals = _h.map((x) => x.$2).toList();
    String fmt(double? v) => v == null || p == null ? '—' : Prop(name: p.name, unit: p.unit, value: v).text;
    final start = widget.now.subtract(const Duration(hours: 24));
    final linked = c.ruleSpecs.entries.where((e) => '${e.value['device']}' == d.id || '${e.value['when']}'.contains('${d.id}.')).toList();
    return ListView(padding: EdgeInsets.zero, children: [
      Row(children: [
        IconButton(onPressed: widget.onBack, icon: const Icon(Icons.arrow_back)),
        const SizedBox(width: 6),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(d.name, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            EscaNote('${d.label.isEmpty ? d.profile : d.label} · ${d.where}', size: 14),
          ]),
        ),
        EscaPill(d.state == 'offline' ? 'Offline' : (d.state == 'online' ? 'Online' : d.state), tone: d.state == 'offline' ? PillTone.critical : PillTone.ok),
      ]),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(child: EscaStat(label: 'Now', value: p?.text ?? '—')),
        const SizedBox(width: 14),
        Expanded(child: EscaStat(label: 'Min today', value: fmt(vals.isEmpty ? null : vals.reduce((a, b) => a < b ? a : b)))),
        const SizedBox(width: 14),
        Expanded(child: EscaStat(label: 'Max today', value: fmt(vals.isEmpty ? null : vals.reduce((a, b) => a > b ? a : b)))),
      ]),
      const SizedBox(height: 16),
      EscaCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          EscaCardTitle('Last 24 hours', trailing: EscaNote(p == null ? '' : p.name)),
          _h.isEmpty
              ? const SizedBox(height: 120, child: Center(child: EscaNote('Values are kept while this application is open', size: 14)))
              : EscaLineChart(points: [for (final x in _h) (x.$1.difference(start).inMinutes / 60.0, x.$2)], height: 160),
        ]),
      ),
      const SizedBox(height: 16),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: EscaCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const EscaCardTitle('Values'),
              for (final (i, x) in d.props.indexed) EscaRow(label: x.name, value: x.text, last: i == d.props.length - 1),
              if (linked.isNotEmpty) ...[
                const SizedBox(height: 10),
                const EscaLabel('Linked'),
                for (final e in linked) EscaRow(label: 'Rule "${e.value['name'] ?? e.key}"', trailing: const EscaPill('Rule', tone: PillTone.info)),
              ],
            ]),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: EscaCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const EscaCardTitle('Device'),
              EscaRow(label: 'Name', value: d.name),
              EscaRow(label: 'Id', value: d.id),
              EscaRow(label: 'Profile', value: d.profile),
              EscaRow(label: 'Connection', value: d.kind, last: true),
              const SizedBox(height: 12),
              Row(children: [
                EscaButton('Read now',
                    ghost: true,
                    onPressed: p == null ? null : () => unawaited(escaAct(context, () async {
                          final v = await c.backend.read(d.id, p.name);
                          if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${p.name}: $v')));
                        }))),
                const SizedBox(width: 10),
                EscaButton('Remove', ghost: true, onPressed: () async {
                  final ok = await confirm(context, 'Remove ${d.name}?', 'esca-iotd stops polling it; its rules stop working.', 'Remove');
                  if (ok && context.mounted) {
                    await escaAct(context, () => c.remove(d));
                    widget.onBack();
                  }
                }),
              ]),
            ]),
          ),
        ),
      ]),
    ]);
  }
}

/// N6: a command asks first.
Future<bool> confirm(BuildContext context, String title, String body, String action) async {
  final t = EscaTokens.of(context);
  return await showDialog<bool>(
        context: context,
        builder: (context) => Dialog(
          backgroundColor: t.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: t.line)),
          child: SizedBox(
            width: 460,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                Text(body, style: TextStyle(fontSize: 14, color: t.text2)),
                const SizedBox(height: 18),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  EscaButton('Cancel', ghost: true, onPressed: () => Navigator.pop(context, false)),
                  const SizedBox(width: 10),
                  EscaButton(action, onPressed: () => Navigator.pop(context, true)),
                ]),
              ]),
            ),
          ),
        ),
      ) ??
      false;
}

// --- SD3 · Add device ----------------------------------------------------------------

/// Connections of the add wizard: transport, title, hint.
const connections = [
  ('modbus', 'Modbus RTU', 'RS-485 port'),
  ('modbus-tcp', 'Modbus TCP', 'Ethernet'),
  ('i2c', 'I2C sensor', 'bus and address'),
  ('ble', 'Bluetooth LE', 'needs USB dongle'),
  ('can', 'CAN', 'message ID'),
  ('gpio', 'Digital I/O', 'DIO pin'),
  ('mqtt-local', 'MQTT in LAN', 'topic'),
  ('serial', 'UART / serial', 'tty and protocol'),
  ('spi', 'SPI', 'not enabled yet'),
];

/// What each connection asks for: param, label, default.
const connectionParams = {
  'modbus': [('port', 'Port', 'rs485'), ('unit', 'Address', '1'), ('baud', 'Baud', '9600')],
  'modbus-tcp': [('host', 'Host', '192.168.1.50'), ('unit', 'Address', '1')],
  'i2c': [('bus', 'Bus', 'i2c1'), ('addr', 'Address', '0x48')],
  'ble': [('address', 'Address', 'AA:BB:CC:DD:EE:FF')],
  'can': [('port', 'Port', 'can0'), ('id', 'Message ID', '0x18FF50E5')],
  'gpio': [('line', 'Line', 'dio.out3')],
  'mqtt-local': [('topic', 'Topic', 'site/switch1')],
  'serial': [('port', 'Port', 'rs232')],
  'spi': <(String, String, String)>[],
};

class AddDevice extends StatefulWidget {
  const AddDevice({super.key, required this.c, required this.onDone});

  final IotController c;
  final VoidCallback onDone;

  @override
  State<AddDevice> createState() => _AddDeviceState();
}

class _AddDeviceState extends State<AddDevice> {
  String _conn = 'modbus';
  String? _profile;
  final _name = TextEditingController();
  final Map<String, TextEditingController> _params = {};
  bool _busy = false;

  List<String> _profilesFor(String conn) {
    final base = conn == 'modbus-tcp' ? 'modbus' : conn.split('-').first;
    return widget.c.profiles.where((p) => p.startsWith(base) || (conn == 'gpio' && p.startsWith('dio'))).toList();
  }

  TextEditingController _p(String k, String v) => _params.putIfAbsent('$_conn.$k', () => TextEditingController(text: v));

  @override
  void dispose() {
    _name.dispose();
    for (final c in _params.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _add() async {
    final profile = _profile ?? _profilesFor(_conn).firstOrNull;
    if (profile == null) return;
    setState(() => _busy = true);
    final spec = <String, Object?>{
      'profile': profile,
      if (_name.text.trim().isNotEmpty) 'name': _name.text.trim(),
      for (final (k, _, v) in connectionParams[_conn]!) k: _typed(_p(k, v).text.trim()),
    };
    final ok = await escaAct(context, () => widget.c.add(spec), done: 'Device added');
    if (mounted) setState(() => _busy = false);
    if (ok) widget.onDone();
  }

  static Object _typed(String s) => int.tryParse(s) ?? s;

  @override
  Widget build(BuildContext context) {
    final profiles = _profilesFor(_conn);
    final title = connections.firstWhere((c) => c.$1 == _conn).$2;
    return ListView(padding: EdgeInsets.zero, children: [
      Row(children: [
        IconButton(onPressed: widget.onDone, icon: const Icon(Icons.arrow_back)),
        const Text('Add device · how is it connected?', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
      ]),
      const SizedBox(height: 14),
      GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 4.2,
        children: [
          for (final (k, t, hint) in connections)
            EscaOption(title: t, subtitle: hint, on: _conn == k, onTap: k == 'spi' ? null : () => setState(() {
                  _conn = k;
                  _profile = null;
                })),
        ],
      ),
      const SizedBox(height: 16),
      EscaCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          EscaCardTitle('$title settings'),
          Wrap(spacing: 14, runSpacing: 12, children: [
            SizedBox(
              width: 260,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const EscaNote('Kind of device'),
                DropdownButton<String>(
                  value: profiles.contains(_profile) ? _profile : profiles.firstOrNull,
                  isExpanded: true,
                  hint: const Text('No profile for this connection'),
                  items: [for (final p in profiles) DropdownMenuItem(value: p, child: Text(p))],
                  onChanged: (v) => setState(() => _profile = v),
                ),
              ]),
            ),
            EscaField(label: 'Name', controller: _name, hint: 'Tank level', width: 220),
            for (final (k, label, v) in connectionParams[_conn]!) EscaField(label: label, controller: _p(k, v), width: 180),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            const Expanded(child: EscaNote('esca-iotd starts polling it at once; a device that does not answer shows offline')),
            EscaBusyButton(label: 'Add', busyLabel: 'Adding…', busy: _busy, onPressed: profiles.isEmpty ? null : _add),
          ]),
        ]),
      ),
    ]);
  }
}

// --- SD4 · Control -----------------------------------------------------------------------

class ControlTab extends StatefulWidget {
  const ControlTab({super.key, required this.c, required this.status});

  final IotController c;
  final StatusSource status;

  @override
  State<ControlTab> createState() => _ControlTabState();
}

class _ControlTabState extends State<ControlTab> {
  final _can = TextEditingController(text: '0x18FF50E5 · 01 00');

  @override
  void dispose() {
    _can.dispose();
    super.dispose();
  }

  Future<void> _switch(Device d, bool on, int level) async {
    final ok = await confirm(context, 'Turn ${on ? 'on' : 'off'} ${d.name}?', '${d.kind} · ${d.where}\nChecked by esca-guardd · board at L$level', on ? 'Turn on' : 'Turn off');
    if (!ok || !mounted) return;
    try {
      await widget.c.setOn(d, on);
    } on EscaCallException catch (e) {
      if (!mounted) return;
      await confirm(context, 'Command refused', e.message.isEmpty ? e.name : e.message, 'OK');
    }
  }

  Future<void> _sendCan() async {
    final parts = _can.text.split('·');
    final id = int.tryParse(parts.first.trim().replaceFirst('0x', ''), radix: 16);
    final data = parts.length > 1 ? parts[1].trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).map((x) => int.tryParse(x, radix: 16) ?? 0).toList() : <int>[];
    if (id == null) return;
    final ok = await confirm(context, 'Send this CAN message?', '0x${id.toRadixString(16).toUpperCase()} · ${data.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}', 'Send');
    if (ok && mounted) await escaAct(context, () => widget.c.backend.canSend('can0', id, data), done: 'Sent');
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final switches = c.devices.where((d) => d.switchable).toList();
    return StreamBuilder<EscaStatus>(
      stream: widget.status.updates,
      initialData: widget.status.current,
      builder: (context, snap) {
        final level = snap.data?.level.level ?? 0;
        return ListView(padding: EdgeInsets.zero, children: [
          EscaCard(
            child: Row(children: [
              const Expanded(child: Text('Every switch asks for confirmation and is checked by the protection service', style: TextStyle(fontSize: 15))),
              EscaPill(level >= 2 ? 'Board L$level · actuators blocked' : 'Board L$level · controls allowed', tone: level >= 2 ? PillTone.warn : PillTone.ok),
            ]),
          ),
          const SizedBox(height: 16),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 14,
            crossAxisSpacing: 14,
            childAspectRatio: 2.3,
            children: [
              for (final d in switches)
                EscaCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(d.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
                      if (c.busy.containsKey(d.id))
                        const EscaSpinner(size: 18, stroke: 2)
                      else
                        EscaSwitch(
                            value: d.main?.value == true || d.main?.value == 1,
                            onChanged: d.state == 'offline' ? null : (v) => unawaited(_switch(d, v, level))),
                    ]),
                    const SizedBox(height: 4),
                    EscaNote('${d.kind} · ${c.busy[d.id] ?? (d.state == 'offline' ? 'offline' : ago(d.main?.ts, DateTime.now()))}'),
                    const Spacer(),
                    if (d.state == 'offline')
                      const EscaPill('Not reachable', tone: PillTone.critical)
                    else if (level >= 2)
                      const EscaPill('Blocked at L2 and above', tone: PillTone.warn)
                    else if (c.ruleSpecs.values.any((s) => '${s['device']}' == d.id))
                      const EscaPill('Rule may override', tone: PillTone.info)
                    else
                      const EscaPill('Interlock OK'),
                  ]),
                ),
              EscaCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('Send CAN message', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Expanded(child: EscaField(label: 'ID · data', controller: _can)),
                    const SizedBox(width: 10),
                    EscaButton('Send…', ghost: true, onPressed: () => unawaited(_sendCan())),
                  ]),
                ]),
              ),
            ],
          ),
          if (switches.isEmpty) const Padding(padding: EdgeInsets.all(12), child: EscaNote('No device that can be switched', size: 14)),
        ]);
      },
    );
  }
}

// --- SD5 · Rules ------------------------------------------------------------------------

class RulesTab extends StatefulWidget {
  const RulesTab({super.key, required this.c});

  final IotController c;

  @override
  State<RulesTab> createState() => _RulesTabState();
}

class _RulesTabState extends State<RulesTab> {
  final _name = TextEditingController(text: 'New rule');
  String? _ifDevice, _ifProp, _thenDevice;
  String _op = '<';
  final _value = TextEditingController(text: '40');
  final _forS = TextEditingController(text: '0');
  bool _thenOn = true;
  String? _editing;

  @override
  void dispose() {
    _name.dispose();
    _value.dispose();
    _forS.dispose();
    super.dispose();
  }

  void _load(RuleInfo r) {
    final s = widget.c.ruleSpecs[r.id];
    setState(() {
      _editing = r.id;
      _name.text = r.name;
      if (s == null) return;
      final m = RegExp(r'^(\S+)\.(\S+)\s*(<=|>=|==|<|>)\s*(\S+)$').firstMatch('${s['when']}');
      if (m != null) {
        _ifDevice = m.group(1);
        _ifProp = m.group(2);
        _op = m.group(3)!;
        _value.text = m.group(4)!;
      }
      _forS.text = '${s['for_s'] ?? 0}';
      _thenDevice = '${s['device']}';
      _thenOn = (s['args'] is Map) ? (s['args'] as Map)['on'] == true : true;
    });
  }

  Map<String, Object?>? get _spec {
    if (_ifDevice == null || _ifProp == null || _thenDevice == null || double.tryParse(_value.text.trim()) == null) return null;
    return {
      if (_editing != null) 'id': _editing,
      'name': _name.text.trim().isEmpty ? 'Rule' : _name.text.trim(),
      'when': '$_ifDevice.$_ifProp $_op ${_value.text.trim()}',
      'for_s': int.tryParse(_forS.text.trim()) ?? 0,
      'device': _thenDevice,
      'command': 'set',
      'args': {'on': _thenOn},
      'enabled': true,
    };
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final ifDev = c.byId(_ifDevice ?? '');
    Widget dd<T>(T? value, List<(T, String)> items, ValueChanged<T?> f, {double width = 180, String hint = 'Choose'}) => Container(
          width: width,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(border: Border.all(color: EscaTokens.of(context).line2), borderRadius: BorderRadius.circular(10)),
          child: DropdownButton<T>(
            value: items.any((i) => i.$1 == value) ? value : null,
            isExpanded: true,
            underline: const SizedBox(),
            hint: Text(hint, style: TextStyle(color: EscaTokens.of(context).muted)),
            items: [for (final (v, l) in items) DropdownMenuItem(value: v, child: Text(l, overflow: TextOverflow.ellipsis))],
            onChanged: f,
          ),
        );
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        width: 430,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Align(
            alignment: Alignment.centerLeft,
            child: EscaButton('+ New rule', onPressed: () => setState(() {
                  _editing = null;
                  _name.text = 'New rule';
                })),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: EscaCard(
              child: c.rules.isEmpty
                  ? const Center(child: EscaNote('No rule yet', size: 14))
                  : ListView(padding: EdgeInsets.zero, children: [
                      for (final (i, r) in c.rules.indexed)
                        EscaRow(
                          label: r.name,
                          sub: c.ruleSummary(r).isEmpty ? r.id : c.ruleSummary(r),
                          last: i == c.rules.length - 1,
                          onTap: () => _load(r),
                          trailing: EscaSwitch(value: r.enabled, onChanged: (v) => unawaited(escaAct(context, () => c.enableRule(r, v)))),
                        ),
                    ]),
            ),
          ),
        ]),
      ),
      const SizedBox(width: 16),
      Expanded(
        child: ListView(padding: EdgeInsets.zero, children: [
          EscaCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              EscaField(label: 'Rule name', controller: _name, width: 320),
              const SizedBox(height: 14),
              Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                const EscaPill('IF', tone: PillTone.info),
                dd<String>(_ifDevice, [for (final d in c.devices) (d.id, d.name)], (v) => setState(() {
                      _ifDevice = v;
                      _ifProp = c.byId(v ?? '')?.main?.name;
                    }), hint: 'Device'),
                dd<String>(_ifProp, [for (final p in ifDev?.props ?? const <Prop>[]) (p.name, p.name)], (v) => setState(() => _ifProp = v), width: 140, hint: 'Value'),
                dd<String>(_op, [for (final o in ruleOps) (o, opWords(o))], (v) => setState(() => _op = v ?? '<'), width: 150),
                SizedBox(width: 90, child: EscaField(label: 'Value', controller: _value)),
                SizedBox(width: 110, child: EscaField(label: 'For (s)', controller: _forS)),
              ]),
              const SizedBox(height: 14),
              Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                const EscaPill('THEN'),
                dd<bool>(_thenOn, const [(true, 'Turn on'), (false, 'Turn off')], (v) => setState(() => _thenOn = v ?? true), width: 130),
                dd<String>(_thenDevice, [for (final d in c.devices.where((d) => d.switchable)) (d.id, d.name)], (v) => setState(() => _thenDevice = v), width: 220, hint: 'Device'),
              ]),
              const SizedBox(height: 14),
              const EscaNote('Rules run on this board even without network. Device commands still pass the interlock check.'),
              const SizedBox(height: 14),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                if (_editing != null)
                  EscaButton('Delete', ghost: true, onPressed: () {
                    final r = c.rules.where((x) => x.id == _editing).firstOrNull;
                    if (r != null) unawaited(escaAct(context, () => c.removeRule(r)));
                    setState(() => _editing = null);
                  }),
                const SizedBox(width: 10),
                EscaButton('Save rule', onPressed: _spec == null ? null : () => unawaited(escaAct(context, () => c.saveRule(_spec!), done: 'Rule saved'))),
              ]),
            ]),
          ),
        ]),
      ),
    ]);
  }
}

// --- SD6 · Activity --------------------------------------------------------------------

class ActivityTab extends StatefulWidget {
  const ActivityTab({super.key, required this.c});

  final IotController c;

  @override
  State<ActivityTab> createState() => _ActivityTabState();
}

(String, PillTone) activityPill(String kind) => switch (kind) {
      'refused' => ('Refused', PillTone.critical),
      'rule' => ('Rule', PillTone.info),
      'alert' => ('Alert', PillTone.warn),
      _ => ('Command', PillTone.ok),
    };

class _ActivityTabState extends State<ActivityTab> {
  String? _kind;

  @override
  Widget build(BuildContext context) {
    final t = EscaTokens.of(context);
    final list = widget.c.activity.where((a) => _kind == null || a.kind == _kind).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        for (final (label, k) in [('All', null), ('Commands', 'command'), ('Refused', 'refused'), ('Device alerts', 'alert'), ('Rules', 'rule')]) ...[
          EscaTag(label, on: _kind == k, onTap: () => setState(() => _kind = k)),
          const SizedBox(width: 8),
        ],
      ]),
      const SizedBox(height: 14),
      Expanded(
        child: EscaCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: list.isEmpty
              ? const Center(child: EscaNote('Nothing yet', size: 14))
              : ListView(padding: EdgeInsets.zero, children: [
                  for (final (i, a) in list.indexed)
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      decoration: BoxDecoration(border: i == list.length - 1 ? null : Border(bottom: BorderSide(color: t.line))),
                      child: Row(children: [
                        SizedBox(width: 56, child: Text(hhmm(a.time), style: TextStyle(fontSize: 13, color: t.muted))),
                        SizedBox(width: 96, child: Align(alignment: Alignment.centerLeft, child: EscaPill(activityPill(a.kind).$1, tone: activityPill(a.kind).$2))),
                        Expanded(child: Text(a.text, style: const TextStyle(fontSize: 14), overflow: TextOverflow.ellipsis)),
                        Text(a.detail, style: TextStyle(fontSize: 13, color: t.muted)),
                      ]),
                    ),
                ]),
        ),
      ),
    ]);
  }
}

// --- SD7 · Ports -----------------------------------------------------------------------------

class PortsTab extends StatelessWidget {
  const PortsTab({super.key, required this.c});

  final IotController c;

  @override
  Widget build(BuildContext context) {
    return ListView(padding: EdgeInsets.zero, children: [
      const Align(alignment: Alignment.centerLeft, child: EscaPill('Engineer view', tone: PillTone.warn)),
      const SizedBox(height: 14),
      if (c.ports.isEmpty) const EscaNote('esca-busd is not running', size: 14),
      GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 14,
        crossAxisSpacing: 14,
        childAspectRatio: 1.6,
        children: [
          for (final p in c.ports)
            EscaCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                EscaCardTitle('${p.kind.toUpperCase()} · ${p.name}',
                    trailing: EscaPill(p.state == 'absent' ? 'Absent' : (p.state == 'open' || p.state == 'up' || p.state == 'available' ? 'Up' : p.state),
                        tone: p.state == 'absent' ? PillTone.info : (p.state == 'error' || p.state == 'down' ? PillTone.critical : PillTone.ok))),
                EscaRow(label: 'Device', value: p.device.isEmpty ? '—' : p.device, dense: true),
                for (final e in p.info.entries.where((e) => e.key != 'state'))
                  EscaRow(label: e.key, value: e.value is List ? (e.value as List).join(', ') : '${e.value}', dense: true),
              ]),
            ),
        ],
      ),
    ]);
  }
}
