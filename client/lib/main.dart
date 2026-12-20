import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:shared_preferences/shared_preferences.dart';

import 'language.dart';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import 'bluetooth.dart';
import 'companion.dart';
import 'installer.dart';
import 'package.dart';
import 'preview.dart';
import 'projects.dart';
import 'scrolling.dart';
import 'vault.dart';
import 'windows_spp.dart'
    show WindowsConnectError, windowsLeBands, windowsUnpairLE;
import 'wire.dart';
import 'xiaomi.dart';
import 'xiaomi_dialog.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  String? lang;
  try {
    lang = await SharedPreferencesAsync()
        .getString('language')
        .timeout(const Duration(seconds: 2));
  } catch (_) {}
  runApp(BandLink(initialLanguage: lang));
}

class BandLink extends StatefulWidget {
  final String? initialLanguage;
  final Widget home;
  const BandLink({super.key, this.initialLanguage, this.home = const Home()});
  @override
  State<BandLink> createState() => _BandLinkState();
}

class _BandLinkState extends State<BandLink> {
  late Locale? locale = ['vi', 'en'].contains(widget.initialLanguage)
      ? Locale(widget.initialLanguage!)
      : null;
  Future<void> changeLanguage(String language) async {
    setState(() => locale = Locale(language));
    try {
      await SharedPreferencesAsync().setString('language', language);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Band Link',
    debugShowCheckedModeBanner: false,
    theme: companionTheme(),
    locale: locale,
    supportedLocales: const [Locale('en'), Locale('vi')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: widget.home,
  );
}

Future<Map<String, String>> _leList() => Isolate.run(windowsLeBands);
Future<void> _leUnpair(String id, String name) =>
    Isolate.run(() => windowsUnpairLE(id, name));

class Home extends StatefulWidget {
  final Inventory? initial;
  final Package? package;
  final String? initialDevice;
  final KeyVault vault;
  final Future<Map<String, String>> Function() discoverBands;
  final Future<Map<String, String>> Function() findKnown;
  final AppleBandHistory? appleHistory;
  final XiaomiSync Function() account;
  final Future<Inventory> Function(String, Bytes, Package?, Report) session;
  final Future<Inventory> Function(String, Bytes, Removal, Report) remove;
  final Future<void> Function() openSettings;
  final Future<void> Function(String) unpair;
  final Future<Map<String, String>> Function() leList;
  final Future<void> Function(String, String) leUnpair;
  const Home({
    super.key,
    this.initial,
    this.package,
    this.initialDevice,
    this.vault = const KeyVault(),
    this.discoverBands = discover,
    this.findKnown = knownBands,
    this.appleHistory,
    this.account = XiaomiSync.new,
    this.session = communicate,
    this.remove = removeFromBand,
    this.openSettings = openBluetoothSettings,
    this.unpair = unpairBand,
    this.leList = _leList,
    this.leUnpair = _leUnpair,
  });
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final auth = TextEditingController();
  final scroll = CompanionScrollController();
  final libraryAnchor = GlobalKey();
  late Inventory? inventory = widget.initial;
  late Package? file = widget.package;
  Map<String, String> devices = {};
  late String? device = widget.initialDevice;
  bool openedSettings = false;
  bool pairingGuide = false;
  bool choosingBand = false;
  bool lookupFailed = false;
  late final AppleBandHistory? history =
      widget.appleHistory ??
      (Platform.isIOS || Platform.isMacOS ? const AppleBandHistory() : null);
  late final AppLifecycleListener lifecycle;
  bool backgrounded = false;
  bool get systemPairing => Platform.isWindows || Platform.isAndroid;
  bool get showSettingsFirst =>
      pairingGuide && systemPairing && !openedSettings && !choosingBand;
  bool verifying = false;
  bool busy = false, advanced = false, error = false;
  bool loading = false;
  String diagnostic = '';
  bool remember = true, storageProblem = false, checkingStore = false;
  String storageReason = '';
  Bytes? saved, imported;
  String status = '';
  double? progress;

  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(
      onPause: () => backgrounded = true,
      onResume: resume,
    );
    if (device == null && inventory == null) {
      loadPaired();
    } else if (device != null && inventory == null) {
      restore(device!);
    }
  }

  void resume() {
    final reopened = backgrounded;
    backgrounded = false;
    if (!mounted ||
        locked ||
        advanced ||
        file != null ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (device == null && openedSettings) {
      loadPaired();
    } else if (reopened &&
        inventory != null &&
        saved != null &&
        imported == null) {
      // A real mobile background/foreground transition, not a focus change.
      connect();
    }
  }

  Future<void> updateHistory(String id, {bool remove = false}) async {
    final store = history;
    if (store == null) return;
    try {
      await (remove ? store.forget(id) : store.remember(id)).timeout(
        const Duration(seconds: 2),
      );
    } catch (_) {
      // An unavailable preference must never invalidate a working session.
    }
  }

  Future<void> loadPaired() async {
    if (locked || device != null) return;
    setState(() {
      loading = true;
      choosingBand = false;
      lookupFailed = false;
      error = false;
      status = '';
      diagnostic = '';
    });
    try {
      String? previous;
      try {
        previous = await history?.read().timeout(const Duration(seconds: 2));
      } catch (_) {}
      if (!mounted) return;
      if (previous != null) {
        setState(() => device = previous);
        await restore(previous);
        if (!mounted) return;
        if (saved == null && !storageProblem) {
          await updateHistory(previous, remove: true);
          if (!mounted) return;
          setState(() => device = null);
        }
      }
      if (device == null) {
        final found = await widget.findKnown().timeout(
          const Duration(seconds: 25),
        );
        if (!mounted) return;
        final bands = Map.of(found)..removeWhere((_, name) => !isBand11(name));
        setState(() {
          devices = bands;
          choosingBand = bands.length > 1;
          if (bands.length == 1) device = bands.keys.single;
        });
        if (device != null) await restore(device!);
      }
    } catch (problem) {
      if (mounted) {
        setState(() {
          error = true;
          lookupFailed = true;
          status = problem is BandError
              ? problem.message
              : 'Couldn’t check paired bands. Turn on Bluetooth and try again.';
        });
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
    if (mounted && device != null && saved != null && !error) {
      await connect();
    }
  }

  void clearSession() {
    pairingGuide = false;
    lookupFailed = false;
    choosingBand = false;
    openedSettings = false;
    file = null;
    imported?.fillRange(0, 16, 0);
    imported = null;
    saved?.fillRange(0, 16, 0);
    saved = null;
    remember = true;
    checkingStore = false;
    storageProblem = false;
    status = '';
    diagnostic = '';
    error = false;
    inventory = null;
    auth.clear();
  }

  Future<void> restore(String id) async {
    setState(() => checkingStore = true);
    Bytes? key;
    String failure = '';
    try {
      key = await widget.vault.read(id).timeout(const Duration(seconds: 12));
    } catch (error) {
      failure = storageMessage(error);
    }
    if (!mounted || device != id) {
      key?.fillRange(0, key.length, 0);
      return;
    }
    setState(() {
      checkingStore = false;
      if (key != null &&
          inventory != null &&
          imported == null &&
          auth.text.isNotEmpty) {
        final active = parseKey(auth.text);
        if (!matches(active, key)) {
          imported = active;
        } else {
          active.fillRange(0, active.length, 0);
        }
        auth.clear();
      }
      saved = key;
      storageProblem = failure.isNotEmpty;
      storageReason = failure;
    });
  }

  Future<void> saveVerified(String id, Bytes key) async {
    if (inventory == null || device != id) return;
    Bytes? existing;
    try {
      // Storage may have been locked on selection or updated by another window.
      existing = await widget.vault
          .read(id)
          .timeout(const Duration(seconds: 12));
      if (!mounted || device != id) return;
      if (existing == null || !matches(existing, key)) {
        if (existing != null &&
            !await confirm(
              context.tr('Replace saved AuthKey?'),
              context.tr(
                'The band verified the new key. Replace the previous key in secure storage on this device?',
              ),
              context.tr('Replace'),
            )) {
          if (mounted && device == id) {
            setState(() {
              remember = false;
              status = 'Using the verified key for this session. Saved key unchanged.';
            });
          }
          return;
        }
        if (!mounted || device != id) return;
        await widget.vault.save(id, key);
      }
      await updateHistory(id);
      if (mounted && device == id) {
        setState(() {
          saved?.fillRange(0, 16, 0);
          imported?.fillRange(0, 16, 0);
          imported = null;
          saved = bytes(key);
          auth.clear();
          remember = false;
          storageProblem = false;
          status = 'This device will remember your band.';
        });
      }
    } catch (problem) {
      if (mounted) {
        setState(() {
          storageProblem = true;
          storageReason = storageMessage(problem);
          error = true;
          remember = false;
          status = 'Band verified. Could not confirm saving the key. You can still use this session.';
        });
      }
    } finally {
      existing?.fillRange(0, existing.length, 0);
    }
  }

  Future<void> forget() async {
    final id = device;
    if (id == null ||
        !await confirm(
          context.tr('Forget this AuthKey?'),
          context.vi
              ? 'Xóa khóa của ${devices[id] ?? id} và kết thúc phiên này? Vòng vẫn được ghép đôi.'
              : 'Remove the key for ${devices[id] ?? id} from this device and clear the session? Bluetooth pairing will stay intact.',
          context.tr('Forget'),
        )) {
      return;
    }
    if (!mounted) return;
    await work('Removing saved key…', () async {
      try {
        await widget.vault.forget(id);
        await updateHistory(id, remove: true);
      } catch (_) {
        fail('Could not confirm removal. Unlock secure storage and try again.');
      }
      if (mounted) {
        setState(() {
          clearSession();
          status = 'AuthKey removed from this device.';
        });
      }
    });
  }

  @override
  void dispose() {
    lifecycle.dispose();
    imported?.fillRange(0, 16, 0);
    saved?.fillRange(0, 16, 0);
    auth.dispose();
    scroll.dispose();
    super.dispose();
  }

  void report(String text, double? value) {
    if (mounted) {
      setState(() {
        status = switch (text) {
          'Starting V2 session…' ||
          'Connecting to band and enabling 005E…' ||
          'Finding Xiaomi service FE95…' => 'Connecting to your band…',
          'Authenticating…' => 'Checking your band…',
          'Reading installed packages…' => 'Checking apps and watch faces…',
          _ =>
            text.contains('005') || text.contains('V2')
                ? 'Connecting to your band…'
                : text,
        };
        progress = value;
        error = false;
      });
    }
  }

  Future<void> work(
    String label,
    Future<void> Function() action, {
    bool changingBand = false,
  }) async {
    if (busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      busy = true;
      progress = null;
      status = label;
      diagnostic = '';
      error = false;
    });
    try {
      await action();
    } catch (e) {
      if (!mounted) return;
      final message = switch (e) {
        BandError e => e.message,
        TimeoutException _ =>
          'Timed out. Wake the band and disconnect any other companion.',
        FileSystemException _ => 'Check the file and your access to it.',
        ProcessException _ =>
          'Install npm for Vela builds or uv for Python builds.',
        _ => 'Could not finish. Check Bluetooth access, pairing and the selected file.',
      };
      setState(() {
        error = true;
        final simple = friendlyError(message);
        diagnostic = !context.vi && simple == message ? '' : message;
        status = changingBand
            ? '$simple Check your band before trying again.'
            : simple;
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String friendlyError(String message) {
    if (message == 'Invalid storage reading.') {
      return 'Your band sent an invalid storage reading. Check it again.';
    }
    if (message == 'Missing device response.' ||
        message == 'Missing package ID.') {
      return 'Your band didn’t send a complete list. Check it again.';
    }
    if (message.contains('did not match this AuthKey')) {
      return 'This key didn’t work. Check your Xiaomi account or use another key in Advanced.';
    }
    if (message.contains('10060') ||
        message.contains('V2') ||
        message.contains('005') ||
        message.contains('FE95')) {
      return 'Your band didn’t answer. Wake it, move it closer and try again.';
    }
    if (message.contains('Invalid hexadecimal') ||
        message.contains('32-character')) {
      return 'Check the key. It needs 32 letters or numbers, using only 0–9 and A–F.';
    }
    return message;
  }

  Future<bool> confirm(
    String title,
    String body,
    String action, {
    bool danger = false,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text(title),
          content: SingleChildScrollView(child: Text(body)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(context.tr('Cancel')),
            ),
            FilledButton(
              style: danger
                  ? FilledButton.styleFrom(
                      backgroundColor: const Color(0xffa43526),
                    )
                  : null,
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;
  Future<void> chooseModel() async {
    final start = await showDialog<bool>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(context.tr('Which band do you have?')),
        children: [
          ListTile(
            leading: const Icon(Icons.watch_outlined),
            title: const Text('Xiaomi Smart Band 11'),
            subtitle: Text(context.tr('Standard model only')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.pop(ctx, true),
          ),
          for (final label in ['Other Xiaomi bands', 'Huawei bands'])
            ListTile(
              enabled: false,
              leading: const Icon(Icons.watch_outlined),
              title: Text(context.tr(label)),
              subtitle: Text(context.tr('Not supported yet')),
            ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(context.tr('Cancel')),
            ),
          ),
        ],
      ),
    );
    if (start != true || !mounted) return;
    setState(() {
      pairingGuide = true;
      openedSettings = choosingBand = lookupFailed = error = false;
      status = '';
    });
  }

  Future<void> selectDevice({bool known = false}) async {
    bool selectedKnownBand = false;
    await work(
      Platform.isWindows || Platform.isAndroid
          ? 'Finding paired devices…'
          : 'Scanning for nearby bands…',
      () async {
        var found = known
            ? devices
            : await widget.discoverBands().timeout(const Duration(seconds: 25));
        found = Map.of(found)
          ..removeWhere((_, name) => !name.toLowerCase().contains('band'));
        if (found.isEmpty) {
          if (mounted) {
            setState(() {
              openedSettings = false;
              choosingBand = false;
              lookupFailed = false;
            });
          }
          if (!pairingGuide) {
            fail(
              'No band found. Wake it and try again, or choose Set up a new band.',
            );
          }
          fail(
            Platform.isAndroid || Platform.isWindows
                ? 'No paired band found. Check that the band is waiting for pairing, then add it in Bluetooth settings.'
                : 'No band found. Keep the pairing screen open and allow Bluetooth access for Band Link.',
          );
        }
        if (!mounted) return;
        final choices = [
          ...found.entries.where((e) => isBand11(e.value)),
          ...found.entries.where((e) => !isBand11(e.value)),
        ];
        report('Choose your band', 1);
        final selected = await showDialog<String>(
          context: context,
          builder: (ctx) => SimpleDialog(
            title: Text(context.tr('Choose your band')),
            children: [
              for (final d in choices)
                ListTile(
                  enabled: isBand11(d.value),
                  leading: const Icon(Icons.watch_outlined),
                  title: Text(
                    d.value == d.key ? context.tr('Bluetooth device') : d.value,
                  ),
                  subtitle: Text(
                    !isBand11(d.value)
                        ? context.tr('Not supported yet')
                        : context.vi
                        ? 'Mã kết thúc bằng ${suffix(d.key)}'
                        : 'ID ending in ${suffix(d.key)}',
                  ),
                  onTap: isBand11(d.value)
                      ? () => Navigator.pop(ctx, d.key)
                      : null,
                ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(context.tr('Cancel')),
                ),
              ),
            ],
          ),
        );
        if (selected != null && mounted && isBand11(found[selected] ?? '')) {
          setState(() {
            if (selected != device) {
              clearSession();
            }
            devices = found;
            device = selected;
            advanced = false;
          });
          if (saved == null && auth.text.isEmpty && inventory == null) {
            await restore(selected);
          }
          selectedKnownBand = known && saved != null;
        }
        report('', null);
      },
    );
    if (mounted && selectedKnownBand && !error) await connect();
  }

  Future<void> chooseFile({required bool app}) async {
    if (inventory == null || locked) return;
    await work('Opening package…', () async {
      final pick = await openFile(
        acceptedTypeGroups: Platform.isWindows || Platform.isMacOS
            ? [
                XTypeGroup(
                  label: app
                      ? context.tr('Quick App')
                      : context.tr('Watch face'),
                  extensions: [app ? 'rpk' : 'bin'],
                ),
              ]
            : const [],
      );
      if (pick != null) {
        final p = await loadFile(pick);
        if (p.app != app) {
          fail(app ? 'Choose a .rpk Quick App.' : 'Choose a .bin watch face.');
        }
        if (mounted) {
          setState(() {
            file = p;
            advanced = false;
          });
        }
      }
      report('', null);
    });
  }

  Future<void> buildFolder() async {
    if (locked || inventory == null) return;
    String? folder;
    try {
      folder = await getDirectoryPath();
    } catch (_) {
      if (mounted) {
        setState(() {
          error = true;
          status = 'Couldn’t open the folder picker.';
        });
      }
      return;
    }

    if (folder == null ||
        !mounted ||
        !await confirm(
          context.tr('Build project?'),
          context.vi
              ? 'Chỉ tạo bản cài đặt từ thư mục bạn tin cậy. Các tập lệnh có thể cài thêm thư viện.\n\n$folder'
              : 'This runs scripts and can install dependencies in:\n\n$folder\n\nOnly build trusted projects.',
          context.tr('Build'),
        )) {
      return;
    }
    if (!mounted || inventory == null) return;
    final selectedFolder = folder;
    await work('Building project…', () async {
      final p = await buildProject(selectedFolder);
      if (mounted) {
        setState(() {
          file = p;
          advanced = false;
        });
      }
      report('Build ready for review.', null);
    });
  }

  Bytes sessionKey() {
    final key = imported ?? saved;
    return key == null ? parseKey(auth.text) : bytes(key);
  }

  Future<void> syncXiaomi() async {
    final id = device;
    if (id == null || busy || checkingStore) return;
    final candidate = await showDialog<Bytes>(
      context: context,
      builder: (_) => XiaomiDialog(
        device: id,
        name: devices[id] ?? 'your band',
        create: widget.account,
      ),
    );
    if (candidate == null) return;
    try {
      if (!mounted || device != id) return;
      verifying = true;
      await work('Verifying the Xiaomi key…', () async {
        late final Inventory snapshot;
        while (true) {
          try {
            snapshot = await widget.session(id, candidate, null, report);
            break;
          } on WindowsConnectError catch (e) {
            if (!mounted || device != id) return;
            final retry = await confirm(
              context.tr('Your band didn’t answer'),
              context.vi
                  ? 'Xiaomi đã tìm thấy vòng. Hãy bật sáng màn hình vòng, đưa lại gần và thử kết nối lại. Bạn không cần đăng nhập lại.\n\nMã lỗi ${e.code}'
                  : 'Xiaomi found your band. Wake it and move it closer, then retry without signing in again.\n\n${e.message}',
              context.tr('Retry connection'),
            );
            if (!mounted || device != id) return;
            if (!retry) {
              report(
                'Verification cancelled. Your existing key is unchanged.',
                null,
              );
              return;
            }
            report('Reconnecting to verify the Xiaomi key…', null);
          }
        }
        if (!mounted || device != id) return;
        final same = saved != null && matches(saved!, candidate);
        setState(() {
          imported?.fillRange(0, 16, 0);
          imported = same ? null : bytes(candidate);
          auth.clear();
          inventory = snapshot;
          advanced = false;
          status = same
              ? 'Your saved key is up to date.'
              : 'Band checked for this session only.';
        });
        if (same) {
          await updateHistory(id);
          return;
        }
        if (saved == null && !remember) return;
        await saveVerified(id, candidate);
      });
    } finally {
      verifying = false;
      candidate.fillRange(0, candidate.length, 0);
    }
  }

  Future<void> connect({Package? install}) async {
    final id = device;
    if (id == null) {
      await selectDevice();
      return;
    }
    if (install != null) {
      if (inventory == null) return;
      final warning = inventory!.contains(install)
          ? context.tr('This replaces the version on your band.')
          : context.tr('This adds a new item to your band.');
      if (!await confirm(
        context.vi ? 'Cài ${install.name}?' : 'Install ${install.name}?',
        context.vi
            ? '${install.filename}\nPhiên bản ${install.version} · ${capacity(install.raw.length)}\n\nThiết bị: ${bandName()}\n\n$warning${install.app ? "" : " Mặt đồng hồ đang dùng có thể thay đổi."} Chỉ cài tệp bạn tin cậy.'
            : '${install.filename}\nVersion ${install.version} · ${capacity(install.raw.length)}\n\nTo ${bandName()}\n\n$warning${install.app ? "" : " Your watch face may change."} Only install files you trust.',
        context.tr('Install'),
      )) {
        return;
      }
    }
    if (!mounted) return;
    await work('Connecting…', () async {
      final key = sessionKey();
      setState(() {
        inventory = null;
        file = null;
      });
      try {
        final snapshot = await widget.session(id, key, install, report);
        if (mounted) {
          setState(() {
            inventory = snapshot;
            advanced = false;
            if (install != null) file = null;
            status = install == null ? '' : 'Installed ${install.name}.';
          });
          if (install == null && saved != null && matches(saved!, key)) {
            await updateHistory(id);
          } else if (install == null && remember && saved == null) {
            await saveVerified(id, key);
          }
        }
      } finally {
        key.fillRange(0, key.length, 0);
      }
    }, changingBand: install != null);
  }

  bool get locked => busy || checkingStore || loading;
  bool get hasKey =>
      saved != null ||
      imported != null ||
      (inventory != null && auth.text.isNotEmpty);
  String suffix(String id) => id.length <= 4 ? id : id.substring(id.length - 4);
  String bandName() {
    final id = device;
    if (id == null) return context.tr('Your band');
    final name = devices[id];
    if (name == null || name == id) return context.tr('Your band');
    return name;
  }

  void navigate({bool settings = false, bool clearFile = false}) {
    FocusManager.instance.primaryFocus?.unfocus();
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      advanced = settings;
      if (clearFile) file = null;
      error = false;
      status = '';
      diagnostic = '';
    });
  }

  void back() => navigate(clearFile: !advanced);

  Future<void> requestRemoval(Removal target, String label) async {
    final id = device;
    final snapshot = inventory;
    if (locked ||
        id == null ||
        snapshot == null ||
        target.blockedBy(snapshot) != null) {
      return;
    }
    final warning = target.app
        ? context.tr('Any data saved by this app on your band may be lost.')
        : context.tr(
            'You’ll need the original file or a download to reinstall it.',
          );
    if (!await confirm(
      context.vi ? 'Gỡ $label?' : 'Remove $label?',
      context.vi
          ? 'Gỡ ${target.app ? "ứng dụng" : "mặt đồng hồ"} này khỏi ${bandName()}?\n\n$warning\n\nID  ${target.item.id}'
          : 'Remove this ${target.app ? "Quick App" : "watch face"} from ${bandName()}?\n\n$warning\n\nID  ${target.item.id}',
      context.tr('Remove'),
      danger: true,
    )) {
      return;
    }
    if (!mounted || locked || device != id || inventory != snapshot) return;
    await work('Connecting to your band…', () async {
      final key = sessionKey();
      setState(() {
        inventory = null;
        file = null;
      });
      try {
        final result = await widget.remove(id, key, target, report);
        if (mounted) {
          setState(() {
            inventory = result;
            status = 'Removed $label.';
          });
        }
      } finally {
        key.fillRange(0, key.length, 0);
      }
    }, changingBand: true);
  }

  Future<void> requestUnpair() async {
    final id = device;
    if (locked || id == null) return;
    final windows = Platform.isWindows;
    final android = Platform.isAndroid;
    final instructions = windows
        ? context.vi
              ? 'Hủy ghép đôi ${bandName()} ($id) trên máy tính này? Bạn sẽ cần ghép đôi lại để kết nối.'
              : 'Remove the Bluetooth pairing for ${bandName()} ($id) from this PC? You’ll need to pair again to connect.'
        : android
        ? context.vi
              ? 'Trong phần Bluetooth, nhấn biểu tượng cài đặt cạnh ${bandName()} rồi chọn Hủy ghép đôi hoặc Quên.'
              : 'In Bluetooth settings, tap the gear beside ${bandName()} and choose Unpair or Forget.'
        : Platform.isIOS
        ? context.vi
              ? 'Vào Cài đặt → Bluetooth, nhấn ⓘ cạnh ${bandName()} và chọn Quên thiết bị này. Các thiết bị khác dùng cùng tài khoản Apple cũng có thể quên vòng.'
              : 'In Settings → Bluetooth, tap ⓘ next to ${bandName()} and choose Forget This Device. This can also forget it on other devices using your Apple Account.'
        : context.vi
        ? 'Vào Cài đặt hệ thống → Bluetooth. Nhấn nút thông tin cạnh ${bandName()} rồi chọn Quên thiết bị này.'
        : 'In System Settings → Bluetooth, click the info button next to ${bandName()} and choose Forget This Device.';
    if (!await confirm(
      windows
          ? context.tr('Unpair this band?')
          : context.tr('Unpair in Bluetooth settings'),
      context.vi
          ? '$instructions\n\nBand Link giữ lại khóa. Nếu muốn xóa cả khóa, chọn Xóa khóa trước khi hủy ghép đôi. Thao tác này không đặt lại vòng hay hủy liên kết Mi Fitness.'
          : '$instructions\n\nBand Link keeps your saved key. To delete it too, choose Forget key before unpairing. This won’t reset your band or unbind Mi Fitness.',
      windows
          ? context.tr('Unpair')
          : android
          ? context.tr('Open settings')
          : context.tr('I’ve unpaired'),
      danger: windows,
    )) {
      return;
    }
    if (!mounted || locked || device != id) return;
    await work('Checking Bluetooth pairing…', () async {
      if (windows || android) {
        if (windows) {
          setState(() {
            inventory = null;
            file = null;
          });
        }
        await widget.unpair(id);
      }
      if (!mounted) return;
      if (android) {
        if (!await confirm(
          context.tr('Finished in settings?'),
          context.tr(
            'After unpairing your band in Bluetooth settings, clear this session in Band Link.',
          ),
          context.tr('I’ve unpaired'),
        )) {
          if (mounted) setState(() => status = '');
          return;
        }
        if (!mounted) return;
      }
      await updateHistory(id, remove: true);
      if (!mounted) return;
      setState(() {
        clearSession();
        devices = Map.of(devices)..remove(id);
        device = null;
        advanced = false;
        status = windows
            ? 'Windows removed the main pairing. Check Advanced → Low Energy pairings for a second entry.'
            : 'Band selection cleared.';
      });
    });
  }

  Future<void> checkLe() async {
    await work('Checking Bluetooth pairing…', () async {
      final pairs = Map.of(
        await widget.leList().timeout(const Duration(seconds: 12)),
      )..removeWhere((_, name) => !isBand11(name));
      if (!mounted) return;
      if (pairs.isEmpty) {
        report('No Low Energy band pairings found.', null);
        return;
      }
      report('', 1);
      final picked = await showDialog<MapEntry<String, String>>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text(context.tr('Low Energy pairings')),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                context.tr(
                  'A band can have two Bluetooth addresses. Only remove an entry you recognize.',
                ),
              ),
            ),
            for (final e in pairs.entries)
              ListTile(
                title: Text(e.value),
                subtitle: Text(e.key),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(ctx, e),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(context.tr('Cancel')),
            ),
          ],
        ),
      );
      if (!mounted || picked == null) return;
      final address = picked.key, name = picked.value;
      if (!await confirm(
        context.tr('Unpair Low Energy connection?'),
        '$name ($address)\n\n${context.tr('This removes only this Windows pairing. Your saved key stays on this device.')}',
        context.tr('Unpair'),
        danger: true,
      )) {
        return;
      }
      report('Checking Bluetooth pairing…', null);
      await widget.leUnpair(address, name);
      if (mounted) {
        setState(() {
          clearSession();
          device = null;
          advanced = false;
          status = 'Low Energy pairing removed.';
        });
      }
    });
  }

  Future<void> bluetoothSettings() async {
    await work('Opening Bluetooth settings…', () async {
      await widget.openSettings();
      if (mounted) {
        setState(() {
          openedSettings = true;
          choosingBand = false;
          lookupFailed = false;
        });
      }
      report('', null);
    });
  }

  String get pairingPath =>
      context.tr('Settings → System → Connect to a new phone');

  String get bluetoothInstructions {
    if (Platform.isWindows) {
      return context.tr(
        'Leave the pairing screen open. On this PC, select Add device → Bluetooth, then choose your band.',
      );
    }
    if (Platform.isAndroid) {
      return context.tr(
        'Leave the pairing screen open. In Bluetooth settings on your phone, tap Pair new device and choose your band.',
      );
    }
    return context.tr(
      'Leave the pairing screen open. Turn on Bluetooth, tap Find my band and allow Bluetooth access when asked.',
    );
  }

  int get setupStep => device == null ? 1 : (hasKey || verifying ? 3 : 2);

  Widget setupGuide() {
    final step = setupStep;
    final steps = [
      (
        context.tr(
          choosingBand
              ? 'Choose your band'
              : pairingGuide
              ? 'Pair over Bluetooth'
              : 'Find your band',
        ),
        choosingBand
            ? context.tr('Choose the band you want to use.')
            : !pairingGuide
            ? context.tr(
                'Only the standard Xiaomi Smart Band 11 works with Band Link today. Other Xiaomi models and Huawei bands are planned.',
              )
            : systemPairing
            ? context.tr(
                'Confirm the pairing request on the band if prompted. Then return here and tap Find my band.',
              )
            : context.tr(
                'Select your band in the list and confirm the pairing request if prompted.',
              ),
      ),
      (
        context.tr('Verify your band'),
        context.tr(
          'Choose the region you use in Mi Fitness. Approve the sign-in, then return here. Already have a key? Use Advanced.',
        ),
      ),
      (
        context.tr('Check the connection'),
        context.tr(
          'Wake your band. We’ll check your access and read what’s installed. Nothing will be installed or removed.',
        ),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, entry) in steps.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 15,
                  backgroundColor: i + 1 == step ? forest : mint,
                  child: i + 1 < step
                      ? const Icon(Icons.check, size: 18, color: forest)
                      : Text(
                          '${i + 1}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: i + 1 == step ? Colors.white : forest,
                          ),
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.$1,
                        style: labelStyle.copyWith(
                          color: i + 1 == step ? forest : muted,
                        ),
                      ),
                      if (i + 1 == step) ...[
                        const SizedBox(height: 4),
                        Text(entry.$2, style: bodyStyle),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  void help() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.tr('Connecting your band')),
        scrollable: true,
        content: SizedBox(
          width: 400,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.tr(
                  'Only the standard Xiaomi Smart Band 11 works with Band Link today. Other Xiaomi models and Huawei bands are planned.',
                ),
                style: bodyStyle,
              ),
              space,
              Text(context.tr('New Xiaomi Smart Band 11'), style: labelStyle),
              gap,
              Text(context.tr('On your band, open'), style: bodyStyle),
              Text(pairingPath, style: labelStyle.copyWith(color: forest)),
              gap,
              Text(bluetoothInstructions, style: bodyStyle),
              gap,
              Text(
                context.tr(
                  'Confirm the pairing request if prompted. If you’re already paired, skip these steps and tap Find my band.',
                ),
                style: bodyStyle,
              ),
              space,
              Text(context.tr('Connect your account'), style: labelStyle),
              gap,
              Text(
                context.tr(
                  'Use the same Xiaomi account and region you use in Mi Fitness. Band Link saves the verified key on this device unless you turn off saving. You can also enter a key under Advanced.',
                ),
                style: bodyStyle,
              ),
              space,
              Text(context.tr('If it doesn’t answer'), style: labelStyle),
              gap,
              Text(
                context.tr(
                  'Close other band apps and try again. If needed, restart the band without resetting or unbinding it.',
                ),
                style: bodyStyle,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(context.tr('Done')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final setup = inventory == null;
    final review = !setup && file != null && !advanced;
    scroll.reduceMotion = MediaQuery.disableAnimationsOf(context);
    final nested = review || advanced;
    final w = MediaQuery.sizeOf(context).width;
    final compact = w < 740 || MediaQuery.textScalerOf(context).scale(16) > 21;
    final padding = w < 370
        ? 14.0
        : w < 740
        ? 20.0
        : 40.0;
    final heading = advanced
        ? context.tr('Advanced')
        : review
        ? context.tr('Review file')
        : setup
        ? context.tr('Set up your band')
        : context.tr('My band');
    return PopScope(
      canPop: !busy && !nested,
      onPopInvokedWithResult: (popped, result) {
        if (!popped && !busy && nested) back();
      },
      child: Scaffold(
        backgroundColor: paper,
        body: SafeArea(
          child: Column(
            children: [
              AnimatedBuilder(
                animation: scroll,
                builder: (context, _) {
                  final y = scroll.hasClients ? scroll.offset : 0.0;
                  final collapsed = y >= 72;
                  final fraction = scroll.reduceMotion
                      ? (collapsed ? 1.0 : 0.0)
                      : ((y - 12) / 72).clamp(0.0, 1.0);
                  return Material(
                    color: Colors.white,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1120),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: padding,
                            vertical: scroll.reduceMotion
                                ? 8
                                : 8 - 6 * fraction,
                          ),
                          child: Row(
                            children: [
                              if (nested)
                                IconButton(
                                  tooltip: context.tr('Back'),
                                  onPressed: busy ? null : back,
                                  icon: const Icon(Icons.arrow_back_rounded),
                                )
                              else
                                Image.asset(
                                  'assets/icon.png',
                                  width: 34,
                                  height: 34,
                                ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Semantics(
                                  header: true,
                                  child: InkWell(
                                    onTap: collapsed
                                        ? scroll.returnToTop
                                        : null,
                                    child: SizedBox(
                                      height: 48,
                                      child: Align(
                                        alignment: Alignment.centerLeft,
                                        child: AnimatedSwitcher(
                                          duration: scroll.reduceMotion
                                              ? Duration.zero
                                              : const Duration(
                                                  milliseconds: 160,
                                                ),
                                          layoutBuilder: (child, old) => Stack(
                                            alignment: Alignment.centerLeft,
                                            children: [...old, ?child],
                                          ),
                                          child: Text(
                                            collapsed ? heading : 'Band Link',
                                            key: ValueKey(collapsed),
                                            style: TextStyle(
                                              color: ink,
                                              fontSize: 21 - fraction * 2,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: -.6,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              if (context
                                      .findAncestorStateOfType<
                                        _BandLinkState
                                      >() !=
                                  null)
                                PopupMenuButton<String>(
                                  tooltip: 'English / Tiếng Việt',
                                  enabled: !locked,
                                  initialValue: context.vi ? 'vi' : 'en',
                                  icon: const Icon(Icons.language_rounded),
                                  onSelected: (v) => context
                                      .findAncestorStateOfType<_BandLinkState>()
                                      ?.changeLanguage(v),
                                  itemBuilder: (_) => const [
                                    PopupMenuItem(
                                      value: 'en',
                                      child: Text('English'),
                                    ),
                                    PopupMenuItem(
                                      value: 'vi',
                                      child: Text('Tiếng Việt'),
                                    ),
                                  ],
                                ),
                              if (collapsed &&
                                  inventory != null &&
                                  !nested &&
                                  !compact)
                                Padding(
                                  padding: const EdgeInsets.only(right: 18),
                                  child: Text(
                                    context.vi
                                        ? 'Còn ${capacity(inventory!.free)}'
                                        : '${capacity(inventory!.free)} free',
                                    style: bodyStyle,
                                  ),
                                ),
                              if (!compact)
                                TextButton.icon(
                                  onPressed: help,
                                  icon: const Icon(
                                    Icons.help_outline_rounded,
                                    size: 21,
                                  ),
                                  label: Text(context.tr('Help')),
                                )
                              else
                                IconButton(
                                  onPressed: help,
                                  tooltip: context.tr('Help'),
                                  icon: const Icon(Icons.help_outline_rounded),
                                ),
                              if (!advanced) ...[
                                if (!compact) const SizedBox(width: 12),
                                if (!compact)
                                  TextButton.icon(
                                    onPressed: locked
                                        ? null
                                        : () => navigate(settings: true),
                                    icon: const Icon(
                                      Icons.tune_rounded,
                                      size: 21,
                                    ),
                                    label: Text(context.tr('Advanced')),
                                  )
                                else
                                  IconButton(
                                    tooltip: context.tr('Advanced'),
                                    onPressed: locked
                                        ? null
                                        : () => navigate(settings: true),
                                    icon: const Icon(Icons.tune_rounded),
                                  ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              const Divider(height: 1, color: rule),
              Expanded(
                child: SingleChildScrollView(
                  controller: scroll,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: advanced
                            ? 760
                            : compact
                            ? 580
                            : 1120,
                      ),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          padding,
                          compact ? 18 : 27,
                          padding,
                          40,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Semantics(
                                  header: true,
                                  child: Text(
                                    heading,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -.95,
                                      color: ink,
                                      fontSize: 31,
                                    ),
                                  ),
                                ),
                                if (!advanced && device != null && !review)
                                  TextButton.icon(
                                    onPressed: locked ? null : selectDevice,
                                    icon: const Icon(
                                      Icons.swap_horiz_rounded,
                                      size: 20,
                                    ),
                                    label: Text(context.tr('Change band')),
                                  ),
                                if (review)
                                  TextButton.icon(
                                    onPressed: locked
                                        ? null
                                        : () => chooseFile(app: file!.app),
                                    icon: const Icon(
                                      Icons.folder_open_rounded,
                                      size: 20,
                                    ),
                                    label: Text(context.tr('Change file')),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            if (advanced)
                              ...settings()
                            else ...[
                              BandScene(
                                compact: compact,
                                art: Preview(setup ? null : file),
                                child: heroInfo(compact),
                              ),
                              if (setup) ...[
                                space,
                                if (!loading && !lookupFailed) setupGuide(),
                              ] else if (review) ...[
                                gap,
                                details(file!),
                              ] else ...[
                                const SizedBox(height: 26),
                                Text(
                                  context.tr('Add to your band'),
                                  style: titleStyle,
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  context.tr(
                                    'Choose a file to preview it before installing.',
                                  ),
                                  style: bodyStyle,
                                ),
                                const SizedBox(height: 14),
                                buildChoices(),
                                if (inventory != null) ...[
                                  const SizedBox(height: 28),
                                  KeyedSubtree(
                                    key: libraryAnchor,
                                    child: Library(
                                      inventory!,
                                      key: ValueKey(device),
                                      onRemove: locked ? null : requestRemoval,
                                    ),
                                  ),
                                ],
                              ],
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget buildChoices() {
    Widget choice(bool app) => FileChoice(
      app: app,
      onTap: locked ? null : () => chooseFile(app: app),
    );
    return LayoutBuilder(
      builder: (ctx, size) =>
          size.maxWidth < 605 || MediaQuery.textScalerOf(ctx).scale(16) > 20
          ? Column(children: [choice(false), gap, choice(true)])
          : Row(
              children: [
                Expanded(child: choice(false)),
                const SizedBox(width: 16),
                Expanded(child: choice(true)),
              ],
            ),
    );
  }

  Widget heroInfo(bool compact) {
    final info = inventory, p = inventory == null ? null : file;
    final review = p != null;
    final needsSync = device != null && !hasKey && info == null;
    final fits = p == null || info == null || p.raw.length <= info.free;
    if (loading) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: feedback(),
      );
    }
    final name = bandName();
    final title =
        p?.name ??
        (device == null
            ? lookupFailed
                  ? context.tr('Check Bluetooth access')
                  : choosingBand
                  ? context.tr('Choose your band')
                  : openedSettings
                  ? context.tr('Finish pairing')
                  : pairingGuide
                  ? 'Xiaomi Smart Band 11'
                  : context.tr('Find your band')
            : name.replaceFirst(RegExp(r'\s+[A-F0-9a-f]{4}$'), ''));
    String message;
    if (p != null && info != null) {
      message = !fits
          ? context.tr('There isn’t enough space. Choose a smaller file.')
          : info.contains(p)
          ? context.tr('This will replace the version on your band.')
          : devices[device] == null
          ? context.tr('Ready to install on your band.')
          : context.vi
          ? 'Sẵn sàng cài đặt trên $name.'
          : 'Ready to install on $name.';
    } else if (device == null) {
      message = choosingBand
          ? context.tr(
              'We found more than one compatible band. Choose yours to continue.',
            )
          : openedSettings
          ? context.tr(
              'Choose your band in Bluetooth settings. Confirm pairing if prompted, then tap Find my band here.',
            )
          : pairingGuide
          ? bluetoothInstructions
          : context.tr(
              'Wake your band and keep it nearby. If you haven’t paired it yet, choose Set up a new band.',
            );
    } else if (needsSync) {
      message = context.tr(
        'Sign in with the same Xiaomi account you use in Mi Fitness.',
      );
    } else if (info == null) {
      message = context.tr(
        'Wake your band and keep it nearby to see your apps and watch faces.',
      );
    } else {
      message = context.vi
          ? '${info.apps.length} ứng dụng · ${info.faces.length} mặt đồng hồ'
          : '${info.apps.length} ${info.apps.length == 1 ? "app" : "apps"} · ${info.faces.length} ${info.faces.length == 1 ? "watch face" : "watch faces"}';
    }
    final (action, symbol, callback) = primary();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (info == null) ...[
          Text(
            context.vi ? 'Bước $setupStep / 3' : 'Step $setupStep of 3',
            style: labelStyle.copyWith(color: forest),
          ),
          const SizedBox(height: 8),
        ],
        Text(
          title,
          style: TextStyle(
            fontSize: compact ? 24 : 30,
            height: 1.15,
            fontWeight: FontWeight.w700,
            letterSpacing: -.75,
            color: ink,
          ),
        ),
        const SizedBox(height: 9),
        if (review || device != null) ...[
          Row(
            children: [
              Icon(
                review
                    ? (p.app ? Icons.apps_rounded : Icons.watch_outlined)
                    : info != null
                    ? Icons.check_circle_rounded
                    : Icons.bluetooth_rounded,
                size: 19,
                color: forest,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  review
                      ? '${context.tr(p.kind)}  ·  ${capacity(p.raw.length)}'
                      : info != null
                      ? context.tr('Band checked')
                      : saved != null && imported == null
                      ? context.tr('Saved on this device')
                      : context.tr('Band selected'),
                  style: const TextStyle(
                    color: forest,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
        ],
        if (device == null &&
            pairingGuide &&
            !openedSettings &&
            !choosingBand &&
            !lookupFailed &&
            !locked) ...[
          Text(
            pairingPath,
            style: labelStyle.copyWith(color: forest, height: 1.35),
          ),
          gap,
        ],
        if (!locked && !lookupFailed && (!error || device == null)) ...[
          Text(message, style: bodyStyle),
        ],
        if (info != null && !busy) ...[
          const SizedBox(height: 10),
          LinearProgressIndicator(
            value: info.total == 0 ? 0 : (info.used / info.total).clamp(0, 1),
            minHeight: 7,
            borderRadius: BorderRadius.circular(4),
            color: forest,
            backgroundColor: const Color(0xffbdd9d1),
          ),
          const SizedBox(height: 6),
          Text(
            context.vi
                ? 'Còn ${capacity(info.free)} trên ${capacity(info.total)}'
                : '${capacity(info.free)} free of ${capacity(info.total)}',
            style: bodyStyle.copyWith(fontSize: 14),
          ),
        ],
        if (review && info == null && device != null)
          Text(context.vi ? 'Cho $name' : 'For $name', style: bodyStyle),
        if (locked || error || status.isNotEmpty || storageProblem) ...[
          gap,
          ...feedback(),
        ],
        if (!locked) ...[
          const SizedBox(height: 18),
          Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: compact ? WrapAlignment.center : WrapAlignment.start,
            children: [
              SizedBox(
                width: compact ? double.infinity : null,
                child: FilledButton.icon(
                  onPressed: fits ? callback : null,
                  icon: Icon(symbol, size: 21),
                  label: Text(action, textAlign: TextAlign.center),
                ),
              ),
              if (!review && info != null)
                TextButton.icon(
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(context.tr('Refresh')),
                  onPressed: () => connect(),
                ),
            ],
          ),
          if (device == null)
            Align(
              alignment: Alignment.centerLeft,
              child: (showSettingsFirst || lookupFailed)
                  ? TextButton(
                      onPressed: selectDevice,
                      child: Text(context.tr('Find my band')),
                    )
                  : openedSettings && systemPairing
                  ? TextButton.icon(
                      onPressed: bluetoothSettings,
                      icon: const Icon(Icons.settings_bluetooth),
                      label: Text(context.tr('Open Bluetooth settings')),
                    )
                  : TextButton.icon(
                      onPressed: chooseModel,
                      icon: const Icon(Icons.add_rounded),
                      label: Text(context.tr('Set up a new band')),
                    ),
            ),
          if (needsSync) ...[
            savePreference(),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => navigate(settings: true),
                child: Text(context.tr('More setup options')),
              ),
            ),
          ],
          if (review && device != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: selectDevice,
                child: Text(context.tr('Change band')),
              ),
            ),
        ],
      ],
    );
  }

  (String, IconData, VoidCallback) primary() {
    if (device == null) {
      if (lookupFailed) {
        return (context.tr('Try again'), Icons.refresh_rounded, loadPaired);
      }
      if (choosingBand) {
        return (
          context.tr('Choose your band'),
          Icons.watch_outlined,
          () => selectDevice(known: true),
        );
      }
      if (showSettingsFirst) {
        return (
          context.tr('Open Bluetooth settings'),
          Icons.settings_bluetooth,
          bluetoothSettings,
        );
      }
      return (
        context.tr('Find my band'),
        Icons.bluetooth_searching_rounded,
        selectDevice,
      );
    }
    if (inventory == null && !hasKey) {
      return (
        context.tr('Sync with Xiaomi'),
        Icons.cloud_sync_outlined,
        syncXiaomi,
      );
    }
    if (inventory == null) {
      return (
        context.tr('Check band'),
        Icons.bluetooth_rounded,
        () => connect(),
      );
    }
    if (file != null) {
      return (
        file!.app
            ? context.tr('Install Quick App')
            : context.tr('Install watch face'),
        Icons.file_upload_outlined,
        () => connect(install: file),
      );
    }
    return (
      context.tr('See what’s installed'),
      Icons.expand_more_rounded,
      () {
        final target = libraryAnchor.currentContext;
        if (target != null) {
          Scrollable.ensureVisible(
            target,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
          );
        }
      },
    );
  }

  Widget savePreference() => CheckboxListTile(
    value: remember,
    onChanged: locked ? null : (v) => setState(() => remember = v ?? false),
    controlAffinity: ListTileControlAffinity.leading,
    contentPadding: EdgeInsets.zero,
    dense: true,
    title: Text(
      context.tr('Remember this band'),
      style: TextStyle(fontSize: 14, color: ink),
    ),
  );

  List<Widget> feedback() => [
    if (locked) ...[
      LinearProgressIndicator(
        value: busy ? progress : null,
        minHeight: 6,
        borderRadius: BorderRadius.circular(3),
      ),
      gap,
    ],
    if (status.isNotEmpty || loading || checkingStore)
      Semantics(
        liveRegion: true,
        child: Text(
          checkingStore
              ? context.tr('Checking secure storage…')
              : loading
              ? context.tr('Looking for paired bands…')
              : context.notice(status),
          style: bodyStyle.copyWith(
            color: error ? const Color(0xff962d1f) : forest,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    if (storageProblem) Text(context.notice(storageReason), style: bodyStyle),
    if (error && diagnostic.isNotEmpty)
      ExpansionTile(
        title: Text(context.tr('Details')),
        tilePadding: EdgeInsets.zero,
        children: [SelectableText(diagnostic)],
      ),
  ];

  Widget details(Package p) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(14),
    child: ExpansionTile(
      shape: const Border(),
      title: Text(context.tr('File details'), style: labelStyle),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SelectableText(
          context.vi
              ? '${p.filename}\nPhiên bản  ${p.version}\nID  ${p.id}\nDung lượng  ${p.size} (${p.raw.length} byte)'
              : '${p.filename}\nVersion  ${p.version}\nID  ${p.id}\nSize  ${p.size} (${p.raw.length} bytes)',
          style: bodyStyle,
        ),
        if (inventory != null)
          SelectableText(
            context.vi ? 'Thiết bị  $device' : 'Target  ${device ?? ""}',
            style: bodyStyle,
          ),
      ],
    ),
  );
  List<Widget> settings() {
    final id = device;
    return [
      if (locked || status.isNotEmpty || storageProblem) ...[
        ...feedback(),
        space,
      ],
      OptionRow(
        Icons.bluetooth_rounded,
        id == null ? context.tr('Find my band') : bandName(),
        id == null
            ? context.tr('Choose a Bluetooth device')
            : context.vi
            ? 'Đổi vòng · $id'
            : 'Change band · $id',
        locked ? null : selectDevice,
      ),
      if (id != null) ...[
        if (storageProblem && saved == null)
          TextButton(
            onPressed: locked ? null : () => restore(id),
            child: Text(context.tr('Retry storage')),
          ),
        space,
        Text(context.tr('Band access'), style: titleStyle),
        gap,
        OptionRow(
          Icons.cloud_sync_outlined,
          context.tr('Sync with Xiaomi'),
          context.tr('Get the key for this band from your Mi Fitness account.'),
          locked ? null : syncXiaomi,
        ),
        if (saved == null && imported == null && inventory == null) ...[
          savePreference(),
          gap,
          Text(context.tr('Manual setup'), style: labelStyle),
          const SizedBox(height: 6),
          Text(
            context.tr(
              'Use this if you already have a key for your band. Keep it private.',
            ),
            style: bodyStyle,
          ),
          gap,
          TextField(
            key: const ValueKey('auth-input'),
            controller: auth,
            enabled: !locked,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            onSubmitted: (_) => connect(),
            decoration: InputDecoration(
              prefixIcon: Icon(Icons.key_outlined),
              labelText: context.vi
                  ? 'Khóa của vòng (AuthKey)'
                  : 'Band key (AuthKey)',
              hintText: context.tr('32 hexadecimal characters'),
            ),
          ),
          gap,
          FilledButton(
            onPressed: locked ? null : () => connect(),
            child: Text(context.tr('Check band')),
          ),
        ],
        if (saved != null) ...[
          gap,
          OptionRow(
            Icons.key_off_outlined,
            context.tr('Forget key'),
            context.tr(
              'Remove the saved key on this device. Bluetooth pairing stays in place.',
            ),
            locked ? null : forget,
            danger: true,
          ),
        ],
        if (imported != null && inventory == null)
          TextButton(
            onPressed: locked
                ? null
                : () => setState(() {
                    imported?.fillRange(0, 16, 0);
                    imported = null;
                    remember = false;
                  }),
            child: Text(
              saved == null
                  ? context.tr('Enter key manually')
                  : context.tr('Use saved key'),
            ),
          ),
        if (inventory != null &&
            saved == null &&
            (auth.text.isNotEmpty || imported != null)) ...[
          gap,
          OptionRow(
            Icons.lock_outline,
            context.tr('Save AuthKey on this device'),
            context.tr('Remember this band in secure storage.'),
            locked
                ? null
                : () => work('Saving AuthKey…', () async {
                    final key = sessionKey();
                    try {
                      await saveVerified(id, key);
                    } finally {
                      key.fillRange(0, key.length, 0);
                    }
                  }),
          ),
        ],
        gap,
        OptionRow(
          Icons.link_off_rounded,
          context.tr('Disconnect'),
          context.tr(
            'Clear this session. Saved keys and pairing stay in place.',
          ),
          locked
              ? null
              : () {
                  setState(() {
                    clearSession();
                    device = null;
                  });
                  navigate();
                },
        ),
        gap,
        OptionRow(
          Icons.bluetooth_disabled_rounded,
          context.tr('Unpair band'),
          context.tr(
            'Remove the Bluetooth pairing. Your saved key stays on this device.',
          ),
          locked ? null : requestUnpair,
          danger: true,
        ),
      ],
      if (Platform.isWindows) ...[
        gap,
        OptionRow(
          Icons.bluetooth_searching_rounded,
          context.tr('Low Energy pairings'),
          context.tr(
            'Check for a second Windows pairing if your band won’t connect.',
          ),
          locked ? null : checkLe,
        ),
      ],
      if (Platform.isWindows && inventory != null) ...[
        space,
        Text(context.tr('Developer tools'), style: titleStyle),
        gap,
        OptionRow(
          Icons.code_rounded,
          context.tr('Build project'),
          context.tr('Open a Quick App or watch face project folder.'),
          locked ? null : buildFolder,
        ),
      ],
      space,
      Center(
        child: TextButton.icon(
          onPressed: busy ? null : back,
          icon: const Icon(Icons.arrow_back_rounded),
          label: Text(
            file == null
                ? context.tr('Back to my band')
                : context.tr('Back to file'),
          ),
        ),
      ),
    ];
  }
}
