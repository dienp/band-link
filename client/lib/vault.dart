import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'windows_credentials.dart';
import 'wire.dart';

String storageMessage(Object error) {
  if (error is MissingPluginException) {
    return 'Secure storage plugin missing. Reinstall the full app.';
  }
  if (error is PlatformException && error.code == 'keychain') {
    return switch (error.details) {
      -34018 => 'Keychain access denied by app signing (−34018). Sign with a matching app ID and Keychain group.',
      -25308 => 'Unlock the device to use Keychain (−25308).',
      -25291 => 'Keychain is unavailable (−25291). Unlock and retry.',
      int code => 'Keychain error ($code). Use a session key or retry.',
      _ => 'Keychain unavailable.',
    };
  }
  return 'Secure storage unavailable';
}

String bandSlot(String id) {
  final normalized = id.trim().toUpperCase();
  if (normalized.isEmpty) fail('Choose a band first.');
  return sha256
      .convert(utf8.encode('Band Link/AuthKey/v1/$normalized'))
      .toString();
}

class KeyVault {
  const KeyVault();
  static const _channel = MethodChannel('dev.labs.band_link/authkey');

  Future<Bytes?> _run(String op, String id, [Bytes? key]) async {
    final slot = bandSlot(id);
    if (Platform.isWindows) return windowsCredential(op, slot, key);
    return _channel.invokeMethod<Bytes>(op, {'slot': slot, 'value': ?key});
  }

  Future<Bytes?> read(String id) async {
    final key = await _run('read', id);
    if (key != null && key.length != 16) fail('Unreadable saved AuthKey.');
    return key;
  }

  Future<void> save(String id, Bytes key) async {
    if (key.length != 16) fail('Invalid AuthKey.');
    await _run('write', id, key);
    final check = await read(id);
    try {
      if (check == null || !matches(key, check)) {
        fail('Could not verify secure storage.');
      }
    } finally {
      check?.fillRange(0, check.length, 0);
    }
  }

  Future<void> forget(String id) async {
    await _run('delete', id);
    final check = await read(id);
    if (check != null) {
      check.fillRange(0, check.length, 0);
      fail('Could not remove the saved AuthKey.');
    }
  }
}

// Apple exposes connected peripherals, not a list of all paired bands.
// Only the opaque local Core Bluetooth UUID goes in preferences. The
// corresponding credential must still be present in Keychain on launch.
class AppleBandHistory {
  const AppleBandHistory();
  static const _slot = 'lastVerifiedPeripheral';
  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$',
    caseSensitive: false,
  );

  Future<String?> read() async {
    final id = await SharedPreferencesAsync().getString(_slot);
    return id != null && _uuid.hasMatch(id) ? id : null;
  }

  Future<void> remember(String id) async {
    if (_uuid.hasMatch(id)) await SharedPreferencesAsync().setString(_slot, id);
  }

  Future<void> forget(String id) async {
    if ((await read())?.toUpperCase() == id.toUpperCase()) {
      await SharedPreferencesAsync().remove(_slot);
    }
  }
}
