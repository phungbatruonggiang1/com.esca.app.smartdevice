// ESCA Smart Device (design board 7): the IoT devices of the board through
// esca-iotd, their controls (checked by esca-guardd), rules and ports.

import 'dart:io';

import 'package:flutter/material.dart';

import 'backend.dart';
import 'controller.dart';
import 'kit/kit.dart';
import 'smart_screen.dart';

void main() {
  final bus = escaBus();
  final c = IotController(DBusIotBackend(bus));
  runApp(SmartApp(controller: c, status: DBusStatusSource(client: bus), ready: c.start(), tokens: tokensFor(Platform.environment['ESCA_THEME']), initial: _tabFrom(Platform.environment['ESCA_TAB'])));
}

class SmartApp extends StatelessWidget {
  const SmartApp({super.key, required this.controller, required this.status, required this.ready, this.tokens = EscaTokens.dark, this.initial = STab.devices, this.now});

  final IotController controller;
  final StatusSource status;
  final Future<void> ready;
  final EscaTokens tokens;
  final STab initial;
  final DateTime? now;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Smart Device',
        debugShowCheckedModeBanner: false,
        theme: escaTheme(tokens),
        home: EscaSplashGate(
          ready: ready,
          splash: EscaAppSplash(title: 'Smart Device', icon: Icons.sensors, waitingFor: 'Reading the devices', iconBackground: tokens.tgreen, iconColor: tokens.okt),
          child: SmartScreen(c: controller, status: status, initial: initial, now: now),
        ),
      );
}

/// The tab to open on, by name (ESCA_TAB=live): for screenshots and for
/// other applications that start this one on a given screen.
STab _tabFrom(String? name) => STab.values.where((t) => t.name == name).firstOrNull ?? STab.values.first;
