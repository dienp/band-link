import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';

import 'installer.dart';
import 'wire.dart';

// The native connection has a single outstanding reader, even during the
// greeting retry. Only the V2 protocol in wire.dart handles AuthKeys.
class IPhoneBand implements BleSessionTransport {
  static const channel = MethodChannel('dev.labs.band_link/fe95');
  final Report report;
  @override
  final int mtu;
  final String _probe;
  final bool _ack;
  IPhoneBand._(this.report, this.mtu, this._probe, this._ack);

  @override
  bool get ble => true;

  static Future<T?> _call<T>(String method, [Object? value]) async {
    try {
      return await channel.invokeMethod<T>(method, value);
    } on PlatformException catch (error) {
      final code = error.details is int ? error.details as int : null;
      final reason = switch (error.code) {
        'connect' when code == 14 =>
          'The band lost its Bluetooth pairing. Reconnect through Mi Fitness.',
        'connect' when code == 15 =>
          'Bluetooth encryption timed out. Wake the band and retry.',
        'unauthorized' => 'Allow Bluetooth for Band Link in Settings.',
        'bluetoothOff' => 'Turn Bluetooth on.',
        'identifier' => 'Scan again and select your band.',
        'connect' => 'Could not connect. Check the band in Mi Fitness.',
        'FE95' => 'Xiaomi service FE95 is unavailable.',
        'channels' => 'Band channels 005E and 005F are unavailable.',
        'notify' => 'iOS could not enable 005E notifications.',
        'receive' => 'iOS could not read the 005E reply.',
        'overflow' => 'Too many unread band notifications.',
        'write' || 'invalidWrite' => 'The 005F write failed.',
        _ => 'The band disconnected. Scan again.',
      };
      fail(code == null ? reason : '$reason (iOS $code)');
    }
  }

  static Future<IPhoneBand> open(String id, Report report) async {
    report('Connecting to band and enabling 005E…', null);
    try {
      final result = await _call<Map>('open', id).timeout(
        const Duration(seconds: 50),
        onTimeout: () => fail(
          'iPhone Bluetooth setup timed out. Check pairing in Mi Fitness.',
        ),
      );
      final limit = result?['limit'];
      if (limit is! int || limit < 20 || limit > 512) {
        fail('Invalid Bluetooth write limit.');
      }
      return IPhoneBand._(
        report,
        limit,
        result?['probe'] as String,
        result?['ack'] == true,
      );
    } catch (_) {
      await _release();
      rethrow;
    }
  }

  @override
  Future<Bytes> read() async =>
      await _call<Bytes>('read') ?? fail('No Bluetooth data.');

  @override
  Future<void> write(Bytes data) async {
    for (int start = 0; start < data.length; start += mtu) {
      final chunk = Uint8List.sublistView(
        data,
        start,
        min(start + mtu, data.length),
      );
      await _call<void>('write', chunk).timeout(
        const Duration(seconds: 10),
        onTimeout: () => fail('iPhone timed out writing to 005F.'),
      );
    }
  }

  @override
  Future<void> retryGreeting(Bytes greeting) {
    report('Retrying the V2 session request…', null);
    return write(greeting);
  }

  @override
  Future<String> setupSummary() async {
    final status = await _call<Map>('status')
        .timeout(const Duration(seconds: 2), onTimeout: () => null);
    final mode = _ack ? 'acknowledged' : 'unconfirmed';
    return '0050 $_probe, 005E ${status?['notify'] == true ? 'on' : 'off'}, '
        '${status?['writes'] ?? '?'} $mode writes, ${status?['updates'] ?? '?'} native replies, $mtu B';
  }

  static Future<void> _release() async {
    try {
      await _call<void>('close').timeout(const Duration(seconds: 3));
    } catch (_) {
      // A closed channel must not replace the original operation's result.
    }
  }

  @override
  Future<void> close() => _release();
}
