# Band Link for desktop and mobile

Band Link is a Flutter companion for managing watch faces, Quick Apps and storage over Bluetooth. The only supported model today is the standard Xiaomi Smart Band 11. The interface is available in English and Vietnamese.

## Platform coverage

These are separate checks. Building the app, running a simulated transfer and connecting to a physical band each tell us something different. Only the standard Xiaomi Smart Band 11 has been tested on hardware.

| Target | Transport | Verification |
| --- | --- | --- |
| Windows x64 | Paired Bluetooth Classic SPP through Winsock | Real band. Pairing, Xiaomi sync, automatic connection, inventory and storage verified. See the transfer details below. |
| Android ARM64 | Paired Bluetooth Classic SPP through Kotlin | APK built with a local debug signing key. Device test pending. |
| iOS | universal_ble and Swift Core Bluetooth recovery for FE95 | Authentication verified on 0.3.4 with a current key. Recovery and Keychain persistence need device testing. |
| macOS | Core Bluetooth via universal_ble, Xiaomi FE95 notifications and writes | Universal app built for macOS 12 and later. Started on Apple silicon. Intel runtime, Bluetooth and Keychain remain unverified. |

On Windows the Python installer updated a Quick App. The Dart installer transferred a Quick App and a watch face and verified both in the band's inventory. The full Flutter install dialog still needs a live test. Apple devices use a different Bluetooth path. No Linux build is included in this client.

### Models and plans

- **Xiaomi Smart Band 11, standard** — The only enabled model. The 212 × 520 watch face format and pairing flow are specific to this device.
- **Other Xiaomi models and Huawei bands** — Planned. A Bluetooth name in the picker is only a discovery result. Unsupported devices cannot start Xiaomi sign-in from the picker. Band Link has no Huawei account integration, pairing protocol or installer.

Before enabling another model, verify discovery, consent, pairing and read-only inventory with a real device. Validate its package format and installation separately. Never send a Xiaomi key or package to a different brand.

## Try it

Band Link follows the device language for English or Vietnamese and defaults to English for other languages. The globe menu lets you choose **English** or **Tiếng Việt** at any time outside a busy operation. Shared preferences hold the language and, on iPhone and Mac, the last verified Bluetooth identifier for a remembered band. Keys stay in secure storage.

On Windows, run `band_link.exe` beside its DLLs and data folder. The Android ARM64 APK is for local testing.

**Already paired?** Open Band Link and allow Bluetooth access if asked. With one recognized Smart Band 11 and its saved key, Band Link checks the band and opens **My band** automatically. If you see a choice, select your band. Without a saved key, continue with **Sync with Xiaomi** or manual setup. If the check fails, wake your band and tap **Check band**. You can choose another device with **Change band**.

Windows checks Bluetooth Classic pairings. Android checks bonded devices that support Classic. iPhone and Mac can reconnect to the last verified band using its Core Bluetooth identifier and Keychain entry. Without that identifier they check currently connected Xiaomi devices. After an upgrade, you may need to use **Find my band** and check it once. On phones, returning from the background refreshes a verified saved band on the home screen. The app leaves file reviews, dialogs and explicit disconnections alone.

Each check opens its own Bluetooth session and releases it when the operation ends. An interrupted read can try one fresh connection. A failed key verification, install or removal never triggers an automatic repeat. Opening the app never signs in to Xiaomi or changes pairing.

1. **For a new pairing**, choose **Set up a new band → Xiaomi Smart Band 11**. Open **Settings → System → Connect to a new phone** on the band itself. Leave the pairing screen open. Stop if asked to erase the band or unbind Mi Fitness.
   - **Windows** — Select **Open Bluetooth settings → Add device → Bluetooth** and choose your Smart Band 11.
   - **Android** — Select **Open Bluetooth settings → Pair new device** and choose the band. Allow Nearby devices when asked.
   - **iPhone and Mac** — Turn on Bluetooth and choose **Find my band** in Band Link. Allow Bluetooth access.
   - Confirm the pairing request on the band if prompted. On Windows and Android, return to Band Link. If the screen hasn’t advanced, choose **Find my band**. If the band is missing, check that it is still waiting for pairing and try the Bluetooth step again.
2. Select the matching band. Choose **Sync with Xiaomi** for first-time setup or **Check band** for a saved band. To use your own key, open **More setup options** or **Advanced** (the sliders icon) and enter the 32 hexadecimal characters under **Manual setup**.
3. Tap **See what’s installed** to browse watch faces and Quick Apps. Tap an item for details. Each operation closes its connection. Use **Refresh** to read the band again. **Help** offers connection tips.
4. After a successful check, you can preview files locally. Choose **Watch face** for a .bin file or **Quick App** for an .rpk file up to 32 MiB. Open only trusted files. **Review file** shows the embedded preview or app icon in place of the sample clock. RPKs need a watch manifest, app.js and META-INF/CERT. Inspection checks ZIP integrity but does not verify the publisher. BINs require a numeric ID and a raw 212 × 520 BGRA preview.
5. Check the target and open **File details** to see the ID and version. Confirm the installation only when ready. A matching ID may be replaced. Installing a face can change the active display. Keep the app open throughout. After an installation result, the client reloads inventory. If a result is missing, check the band before retrying. A successful byte transfer alone never reports an install.

Windows also supports **Advanced → Build project**. It runs trusted scripts after confirmation. Install Node.js and npm for Vela projects with package.json, or uv for Python 3.12 face projects with build.py and optional requirements.txt. The builder expects new output in dist. Mobile and Mac builds accept prebuilt files.

If verification or inventory fails, Band Link keeps installation, project builds and removal unavailable. The globe, connection help and setup recovery remain available. The [test suite](test/) covers these cases.

## Manage storage

1. Choose **Check band** or **Refresh**, then **See what’s installed**. The header shrinks as you scroll. Tap its title to return to the top. Wide screens also show the remaining space in the compact header.
2. Select a Quick App or watch face. **Remove from band** appears only for an identifiable item marked removable by the band. To remove the active face, switch to a different face on the band first and refresh the list.
3. Check the item and destination before confirming **Remove**. App data may be lost. Keep the original file if you want to reinstall it. Band Link has no undo or automatic cleanup.
4. Band Link checks the item again in a fresh authenticated session, sends at most one removal command and reads both lists and storage again. If interrupted, check the band before doing anything else.

The protocol uses Xiaomi’s [third-party app list and fingerprint](https://github.com/AstralSightStudios/AstroBox-NG-Module-Pb/blob/main/protos/xiaomi/wear_thirdparty_app.proto) and [watch face permission and current status](https://github.com/AstralSightStudios/AstroBox-NG-Module-Pb/blob/main/protos/xiaomi/wear_watch_face.proto). The app checks inventory for the [Quick App removal](https://github.com/AstralSightStudios/AstroBox-NG-Module-Core/blob/main/src/device/xiaomi/components/thirdparty_app.rs) and additionally requires a positive [watch face acknowledgement](https://github.com/AstralSightStudios/AstroBox-NG-Module-Core/blob/main/src/device/xiaomi/components/watchface.rs). Removal has been tested with simulated responses only.

## Unpair a band

Open **Advanced → Unpair band**. To also delete the saved key, use **Forget key** first. Unpairing ends the local session once confirmed. Band Link leaves the Mi Fitness binding intact.

- Windows asks for confirmation before calling [BluetoothRemoveDevice](https://learn.microsoft.com/en-us/windows/win32/api/bluetoothapis/nf-bluetoothapis-bluetoothremovedevice) for the selected paired band. Windows can retain a separate Bluetooth LE pairing under a different address. **Advanced → Low Energy pairings** lists paired bands using the bundled band_pairing.dll. Review the exact name and address before confirming a separate removal. Band Link never infers another address from the name.
- Android opens [Bluetooth settings](https://developer.android.com/reference/android/provider/Settings#ACTION_BLUETOOTH_SETTINGS). Choose the band and tap Unpair or Forget.
- Follow the instructions in [iPhone Settings](https://support.apple.com/en-us/105108) or [Mac System Settings](https://support.apple.com/guide/mac-help/connect-a-bluetooth-device-blth1004/mac). Forgetting an accessory can also affect other devices on your Apple Account.

On Android and Apple platforms, return to Band Link after unpairing and choose **I’ve unpaired** to clear the selection. This step relies on your confirmation. To use the band again, pair it as needed and check it. A new pairing may require another Xiaomi sync.

## Sync with Xiaomi

Select the band, tap **Sync with Xiaomi**, choose your Mi Fitness region and continue. Southeast Asia (Vietnam) uses Singapore by default. Open Xiaomi sign-in or scan the private QR code with Xiaomi Account on another device. Approve only a sign-in you started and return to Band Link. The code expires in at most five minutes. Cancel to stop waiting.

Each sync uses one Xiaomi approval and requests the device list from the selected regional Xiaomi Health server. Band Link sends no local AuthKey to Xiaomi and saves no account session. A browser or Xiaomi app may keep its own sign-in. On Windows and Android the app matches the full Bluetooth address. On Apple devices, choose the matching name and address suffix. Wake the band and close other companions before verification.

The band must authenticate and return its inventory before the app uses the new key. A rejected key leaves the current key intact. Replacing a saved key requires confirmation. If no devices appear, check the account and region. If the selected device has no usable key or the band rejects it, keep the working manual key. Re-pairing can change the key.

On Windows 0.4.1, **Xiaomi returned a key** means the account lookup succeeded but Windows could not open the serial connection. Error 10060 is a connection timeout. Bring the band close and wake it, then choose **Retry connection**. If another companion is connected, temporarily release it and retry. Each retry uses the same candidate in memory. Cancel discards it. No package transfer or rejected authentication is retried. After a successful check, you can save the verified key to Credential Manager and use **Check band** for future reads.

This is an experimental integration. [Xiaomi’s published health API](https://dev.mi.com/xiaomihyperos/documentation/detail?pId=2333) does not document AuthKey retrieval. The implementation uses the Xiaomi-hosted approval flow described by [ha_miband](https://github.com/lzghzr/ha_miband/blob/main/custom_components/miband/cloud.py) and regional Xiaomi Health requests as in the [AstroBox account module](https://github.com/AstralSightStudios/AstroBox-NG-Module-Account/blob/main/src/xiaomi.rs). A service change or missing device field can prevent sync. The owner confirmed that Windows retrieved a matching key. Band verification requires a working Bluetooth connection.

## Checking a band on iPhone

Keep iPhone Bluetooth on. Close other companion apps for this test and keep the band paired. Choose the band and use **Check band** before trying an install. Accept a pairing request only if it matches the band. The app shows the [Apple Bluetooth error code](https://developer.apple.com/documentation/corebluetooth/cberror-swift.struct/code) when available.

Band Link subscribes to 005E, waits up to 15 seconds for a read of 0050 when supported, then starts the V2 session on 005F. This follows the [AstroBox setup sequence](https://github.com/AstralSightStudios/AstroBox-NG-Module-Bluetooth/blob/main/src/stdimp.rs#L815-L845). Version 0.3.5 selects the [BLE window and timeout](https://github.com/AstralSightStudios/AstroBox-NG-Module-Core/blob/main/src/device/xiaomi/sar/mod.rs) by write size. With a 512-byte payload it requests a window of 16 frames and waits 15 seconds before one retry if no bytes arrive. A partial frame keeps the same reader and never triggers a second request.

| Message | What to check |
| --- | --- |
| Connecting to band | Wake the band, bring it close and scan again. |
| Connection error 14 | The band lost its side of the Bluetooth pairing. Check whether Mi Fitness can sync with the existing band. If it cannot, review the pairing instructions below. |
| Connection error 15 | Bluetooth encryption timed out. Wake the band and retry before changing any pairing. |
| Finding Xiaomi service FE95 | Confirm that you selected the correct device. |
| Enabling band replies on 005E or writing on 005F | Record the exact error code. These are the receive and transmit channels. |
| No 005E notifications | If Mi Fitness also cannot sync, restart the band and try syncing again. Keep the pairing. After a successful sync, close other companions and retry. Report the 0050 result, write count and native reply count if available. |
| Incomplete 005E reply | The band sent part of a frame. Report the byte count shown. |
| No reply to the authentication challenge | The V2 session started. Check for another active companion. |
| AuthKey mismatch | The band answered the V2 request. Verify the current key for this band privately. If using AstroBox, see [Sync Device](https://abdocs.lladlam.top/en/docs/astrobox/connect) to refresh its device list. Never send a key in a bug report. |

If the pairing is stale, keep the band bound in Mi Fitness. For a band that still appears in Settings → Bluetooth, [forgetting the device](https://support.apple.com/en-us/105108) removes its Bluetooth pairing across devices on the same Apple Account. If you choose to do this, forget only that band, then reconnect the existing device in Mi Fitness and accept the pairing prompt. Once Mi Fitness syncs, close it, scan again in Band Link and use **Check band**. A connection failure occurs before the app verifies your AuthKey.

Version 0.4.0 tries one fresh connection after an interrupted Apple read or silent V2 setup. The iPhone retry uses the Swift connection. A failed key check or installation never starts a second operation. Wake the band if it is asleep. For troubleshooting, share only the step and error code. Keep the AuthKey, device identifiers and Bluetooth data private.

## Remember a band

**Remember this band** is checked by default. After a successful band check and inventory read, Band Link automatically saves the verified key from manual entry or Xiaomi sync. Uncheck the box before connecting for a temporary session. You can still save later under **Advanced**. A different stored key requires confirmation before replacement, even if another window saved it during verification.

Each band has a separate entry identified by a hash of its Bluetooth identifier. Selecting that band again loads its key without putting it into the text field. If secure storage is unavailable, the app keeps the session usable and reports that saving could not be confirmed. It never writes a plaintext fallback.

**Disconnect** clears the current session and retains the saved entry for the next launch. **Forget key** removes that band's entry and clears the current session after confirmation. Bluetooth pairing and other bands stay unchanged.

Windows uses a local generic credential in Credential Manager. Apple builds use a non-synchronizing, device-only Keychain item while unlocked. Android uses a per-band AES key in Android Keystore and saves authenticated ciphertext in the app’s no-backup directory. Saving is local to the device and OS user. The [Windows smoke test](tool/check_credentials.dart) checks a temporary randomly named entry and deletes it on completion. Run `dart run tool/check_credentials.dart` on Windows.

On iPhone, selecting a band immediately checks Keychain. A missing entry leaves the input blank. If a read fails, unlock and tap **Retry storage**. For −34018 check the [signed app's Keychain entitlements](https://developer.apple.com/forums/thread/114456). Keep a consistent signing identity across sideloads. You can continue with a temporary key when storage is unavailable.

## Develop

Use Flutter 3.50.3 with Dart 3.14.3 and the relevant toolchain reported by `flutter doctor -v`. No environment variables, private keys, companion servers or other workspace builds are required. Dart implements V2 framing, mutual authentication, encryption and transfer. The app uses Pointy Castle, crypto, archive, ffi, file_selector, material_ui, universal_ble, shared_preferences and url_launcher. Flutter’s localization delegates handle English and Vietnamese controls. Dependencies are locked in pubspec.lock.

```sh
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter run -d windows
flutter build windows --release
flutter build apk --release --target-platform android-arm64
```

Windows requires Visual Studio C++ desktop tools and plugin link support. Use Android Studio with JDK 21 and the Android SDK to build the APK. Release mode uses debug signing for local testing. Replace the signing configuration before public distribution.

For Apple platforms, see [Build for macOS](#build-for-macos). To build both Apple targets, install the iOS platform in Xcode and run `sh tool/build_apple.sh`. For iPhone testing open ios/Runner.xcworkspace, select a team and use an available bundle ID. See Flutter’s [iOS setup](https://docs.flutter.dev/platform-integration/ios/setup).

On Windows, `dart run tool/read.dart` lists paired addresses. Supply a paired address as its only argument to run the read-only test. The key prompt reads from standard input. Never pass the AuthKey as a command argument.

## Build for macOS

The [first successful public Mac run](https://github.com/dienp/band-link/actions/runs/50596569336) built version 0.6.3 (14) from [9e369ef](https://github.com/dienp/band-link/commit/9e369ef5974de75ecc74259ab1ef8e222436b1b2). It passed analysis and 73 offline tests, skipping seven Windows or Android checks. The app stayed open for eight seconds on the hosted Mac. The test did not interact with the interface or a band.

Signed-in GitHub users can download test artifacts from [recent Mac runs](https://github.com/dienp/band-link/actions/workflows/band-link-macos.yml) for seven days after each successful build. Extract the downloaded artifact and the enclosed ZIP to get the app. These builds are locally signed and have no Apple notarization. macOS may prevent them from opening.

Use a Mac with [Flutter and Xcode](https://docs.flutter.dev/platform-integration/macos/setup), Python 3 and the macOS SDK. You can build the Mac app independently of iOS. From the client directory, run

```sh
sh tool/build_macos.sh
```

This runs analysis and offline tests, builds the release app and checks the signature, Bluetooth permission prompt and sandbox entitlements. The script packages `Band Link.app` as `build/Band-Link-macOS.zip` and prints its SHA-256 checksum. The default local signature is for testing. Public distribution outside the Mac App Store requires a separate Developer ID signing and notarization process.

On a Mac, open the app and grant Bluetooth access. Verify discovery and an inventory read with a nearby band, then quit and relaunch to check saved access. If Keychain storage fails, use a temporary session and keep the error code private until you can redact identifying information. Check a trusted file preview before trying a transfer.

The [xcross Flutter builder](https://github.com/arxdeus/xcross) targets iOS devices and the iOS simulator. Its iOS `.app` cannot serve as the macOS desktop build.

## Windows cross-build for iPhone

This project uses its own AppDelegate to register Apple Keychain and Core Bluetooth support. When using [xcross](https://github.com/arxdeus/xcross) in an environment authorized for the [Apple SDK](https://www.apple.com/legal/sla/docs/xcode.pdf), choose the project runner explicitly. This build uses Flutter 3.50.3, xcross 2.3.1, Swift 6.4.4, LLVM 23.1.7 and the Darwin Swift SDK prepared from Xcode 27.3. Keep SDKs, Apple credentials and signing materials outside the workspace.

After Flutter dependency resolution, run from this directory in PowerShell.

```powershell
xcross flutter doctor
$env:XCROSS_RUNNER = 'project'
xcross flutter build --release --no-pub --ipa
```

Check the Flutter project and iOS toolchain sections of the diagnostics. The unsigned build writes `build/xcross-ios/band_link.ipa` and does not need Apple sign-in, a connected phone or a Podfile. Signing and provisioning are separate steps before on-device testing. Verify Bluetooth access, file selection and Keychain persistence on a real iPhone before using the installer.

The tests cover protocol compatibility with the Python reference, file integrity, simulated app and face transfers, rejection and timeout handling, responsive layouts and confirmation cancellation. They use the workspace examples if built and synthetic packages otherwise.

## Windows Python tools

The original Windows desktop installer and Bluetooth diagnostics live in [tools](../tools/). They require Python 3.12 and uv. Run from the repository root, one level above this client directory.

```sh
uv sync --locked
uv run python -m unittest discover -s tools -v
uv run python tools/desktop.py
```

The Python installer uses a session-only key. The Flutter app supports OS secure storage. Both test suites can run without a physical band or account.

## Feedback and credits

This repository is a one-way source mirror. [Report an issue](https://github.com/dienp/band-link/issues) with your platform, app version, the step that failed and a redacted error message. Keep keys, account details, Bluetooth addresses, login links and raw Bluetooth captures private. Suggestions can be applied upstream.

Interoperability references include [AstroBox](https://github.com/AstralSightStudios/AstroBox-NG-Module-Core), [minstall](https://github.com/HyperionD/minstall) and [ha_miband](https://github.com/lzghzr/ha_miband). Band Link uses the [MIT License](../LICENSE). Third-party dependencies retain their own licenses.
