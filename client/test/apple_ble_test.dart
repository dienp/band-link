import 'dart:async';

import 'package:band_link/bluetooth.dart';
import 'package:band_link/wire.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_ble/universal_ble.dart';

const device = 'cccccccc-0000-4000-8000-aaaaaaaaaaaa';

class FakeApple extends UniversalBlePlatform {
  @override
  Future<List<BleDevice>> getSystemDevices(List<String>? withServices) async {
    expectSync(withServices?.single, startsWith('0000fe95'));
    return [BleDevice(deviceId: device, name: 'Smart Band 11')];
  }

  bool connected = false, failCleanup = false, failNotify = false;
  AvailabilityState state = AvailabilityState.poweredOn;
  List<BleService> services = [
    BleService('FE95', [
      BleCharacteristic('005E', [CharacteristicProperty.notify], []),
      BleCharacteristic('005F', [
        CharacteristicProperty.writeWithoutResponse,
      ], []),
    ]),
  ];
  final writes = <(BleOutputProperty, int)>[];
  final subscriptions = <BleInputProperty>[];
  final sent = <Bytes>[];
  Completer<Bytes>? pairing;
  bool earlyNotification = true;
  int width = 185;
  int? connectionError;

  @override
  Future<Bytes> readValue(
    String id,
    String service,
    String characteristic, {
    Duration? timeout,
  }) async {
    expectSync(characteristic, startsWith('00000050'));
    expectSync(subscriptions, [BleInputProperty.notification]);
    expectSync(sent, isEmpty);
    return pairing!.future;
  }

  void receive(Bytes value) {
    updateCharacteristicValue(
      device.toUpperCase(),
      '005E',
      value,
      null,
      serviceId: 'FE95',
    );
  }

  @override
  Future<AvailabilityState> getBluetoothAvailabilityState() async => state;
  @override
  Future<BleConnectionState> getConnectionState(String id) async => connected
      ? BleConnectionState.connected
      : BleConnectionState.disconnected;
  @override
  Future<void> connect(
    String id, {
    Duration? connectionTimeout,
    bool autoConnect = false,
    ConnectionPlatformConfig? platformConfig,
  }) async {
    if (connectionError != null) {
      updateConnection(
        id,
        false,
        'private device info',
        UniversalBleErrorCode.connectionFailed,
        connectionError,
      );
      return;
    }
    connected = true;
    updateConnection(id.toUpperCase(), true);
  }

  @override
  Future<void> disconnect(String id) async {
    connected = false;
    updateConnection(id, false);
    if (failCleanup) throw StateError('cleanup error');
  }

  @override
  Future<List<BleService>> discoverServices(
    String id,
    bool withDescriptors, {
    DiscoverServicesPlatformConfig? platformConfig,
  }) async => services;
  @override
  Future<int> requestMtu(String id, int expectedMtu) async {
    if (width == 0) throw TimeoutException('MTU unavailable');
    return width;
  }

  @override
  Future<void> setNotifiable(
    String id,
    String service,
    String characteristic,
    BleInputProperty mode,
  ) async {
    subscriptions.add(mode);
    if (mode == BleInputProperty.disabled) return;
    if (failNotify) {
      throw UniversalBleException(
        code: UniversalBleErrorCode.insufficientEncryption,
        message: 'private device info',
      );
    }
    if (earlyNotification) receive(bytes([1, 2]));
  }

  @override
  Future<void> writeValue(
    String id,
    String service,
    String characteristic,
    Bytes value,
    BleOutputProperty mode,
  ) async {
    expectSync(characteristic, startsWith('0000005f'));
    sent.add(bytes(value));
    writes.add((mode, value.length));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeApple radio;
  setUp(() => UniversalBle.setInstance(radio = FakeApple()));
  Future<Transport> open() => openAppleBand(device, (_, _) {});
  Matcher failure(String detail) => throwsA(
    isA<BandError>().having((e) => e.message, 'reason', contains(detail)),
  );

  testWidgets(
    'pairing completes after subscription and before the first V2 write',
    (tester) async {
      radio.earlyNotification = false;
      radio.pairing = Completer<Bytes>();
      radio.services.single.characteristics.add(
        BleCharacteristic('0050', [CharacteristicProperty.read], []),
      );
      final future = open();
      await tester.pump();
      await tester.pump(const Duration(seconds: 8));
      expect(radio.sent, isEmpty);
      expect(radio.subscriptions, [BleInputProperty.notification]);
      radio.pairing!.complete(bytes([7]));
      await tester.pump();
      final link = await future;
      final session = Session(link).negotiate();
      await tester.pump();
      expect(
        radio.sent.single,
        unhex('a5a502001600515b0101030001000002020000fc03020004000402007017'),
      );
      radio.receive(frame(2, 0, [2]));
      await tester.pump();
      await session;
      await link.close();
    },
  );

  testWidgets(
    'silent BLE setup retries the greeting once and receives a late reply',
    (tester) async {
      radio.earlyNotification = false;
      radio.width = 515;
      radio.services.single.characteristics.last.properties.add(
        CharacteristicProperty.write,
      );
      final link = await open();
      final connection = Session(link);
      final session = connection.negotiate();
      await tester.pump();
      await tester.pump(const Duration(seconds: 14));
      expect(radio.sent.single, sessionGreeting(blePayload: 512));
      await tester.pump(const Duration(seconds: 1));
      expect(radio.writes, [
        (BleOutputProperty.withoutResponse, 30),
        (BleOutputProperty.withResponse, 30),
      ]);
      expect(radio.sent.last, radio.sent.first);
      radio.receive(frame(2, 0, [2]));
      await tester.pump();
      await session;
      // Both greeting attempts can be answered during the initial challenge.
      final event = connection.event(auth: true);
      radio.receive(frame(2, 0, [2]));
      radio.receive(frame(1, 7, []));
      await tester.pump();
      expect((await event).$2, 7);
      final unexpected = expectLater(
        connection.event(auth: true),
        throwsA(isA<BandInterrupted>()),
      );
      radio.receive(frame(2, 0, [2]));
      await tester.pump();
      await unexpected;
      await link.close();
    },
  );

  test(
    'BLE greetings match independent CRC fixtures at every payload tier',
    () {
      expect(
        sessionGreeting(),
        unhex('a5a5020016001d4d0101030001000002020000fc03020020000402001027'),
      );
      for (final (size, hex) in [
        (182, 'a5a502001600515b0101030001000002020000fc03020004000402007017'),
        (244, 'a5a502001600a74c0101030001000002020000fc03020008000402002823'),
        (400, 'a5a50200160074890101030001000002020000fc0302000c00040200e02e'),
        (512, 'a5a5020016008b470101030001000002020000fc0302001000040200983a'),
      ]) {
        expect(sessionGreeting(blePayload: size), unhex(hex));
      }
    },
  );

  for (final partial in [false, true]) {
    testWidgets(
      'V2 timeout distinguishes partial=$partial and never sends authentication',
      (tester) async {
        radio.earlyNotification = false;
        final link = await open();
        final checked = expectLater(
          Session(link).start(Bytes(16)),
          failure(partial ? 'Incomplete 005E reply' : 'No 005E notifications'),
        );
        await tester.pump();
        if (partial) radio.receive(bytes([165, 165, 2]));
        await tester.pump();
        await tester.pump(const Duration(seconds: 6));
        await tester.pump(const Duration(seconds: 10));
        await checked;
        expect(radio.sent.length, partial ? 1 : 2);
        expect(radio.sent.every((data) => data[2] == 2), isTrue);
        await link.close();
      },
    );
  }

  test('FE95 with only 005E and 005F preserves early notifications and releases the link', () async {
    final link = await open();
    expect(await link.read().timeout(const Duration(seconds: 1)), [1, 2]);
    await link.write(Bytes(184));
    expect(radio.writes, [
      (BleOutputProperty.withoutResponse, 182),
      (BleOutputProperty.withoutResponse, 2),
    ]);
    final pending = link.read();
    radio.updateConnection(device, false);
    await expectLater(pending, failure('disconnected'));
    await link.close();
    expect(radio.subscriptions, [
      BleInputProperty.notification,
      BleInputProperty.disabled,
    ]);
  });
  test('indications, acknowledged writes and default MTU are usable', () async {
    radio.width = 0;
    radio.services.single.characteristics[0].properties = [
      CharacteristicProperty.indicate,
    ];
    radio.services.single.characteristics[1].properties = [
      CharacteristicProperty.write,
    ];
    final link = await open();
    await link.write(Bytes(22));
    expect(radio.subscriptions.single, BleInputProperty.indication);
    expect(radio.writes, [
      (BleOutputProperty.withResponse, 20),
      (BleOutputProperty.withResponse, 2),
    ]);
    await link.close();
  });
  test(
    'distinguish Apple pairing loss from encryption and connection timeouts',
    () async {
      for (final entry in {
        14: 'pairing',
        15: 'encryption timed out',
        6: 'connection timed out',
        99: 'could not connect',
      }.entries) {
        radio.connectionError = entry.key;
        await expectLater(
          open(),
          throwsA(
            isA<BandError>().having(
              (e) => e.message,
              'diagnosis',
              allOf(
                contains('CBError ${entry.key}'),
                contains(entry.value),
                isNot(contains('private')),
                isNot(contains(device)),
              ),
            ),
          ),
        );
        expect(radio.subscriptions, isEmpty);
        expect(radio.writes, isEmpty);
      }
    },
  );
  test('failed cleanup cannot hide a missing Xiaomi service', () async {
    radio.services.clear();
    radio.failCleanup = true;
    await expectLater(open(), failure('FE95 is missing'));
    expect(radio.connected, isFalse);
  });
  test(
    'denied notification gives the step and code without raw details',
    () async {
      radio.failNotify = true;
      await expectLater(
        open(),
        throwsA(
          isA<BandError>().having(
            (e) => e.message,
            'diagnosis',
            allOf(
              contains('005E'),
              contains('insufficientEncryption'),
              isNot(contains('private')),
            ),
          ),
        ),
      );
    },
  );
  test(
    'Apple startup queries connected FE95 bands without scanning or writing',
    () async {
      expect(await connectedAppleBands(), {device: 'Smart Band 11'});
      expect(radio.connected, isFalse);
      expect(radio.sent, isEmpty);
      radio.state = AvailabilityState.poweredOff;
      await expectLater(connectedAppleBands(), failure('Turn Bluetooth on'));
    },
  );
  test('permission and powered off are distinct before connection', () async {
    radio.state = AvailabilityState.unauthorized;
    await expectLater(open(), failure('Allow Bluetooth'));
    radio.state = AvailabilityState.poweredOff;
    await expectLater(open(), failure('poweredOff'));
    expect(radio.connected, isFalse);
  });
}
