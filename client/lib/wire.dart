import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart';

typedef Bytes = Uint8List;
typedef Message = Map<int, Object>;
typedef Event = (int, int, Message);

class BandError implements Exception {
  final String message;
  const BandError(this.message);
  @override
  String toString() => message;
}

class BandInterrupted extends BandError {
  const BandInterrupted(super.message);
}

Never fail(String message) => throw BandError(message);
Bytes bytes(List<int> values) => Uint8List.fromList(values);
Bytes unhex(String s) {
  if (s.length.isOdd || !RegExp(r'^[a-fA-F0-9]+$').hasMatch(s)) {
    fail('Invalid hexadecimal value.');
  }
  return bytes([
    for (int i = 0; i < s.length; i += 2)
      int.parse(s.substring(i, i + 2), radix: 16),
  ]);
}

Bytes parseKey(String input) {
  final k = input.trim().replaceFirst(RegExp('^0[xX]'), '');
  if (k.length != 32) fail('Enter a 32-character AuthKey.');
  return unhex(k);
}

List<int> le(int n, int len) => [
  for (int i = 0; i < len; i++) (n >> (8 * i)) & 255,
];
int u16(List<int> data, int p) => data[p] + (data[p + 1] << 8);
int crc16(List<int> data) {
  int n = 0;
  for (final b in data) {
    n ^= b;
    for (int i = 0; i < 8; i++) {
      n = (n >> 1) ^ ((n & 1) == 1 ? 0xa001 : 0);
    }
  }
  return n;
}

List<int> variable(int n) {
  if (n < 0) fail('Invalid field value.');
  final out = <int>[];
  while (n > 127) {
    out.add((n & 127) | 128);
    n >>= 7;
  }
  return out..add(n);
}

List<int> field(int tag, Object value) {
  if (value is int) return [...variable(tag << 3), ...variable(value)];
  final b = value is String ? utf8.encode(value) : value as List<int>;
  return [...variable((tag << 3) | 2), ...variable(b.length), ...b];
}

Iterable<MapEntry<int, Object>> entries(Object? data) sync* {
  if (data is! Uint8List) fail('Missing device response.');
  int pos = 0;
  int number() {
    int v = 0;
    for (int shift = 0; shift < 64 && pos < data.length; shift += 7) {
      final b = data[pos++];
      v |= (b & 127) << shift;
      if (b < 128) return v;
    }
    fail('Bad response integer.');
  }

  while (pos < data.length) {
    final tag = number(), n = tag >> 3;
    if (n <= 0) fail('Bad device response.');
    if ((tag & 7) == 0) {
      yield MapEntry(n, number());
      continue;
    }
    final count = switch (tag & 7) {
      1 => 8,
      2 => number(),
      5 => 4,
      _ => fail('Bad wire type.'),
    };
    if (count < 0 || pos + count > data.length) {
      fail('Truncated device response.');
    }
    yield MapEntry(n, Uint8List.sublistView(data, pos, pos + count));
    pos += count;
  }
}

Message fields(Object? raw) => Map.fromEntries(entries(raw));
Bytes frame(int type, int seq, List<int> data) {
  if (data.length > 65535) fail('Frame is too large.');
  return bytes([
    165,
    165,
    type,
    seq,
    ...le(data.length, 2),
    ...le(crc16(data), 2),
    ...data,
  ]);
}

Bytes crypt(Bytes key, List<int> plain) {
  final cipher = CTRStreamCipher(AESEngine())
    ..init(true, ParametersWithIV(KeyParameter(key), key));
  return cipher.process(bytes(plain));
}

Bytes mac(List<int> key, List<int> msg) =>
    bytes(Hmac(sha256, key).convert(msg).bytes);
bool matches(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  int diff = 0;
  for (int i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

({Bytes rx, Bytes tx, List<int> proof}) confirm(
  Bytes key,
  Bytes phone,
  Message challenge, {
  required bool ble,
}) {
  final watch = challenge[1], signature = challenge[2];
  if (watch is! Bytes || watch.length != 16 || signature is! Bytes) {
    fail('Invalid band challenge.');
  }
  // The first two HKDF-SHA256 blocks contain the direction keys and CCM nonce.
  final prk = mac([...phone, ...watch], key);
  final info = ascii.encode('miwear-auth');
  final first = mac(prk, [...info, 1]),
      second = mac(prk, [...first, ...info, 2]);
  final rx = first.sublist(0, 16), tx = first.sublist(16);
  if (!matches(signature, mac(rx, [...watch, ...phone]))) {
    fail('The band did not match this AuthKey.');
  }
  final companion = bytes([
    ...field(1, ble ? 1 : 0),
    if (!ble) ...[21, 0, 0, 8, 66],
    ...field(3, 'Band Link'),
    ...field(4, 224),
  ]);
  final nonce = bytes([...second.sublist(4, 8), ...List.filled(8, 0)]);
  final ccm = CCMBlockCipher(AESEngine())
    ..init(true, AEADParameters(KeyParameter(tx), 32, nonce, Bytes(0)));
  final proof = [
    ...field(1, mac(tx, [...phone, ...watch])),
    ...field(2, ccm.process(companion)),
  ];
  return (rx: rx, tx: tx, proof: proof);
}

abstract interface class Transport {
  bool get ble;
  Future<void> write(Bytes data);
  Future<Bytes> read();
  Future<void> close();
}

abstract interface class BleSessionTransport implements Transport {
  /// Maximum ATT payload in bytes, excluding the three-byte ATT header.
  int get mtu;
  Future<String> setupSummary();
  Future<void> retryGreeting(Bytes greeting);
}

// Xiaomi V2 uses a smaller send window on BLE. Keep the serial link's
// 32-frame window and 10-second timeout independent of BLE negotiation.
({int window, int timeoutMs}) bleParameters(int payload) => switch (payload) {
  >= 401 && < 518 => (window: 16, timeoutMs: 15000),
  >= 301 && <= 400 => (window: 12, timeoutMs: 12000),
  >= 201 && <= 300 => (window: 8, timeoutMs: 9000),
  _ => (window: 4, timeoutMs: 6000),
};

Bytes sessionGreeting({int? blePayload}) {
  final params = blePayload == null
      ? (window: 32, timeoutMs: 10000)
      : bleParameters(blePayload);
  return frame(2, 0, [
    1, // Start request
    1, 3, 0, 1, 0, 0, // Version 1.0.0
    2, 2, 0, ...le(64512, 2),
    3, 2, 0, ...le(params.window, 2),
    4, 2, 0, ...le(params.timeoutMs, 2),
  ]);
}

class Session {
  final Transport link;
  final _buffer = <int>[];
  int _seq = 0;
  Bytes? _rx, _tx;
  bool _retriedGreeting = false;
  static const payloads = {1: 3, 2: 4, 4: 6, 20: 22, 22: 24};
  Session(this.link);
  Future<(int, int, Bytes)> receive({bool greeting = false}) async {
    while (true) {
      if (_buffer.length >= 8) {
        if (u16(_buffer, 0) != 0xa5a5) {
          // Some serial connections start with an unexpected response. Discard
          // the entire connection instead of guessing where a frame starts.
          if (greeting && !link.ble) {
            throw const BandInterrupted(
              'The band didn’t start the connection. Wake it and try again.',
            );
          }
          fail('Bad Bluetooth frame header.');
        }
        final end = 8 + u16(_buffer, 4);
        if (_buffer.length >= end) {
          final type = _buffer[2] & 15,
              seq = _buffer[3],
              body = bytes(_buffer.sublist(8, end));
          if (crc16(body) != u16(_buffer, 6)) {
            fail('Bluetooth frame checksum failed.');
          }
          _buffer.removeRange(0, end);
          if (type == 3) await link.write(frame(1, seq, []));
          return (type, seq, body);
        }
      }
      final chunk = await link.read();
      if (chunk.isEmpty) {
        throw const BandInterrupted(
          'The band disconnected. Wake it and retry.',
        );
      }
      _buffer.addAll(chunk);
    }
  }

  Future<int> send(List<int> data) async {
    final seq = _seq;
    _seq = (_seq + 1) & 255;
    await link.write(frame(3, seq, data));
    return seq;
  }

  Future<Event> event({bool auth = false}) async {
    while (true) {
      final (type, seq, data) = await receive();
      if (type == 1) return (0, seq, <int, Object>{});
      // Both greetings can be answered when the band wakes mid-retry.
      if (_retriedGreeting &&
          auth &&
          _rx == null &&
          type == 2 &&
          data.isNotEmpty &&
          data.first == 2) {
        _retriedGreeting = false;
        continue;
      }
      if (type == 0 || type == 2) {
        throw const BandInterrupted(
          'Session interrupted. Wake the band, close other band apps and retry.',
        );
      }
      if (type != 3 || data.length < 2 || (data[0] & 15) != 1) continue;
      if (data[1] != 2 && !(auth && data[1] == 1)) continue;
      final pkt = fields(
        data[1] == 2
            ? crypt(_rx ?? fail('Premature encrypted reply.'), data.sublist(2))
            : data.sublist(2),
      );
      final s = pkt[1], op = pkt[2];
      if (s is! int || op is! int || !payloads.containsKey(s)) continue;
      if (pkt.containsKey(100)) fail('Band rejected request $s/$op.');
      if (s == 22 && op == 1) fail('The band cancelled the transfer.');
      final payload = fields(pkt[payloads[s]] ?? Bytes(0));
      return (s, op, payload);
    }
  }

  Future<void> sendCommand(
    int service,
    int op, [
    List<int> body = const [],
  ]) async {
    final data = [
      ...field(1, service),
      ...field(2, op),
      if (body.isNotEmpty) ...field(payloads[service]!, body),
    ];
    final auth = service == 1;
    await send(auth ? [1, 1, ...data] : [1, 2, ...crypt(_tx!, data)]);
  }

  Future<Message> request(
    int service,
    int op, [
    List<int> body = const [],
  ]) async {
    await sendCommand(service, op, body);
    final auth = service == 1;
    Future<Message> wait() async {
      while (true) {
        final (s, c, m) = await event(auth: auth);
        if (s == service && c == op) return m;
      }
    }

    return wait().timeout(
      const Duration(seconds: 20),
      onTimeout: () {
        final step = switch ((service, op)) {
          (1, 26) => 'authentication challenge',
          (1, 27) => 'authentication confirmation',
          (2, 62) => 'storage request',
          (20, 0) => 'Quick App list',
          (4, 0) => 'watch face list',
          _ => 'request $service/$op',
        };
        fail('No reply to the $step. Close other band apps and retry.');
      },
    );
  }

  Future<void> negotiate() async {
    if (!link.ble) await link.write(unhex('badcfe00c00300000100ef'));
    final transport = link;
    final payload = transport is BleSessionTransport ? transport.mtu : null;
    final greeting = sessionGreeting(blePayload: payload);
    await link.write(greeting);
    // One reader spans both attempts. A timeout on a Future does not cancel
    // the pending read, so starting a second reader would lose late packets.
    final reply = receive(greeting: true);
    final (kind, _, data) = transport is BleSessionTransport
        ? await reply.timeout(
            Duration(milliseconds: bleParameters(transport.mtu).timeoutMs),
            onTimeout: () async {
              if (_buffer.isEmpty) {
                _retriedGreeting = true;
                await transport.retryGreeting(greeting);
              }
              return reply.timeout(
                const Duration(seconds: 9),
                onTimeout: () async {
                  final reason = _buffer.isEmpty
                      ? 'No 005E notifications'
                      : 'Incomplete 005E reply (${_buffer.length} B)';
                  throw BandInterrupted(
                    'V2 session failed. $reason. ${await transport.setupSummary()}.',
                  );
                },
              );
            },
          )
        : await reply.timeout(
            const Duration(seconds: 15),
            onTimeout: () => fail(
              'No reply to the V2 session request. Close other band apps and retry.',
            ),
          );
    if (kind != 2 || data.isEmpty || data[0] != 2) {
      fail('The band declined the V2 session.');
    }
  }

  Future<void> start(Bytes key, {void Function()? onSessionReady}) async {
    await negotiate();
    onSessionReady?.call();
    final rng = Random.secure();
    final phone = bytes(List.generate(16, (_) => rng.nextInt(256)));
    final challenge = await request(1, 26, field(30, field(1, phone)));
    final keys = confirm(key, phone, fields(challenge[31]), ble: link.ble);
    _rx = keys.rx;
    _tx = keys.tx;
    final result = await request(1, 27, field(32, keys.proof));
    if (fields(result[33])[1] != 1) fail('Band declined authentication.');
    await Future<void>.delayed(const Duration(seconds: 1));
  }
}
