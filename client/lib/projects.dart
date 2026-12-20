import 'dart:io';

import 'package:file_selector/file_selector.dart';

import 'package.dart';
import 'wire.dart';

Future<Package> loadFile(XFile file) async {
  if (await file.length() > maxPackage) fail('Choose a file under 32 MiB.');
  return Package.inspect(file.name, await file.readAsBytes());
}

Map<String, DateTime> _outputs(String folder, String ext) {
  final dir = Directory('$folder/dist');
  if (!dir.existsSync()) return {};
  return {
    for (final f in dir.listSync(followLinks: false).whereType<File>())
      if (f.path.endsWith(ext)) f.path: f.lastModifiedSync(),
  };
}

// Desktop only. The caller confirms the selected folder before running scripts.
Future<Package> buildProject(String folder) async {
  final face = File('$folder/build.py').existsSync();
  final ext = face ? '.bin' : '.rpk';
  final before = _outputs(folder, ext);
  Future<void> run(String exe, List<String> args) async {
    final result = await Process.run(
      exe,
      args,
      workingDirectory: folder,
      runInShell: exe == 'npm.cmd',
    );
    if (result.exitCode != 0) {
      fail(
        '$exe could not build this project. Check the project dependencies.',
      );
    }
  }

  if (face) {
    await run('uv', [
      'run',
      '--no-project',
      '--python',
      '3.12',
      if (File('$folder/requirements.txt').existsSync()) ...[
        '--with-requirements',
        'requirements.txt',
      ],
      'python',
      'build.py',
    ]);
  } else {
    if (!File('$folder/package.json').existsSync()) {
      fail('Choose a folder containing build.py or package.json.');
    }
    if (!Directory('$folder/node_modules').existsSync()) {
      await run('npm.cmd', ['ci']);
    }
    await run('npm.cmd', ['run', 'build']);
  }
  final paths =
      _outputs(folder, ext).entries
          .where((e) => before[e.key] != e.value)
          .map((e) => e.key)
          .toList()
        ..sort((a, b) => a.length.compareTo(b.length));
  if (paths.isEmpty) fail('No new $ext file found in dist.');
  final p = await loadFile(XFile(paths.first));
  for (final other in paths.skip(1)) {
    if (!matches(p.raw, (await loadFile(XFile(other))).raw)) {
      fail('Several builds found. Open your preferred file from dist.');
    }
  }
  return p;
}
