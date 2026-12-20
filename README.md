# Band Link

See how a new watch face looks on your wrist before you install it. Band Link previews files, checks free space and sends watch faces and Quick Apps to your band over Bluetooth.

**Early access · Xiaomi Smart Band 11 only**

The standard model is the only band we've tested in person. If you're using a Huawei band or another Xiaomi model, keep your current pairing. Support for those bands is planned.

[Connect your band](client/README.md#try-it) · [Build the app](client/README.md#develop) · [Get help](https://github.com/dienp/band-link/issues)

![Band Link previewing Neon Saigon with sample storage data](client/watch-preview.png)

## What’s working?

- **Windows** — We connected a real band, read its apps and storage, installed a Quick App and switched to a new watch face. Transfers used the installer code directly. The full install screen still needs a hardware test.
- **iPhone** — An earlier build connected with a manually entered key. The current build needs another device test.
- **Mac** — The [test app](https://github.com/dienp/band-link/actions/workflows/band-link-macos.yml) built and started on an Apple silicon Mac. We haven't tested a band connection or run it on Intel.
- **Android** — We built a test APK. Pairing and transfers still need a device test.

Removing apps and faces has only been tested in simulation. [See the test details](client/README.md#platform-coverage).

## First time here?

Choose **Find my band** if you're already paired, or **Set up a new band** for a guided walkthrough. Band Link speaks **English** and **Tiếng Việt**. Tap the globe to switch languages.

Independent community project. Unaffiliated with Xiaomi or Huawei. [MIT license](LICENSE)
