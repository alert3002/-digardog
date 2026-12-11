import 'package:flutter/services.dart';

/// Toggles Android FLAG_SECURE so screenshots / screen recording capture a black frame.
class SecureScreen {
  SecureScreen._();
  static const _channel = MethodChannel('digardog/secure_screen');
  static int _depth = 0;

  static Future<void> enter() async {
    _depth += 1;
    if (_depth == 1) {
      try {
        await _channel.invokeMethod<void>('enable');
      } catch (_) {}
    }
  }

  static Future<void> leave() async {
    if (_depth <= 0) return;
    _depth -= 1;
    if (_depth == 0) {
      try {
        await _channel.invokeMethod<void>('disable');
      } catch (_) {}
    }
  }
}
