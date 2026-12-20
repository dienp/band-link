import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:band_link/package.dart';

import 'wire.dart';

class Item {
  final String id, name;
  final int? version;
  final bool current;
  final bool? canRemove;
  final Bytes? fingerprint;
  const Item(
    this.id,
    this.name,
    this.version,
    this.current, {
    this.canRemove,
    this.fingerprint,
  });
}

class Inventory {
  final int used, total;
  final List<Item> apps, faces;
  const Inventory(this.used, this.total, this.apps, this.faces);
  int get free => total - used;
  bool contains(Package p) =>
      (p.app ? apps : faces).any((item) => item.id == p.id);
}

Future<(int, int)> storage(Session s) async {
  final m = fields((await s.request(2, 62))[44]);
  final used = m[1], total = m[2];
  if (used is! int || total is! int || used < 0 || total < used || total == 0) {
    fail('Invalid storage reading.');
  }
  return (used, total);
}

Future<List<Item>> inventory(Session s, int service) async {
  final response = await s.request(service, 0);
  final result = <Item>[];
  for (final e in entries(response[1])) {
    if (e.key != 1) {
      fail('Your band didn’t send a complete list. Check it again.');
    }
    final values = entries(e.value).toList();
    final m = Map<int, Object>.fromEntries(values);
    if (values
        .where((v) => v.key <= 5)
        .any((v) => values.where((f) => f.key == v.key).length != 1)) {
      fail('Your band didn’t send a complete list. Check it again.');
    }
    final app = service == 20;
    final fingerprint = app && m[2] is Bytes ? m[2] as Bytes : null;
    String text(int i) =>
        m[i] is Bytes ? utf8.decode(m[i] as Bytes, allowMalformed: true) : '';
    final id = text(1), name = text(service == 20 ? 5 : 2);
    if (id.isEmpty) fail('Missing package ID.');
    final version = m[app ? 3 : 5];
    if (version != null && version is! int) {
      fail('Your band didn’t send a complete list. Check it again.');
    }
    result.add(
      Item(
        id,
        name.isEmpty ? 'Unnamed' : name,
        version as int?,
        service == 4 && m[3] == 1,
        canRemove: switch (m[4]) {
          0 => false,
          1 when app || m[3] == 0 || m[3] == 1 => true,
          _ => null,
        },
        fingerprint: fingerprint,
      ),
    );
  }
  result.sort(
    (a, b) => a.current == b.current
        ? a.name.compareTo(b.name)
        : a.current
        ? -1
        : 1,
  );
  return result;
}

typedef Report = void Function(String message, double? fraction);

class Removal {
  final Item item;
  final bool app;
  const Removal(this.item, {required this.app});

  String? blockedBy(Inventory snapshot) =>
      _checkItems(app ? snapshot.apps : snapshot.faces);

  String? _checkItems(List<Item> list) {
    final found = list.where((i) => i.id == item.id);
    if (found.length != 1 ||
        item.id.trim().isEmpty ||
        item.id.contains('\x00')) {
      return 'Check your band again to identify this item.';
    }
    final live = found.single;
    if (!app && (live.current || item.current)) {
      return 'Switch to another face on your band before removing this one.';
    }
    if (live.canRemove == false || item.canRemove == false) {
      return 'Your band protects this item from removal.';
    }
    if (item.canRemove != true ||
        live.canRemove != true ||
        (!app && list.where((i) => i.current).length != 1) ||
        (app &&
            (live.fingerprint?.isNotEmpty != true ||
                item.fingerprint?.isNotEmpty != true))) {
      return 'Your band didn’t provide enough information for safe removal.';
    }
    if (live.version != item.version ||
        live.name != item.name ||
        (app && !matches(live.fingerprint!, item.fingerprint!))) {
      return 'This item changed. Check your band again.';
    }
    return null;
  }
}

Future<Inventory> readInventory(Session s) async {
  final apps = await inventory(s, 20);
  final faces = await inventory(s, 4);
  final (used, total) = await storage(s);
  return Inventory(used, total, apps, faces);
}

Future<Inventory> removeItem(Session s, Removal target, Report report) async {
  report('Checking the item on your band…', null);
  // Re-read the selected list immediately before writing. An app removal
  // only addresses service 20 and a face removal only addresses service 4.
  final items = await inventory(s, target.app ? 20 : 4);
  final reason = target._checkItems(items);
  if (reason != null) fail(reason);
  final item = target.item;
  report(target.app ? 'Removing Quick App…' : 'Removing watch face…', null);
  if (target.app) {
    // ThirdpartyApp.RemoveApp has no dedicated result. Never resend it.
    await s.sendCommand(
      20,
      3,
      field(5, [...field(1, item.id), ...field(2, item.fingerprint!)]),
    );
    await Future<void>.delayed(const Duration(milliseconds: 450));
  } else {
    final reply = await s.request(4, 2, field(2, item.id));
    if (reply[4] != 1) fail('Your band didn’t confirm watch face removal.');
  }
  report('Checking what’s installed and the space available…', null);
  for (var attempt = 0; attempt < 2; attempt++) {
    if (attempt > 0) await Future<void>.delayed(const Duration(seconds: 1));
    final after = await readInventory(s);
    final list = target.app ? after.apps : after.faces;
    if (list.any((i) => i.id == item.id)) continue;
    if (items.any(
          (old) => old.id != item.id && !list.any((i) => i.id == old.id),
        ) ||
        (!target.app && list.where((i) => i.current).length != 1)) {
      fail('Couldn’t verify the remaining items.');
    }
    return after;
  }
  fail('Your band still lists this item.');
}

void ready(Object? code) {
  if (code == 0) return;
  const errors = {
    1: 'Band is busy',
    2: 'Already installed',
    3: 'Insufficient space',
    4: 'Low battery',
    5: 'Downgrade refused',
    6: 'Unsupported package',
    7: 'Package limit reached',
    8: 'Band network error',
  };
  fail(errors[code] ?? 'Band declined transfer preparation.');
}

bool installed(Package p, Event event) {
  final (service, op, m) = event;
  if (service != (p.app ? 20 : 4) || op != (p.app ? 2 : 5)) return false;
  final result = fields(m[p.app ? 4 : 7]);
  final id = p.app
      ? (result[3] == null ? result[2] : fields(result[3])[1])
      : result[1];
  if (!(p.app && id == null) &&
      (id is! Bytes || !matches(id, utf8.encode(p.id)))) {
    fail('The band reported a different package ID.');
  }
  final code = result[p.app ? 1 : 2];
  if (p.app ? code != 0 : code != 2 && code != 3) {
    fail('The band could not install this package.');
  }
  return true;
}

Future<void> transfer(Session s, Package p, Report report) async {
  final n = p.raw.length, kind = p.app ? 64 : 16;
  final id = field(1, p.id);
  report('Preparing the band…', null);
  // The compatibility markers are part of the installation request only.
  if (p.app) {
    final result = await s.request(
      20,
      1,
      field(2, [...id, ...field(2, 114514), ...field(3, n)]),
    );
    ready(fields(result[3])[1]);
  } else {
    final result = await s.request(
      4,
      4,
      field(6, [...id, ...field(2, n), ...field(3, 65536)]),
    );
    if (result.containsKey(9)) {
      final info = fields(result[9]);
      if (!matches(info[1] as Bytes, utf8.encode(p.id)) ||
          (info[3] ?? 0) != 0) {
        fail('Unexpected face or compression mode.');
      }
      ready(info[2]);
    } else {
      ready(result[5]);
    }
  }
  final digest = md5.convert(p.raw).bytes;
  final reply = await s.request(
    22,
    0,
    field(1, [...field(1, kind), ...field(2, digest), ...field(3, n)]),
  );
  final params = fields(reply[2]);
  ready(params[2]);
  final limit = params[5] ?? 12288;
  if (!matches(params[1] as Bytes, digest) ||
      (params[3] ?? 0) != 0 ||
      limit is! int ||
      limit < 70 ||
      limit > 65535) {
    fail('Invalid transfer negotiation.');
  }
  final blob = Bytes(n + 26)
    ..setAll(0, [0, kind, ...digest, ...le(n, 4)])
    ..setAll(22, p.raw);
  blob.setAll(n + 22, le(getCrc32(Uint8List.sublistView(blob, 0, n + 22)), 4));
  final step = limit - 6, count = (blob.length + step - 1) ~/ step;
  if (count > 65535) fail('Too many fragments.');
  Future<bool> wait(int? seq, int i) async {
    while (true) {
      final e = await s.event();
      if (installed(p, e)) {
        if (i != count) fail('Unexpected early installation response.');
        return true;
      }
      if (e.$1 == 0 && e.$2 == seq) return false;
    }
  }

  for (int i = 1; i <= count; i++) {
    final part = Uint8List.sublistView(
      blob,
      (i - 1) * step,
      (i * step).clamp(0, blob.length),
    );
    final seq = await s.send([2, 1, ...le(count, 2), ...le(i, 2), ...part]);
    if (i % 4 == 0 || i == count) {
      if (await wait(seq, i).timeout(const Duration(seconds: 30))) return;
      report('Sending ${p.name}', i / count * .99);
    }
  }
  report('Waiting for installation confirmation…', .99);
  await wait(null, count).timeout(const Duration(seconds: 35));
}

Future<Inventory> operate(
  Transport link,
  Bytes key,
  Package? package,
  Report report, {
  Removal? removal,
}) async {
  final s = Session(link);
  try {
    report('Starting V2 session…', null);
    await s.start(key, onSessionReady: () => report('Authenticating…', null));
    if (removal != null) {
      if (package != null) fail('Choose one operation at a time.');
      return await removeItem(s, removal, report);
    }
    if (package != null) {
      report('Reading storage…', null);
      final (used, total) = await storage(s);
      if (package.raw.length > total - used) fail('Insufficient free space.');
      await transfer(s, package, report);
    }
    report('Reading installed packages…', null);
    final result = await readInventory(s);
    if (package != null && !result.contains(package)) {
      fail(
        'The band confirmed the transfer but the package was not listed. Check the band.',
      );
    }
    return result;
  } finally {
    await link.close();
  }
}
