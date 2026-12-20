import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

// CREDENTIALW from wincred.h. The FILETIME member is two aligned DWORDs.
final class _Credential extends Struct {
  @Uint32()
  external int flags;
  @Uint32()
  external int type;
  external Pointer<Utf16> target;
  external Pointer<Utf16> comment;
  @Uint32()
  external int lastWrittenLow;
  @Uint32()
  external int lastWrittenHigh;
  @Uint32()
  external int length;
  external Pointer<Uint8> blob;
  @Uint32()
  external int persist;
  @Uint32()
  external int attributeCount;
  external Pointer<Void> attributes;
  external Pointer<Utf16> targetAlias;
  external Pointer<Utf16> username;
}

final _api = DynamicLibrary.open('advapi32.dll');
final _read = _api
    .lookupFunction<
      Int32 Function(
        Pointer<Utf16>,
        Uint32,
        Uint32,
        Pointer<Pointer<_Credential>>,
      ),
      int Function(Pointer<Utf16>, int, int, Pointer<Pointer<_Credential>>)
    >('CredReadW');
final _write = _api
    .lookupFunction<
      Int32 Function(Pointer<_Credential>, Uint32),
      int Function(Pointer<_Credential>, int)
    >('CredWriteW');
final _delete = _api
    .lookupFunction<
      Int32 Function(Pointer<Utf16>, Uint32, Uint32),
      int Function(Pointer<Utf16>, int, int)
    >('CredDeleteW');
final _free = _api
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
      'CredFree',
    );
final _error = DynamicLibrary.open('kernel32.dll')
    .lookupFunction<Uint32 Function(), int Function()>('GetLastError');

const _generic = 1, _localMachine = 2, _notFound = 1168;
const _failure = 'Credential Manager is unavailable.';

Uint8List? windowsCredential(String operation, String slot, [Uint8List? data]) {
  // Resolve the last-error function before entering the Windows API.
  final lastError = _error;
  return using((arena) {
    final name = 'Band Link/$slot'.toNativeUtf16(allocator: arena);
    if (operation == 'delete') {
      if (_delete(name, _generic, 0) == 0 && lastError() != _notFound) {
        throw StateError(_failure);
      }
      return null;
    }
    if (operation == 'write') {
      if (data == null || data.length != 16) {
        throw StateError('Invalid key size.');
      }
      final c = arena<_Credential>();
      final buffer = arena<Uint8>(16);
      buffer.asTypedList(16).setAll(0, data);
      c.ref
        ..target = name
        ..type = _generic
        ..length = 16
        ..blob = buffer
        ..persist = _localMachine
        ..username = 'Band Link'.toNativeUtf16(allocator: arena);
      try {
        if (_write(c, 0) == 0) throw StateError(_failure);
      } finally {
        buffer.asTypedList(16).fillRange(0, 16, 0);
      }
      return null;
    }
    if (operation != 'read') {
      throw UnsupportedError('Unknown credential operation.');
    }
    final output = arena<Pointer<_Credential>>();
    if (_read(name, _generic, 0, output) == 0) {
      if (lastError() == _notFound) return null;
      throw StateError(_failure);
    }
    final c = output.value;
    try {
      if (c.ref.length != 16 || c.ref.blob == nullptr) {
        throw StateError(_failure);
      }
      final buffer = c.ref.blob.asTypedList(16);
      final copy = Uint8List.fromList(buffer);
      buffer.fillRange(0, 16, 0);
      return copy;
    } finally {
      _free(c.cast());
    }
  });
}
