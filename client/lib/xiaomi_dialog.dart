import 'language.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'wire.dart';
import 'xiaomi.dart';

class XiaomiDialog extends StatefulWidget {
  final String device, name;
  final XiaomiSync Function() create;
  const XiaomiDialog({
    super.key,
    required this.device,
    required this.name,
    this.create = XiaomiSync.new,
  });
  @override
  State<XiaomiDialog> createState() => _XiaomiDialogState();
}

class _XiaomiDialogState extends State<XiaomiDialog> {
  String region = 'sg';
  XiaomiSync? client;
  XiaomiApproval? code;
  List<XiaomiBand> choices = [];
  String? error;
  bool approved = false, linkFailed = false;
  Timer? timer;

  void release() {
    timer?.cancel();
    client?.close();
    client = null;
    final image = code?.image;
    if (image != null) unawaited(MemoryImage(image).evict());
    code = null;
  }

  @override
  void dispose() {
    release();
    for (final band in choices) {
      band.clear();
    }
    super.dispose();
  }

  Future<void> start() async {
    if (client != null) return;
    late final XiaomiSync current;
    try {
      current = widget.create();
    } catch (_) {
      setState(
        () => error = 'Could not reach Xiaomi. Check the connection or enter a key manually.',
      );
      return;
    }
    setState(() {
      client = current;
      approved = false;
      linkFailed = false;
      error = null;
    });
    try {
      final login = await current.begin().timeout(const Duration(seconds: 30));
      if (!mounted || client != current) return;
      setState(() => code = login);
      timer = Timer(login.expires, () {
        if (mounted && client == current) {
          release();
          setState(() {
            error = 'The Xiaomi code expired. Start a new sign-in.';
          });
        }
      });
      final devices = await current.complete(login, region, widget.device, () {
        if (!mounted || client != current) return;
        timer?.cancel();
        setState(() => approved = true);
      });
      if (!mounted || client != current) {
        for (final band in devices) {
          band.clear();
        }
        return;
      }
      if (devices.isEmpty) {
        fail('No devices returned. Check your Mi Fitness account and region.');
      }
      choices = devices;
      if (devices.length == 1 &&
          widget.device.replaceAll(RegExp('[:-]'), '').toUpperCase() ==
              devices.single.mac) {
        choose(devices.single);
      }
    } catch (e) {
      if (!mounted || client != current) return;
      error = switch (e) {
        BandError err => err.message,
        TimeoutException _ => 'Xiaomi did not respond in time. Please retry.',
        FormatException _ =>
          'Xiaomi returned an unsupported response. Your key is unchanged.',
        _ => 'Could not reach Xiaomi. Check the connection or enter a key manually.',
      };
    } finally {
      if (mounted && client == current) setState(release);
    }
  }

  void choose(XiaomiBand band) {
    if (ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context, bytes(band.key));
    }
  }

  Future<void> openLink() async {
    final url = code?.link;
    if (url == null) return;
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (mounted) setState(() => linkFailed = true);
  }

  @override
  Widget build(BuildContext context) {
    final selecting = choices.isNotEmpty;
    return AlertDialog(
      title: Text(
        selecting
            ? context.tr('Match your band')
            : context.tr('Sync with Xiaomi'),
      ),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (selecting) ...[
                Text(
                  context.vi
                      ? 'Chọn thiết bị trùng với ${widget.name}. Band Link sẽ kiểm tra khóa qua Bluetooth.'
                      : 'Choose the account device matching ${widget.name}. Band Link will verify its key over Bluetooth.',
                ),
                const SizedBox(height: 12),
                for (final b in choices)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.watch_outlined),
                    title: Text(
                      b.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      context.vi
                          ? 'Địa chỉ kết thúc bằng ${b.suffix}'
                          : 'Address ends in ${b.suffix}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => choose(b),
                  ),
              ] else if (client != null) ...[
                if (code == null || approved) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 14),
                  Text(
                    approved
                        ? context.tr('Looking up your Mi Fitness devices…')
                        : context.tr('Requesting a code from Xiaomi…'),
                  ),
                ] else ...[
                  Text(
                    context.tr(
                      'Approve this sign-in with Xiaomi. Return here after approval.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: openLink,
                    child: Text(context.tr('Open Xiaomi sign-in')),
                  ),
                  if (linkFailed)
                    Text(
                      context.tr(
                        'Could not open the link. Use the QR code instead.',
                      ),
                    ),
                  const SizedBox(height: 14),
                  Text(
                    context.tr(
                      'Or scan with Xiaomi Account on another device.',
                    ),
                  ),
                  Center(
                    child: Image.memory(
                      code!.image,
                      width: 200,
                      height: 200,
                      filterQuality: FilterQuality.none,
                      semanticLabel: context.tr('Xiaomi sign-in QR code'),
                    ),
                  ),
                  Text(
                    context.tr(
                      'Keep this code private. Only approve a request you started.',
                    ),
                  ),
                ],
              ] else ...[
                Text(
                  context.tr(
                    'Use the Xiaomi account linked to your band in Mi Fitness. Band Link gets your band’s key without saving your Xiaomi login.',
                  ),
                ),
                const SizedBox(height: 18),
                DropdownButtonFormField<String>(
                  initialValue: region,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.tr('Mi Fitness region'),
                  ),
                  items: [
                    for (final e in xiaomiRegions.entries)
                      DropdownMenuItem(
                        value: e.key,
                        child: Text(
                          context.tr(e.value),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => region = v ?? region),
                ),
                const SizedBox(height: 14),
                Text(
                  context.tr(
                    'Choose the same region as in Mi Fitness. You may need a second device to scan a QR code.',
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    context.notice(error!),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            release();
            Navigator.pop(context);
          },
          child: Text(context.tr('Cancel')),
        ),
        if (client == null && !selecting)
          FilledButton(
            onPressed: start,
            child: Text(
              error == null ? context.tr('Continue') : context.tr('Try again'),
            ),
          ),
      ],
    );
  }
}
