import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart' show KeyParameter, RC4Engine;

import 'wire.dart';

const xiaomiRegions = {
  'sg': 'Southeast Asia · Vietnam',
  'cn': 'Mainland China',
  'de': 'Europe',
  'us': 'Americas',
  'i2': 'India',
  'ru': 'Russia',
};

class XiaomiBand {
  final String name, mac;
  final Bytes key;
  XiaomiBand(this.name, this.mac, this.key);
  String get suffix => mac.substring(8);
  void clear() => key.fillRange(0, key.length, 0);
}

String? _mac(String value) {
  final id = value.replaceAll(RegExp('[:-]'), '').toUpperCase();
  return RegExp(r'^[A-F0-9]{12}$').hasMatch(id) ? id : null;
}

// Core Bluetooth IDs are UUIDs. A four-digit suffix can suggest a band, but
// only mutual authentication establishes the match for an Apple peripheral.
List<XiaomiBand> accountBands(Map response, String selectedId) {
  if (response['code'] != 0) {
    fail('Xiaomi declined device sync. Check the Mi Fitness region and retry.');
  }
  final result = response['result'];
  final rows = result is Map ? result['list'] : null;
  if (rows is! List || rows.isEmpty) {
    fail('No devices returned. Check your Mi Fitness account and region.');
  }
  final selected = _mac(selectedId);
  final bands = <String, XiaomiBand>{};
  var seen = false;
  for (final row in rows.whereType<Map>()) {
    final detail = row['detail'];
    if (detail is! Map) continue;
    final mac = _mac(detail['mac']?.toString() ?? '');
    if (mac == null || (selected != null && mac != selected)) continue;
    seen = true;
    // A MiBeacon key or account token is not a wearable authentication key.
    final value = detail['encrypt_key'];
    if (value is! String ||
        !RegExp(r'^(?:0[xX])?[a-fA-F0-9]{32}$').hasMatch(value.trim())) {
      continue;
    }
    final key = parseKey(value);
    if (key.every((v) => v == 0)) continue;
    final previous = bands[mac];
    if (previous != null) {
      final same = matches(key, previous.key);
      key.fillRange(0, key.length, 0);
      if (!same) {
        for (final b in bands.values) {
          b.clear();
        }
        fail(
          'Xiaomi returned conflicting keys. Sync in Mi Fitness and try again.',
        );
      }
      continue;
    }
    final name = row['name'];
    bands[mac] = XiaomiBand(
      name is String && name.isNotEmpty ? name : 'Xiaomi wearable',
      mac,
      key,
    );
  }
  if (bands.isEmpty) {
    if (!seen) {
      fail(
        'The selected band is missing. Check your Mi Fitness region and account.',
      );
    }
    fail(
      'Xiaomi listed the device without a usable AuthKey. Your existing key is unchanged. Use manual entry.',
    );
  }
  return bands.values.toList();
}

class XiaomiApproval {
  final Uri link, poll;
  final Bytes image;
  final Duration expires;
  XiaomiApproval(this.link, this.poll, this.image, this.expires);
}

Uri xiaomiEndpoint(Object? raw, String path) {
  final url = raw is String ? Uri.tryParse(raw) : null;
  final host = url?.host ?? '';
  final allowed = path == '/healthapp/sts'
      ? RegExp(r'^(?:(?:sg|cn|de|us|ru|i2)\.)?sts-hlth\.io\.mi\.com$')
            .hasMatch(host)
      : host == 'account.xiaomi.com' || host.endsWith('.account.xiaomi.com');
  if (url == null ||
      url.scheme != 'https' ||
      url.userInfo.isNotEmpty ||
      url.port != 443 ||
      !allowed ||
      url.path != path ||
      url.hasFragment) {
    fail('Unexpected Xiaomi sign-in destination. Sync stopped.');
  }
  return url;
}

// Xiaomi Health's legacy wire format. TLS is mandatory and the signed form
// is sent in the POST body. Session material is confined to one approval.
class HealthEnvelope {
  static const path = '/app/v1/source/get_source_list';
  final Bytes _key;
  final String _nonce;
  HealthEnvelope(Bytes secret, Bytes nonce)
    : _key = bytes(sha256.convert([...secret, ...nonce]).bytes),
      _nonce = base64.encode(nonce);

  String _sign(Map<String, String> fields) {
    final keys = fields.keys.toList()..sort();
    final text = [
      'POST',
      path,
      for (final key in keys) '$key=${fields[key]}',
      base64.encode(_key),
    ].join('&');
    return base64.encode(sha1.convert(utf8.encode(text)).bytes);
  }

  Bytes transform(Bytes data) {
    final stream = RC4Engine()..init(true, KeyParameter(_key));
    stream.process(Bytes(1024));
    return stream.process(data);
  }

  Map<String, String> request() {
    final plain = {
      'data': jsonEncode({'page_size': 50, 'status': 1}),
    };
    plain['rc4_hash__'] = _sign(plain);
    final body = {
      for (final e in plain.entries)
        e.key: base64.encode(transform(utf8.encode(e.value))),
    };
    return {...body, 'signature': _sign(body), '_nonce': _nonce};
  }

  void clear() => _key.fillRange(0, _key.length, 0);
}

typedef XiaomiReply = ({Bytes body, String? service});

class XiaomiSync {
  final HttpClient _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 12)
    ..userAgent = 'BandLink/0.4';
  bool _closed = false;
  void close() {
    _closed = true;
    _client.close(force: true);
  }

  Future<XiaomiReply> _request(
    Uri url, {
    Map<String, String>? body,
    Map<String, String> headers = const {},
    Duration? timeout,
  }) async {
    Future<XiaomiReply> send() async {
      if (_closed) fail('Sync cancelled.');
      final req = await _client.openUrl(body == null ? 'GET' : 'POST', url);
      req.followRedirects = false;
      headers.forEach((k, v) => req.headers.set(k, v));
      if (body != null) {
        req.headers.contentType = ContentType(
          'application',
          'x-www-form-urlencoded',
        );
        req.write(Uri(queryParameters: body).query);
      }
      final response = await req.close();
      String? token;
      if (url.path == '/healthapp/sts') {
        for (final c in response.cookies) {
          if ((c.name == 'serviceToken' ||
                  c.name == 'miothealth_serviceToken') &&
              c.value.isNotEmpty) {
            token = c.value;
          }
        }
      }
      if (response.statusCode != 200 && token == null) {
        fail(
          'Xiaomi returned HTTP ${response.statusCode}. Retry sign-in or use manual entry.',
        );
      }
      final buffer = BytesBuilder(copy: false);
      await for (final chunk in response) {
        if (buffer.length + chunk.length > 2 * 1024 * 1024) {
          fail('Xiaomi response was too large.');
        }
        buffer.add(chunk);
      }
      return (body: buffer.takeBytes(), service: token);
    }

    return send().timeout(timeout ?? const Duration(seconds: 20));
  }

  Map _json(Bytes data) {
    final value = jsonDecode(
      utf8.decode(data).replaceFirst(RegExp(r'^&&&START&&&'), ''),
    );
    if (value is! Map) fail('Xiaomi returned an unexpected response.');
    return value;
  }

  Future<XiaomiApproval> begin() async {
    final uri = Uri.https('account.xiaomi.com', '/longPolling/loginUrl', {
      '_qrsize': '400',
      '_hasLogo': 'false',
      'sid': 'miothealth',
      'serviceParam': '',
      'qs': '%3Fsid%3Dmiothealth%26_json%3Dtrue',
      'callback': 'https://sts-hlth.io.mi.com/healthapp/sts',
      '_locale': 'en_US',
      '_dc': DateTime.now().millisecondsSinceEpoch.toString(),
    });
    final data = _json((await _request(uri)).body);
    if (data['code'] != 0) fail('Xiaomi could not start sign-in.');
    final link = xiaomiEndpoint(data['loginUrl'], '/longPolling/login');
    final poll = xiaomiEndpoint(data['lp'], '/lp/s');
    final image = (await _request(xiaomiEndpoint(data['qr'], '/pass/qr/login')))
        .body;
    if (image.length < 8 ||
        !matches(image.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10])) {
      fail('Xiaomi did not return a QR code.');
    }
    final seconds = int.tryParse(data['timeout'].toString()) ?? 300;
    return XiaomiApproval(
      link,
      poll,
      image,
      Duration(seconds: seconds.clamp(1, 300)),
    );
  }

  Future<List<XiaomiBand>> complete(
    XiaomiApproval approval,
    String region,
    String deviceId,
    void Function() approved,
  ) async {
    if (!xiaomiRegions.containsKey(region)) fail('Choose a Mi Fitness region.');
    final raw = await _request(
      xiaomiEndpoint(approval.poll.toString(), '/lp/s'),
      timeout: approval.expires,
    );
    final Map auth;
    try {
      auth = _json(raw.body);
    } finally {
      raw.body.fillRange(0, raw.body.length, 0);
    }
    final user = auth['userId'].toString();
    final alias = auth['cUserId'];
    final extra =
        alias is String && RegExp(r'^[A-Za-z0-9_+=/-]+$').hasMatch(alias)
        ? 'cUserId=$alias; '
        : '';
    if (!RegExp(r'^\d+$').hasMatch(user) || auth['ssecurity'] is! String) {
      fail('Xiaomi sign-in was declined or expired.');
    }
    approved();
    final exchange = await _request(
      xiaomiEndpoint(auth['location'], '/healthapp/sts'),
    );
    final token = exchange.service;
    if (token == null || token.contains(RegExp(r'[;\s]'))) {
      fail('Xiaomi did not authorize Mi Fitness sync.');
    }
    final secret = base64.decode(auth['ssecurity']);
    final random = Random.secure();
    final nonce = Bytes(12);
    for (var i = 0; i < 8; i++) {
      nonce[i] = random.nextInt(256);
    }
    ByteData.sublistView(nonce)
        .setUint32(8, DateTime.now().millisecondsSinceEpoch ~/ 60000);
    final envelope = HealthEnvelope(secret, nonce);
    secret.fillRange(0, secret.length, 0);
    auth.clear();
    try {
      final host = region == 'cn' ? 'hlth.io.mi.com' : '$region.hlth.io.mi.com';
      final response = await _request(
        Uri.https(host, HealthEnvelope.path),
        body: envelope.request(),
        headers: {
          'region_tag': region,
          'HandleParams': 'true',
          'Cookie': 'userId=$user; ${extra}serviceToken=$token; locale=en_us',
        },
      );
      final encoded = utf8.decode(response.body).trim();
      if (encoded.startsWith('{')) {
        fail(
          'Xiaomi declined the regional device request. Check your Mi Fitness region.',
        );
      }
      final decoded = envelope.transform(base64.decode(encoded));
      try {
        return accountBands(_json(decoded), deviceId);
      } finally {
        decoded.fillRange(0, decoded.length, 0);
      }
    } finally {
      envelope.clear();
    }
  }
}
