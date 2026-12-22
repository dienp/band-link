# Notes for AI coding agents

Band Link installs Quick Apps and watch faces on a fitness band over Bluetooth. The Flutter app in `client/` is the product. The Python code in `tools/` is the original Windows installer and the Bluetooth probes. Only the standard Xiaomi Smart Band 11 is supported today.

## Ground rules

- Never send a Xiaomi AuthKey, account token or package to a band of another brand. Keys are per device. A wrong guess can leave a user's band in a bad state.
- Don't call something verified unless it ran on real hardware. Say "built", "simulated" or "tested on a band", and keep the platform table in `client/README.md` accurate.
- Every new user-facing string needs a Vietnamese entry in the `vietnamese` map in `client/lib/language.dart`. `context.tr()` falls back to English silently, so a missing translation won't fail any test.
- Keep secrets out of logs, error text, test fixtures and command arguments. `tool/read.dart` reads the key from standard input for this reason.

## Build and test

From `client/`:

```sh
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
sh tool/build_macos.sh      # Mac release build, signature and entitlement checks
```

From the repository root, for the Python tools:

```sh
uv sync --locked
uv run python -m unittest discover -s tools -v
```

The Flutter version is pinned in `client/README.md`. Local Mac builds are signed ad hoc. `client/apple/AuthKeyStore.swift` falls back to the login keychain on macOS, because the data protection keychain refuses unsigned apps.

## Adding support for a new band

This section covers a band that isn't supported yet, such as another Xiaomi model or a Huawei band. Work in the order below. Each phase depends on evidence from the one before it, so don't skip ahead to installing packages.

### 1. Confirm you can test on the device

Ask the owner which exact model and regional variant they have, and whether they can run tests with it. Without a physical band you can prepare code, but you can't enable the model. Leave it disabled in the picker until a person confirms that a read-only check passes.

### 2. Collect read-only evidence

Record what the band reports before writing any code:

- **Bluetooth names.** Collect every name it advertises on each platform (for example `Xiaomi Smart Band 11 AB12`, `Mi Band 11`, `Smart Band 11_ab23`), plus names from close variants it must *not* match, such as Pro, NFC and other generations.
- **Services.** On Windows, `uv run python tools/ble_probe.py` lists candidates. Pass an address to read the model, firmware and battery, and add `--session` to send a session request that stops before authentication. Xiaomi bands in this family use service `FE95` with characteristics `0050` (info), `005E` (receive) and `005F` (write). Note any differences.
- **Classic Bluetooth.** Windows and Android connect over paired SPP (`client/lib/windows_spp.dart`, `client/android/.../MainActivity.kt`). Check whether the new band offers SPP at all.
- **Display.** Record the screen size in pixels and the watch face file layout. Band 11 faces are 212 × 520.

Don't run `--session` authentication, installs or removals at this stage.

### 3. Teach the app to recognize the model

Band 11 is identified by `isBand11()` in `client/lib/bluetooth.dart`. Its call sites in `client/lib/main.dart` filter discovery results, sort the band list and enable the matching rows. Replace the yes/no check with a model lookup, such as an enum or a small `BandModel` record holding its name pattern, brand, screen size and supported features. Don't add a second boolean helper next to the first.

- Write strict patterns. The Band 11 test in `client/test/startup_test.dart` accepts four real names and rejects `Mi Band 110`, `Smart Band 11 Pro`, `Huawei Band 11` and others. Add the same kind of positive and negative cases for the new model.
- The Windows paired-device filter in `client/lib/windows_spp.dart` matches any `smart band` or `mi band` name. Widen it only if the new band's name doesn't fit.
- On Apple platforms, discovery in `bluetooth.dart` and `iphone.dart` also keys on the Xiaomi `FE95` service. A band from another brand will need its own service ID.

### 4. Pick the right protocol path

**Another Xiaomi band.** It may share the V2 session in `client/lib/wire.dart` (`Session`, `sessionGreeting`), the 16-byte AuthKey and the Mi Fitness key sync in `client/lib/xiaomi.dart`. Don't assume this. First run a read-only inventory with a valid key: `readInventory()` in `client/lib/installer.dart` reads apps (service 20), faces (service 4) and storage (`request(2, 62)`). If any reply has a different shape, stop and record it. Don't patch the parser to accept it.

**Another brand, such as Huawei.** Write a new transport that implements `Transport` or `BleSessionTransport` from `wire.dart`, with its own authentication and installer. Hide the Xiaomi-only UI ("Sync with Xiaomi" and the Mi Fitness copy in `main.dart`) for that brand. Store its keys under a separate slot prefix: `bandSlot()` in `client/lib/vault.dart` hashes `Band Link/AuthKey/v1/<id>`, so give the new brand its own namespace and never reuse Xiaomi slots.

### 5. Make package checks model-aware

Package validation is hard-coded for Band 11 today:

- `client/lib/package.dart` accepts Quick Apps (`.rpk`) only when `designWidth` is 212. It accepts watch faces (`.bin`) only when they have magic `0x1234a55a` and a raw 212 × 520 preview of 440,960 bytes.
- `client/lib/preview.dart` decodes that 212 × 520 preview, and `_Casing` paints the Band 11 case.
- `transfer()` in `client/lib/installer.dart` sends compatibility markers (`114514` for apps, `65536` for faces) that were confirmed on Band 11 only.

Pass the model into these checks instead of copying the constants. A package for one model must be rejected for any other. Add fixtures next to the existing one in `client/test/protocol_test.dart`, and keep the Band 11 cases passing unchanged.

### 6. Write operations last

Install and remove only after read-only inventory has worked on the real band. Use a small, known-good package from the model's own ecosystem. Note that removal has only been tested in simulation, even on Band 11. If an install fails, report the band's response code. Don't retry automatically.

### 7. Turn it on and document it

- In `chooseModel()` in `main.dart`, move the model out of the disabled "Other Xiaomi bands" / "Huawei bands" rows. Update the "Only the standard Xiaomi Smart Band 11 works…" text and the default band name in `main.dart`.
- Update **What's working?** in `README.md`, and **Platform coverage** and **Models and plans** in `client/README.md`. List each platform separately as built, simulated or tested on hardware.
- Add Vietnamese for every new string.

### Done means

- `flutter analyze` and `flutter test` pass, with new tests for name matching and package checks.
- Band 11 behaves exactly as before.
- A person has confirmed discovery and a read-only inventory on the real band. Note who and which platform in the PR.
- The model stays disabled in the picker on any platform it hasn't been tested on.
