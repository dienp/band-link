import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:universal_ble/universal_ble.dart';
import 'package:url_launcher/url_launcher.dart';

import 'installer.dart';
import 'iphone.dart';
import 'package.dart';
import 'windows_spp.dart';
import 'wire.dart';

const _channel = MethodChannel('dev.labs.band_link/spp');

Future<void> unpairBand(String id) async {
  if (Platform.isWindows) {
    return Isolate.run(() => windowsUnpair(id));
  }
  await openBluetoothSettings();
}

Future<void> openBluetoothSettings() async {
  if (Platform.isWindows) {
    try {
      if (await launchUrl(Uri.parse('ms-settings:bluetooth'))) return;
    } catch (_) {}
    fail('Open Settings → Bluetooth & devices on your PC.');
  }
  if (Platform.isAndroid) {
    try {
      await _channel.invokeMethod<void>('bluetoothSettings');
    } catch (_) {
      fail('Open Settings → Connected devices on your phone.');
    }
  }
}

Future<Inventory> removeFromBand(
  String id,
  Bytes key,
  Removal removal,
  Report report,
) => communicate(id, key, null, report, removal: removal);
Future<void> _permission() async {
  if (await _channel.invokeMethod<bool>('permission') != true) {
    fail('Allow Nearby devices in Android settings.');
  }
}

// Startup never scans for advertisements. A nearby band can belong to someone else.
Future<Map<String, String>> knownBands() async {
  if (Platform.isWindows) return Isolate.run(windowsClassicBands);
  if (Platform.isAndroid) {
    await _permission();
    return await _channel.invokeMapMethod<String, String>('paired') ?? {};
  }
  return connectedAppleBands();
}

Future<Map<String, String>> connectedAppleBands() async {
  try {
    await UniversalBle.requestPermissions();
  } catch (_) {
    fail('Allow Bluetooth for Band Link in Settings.');
  }
  if (await UniversalBle.getBluetoothAvailabilityState() !=
      AvailabilityState.poweredOn) {
    fail('Turn Bluetooth on.');
  }
  final connected = await UniversalBle.getSystemDevices(
    withServices: [_Apple.service],
  );
  return {for (final d in connected) d.deviceId: d.name ?? ''};
}

bool isBand11(String name) => RegExp(
  r'^(?:xiaomi[ _-]+)?(?:smart|mi)[ _-]*band[ _-]*11(?:[ _-]+[a-f0-9]{4})?$',
  caseSensitive: false,
).hasMatch(name.trim());

Future<Map<String, String>> discover() async {
  if (Platform.isWindows) return Isolate.run(windowsPaired);
  if (Platform.isAndroid) return knownBands();
  final devices = <String, String>{};
  void found(BleDevice d) {
    if (d.services.contains(_Apple.service) ||
        (d.name ?? '').toLowerCase().contains('band')) {
      devices[d.deviceId] = d.name ?? 'Xiaomi device';
    }
  }

  Object? scanFailure;
  final scan = UniversalBle.scanStream.listen(
    found,
    onError: (Object error) => scanFailure = error,
  );
  try {
    await UniversalBle.startScan().timeout(const Duration(seconds: 10));
    final connected = await UniversalBle.getSystemDevices(
      withServices: [_Apple.service],
    ).timeout(const Duration(seconds: 8));
    for (final d in connected) {
      devices[d.deviceId] = d.name ?? 'Xiaomi device';
    }
    await Future<void>.delayed(const Duration(seconds: 6));
    if (devices.isEmpty && scanFailure != null) throw scanFailure!;
  } catch (error) {
    if (devices.isEmpty) fail(_bleFailure('Finding your band', error));
  } finally {
    await scan.cancel();
    try {
      await UniversalBle.stopScan().timeout(const Duration(seconds: 4));
    } catch (_) {}
  }
  return devices;
}

class _Android implements Transport {
  @override
  bool get ble => false;
  @override
  Future<void> write(Bytes data) => _channel.invokeMethod('write', data);
  @override
  Future<void> close() => _channel.invokeMethod('close');
  @override
  Future<Bytes> read() async {
    final timer = Stopwatch()..start();
    while (timer.elapsed.inSeconds < 20) {
      final b = await _channel.invokeMethod<Bytes>('read');
      if (b != null && b.isNotEmpty) return b;
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
    throw TimeoutException('SPP read');
  }
}

// Keep the platform error code, never the raw message (it can contain IDs).
String _bleFailure(String stage, Object error) {
  final code = error is UniversalBleException ? error.code : null;
  // CoreBluetooth's didFailToConnect is always classified as connectionFailed.
  // Only the Apple connection event carries the underlying CBError.Code.
  if (error is ConnectionException && error.details is BleConnectionChange) {
    final native = (error.details as BleConnectionChange).nativeErrorCode;
    if (native != null) {
      final reason = switch (native) {
        14 => 'The band no longer recognizes this Bluetooth pairing. Pair again through Mi Fitness. Keep the band bound.',
        15 => 'Bluetooth encryption timed out. Wake the band and retry.',
        16 => 'The phone has reached its Bluetooth pairing limit.',
        11 => 'Bluetooth connection limit reached. Disconnect an unused accessory and retry.',
        12 => 'Bluetooth no longer recognizes this device. Scan again.',
        6 => 'Bluetooth connection timed out. Wake the band and retry.',
        _ => 'Bluetooth could not connect. Check the band connection in Mi Fitness.',
      };
      return '$stage (CBError $native). $reason';
    }
  }
  final detail = switch (code) {
    UniversalBleErrorCode.bluetoothUnauthorized ||
    UniversalBleErrorCode.bluetoothNotAllowed =>
      'Allow Bluetooth for Band Link in Settings.',
    UniversalBleErrorCode.bluetoothNotEnabled => 'Turn Bluetooth on.',
    UniversalBleErrorCode.deviceNotFound => 'Scan again and select the band.',
    UniversalBleErrorCode.connectionFailed =>
      'Bluetooth could not connect. Check the band connection in Mi Fitness.',
    UniversalBleErrorCode.deviceDisconnected =>
      'The band disconnected. Scan again.',
    UniversalBleErrorCode.operationTimeout ||
    UniversalBleErrorCode.connectionTimeout =>
      'Timed out. Wake the band and retry.',
    _ when error is TimeoutException => 'Timed out. Wake the band and retry.',
    _ => 'Failed (${code?.name ?? error.runtimeType}).',
  };
  return '$stage. $detail';
}

class _Apple implements BleSessionTransport {
  static const service = '0000fe95-0000-1000-8000-00805f9b34fb';
  static const info = '00000050-0000-1000-8000-00805f9b34fb';
  static const rx = '0000005e-0000-1000-8000-00805f9b34fb';
  static const tx = '0000005f-0000-1000-8000-00805f9b34fb';
  final String id;
  final Report report;
  final _incoming = StreamController<Bytes>();
  StreamSubscription<Bytes>? _values;
  StreamSubscription<bool>? _connections;
  StreamIterator<Bytes>? stream;
  bool _opened = false, _subscribed = false, _withoutResponse = true;
  bool _canAcknowledge = false;
  String _probe = 'unavailable';
  @override
  Future<String> setupSummary() async =>
      '0050 $_probe, write ${_withoutResponse ? "unconfirmed" : "acknowledged"}, payload $mtu B';
  @override
  int mtu = 20;
  _Apple(this.id, this.report);
  @override
  bool get ble => true;
  Future<T> _step<T>(String name, Future<T> Function() action) async {
    report('$name…', null);
    try {
      return await action();
    } on BandError {
      rethrow;
    } catch (error) {
      fail(_bleFailure(name, error));
    }
  }

  Future<void> open() async {
    final state = await _step(
      'Checking Bluetooth',
      () => UniversalBle.getBluetoothAvailabilityState(),
    );
    if (state == AvailabilityState.unauthorized) {
      fail('Allow Bluetooth for Band Link in Settings.');
    }
    if (state != AvailabilityState.poweredOn) {
      fail(
        'Bluetooth is not ready (${state.name}). Turn it on and scan again.',
      );
    }
    _opened = true;
    await _step(
      'Connecting to band',
      () => UniversalBle.connect(id, timeout: const Duration(seconds: 20)),
    );
    _connections = UniversalBle.connectionStream(id).listen((connected) {
      if (!connected) unawaited(_incoming.close());
    });
    final services = await _step(
      'Finding Xiaomi service FE95',
      () => UniversalBle.discoverServices(
        id,
        timeout: const Duration(seconds: 20),
      ),
    );
    final channels = {
      for (final s in services.where((s) => s.uuid == service))
        for (final c in s.characteristics) c.uuid: c.properties,
    };
    if (!services.any((s) => s.uuid == service)) {
      fail('Xiaomi service FE95 is missing. Scan again and select your band.');
    }
    final input = channels[rx], output = channels[tx];
    if (input == null || output == null) {
      fail(
        'FE95 is missing the ${input == null ? "005E receive" : "005F write"} channel.',
      );
    }
    _withoutResponse = output.contains(
      CharacteristicProperty.writeWithoutResponse,
    );
    _canAcknowledge = output.contains(CharacteristicProperty.write);
    if (!_withoutResponse && !_canAcknowledge) {
      fail('Band channel 005F does not allow writes.');
    }
    final notify = input.contains(CharacteristicProperty.notify);
    if (!notify && !input.contains(CharacteristicProperty.indicate)) {
      fail('Band channel 005E does not support notifications or indications.');
    }
    // Apple reports the negotiated write limit. A failed query can safely
    // use the default ATT payload size without abandoning the connection.
    try {
      mtu =
          (await UniversalBle.requestMtu(
                    id,
                    512,
                    timeout: const Duration(seconds: 3),
                  ) -
                  3)
              .clamp(20, 512);
    } on UniversalBleException catch (e) {
      if (e.code == UniversalBleErrorCode.deviceDisconnected) {
        fail('Band disconnected during setup.');
      }
    } on TimeoutException {
      mtu = 20;
    }
    // Listen before enabling notifications so an early reply is never lost.
    stream = StreamIterator(_incoming.stream);
    _values = UniversalBle.characteristicValueStream(id, rx, serviceId: service)
        .listen(
          (value) {
            if (!_incoming.isClosed) _incoming.add(value);
          },
          onError: (Object _) => unawaited(_incoming.close()),
          onDone: () => unawaited(_incoming.close()),
        );
    await _step(
      'Enabling band replies on 005E',
      () => notify
          ? UniversalBle.subscribeNotifications(
              id,
              service,
              rx,
              timeout: const Duration(seconds: 20),
            )
          : UniversalBle.subscribeIndications(
              id,
              service,
              rx,
              timeout: const Duration(seconds: 20),
            ),
    );
    _subscribed = true;
    // A protected read lets CoreBluetooth complete pairing before the first
    // write without response. Older firmware may omit or restrict this read.
    if (channels[info]?.contains(CharacteristicProperty.read) == true) {
      report('Waiting for Bluetooth pairing…', null);
      try {
        await UniversalBle.read(
          id,
          service,
          info,
          timeout: const Duration(seconds: 15),
        );
        _probe = 'read';
      } on TimeoutException {
        _probe = 'timed out';
      } on UniversalBleException catch (e) {
        if (e.code == UniversalBleErrorCode.deviceDisconnected ||
            e.code == UniversalBleErrorCode.operationCancelled) {
          fail(_bleFailure('Checking pairing on 0050', e));
        }
        _probe = e.code.name;
      }
    }
    if (_incoming.isClosed) fail('The band disconnected during pairing.');
  }

  @override
  Future<void> retryGreeting(Bytes greeting) async {
    report('Retrying the V2 session request…', null);
    if (_canAcknowledge) _withoutResponse = false;
    await write(greeting);
  }

  @override
  Future<Bytes> read() async {
    if (!await stream!.moveNext()) {
      throw const BandInterrupted(
        'Band disconnected. Wake the band and try again.',
      );
    }
    return stream!.current;
  }

  @override
  Future<void> write(Bytes data) async {
    for (int i = 0; i < data.length; i += mtu) {
      final b = Uint8List.sublistView(data, i, min(data.length, i + mtu));
      try {
        await UniversalBle.write(
          id,
          service,
          tx,
          b,
          withoutResponse: _withoutResponse,
        );
      } catch (error) {
        fail(_bleFailure('Writing to band on 005F', error));
      }
      if (i + mtu < data.length) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }
  }

  @override
  Future<void> close() async {
    // Teardown must not replace a more useful error or a confirmed install.
    Future<void> cleanup(Future<void> Function() action) async {
      try {
        await action().timeout(const Duration(seconds: 4));
      } catch (_) {}
    }

    if (_connections != null) await cleanup(_connections!.cancel);
    if (_values != null) await cleanup(_values!.cancel);
    unawaited(_incoming.close());
    if (stream != null) await cleanup(stream!.cancel);
    if (_subscribed) {
      await cleanup(
        () => UniversalBle.unsubscribe(
          id,
          service,
          rx,
          timeout: const Duration(seconds: 2),
        ),
      );
    }
    if (_opened) {
      await cleanup(
        () => UniversalBle.disconnect(id, timeout: const Duration(seconds: 3)),
      );
    }
  }
}

Future<Transport> openAppleBand(String id, Report report) async {
  final link = _Apple(id, report);
  try {
    await link.open();
    return link;
  } catch (_) {
    await link.close();
    rethrow;
  }
}

Future<Inventory> _windows(
  String id,
  Bytes key,
  Package? p,
  SendPort port,
  Removal? removal,
) => Isolate.run(
  () => operate(
    WindowsSpp(id),
    key,
    p,
    (m, f) => port.send((m, f)),
    removal: removal,
  ),
);

Future<Inventory> withIdleRecovery(
  Future<Inventory> Function(bool retry) run,
  Report report, {
  required bool writing,
}) async {
  try {
    return await run(false);
  } on BandInterrupted {
    // Only inventory reads are safe to replay.
    if (writing) rethrow;
    report('Reconnecting… Wake the band if it’s asleep.', null);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    return run(true);
  }
}

Future<Inventory> communicate(
  String id,
  Bytes key,
  Package? p,
  Report report, {
  Removal? removal,
}) async {
  return withIdleRecovery(
    (retry) async {
      if (Platform.isWindows) {
        final messages = ReceivePort();
        messages.listen((data) => report(data.$1, data.$2));
        try {
          return await _windows(id, key, p, messages.sendPort, removal);
        } finally {
          messages.close();
        }
      }
      if (Platform.isAndroid) {
        await _permission();
        await _channel.invokeMethod('open', id);
        return operate(_Android(), key, p, report, removal: removal);
      }
      if (retry && Platform.isIOS) {
        try {
          final native = await IPhoneBand.open(id, report);
          return await operate(native, key, p, report, removal: removal);
        } on MissingPluginException {
          // Some sideloaded builds may not have registered the native channel.
        }
      }
      final link = await openAppleBand(id, report);
      return operate(link, key, p, report, removal: removal);
    },
    report,
    writing: p != null || removal != null,
  );
}
