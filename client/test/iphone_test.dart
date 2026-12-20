import 'dart:async';

import 'package:band_link/iphone.dart';
import 'package:band_link/wire.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final writes = <Bytes>[];
  final calls = <String>[];
  late Completer<Bytes> response;
  int? failure;
  setUp(() {
    response = Completer<Bytes>();
    writes.clear();
    calls.clear();
    failure = null;
    messenger.setMockMethodCallHandler(IPhoneBand.channel, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'open':
          if (failure != null) {
            throw PlatformException(
              code: 'connect',
              message: 'private info',
              details: failure,
            );
          }
          return {'limit': 512, 'probe': 'read', 'ack': false};
        case 'write':
          writes.add(call.arguments as Bytes);
          return null;
        case 'read':
          return response.future;
        case 'status':
          return {'writes': writes.length, 'updates': 0, 'notify': true};
        case 'close':
          if (!response.isCompleted) response.complete(Bytes(0));
          return null;
        default:
          throw StateError(call.method);
      }
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(IPhoneBand.channel, null));
  Future<IPhoneBand> open() => IPhoneBand.open('test', (_, _) {});
  test(
    '512 byte iPhone link uses the BLE window and receives a native reply',
    () async {
      final link = await open();
      response.complete(frame(2, 0, [2]));
      await Session(link).negotiate();
      expect(writes.single, sessionGreeting(blePayload: 512));
      expect(calls.where((c) => c == 'read').length, 1);
      await link.close();
    },
  );
  test(
    'iPhone diagnostics count writes and show native notification state',
    () async {
      final link = await open();
      await link.write(Bytes(1027));
      expect(writes.map((v) => v.length), [512, 512, 3]);
      expect(
        await link.setupSummary(),
        contains('005E on, 3 unconfirmed writes, 0 native replies'),
      );
      await link.close();
    },
  );
  test(
    'iPhone preserves pairing errors, omits raw text and closes failed setup',
    () async {
      failure = 14;
      await expectLater(
        open(),
        throwsA(
          isA<BandError>().having(
            (e) => e.message,
            'error',
            allOf(
              contains('pairing'),
              contains('iOS 14'),
              isNot(contains('private')),
            ),
          ),
        ),
      );
      expect(calls, ['open', 'close']);
    },
  );
}
