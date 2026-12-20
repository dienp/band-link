import 'language.dart';

import 'package:material_ui/material_ui.dart';

import 'installer.dart';
import 'preview.dart';

const paper = Color(0xfff5f8f7), rule = Color(0xffdbe6e3);
const titleStyle = TextStyle(
  fontSize: 22,
  fontWeight: FontWeight.w700,
  color: ink,
  letterSpacing: -.55,
);
const bodyStyle = TextStyle(fontSize: 15, color: muted, height: 1.42);
const labelStyle = TextStyle(
  fontSize: 16,
  fontWeight: FontWeight.w600,
  color: ink,
);
const gap = SizedBox(height: 12), space = SizedBox(height: 24);
String capacity(int bytes) {
  if (bytes < 1000) return '$bytes ${bytes == 1 ? "byte" : "bytes"}';
  if (bytes < 1000000) return '${(bytes / 1000).toStringAsFixed(1)} KB';
  return '${(bytes / 1000000).toStringAsFixed(1)} MB';
}

ThemeData companionTheme() {
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  return ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(seedColor: forest).copyWith(
      primary: forest,
      onPrimary: Colors.white,
      onSurface: ink,
      onSurfaceVariant: muted,
      surface: Colors.white,
      primaryContainer: mint,
      outlineVariant: rule,
      surfaceTint: Colors.transparent,
      outline: const Color(0xff92aba8),
    ),
    dividerColor: rule,
    scaffoldBackgroundColor: paper,
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(44, 48),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 52),
        padding: const EdgeInsets.symmetric(horizontal: 23, vertical: 12),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        shape: shape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 50),
        shape: shape,
      ),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      backgroundColor: Colors.white,
    ),
  );
}

/// The landscape sits across from the next action on desktop and above it on a phone.
class BandScene extends StatelessWidget {
  final Widget art, child;
  final bool compact;
  const BandScene({
    super.key,
    required this.art,
    required this.child,
    required this.compact,
  });
  @override
  Widget build(BuildContext context) {
    const sky = Color(0xffe1f3ed);
    final info = Padding(
      padding: compact
          ? const EdgeInsets.fromLTRB(21, 14, 21, 22)
          : const EdgeInsets.fromLTRB(38, 30, 24, 30),
      child: child,
    );
    final view = Stack(
      fit: StackFit.expand,
      children: [
        art,
        if (!compact)
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [sky, Color(0x00e1f3ed)],
                stops: [0, .36],
              ),
            ),
          ),
      ],
    );
    return Material(
      color: sky,
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(22),
      child: compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: 196, child: view),
                info,
              ],
            )
          : Stack(
              alignment: Alignment.centerLeft,
              children: [
                Positioned(
                  top: 0,
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FractionallySizedBox(
                      widthFactor: .49,
                      heightFactor: 1,
                      child: view,
                    ),
                  ),
                ),
                FractionallySizedBox(
                  widthFactor: .56,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 298),
                    child: Align(alignment: Alignment.centerLeft, child: info),
                  ),
                ),
              ],
            ),
    );
  }
}

class OptionRow extends StatelessWidget {
  final IconData icon;
  final String title, subtitle;
  final VoidCallback? onTap;
  final bool danger;
  const OptionRow(
    this.icon,
    this.title,
    this.subtitle,
    this.onTap, {
    super.key,
    this.danger = false,
  });
  @override
  Widget build(BuildContext context) {
    final color = danger ? const Color(0xffa43526) : forest;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(15),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child: Row(
            children: [
              Icon(icon, color: color, size: 25),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: labelStyle.copyWith(color: danger ? color : ink),
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(subtitle, style: bodyStyle.copyWith(fontSize: 14)),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.chevron_right_rounded, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}

class FileChoice extends StatelessWidget {
  final bool app;
  final VoidCallback? onTap;
  const FileChoice({super.key, required this.app, required this.onTap});
  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: rule),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 17),
          child: Row(
            children: [
              SizedBox(
                width: 56,
                height: 62,
                child: ExcludeSemantics(child: app ? _apps() : _faces()),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      app ? context.tr('Quick App') : context.tr('Watch face'),
                      style: labelStyle.copyWith(fontSize: 18),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      app
                          ? context.tr('Choose an .rpk file')
                          : context.tr('Choose a .bin file'),
                      style: bodyStyle.copyWith(fontSize: 14),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: muted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _apps() => Center(
    child: Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final (symbol, color) in [
          (Icons.music_note_rounded, 0xff6555b4),
          (Icons.bolt_rounded, 0xffef823b),
          (Icons.favorite_rounded, 0xffde525b),
          (Icons.directions_run, 0xff00846e),
        ])
          Container(
            height: 25,
            width: 25,
            decoration: BoxDecoration(
              color: Color(color),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(symbol, size: 17, color: Colors.white),
          ),
      ],
    ),
  );
  Widget _faces() => Stack(
    alignment: Alignment.center,
    children: [
      for (final front in [false, true])
        Transform.translate(
          offset: Offset(front ? 8 : -10, 0),
          child: Transform.rotate(
            angle: front ? 0.21 : -.20,
            child: Container(
              width: 30,
              height: 57,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xff162f34), width: 2.5),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: front
                      ? const [Color(0xff1c5258), Color(0xff071d22)]
                      : const [
                          Color(0xffffce8a),
                          Color(0xffff8668),
                          Color(0xffca6170),
                        ],
                ),
              ),
              child: Center(
                child: front
                    ? Text(
                        '10\n08',
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                          height: .91,
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          color: Color(0xffa1f5d7),
                        ),
                      )
                    : const Icon(
                        Icons.sunny,
                        size: 17,
                        color: Color(0xfffff4cb),
                      ),
              ),
            ),
          ),
        ),
    ],
  );
}

class Library extends StatefulWidget {
  final Inventory inventory;
  final void Function(Removal target, String label)? onRemove;
  const Library(this.inventory, {super.key, this.onRemove});
  @override
  State<Library> createState() => _LibraryState();
}

class _LibraryState extends State<Library> {
  bool apps = false;
  String labelFor(Item item, int index) => item.name != 'Unnamed'
      ? item.name
      : context.vi
      ? '${apps ? "Ứng dụng" : "Mặt đồng hồ"} ${index + 1}'
      : '${apps ? "App" : "Watch face"} ${index + 1}';

  Future<void> details(Item item, int index) async {
    final label = labelFor(item, index);
    final target = Removal(item, app: apps);
    final snapshot = widget.inventory;
    final reason = target.blockedBy(snapshot);
    final remove = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(label),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              context.vi
                  ? '${apps ? "Ứng dụng nhanh" : "Mặt đồng hồ"}${item.current ? " · Đang dùng" : ""}'
                  : '${apps ? "Quick App" : "Watch face"}${item.current ? " · Active" : ""}',
              style: labelStyle,
            ),
            if (reason != null) ...[
              gap,
              Text(context.tr(reason), style: bodyStyle),
            ],
            space,
            SelectableText(
              context.vi
                  ? 'ID  ${item.id}${item.version == null ? "" : "\nMã phiên bản  ${item.version}"}'
                  : 'ID  ${item.id}${item.version == null ? "" : "\nVersion code  ${item.version}"}',
              style: bodyStyle,
            ),
          ],
        ),
        actions: [
          if (reason == null && widget.onRemove != null)
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xffa43526),
              ),
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () => Navigator.pop(ctx, true),
              label: Text(context.tr('Remove from band')),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(context.tr('Done')),
          ),
        ],
      ),
    );
    if (remove == true && mounted && widget.inventory == snapshot) {
      widget.onRemove?.call(target, label);
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.inventory;
    final items = apps ? info.apps : info.faces;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(context.tr('On your band'), style: titleStyle),
        const SizedBox(height: 5),
        Text(
          context.tr('Tap an item for details and removal options.'),
          style: bodyStyle,
        ),
        gap,
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final showApps in [false, true])
              ChoiceChip(
                showCheckmark: false,
                selectedColor: mint,
                backgroundColor: Colors.white,
                selected: apps == showApps,
                side: BorderSide(color: apps == showApps ? forest : rule),
                label: Text(
                  showApps
                      ? context.vi
                            ? 'Ứng dụng (${info.apps.length})'
                            : 'Quick Apps (${info.apps.length})'
                      : context.vi
                      ? 'Mặt đồng hồ (${info.faces.length})'
                      : 'Watch faces (${info.faces.length})',
                  style: TextStyle(
                    color: apps == showApps ? forest : muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onSelected: (_) => setState(() => apps = showApps),
              ),
          ],
        ),
        gap,
        Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              if (items.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(22),
                  child: Text(
                    apps
                        ? context.tr('No Quick Apps installed yet.')
                        : context.tr('No watch faces found.'),
                    style: bodyStyle,
                  ),
                ),
              for (final (index, item) in items.indexed) ...[
                if (index > 0) const Divider(height: 1, indent: 56),
                ListTile(
                  leading: Icon(
                    apps ? Icons.apps_rounded : Icons.watch_outlined,
                    color: forest,
                  ),
                  title: Text(labelFor(item, index), style: labelStyle),
                  subtitle: item.current
                      ? Text(
                          context.tr('Active'),
                          style: TextStyle(
                            color: forest,
                            fontWeight: FontWeight.bold,
                          ),
                        )
                      : null,
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => details(item, index),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
