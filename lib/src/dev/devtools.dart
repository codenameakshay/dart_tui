/// `dart_tui devtools`: shows a running app's messages, commands and frames.
///
/// Internal. Not exported.
library;

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../bubbles/style.dart';
import '../cli.dart';
import '../program.dart';
import 'describe.dart' show hiddenText;
import 'devtools_model.dart';
import 'inspect_log.dart';
import 'inspector_link.dart';
import 'service_file.dart';

/// `dart_tui devtools [uri]`.
///
/// Exits with 64 when there is no app here or the arguments are wrong, 69 when
/// the app does not answer or its file is locked, and 77 when the user may not
/// read that file.
class DevtoolsCommand extends CliCommand<int> {
  /// Looks for the app in [root], by default the current directory.
  /// [readFile] reads the service file; tests give their own.
  DevtoolsCommand({
    String? root,
    ServiceFile? Function(String root) readFile = readServiceFile,
  })  : _root = root,
        _readFile = readFile {
    argParser.addFlag(
      'raw',
      negatable: false,
      help: 'Also show typed characters, pasted text, the text of your own '
          'messages and errors, and the model. They can hold passwords.',
    );
  }

  final String? _root;
  final ServiceFile? Function(String root) _readFile;

  @override
  String get name => 'devtools';
  @override
  String get description =>
      "Watch a running app's messages, commands and frames.\n\n"
      'Start the app with dart_tui dev, then run this in the same directory '
      'in a second terminal. It follows the app through reloads and '
      'restarts. Or give the VM service URI of an app that runs with '
      '--enable-vm-service.\n\n'
      'Typed characters and other text show as $hiddenText, because they can '
      'be a password; the number of keys and their timing do show. With '
      '--plain, or in a pipe, it prints one line per event and exits when '
      'the app ends. Sync prompts (promptSelectSync and the like) have no '
      'message loop, so they do not show.';
  @override
  String get invocation => 'dart_tui devtools [uri] [arguments]';
  @override
  List<String> get examples => [
        'dart_tui devtools',
        'dart_tui devtools --plain > events.log',
        'dart_tui devtools http://127.0.0.1:8181/token=/',
      ];

  @override
  Future<int> run() async {
    final args = argResults!;
    if (args.rest.length > 1) {
      usageException('Give one URI, not ${args.rest.length}.');
    }
    final given = args.rest.firstOrNull;
    final uri = given == null ? null : parseServiceUri(given);
    if (given != null && uri == null) {
      usageException('"$given" is not a VM service URI. It looks like '
          'http://127.0.0.1:8181/token=/');
    }
    final root = _root ?? Directory.current.path;
    var found = uri != null || _readFile(root) != null;
    if (!found) {
      // `dart_tui dev` may be replacing the file right now.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      found = _readFile(root) != null;
    }
    if (!found) {
      final file = File(serviceFilePath(root));
      final shown = p.relative(file.path, from: root);
      switch (_openError(file)) {
        case null:
          break;
        case final error when isLocked(error):
          logger.err('Another program has $shown locked. Run '
              'dart_tui devtools again.');
          return 69;
        case _:
          logger
            ..err('You may not read $shown. Only the user who started '
                'dart_tui dev can.')
            ..err('Run dart_tui devtools as that user.');
          return 77;
      }
      logger
        ..err('No running app found here '
            '($shown is missing).')
        ..err('')
        ..err('Start the app in this directory with:')
        ..err('')
        ..err('  dart_tui dev')
        ..err('')
        ..err('Then run dart_tui devtools again, or give the VM service URI '
            'of an app that runs with --enable-vm-service.')
        ..err('')
        ..err('dart_tui dev cannot share the address on a drive without file '
            'permissions.')
        ..err('There, use dart run --enable-vm-service and give the URI it '
            'prints.');
      return 64;
    }

    final raw = args.flag('raw');
    final log = InspectLog();
    final link = InspectorLink(
        log: log, root: root, uri: uri, raw: raw, readFile: _readFile);
    try {
      if (loggerIsPlain(logger)) return await _printLines(link);

      // A dead address is an error message, not an empty screen.
      final settled = Completer<void>();
      link.onChange = (_) {
        if (log.state != LinkState.connecting && !settled.isCompleted) {
          settled.complete();
        }
      };
      link.start();
      await settled.future;
      if (log.state == LinkState.unreachable) return _unreachable(link);

      final color = globalResults;
      final program = Program(options: [
        withAltScreen(),
        if (color != null && color.wasParsed('color'))
          withColorProfile(Style.defaultProfile),
      ]);
      link.onChange = (_) => program.send(const LogChangedMsg());
      await program.run(DevtoolsModel(
        log: log,
        raw: raw,
        fetchModels: link.models,
      ));
      return 0;
    } finally {
      await link.close();
    }
  }

  /// Why [file] cannot be opened; null when it can be, or is not there.
  static FileSystemException? _openError(File file) {
    try {
      file.openSync().closeSync();
    } on PathNotFoundException {
      return null;
    } on FileSystemException catch (error) {
      return error;
    }
    return null;
  }

  int _unreachable(InspectorLink link) {
    if (link.uri case final uri?) {
      final host = uri.host.contains(':') ? '[${uri.host}]' : uri.host;
      logger.err('Nothing answers at $host:${uri.port}. Is the app '
          'still running, with this URI?');
    } else {
      logger
        ..err('The app does not answer. '
            '${p.relative(serviceFilePath(link.root), from: link.root)} is left from a '
            'dart_tui dev that was killed.')
        ..err('Start it again: dart_tui dev');
    }
    return 69;
  }

  /// Prints one line per event until the app ends.
  Future<int> _printLines(InspectorLink link) async {
    final log = link.log;
    final ended = Completer<int>();
    var seen = false;
    var state = log.state;
    var dropped = 0;
    void end(int code) {
      if (!ended.isCompleted) ended.complete(code);
    }

    final signals = <StreamSubscription<ProcessSignal>>[
      ProcessSignal.sigint.watch().listen((_) => end(0)),
      if (!Platform.isWindows)
        ProcessSignal.sigterm.watch().listen((_) => end(0)),
    ];
    try {
      link.onChange = (added) {
        if (ended.isCompleted) return;
        if (log.state != state) {
          state = log.state;
          switch (state) {
            case LinkState.unreachable:
              if (seen) {
                logger.info('# the app ended');
                end(0);
              } else {
                end(_unreachable(link));
              }
            case LinkState.ended:
              logger.info('# the app ended');
              end(0);
            case LinkState.connected:
              seen = true;
              logger.info(
                '# connected'
                '${log.app == null || log.app!.isEmpty ? '' : ': ${log.app}'}',
              );
            case LinkState.connecting:
              break; // Between a drop and its reason.
            case LinkState.starting || LinkState.noProgram || LinkState.busy:
              logger.info('# ${state.text}');
          }
        }
        for (final entry in added) {
          logger.info(plainLine(entry));
        }
        if (log.dropped > dropped) {
          logger.info('# ${log.dropped - dropped} events dropped');
          dropped = log.dropped;
        }
      };
      // `dart_tui devtools --plain | head` closes the pipe: stop quietly.
      unawaited(stdout.done.then((_) => end(0), onError: (Object _) => end(0)));
      link.start();
      return await ended.future;
    } finally {
      for (final sub in signals) {
        await sub.cancel();
      }
    }
  }
}

/// Formats [entry] as one plain-text line, such as
/// `14:03:09.123 msg   KeyPressMsg enter (12 µs)`. Omits the duration when
/// [LogEntry.micros] is null.
String plainLine(LogEntry entry) {
  final kind = switch (entry.tab) {
    LogTab.messages => 'msg  ',
    LogTab.commands => 'cmd  ',
    LogTab.frames => 'frame',
  };
  final micros = entry.micros;
  return '${formatTime(entry.at)} $kind ${entry.title}'
      '${micros == null ? '' : ' (${formatMicros(micros)})'}';
}

/// Parses [text] as an `http`, `https`, `ws` or `wss` VM service URI,
/// turning `ws`/`wss` into `http`/`https` and stripping a trailing `/ws`
/// path segment. Returns null when [text] is invalid, has no host or uses
/// another scheme.
Uri? parseServiceUri(String text) {
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) return null;
  final path = uri.path.replaceFirst(RegExp(r'(?:^|/)ws/?$'), '/');
  switch (uri.scheme) {
    case 'http' || 'https':
      return uri.replace(path: path);
    case 'ws' || 'wss':
      return uri.replace(
        scheme: uri.scheme == 'ws' ? 'http' : 'https',
        path: path,
      );
    default:
      return null;
  }
}
