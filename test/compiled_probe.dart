import 'dart:io';

import 'package:test/test.dart';

/// Compiles [script] and returns the kernel file, for tests that start it in
/// a process of its own. Call it in `setUpAll`; the file is deleted after the
/// last test.
///
/// `dart run` would compile the package again for every process. While the
/// whole suite runs, that alone can take longer than a test may wait.
Future<String> compileProbe(
  String script, {
  Map<String, String> defines = const {},
}) async {
  final dir = Directory.systemTemp.createTempSync('dart_tui_probe');
  addTearDown(() => dir.deleteSync(recursive: true));
  final probe = '${dir.path}${Platform.pathSeparator}probe.dill';
  final compiled = await Process.run(Platform.resolvedExecutable, [
    'compile',
    'kernel',
    for (final MapEntry(:key, :value) in defines.entries) '-D$key=$value',
    script,
    '-o',
    probe,
  ]);
  if (compiled.exitCode != 0) {
    fail('could not compile $script: ${compiled.stdout}${compiled.stderr}');
  }
  return probe;
}
