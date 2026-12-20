import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:band_link/windows_credentials.dart';

void main() {
  if (!Platform.isWindows) throw UnsupportedError('Windows only');
  final rng = Random.secure();
  final slot = 'test-${rng.nextInt(1 << 32)}-${rng.nextInt(1 << 32)}';
  final value = Uint8List.fromList(List.generate(16, (_) => rng.nextInt(256)));
  if (windowsCredential('read', slot) != null) {
    throw StateError('Test slot occupied');
  }
  try {
    windowsCredential('write', slot, value);
    final read = windowsCredential('read', slot);
    if (read == null ||
        read.length != 16 ||
        !List.generate(16, (i) => value[i] == read[i]).every((v) => v)) {
      throw StateError('Round trip failed');
    }
    if (windowsCredential('read', '$slot-other') != null) {
      throw StateError('Slot collision');
    }
  } finally {
    windowsCredential('delete', slot);
  }
  if (windowsCredential('read', slot) != null) {
    throw StateError('Deletion failed');
  }
  stdout.writeln(
    'Credential Manager round trip, isolation and cleanup passed.',
  );
}
