// lib/core/network/sync_lock.dart

import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/foundation.dart';

/// Un solo envío a la vez, también entre la app y el envío en segundo plano,
/// que en Android corren en el mismo proceso pero en isolates distintos.
///
/// Dos envíos a la vez pedirían a REDCap el mismo número de instancia y uno
/// escribiría encima del otro.
class SyncLock {
  @visibleForTesting
  static const portName = 'healthy_tracker_sync';

  /// Ejecuta [body] cuando no haya otro envío en marcha.
  static Future<T> run<T>(Future<T> Function() body) async {
    final port = ReceivePort();
    // Quien espera pregunta si este envío sigue vivo.
    port.listen((message) {
      if (message is SendPort) message.send(true);
    });
    try {
      while (!IsolateNameServer.registerPortWithName(port.sendPort, portName)) {
        final other = IsolateNameServer.lookupPortByName(portName);
        if (other != null && await _alive(other)) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        } else if (other == null || IsolateNameServer.lookupPortByName(portName) == other) {
          // El sistema paró aquel envío a medias: su turno ya no vale.
          IsolateNameServer.removePortNameMapping(portName);
        }
      }
      try {
        return await body();
      } finally {
        if (IsolateNameServer.lookupPortByName(portName) == port.sendPort) {
          IsolateNameServer.removePortNameMapping(portName);
        }
      }
    } finally {
      port.close();
    }
  }

  static Future<bool> _alive(SendPort other) async {
    final answer = ReceivePort();
    try {
      other.send(answer.sendPort);
      await answer.first.timeout(const Duration(seconds: 3));
      return true;
    } on TimeoutException {
      return false;
    } finally {
      answer.close();
    }
  }
}
