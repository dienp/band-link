<p align="center"><img src="client/assets/icon.png" alt="" width="88"></p>

# Band Link

Manage Quick Apps and watch faces on a **Xiaomi Smart Band 11** over Bluetooth. Check free space, see what's installed and preview local files before sending them to the band. The app speaks English and Vietnamese.

Band Link is an independent project for the standard 212 × 520 model. It is unaffiliated with Xiaomi.

## Get started

This repository contains source code. Build the [Flutter app](client/README.md#develop) with Flutter 3.50.3, Dart 3.14.3 and the toolchain for your platform. To run the offline tests and launch on Windows, use

```sh
cd client
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
flutter run -d windows
```

| Platform | Status |
| --- | --- |
| Windows x64 | Bluetooth Classic. Hardware checks cover pairing, inventory and the underlying Quick App and watch face installer. |
| Android ARM64 | Bluetooth Classic. APK built for testing. Hardware checks pending. |
| iOS | Bluetooth Low Energy. Authentication tested on an earlier version. Requires Apple signing. |
| macOS | Bluetooth Low Energy. Build and hardware checks pending. |

## Connect your band

1. Open Band Link. If the band is already paired, select it or let Band Link check it automatically.
2. For a new pairing, open **Settings → System → Connect to a new phone** on the band and follow [the platform instructions](client/README.md#try-it). Stop if asked to reset or erase your band.
3. Choose **Sync with Xiaomi** and the region used in Mi Fitness, or enter your AuthKey under **Advanced** for offline use. Xiaomi sync is experimental. Keep your key and any login QR code private.
4. After verification, open **My band** to review apps, faces and storage. Only install files you trust. Installing a matching ID can replace a package, and a new watch face may become active.

[Storage management](client/README.md#manage-storage) · [Saved keys](client/README.md#remember-a-band) · [iPhone troubleshooting](client/README.md#checking-a-band-on-iphone)

## Windows Python tools

The original Windows desktop installer and Bluetooth diagnostics live in [tools](tools/). They use Python 3.12 and uv. Run these commands from the repository root.

```sh
uv sync --locked
uv run python -m unittest discover -s tools -v
uv run python tools/desktop.py
```

The Python installer uses a session-only key. The Flutter app supports OS secure storage. Neither test suite requires a real band or an account.

## Reporting issues

This is a one-way source mirror. Please open an issue with your platform, app version, the step that failed and a redacted error message. Keep keys, account details, Bluetooth addresses, login links and raw Bluetooth captures out of reports. Send changes as suggestions in an issue so they can be applied upstream.

## Credits and license

Interoperability references include [AstroBox](https://github.com/AstralSightStudios/AstroBox-NG-Module-Core), [minstall](https://github.com/HyperionD/minstall) and [ha_miband](https://github.com/lzghzr/ha_miband). See the [client guide](client/README.md#sync-with-xiaomi) for details.

Band Link is available under the [MIT License](LICENSE). Third-party dependencies retain their own licenses.
