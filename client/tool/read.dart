import 'dart:io';
import 'dart:isolate';

import 'package:band_link/wire.dart';
import 'package:band_link/installer.dart';
import 'package:band_link/windows_spp.dart';

Future<void> main(List<String> args) async {
  final paired = windowsPaired();
  if (args.isEmpty) {
    for (final e in paired.entries) {
      stdout.writeln('${e.key}   ${e.value}');
    }
    return;
  }
  final id = args.single;
  if (!paired.containsKey(id)) fail('Select a paired device.');
  final tty = stdin.hasTerminal;
  if (tty) {
    stdout.write('AuthKey (hidden) ');
    stdin.echoMode = false;
  }
  late final Bytes key;
  try {
    key = parseKey(stdin.readLineSync() ?? '');
  } finally {
    if (tty) {
      stdin.echoMode = true;
      stdout.writeln();
    }
  }
  try {
    final result = await Isolate.run(
      () => operate(WindowsSpp(id), key, null, (m, _) => stdout.writeln(m)),
    );
    stdout.writeln(
      'Free bytes ${result.free}, Quick Apps ${result.apps.length}, faces ${result.faces.length}',
    );
    for (final app in result.apps) {
      stdout.writeln('${app.name} • code ${app.version}');
    }
    for (final face in result.faces.where((f) => f.current)) {
      stdout.writeln('Active face ${face.name}');
    }
  } finally {
    key.fillRange(0, key.length, 0);
  }
}
