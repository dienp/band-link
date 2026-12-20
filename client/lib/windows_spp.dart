import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'wire.dart';

// Blocking Windows x64/ARM64 calls run in a dedicated isolate.
Map<String, String> windowsPaired() => using((arena) {
  final api = DynamicLibrary.open('bthprops.cpl');
  final first = api
      .lookupFunction<
        IntPtr Function(Pointer<Uint8>, Pointer<Uint8>),
        int Function(Pointer<Uint8>, Pointer<Uint8>)
      >('BluetoothFindFirstDevice');
  final next = api
      .lookupFunction<
        Int32 Function(IntPtr, Pointer<Uint8>),
        int Function(int, Pointer<Uint8>)
      >('BluetoothFindNextDevice');
  final close = api.lookupFunction<Int32 Function(IntPtr), int Function(int)>(
    'BluetoothFindDeviceClose',
  );
  final options = arena<Uint8>(40), info = arena<Uint8>(560);
  options.cast<Uint32>()[0] = 40;
  options.cast<Uint32>()[1] = 1;
  options.cast<Uint32>()[2] = 1;
  info.cast<Uint32>().value = 560;
  final result = <String, String>{};
  final h = first(options, info);
  if (h == 0) return result;
  try {
    do {
      final address = info
          .asTypedList(16)
          .sublist(8, 14)
          .reversed
          .map((n) => n.toRadixString(16).padLeft(2, '0'))
          .join(':')
          .toUpperCase();
      final name = (info + 64).cast<Utf16>().toDartString();
      result[address] = name.isEmpty ? address : name;
    } while (next(h, info) != 0);
  } finally {
    close(h);
  }
  return result;
});

int pairedBandAddress(String id, Map<String, String> paired) {
  final name = paired[id];
  if (name == null ||
      !RegExp(r'\b(smart|mi)\s*band\b', caseSensitive: false).hasMatch(name) ||
      !RegExp(r'^([0-9A-F]{2}:){5}[0-9A-F]{2}$').hasMatch(id)) {
    fail(
      'Select a paired Smart Band or remove it in Windows Bluetooth settings.',
    );
  }
  return int.parse(id.replaceAll(':', ''), radix: 16);
}

void windowsUnpair(String id) {
  final address = pairedBandAddress(id, windowsPaired());
  final remove = DynamicLibrary.open('bthprops.cpl')
      .lookupFunction<
        Uint32 Function(Pointer<Uint64>),
        int Function(Pointer<Uint64>)
      >('BluetoothRemoveDevice');
  final code = using((arena) => remove(arena<Uint64>()..value = address));
  if (code != 0 || windowsPaired().containsKey(id)) {
    fail(
      'Windows couldn’t confirm unpairing. Check Bluetooth settings for this band.',
    );
  }
}

DynamicLibrary get _pairing => DynamicLibrary.open(
  '${File(Platform.resolvedExecutable).parent.path}\\band_pairing.dll',
);

Map<String, String> windowsLeBands() => _pairedBands('ListPairedLE');
Map<String, String> windowsClassicBands() => _pairedBands('ListPairedClassic');

Map<String, String> _pairedBands(String symbol) => using((arena) {
  const capacity = 65536;
  final buffer = arena<Uint16>(capacity);
  final read = _pairing
      .lookupFunction<
        Int32 Function(Pointer<Uint16>, Int32),
        int Function(Pointer<Uint16>, int)
      >(symbol);
  final end = read(buffer, capacity);
  if (end < 0 || end > capacity) {
    fail('Check Bluetooth settings for any remaining band entries.');
  }
  final result = <String, String>{};
  var i = 0;
  String next() {
    if (i >= end) fail('Incomplete pairing list.');
    final n = buffer[i++];
    if (i + n > end) fail('Incomplete pairing list.');
    final text = String.fromCharCodes((buffer + i).asTypedList(n));
    i += n;
    return text;
  }

  while (i < end) {
    final address = next().toUpperCase(), name = next();
    if (RegExp(r'\b(smart|mi)\s*band\b', caseSensitive: false).hasMatch(name) &&
        !name.contains('\x00')) {
      result[address] = name;
    }
  }
  return result;
});

void windowsUnpairLE(String id, String name) {
  final paired = windowsLeBands();
  pairedBandAddress(id, paired);
  if (paired[id] != name) fail('Pairing changed. Check Bluetooth settings.');
  final remove = _pairing
      .lookupFunction<
        Int32 Function(Pointer<Utf16>, Pointer<Utf16>),
        int Function(Pointer<Utf16>, Pointer<Utf16>)
      >('UnpairSelectedLE');
  final code = using(
    (arena) => remove(
      id.toNativeUtf16(allocator: arena),
      name.toNativeUtf16(allocator: arena),
    ),
  );
  if (code != 0 || windowsLeBands().containsKey(id)) {
    fail(
      'Check Windows Bluetooth settings. Low Energy unpairing wasn’t confirmed.',
    );
  }
}

typedef _IoC = Int32 Function(IntPtr, Pointer<Uint8>, Int32, Int32);
typedef _Io = int Function(int, Pointer<Uint8>, int, int);

class WindowsConnectError extends BandError {
  final int code;
  WindowsConnectError(this.code)
    : super(switch (code) {
        10060 => 'Windows timed out opening Bluetooth (10060). Wake the band and bring it close.',
        10061 => 'The band refused the Bluetooth connection (10061). Check for an active companion.',
        0 => 'Windows could not open Bluetooth. Wake the band and check the connection.',
        _ =>
          'Windows could not open Bluetooth ($code). Check the band and Windows Bluetooth.',
      });
}

class WindowsSpp implements Transport {
  static final _ws = DynamicLibrary.open('ws2_32.dll');
  late final _send = _ws.lookupFunction<_IoC, _Io>('send');
  late final _recv = _ws.lookupFunction<_IoC, _Io>('recv');
  late final _close = _ws
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>('closesocket');
  late final _cleanup = _ws.lookupFunction<Int32 Function(), int Function()>(
    'WSACleanup',
  );
  int _fd = -1;
  bool _started = false;
  @override
  bool get ble => false;
  // Resolving a native symbol after Winsock fails can clear the thread's error.
  final _lastError = _ws.lookupFunction<Int32 Function(), int Function()>(
    'WSAGetLastError',
    isLeaf: true,
  );
  Never _error(int code) {
    final detail = code == 0 ? '' : ' ($code)';
    fail(
      'Windows Bluetooth failed$detail. Check the band and Windows Bluetooth.',
    );
  }

  WindowsSpp(String address) {
    final raw = unhex(address.replaceAll(':', ''));
    if (raw.length != 6) fail('Enter the full Bluetooth address.');
    using((arena) {
      final start = _ws
          .lookupFunction<
            Int32 Function(Uint16, Pointer<Uint8>),
            int Function(int, Pointer<Uint8>)
          >('WSAStartup');
      if (start(0x202, arena<Uint8>(512)) != 0) {
        fail('Windows Bluetooth is unavailable.');
      }
      _started = true;
      try {
        final socket = _ws
            .lookupFunction<
              IntPtr Function(Int32, Int32, Int32),
              int Function(int, int, int)
            >('socket');
        _fd = socket(32, 1, 3);
        if (_fd == -1) _error(_lastError());
        final option = _ws
            .lookupFunction<
              Int32 Function(IntPtr, Int32, Int32, Pointer<Int32>, Int32),
              int Function(int, int, int, Pointer<Int32>, int)
            >('setsockopt');
        for (final opt in [0x1005, 0x1006]) {
          if (option(_fd, 65535, opt, arena<Int32>()..value = 20000, 4) != 0) {
            _error(_lastError());
          }
        }
        final target = arena<Uint8>(30);
        // Packed SOCKADDR_BTH with the SPP service UUID and automatic SDP channel.
        target.asTypedList(30).setAll(0, [
          32,
          0,
          ...raw.reversed,
          0,
          0,
          ...unhex('0111000000000010800000805f9b34fb'),
          0,
          0,
          0,
          0,
        ]);
        final connect = _ws
            .lookupFunction<
              Int32 Function(IntPtr, Pointer<Uint8>, Int32),
              int Function(int, Pointer<Uint8>, int)
            >('connect');
        if (connect(_fd, target, 30) != 0) {
          throw WindowsConnectError(_lastError());
        }
      } catch (_) {
        _dispose();
        rethrow;
      }
    });
  }
  @override
  Future<void> write(Bytes data) async {
    using((arena) {
      final p = arena<Uint8>(data.length);
      p.asTypedList(data.length).setAll(0, data);
      int sent = 0;
      while (sent < data.length) {
        final n = _send(_fd, p + sent, data.length - sent, 0);
        if (n == 0) fail('The band closed the Bluetooth connection.');
        if (n < 0) _error(_lastError());
        sent += n;
      }
    });
  }

  @override
  Future<Bytes> read() async => using((arena) {
    final p = arena<Uint8>(4096);
    final n = _recv(_fd, p, 4096, 0);
    if (n < 0) _error(_lastError());
    return bytes(p.asTypedList(n));
  });
  void _dispose() {
    if (_fd != -1) {
      _close(_fd);
      _fd = -1;
    }
    if (_started) {
      _cleanup();
      _started = false;
    }
  }

  @override
  Future<void> close() async => _dispose();
}
