// Run by plain_handover_test.dart: an async plain prompt, then a sync one.
import 'dart:async';
import 'dart:io';

import 'package:dart_tui/dart_tui.dart';

Future<void> main(List<String> args) async {
  // A busy isolate handles messages from the stdin reader late.
  final busy = Timer.periodic(const Duration(milliseconds: 1),
      (_) => sleep(const Duration(milliseconds: 20)));
  final plain = [withPlainMode(), withEnvironment(const {})];
  final first = await promptInput('FIRST:', options: plain);
  final second = promptInputSync('SECOND:', options: plain);
  busy.cancel();
  stdout.writeln('ANSWERS=$first|$second');
}
