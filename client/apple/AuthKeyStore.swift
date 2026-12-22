import Foundation
import Security
#if os(macOS)
import FlutterMacOS
#else
import Flutter
#endif

// Private, device-local generic passwords, shared by the two runner sources.
enum AuthKeyStore {
  private static var registeredChannel: FlutterMethodChannel?

  static func register(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "dev.labs.band_link/authkey", binaryMessenger: messenger)
    registeredChannel = channel
    channel.setMethodCallHandler { call, reply in
      guard let args = call.arguments as? [String: Any],
            let slot = args["slot"] as? String, !slot.isEmpty else {
        reply(FlutterError(code: "arguments", message: "Missing band identifier.", details: nil))
        return
      }
      func failure(_ status: OSStatus) -> FlutterError {
        FlutterError(code: "keychain", message: "Keychain operation failed.", details: Int(status))
      }
      var query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "dev.labs.band_link.authkey.v1",
        kSecAttrAccount as String: slot
      ]
      #if os(macOS)
      query[kSecUseDataProtectionKeychain as String] = true
      #endif
      // Ad-hoc local builds have no team ID. The data protection keychain
      // rejects their writes with errSecMissingEntitlement (-34018) and answers
      // their reads and deletes with errSecItemNotFound. On macOS, retry once in
      // the login keychain so locally signed test builds can save keys.
      func perform(_ op: ([String: Any]) -> OSStatus) -> OSStatus {
        let status = op(query)
        #if os(macOS)
        if status == errSecMissingEntitlement || status == errSecItemNotFound {
          var legacy = query
          legacy.removeValue(forKey: kSecUseDataProtectionKeychain as String)
          return op(legacy)
        }
        #endif
        return status
      }
      switch call.method {
      case "read":
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = perform { SecItemCopyMatching($0 as CFDictionary, &item) }
        if status == errSecItemNotFound { reply(nil); return }
        guard status == errSecSuccess, let data = item as? Data, data.count == 16 else {
          reply(failure(status == errSecSuccess ? errSecDecode : status)); return
        }
        reply(FlutterStandardTypedData(bytes: data))
      case "write":
        guard let value = args["value"] as? FlutterStandardTypedData, value.data.count == 16 else {
          reply(failure(errSecParam)); return
        }
        let attributes: [String: Any] = [
          kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
          kSecValueData as String: value.data
        ]
        let status = perform { scoped in
          let added = SecItemAdd(scoped.merging(attributes) { _, new in new } as CFDictionary, nil)
          guard added == errSecDuplicateItem else { return added }
          return SecItemUpdate(scoped as CFDictionary, attributes as CFDictionary)
        }
        reply(status == errSecSuccess ? nil : failure(status))
      case "delete":
        let status = perform { SecItemDelete($0 as CFDictionary) }
        reply(status == errSecSuccess || status == errSecItemNotFound ? nil : failure(status))
      default:
        reply(FlutterMethodNotImplemented)
      }
    }
  }
}
