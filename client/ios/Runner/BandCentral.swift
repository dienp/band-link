import CoreBluetooth
import Flutter

// One owner per Check band operation. All callbacks run on the main queue.
// Discovery in Flutter supplies the peripheral ID. The channel carries no
// credentials, only the shared protocol's frames and bounded status metadata.
final class BandCentral: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
  private static let service = CBUUID(string: "FE95")
  private static let input = CBUUID(string: "005E")
  private static let output = CBUUID(string: "005F")
  private static let info = CBUUID(string: "0050")

  static func register(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "dev.labs.band_link/fe95", binaryMessenger: messenger)
    var active: BandCentral?
    channel.setMethodCallHandler { call, reply in
      if call.method == "close" {
        active?.stop("closed")
        active = nil
        reply(nil)
        return
      }
      if call.method == "open" {
        guard let id = call.arguments as? String, let uuid = UUID(uuidString: id) else {
          reply(FlutterError(code: "identifier", message: nil, details: nil))
          return
        }
        active?.stop("replaced")
        let link = BandCentral()
        active = link
        link.identifier = uuid
        link.openReply = reply
        link.manager = CBCentralManager(delegate: link, queue: .main)
        return
      }
      guard let link = active, link.ready else {
        reply(active?.failure ?? FlutterError(code: "disconnected", message: nil, details: nil))
        return
      }
      switch call.method {
      case "read":
        if !link.inbox.isEmpty {
          reply(FlutterStandardTypedData(bytes: link.inbox.removeFirst()))
        } else if link.reader == nil {
          link.reader = reply
        } else {
          reply(FlutterError(code: "duplicateRead", message: nil, details: nil))
        }
      case "write":
        guard let value = call.arguments as? FlutterStandardTypedData,
              link.writer == nil, value.data.count <= link.limit else {
          reply(FlutterError(code: "invalidWrite", message: nil, details: nil))
          return
        }
        link.writer = reply
        link.pending = value.data
        link.flush()
      case "status":
        reply(["notify": link.rx?.isNotifying == true, "writes": link.writes, "updates": link.updates])
      default: reply(FlutterMethodNotImplemented)
      }
    }
  }

  private var manager: CBCentralManager?
  private var identifier: UUID?
  private var band: CBPeripheral?
  private var rx: CBCharacteristic?
  private var tx: CBCharacteristic?
  private var openReply: FlutterResult?
  private var reader: FlutterResult?
  private var writer: FlutterResult?
  private var pending: Data?
  private var inbox = [Data]()
  private var failure: FlutterError?
  private var ready = false
  private var limit = 20
  private var writes = 0
  private var updates = 0
  private var mode = CBCharacteristicWriteType.withoutResponse

  private func stop(_ step: String, _ error: Error? = nil) {
    guard failure == nil else { return }
    let failure = FlutterError(code: step, message: nil, details: (error as NSError?)?.code)
    self.failure = failure
    ready = false
    manager?.delegate = nil
    if let band = band {
      band.delegate = nil
      if band.state == .connected, let rx = rx, rx.isNotifying {
        band.setNotifyValue(false, for: rx)
      }
      manager?.cancelPeripheralConnection(band)
    }
    let callbacks = [openReply, reader, writer]
    openReply = nil
    reader = nil
    writer = nil
    pending = nil
    inbox.removeAll()
    callbacks.forEach { $0?(failure) }
  }

  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    if central.state == .unknown || central.state == .resetting { return }
    guard central.state == .poweredOn else {
      return stop(central.state == .unauthorized ? "unauthorized" : "bluetoothOff")
    }
    guard let id = identifier, band == nil else { return }
    let existing = central.retrieveConnectedPeripherals(withServices: [Self.service])
      .first { $0.identifier == id }
    guard let target = existing ?? central.retrievePeripherals(withIdentifiers: [id]).first else {
      return stop("identifier")
    }
    band = target
    target.delegate = self
    central.connect(target)
  }

  func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
    peripheral.discoverServices([Self.service])
  }

  func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
    stop("connect", error)
  }

  func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
    stop("disconnected", error)
  }

  func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
    guard error == nil, let service = p.services?.first(where: { $0.uuid == Self.service }) else {
      return stop("FE95", error)
    }
    p.discoverCharacteristics([Self.input, Self.output, Self.info], for: service)
  }

  func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
    guard error == nil, let chars = service.characteristics,
          let input = chars.first(where: { $0.uuid == Self.input }),
          let output = chars.first(where: { $0.uuid == Self.output }) else {
      return stop("channels", error)
    }
    guard input.properties.contains(.notify) || input.properties.contains(.indicate) else {
      return stop("notify")
    }
    if !output.properties.contains(.writeWithoutResponse) {
      guard output.properties.contains(.write) else { return stop("write") }
      mode = .withResponse
    }
    rx = input
    tx = output
    p.setNotifyValue(true, for: input)
  }

  func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
    guard c === rx else { return }
    guard error == nil, c.isNotifying else { return stop("notify", error) }
    guard openReply != nil else { return }
    if let info = c.service?.characteristics?.first(where: { $0.uuid == Self.info && $0.properties.contains(.read) }) {
      p.readValue(for: info)
      DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
        self?.opened("timeout")
      }
    } else {
      opened("unavailable")
    }
  }

  private func opened(_ probe: String) {
    guard let reply = openReply, let band = band, failure == nil else { return }
    guard rx?.isNotifying == true else { return stop("notify") }
    limit = min(512, max(20, band.maximumWriteValueLength(for: mode)))
    ready = true
    openReply = nil
    reply(["limit": limit, "probe": probe, "ack": mode == .withResponse])
  }

  func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
    if c.uuid == Self.info {
      opened(error == nil ? "read" : "unavailable")
      return
    }
    guard c.uuid == Self.input else { return }
    updates += 1
    guard error == nil, let data = c.value, !data.isEmpty else { return stop("receive", error) }
    if let reply = reader {
      reader = nil
      reply(FlutterStandardTypedData(bytes: data))
    } else if inbox.count < 512 {
      inbox.append(data)
    } else {
      stop("overflow")
    }
  }

  private func flush() {
    guard let data = pending, let p = band, let tx = tx else { return }
    if mode == .withoutResponse && !p.canSendWriteWithoutResponse { return }
    pending = nil
    writes += 1
    p.writeValue(data, for: tx, type: mode)
    if mode == .withoutResponse { wrote() }
  }

  func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) { flush() }

  func peripheral(_ peripheral: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
    guard c === tx else { return }
    if let error = error { return stop("write", error) }
    wrote()
  }

  private func wrote() {
    let reply = writer
    writer = nil
    reply?(nil)
  }
}
