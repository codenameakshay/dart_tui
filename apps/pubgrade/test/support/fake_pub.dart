import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// A tiny package server, so tests can run the real `dart pub` without a
/// network. Run this file to serve it to another process: it prints its URL.
Future<void> main() async => print((await FakePub.start()).url);

final class FakePub {
  FakePub._(this._server);
  final HttpServer _server;

  String get url => 'http://localhost:${_server.port}';

  static Future<FakePub> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final pub = FakePub._(server);
    server.listen(pub._serve);
    return pub;
  }

  Future<void> close() => _server.close(force: true);

  /// name → version → its dependencies.
  static const packages = <String, Map<String, Map<String, String>>>{
    // An ordinary package with a patch, a minor and a breaking version.
    'alpha': {'1.0.0': {}, '1.0.1': {}, '1.2.0': {}, '2.0.0': {}},
    // 0.x: a new minor version is breaking.
    'zero': {'0.1.0': {}, '0.1.1': {}, '0.2.0': {}},
    // 2.0.0 works only with alpha 1.x.
    'needs_old_alpha': {
      '1.0.0': {},
      '2.0.0': {'alpha': '^1.0.0'},
    },
    'gone': {'1.0.0': {}, '1.1.0': {}},
    'pulled': {'1.0.0': {}, '1.0.1': {}, '1.0.2': {}},
    'steady': {'1.0.0': {}},
    // Downloading 2.0.0 takes a minute: time to press Ctrl+C.
    'slow': {'1.0.0': {}, '2.0.0': {}},
    // `dart test` runs this one.
    'test': {'1.0.0': {}},
  };

  static const _retracted = {'pulled 1.0.1'};
  static const _replacedBy = {'gone': 'alpha'};

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    final path = request.uri.pathSegments;
    try {
      if (path case ['api', 'packages', final name]
          when packages.containsKey(name)) {
        response.headers.contentType =
            ContentType('application', 'vnd.pub.v2+json');
        final versions = [
          for (final version in packages[name]!.keys) _version(name, version),
        ];
        response.write(jsonEncode({
          'name': name,
          if (_replacedBy.containsKey(name)) ...{
            'isDiscontinued': true,
            'replacedBy': _replacedBy[name],
          },
          'latest': versions.last,
          'versions': versions,
        }));
      } else if (path case ['archives', final name, final version]) {
        if ((name, version) == ('slow', '2.0.0')) {
          await Future<void>.delayed(const Duration(minutes: 1));
        }
        response.add(_archive(name, version));
      } else {
        response.statusCode = HttpStatus.notFound;
      }
      await response.close();
    } on Exception {
      // The client went away.
    }
  }

  Map<String, Object?> _version(String name, String version) => {
        'version': version,
        if (_retracted.contains('$name $version')) 'retracted': true,
        'archive_url': '$url/archives/$name/$version',
        'pubspec': _pubspec(name, version),
      };

  Map<String, Object?> _pubspec(String name, String version) => {
        'name': name,
        'version': version,
        'environment': {'sdk': '>=3.0.0 <4.0.0'},
        'dependencies': packages[name]![version],
      };

  List<int> _archive(String name, String version) => gzip.encode(_tar({
        // JSON is YAML.
        'pubspec.yaml': jsonEncode(_pubspec(name, version)),
        'lib/$name.dart': "const version = '$version';\n",
        if (name == 'alpha') 'CHANGELOG.md': _changelog,
        if (name == 'test') 'bin/test.dart': _testRunner,
      }));

  /// Like a real one: Windows line ends and an escape sequence in between.
  static const _changelog = '# Changelog\r\n\r\n'
      '## 2.0.0\r\n\r\n- **BREAKING**: remove `oldName`.\r\n\r\n'
      '## 1.2.0\r\n\r\n- Add \x1b[2J`newName`.\r\n\r\n'
      '## 1.0.1\r\n\r\n- Fix a typo.\r\n\r\n'
      '## 1.0.0\r\n\r\n- The first release.\r\n';

  /// Fails when the lockfile has a line that is also in `test/fails_with.txt`.
  static const _testRunner = r'''
import 'dart:io';

void main() {
  final bad = File('test/fails_with.txt');
  final lock = File('pubspec.lock').readAsStringSync();
  if (bad.existsSync() && lock.contains(bad.readAsStringSync().trim())) {
    print('00:01 +3 -1: parses the answer [E]');
    print('  Expected: 42');
    print('    Actual: 41');
    exit(1);
  }
  print('00:01 +4: All tests passed!');
}
''';
}

/// [files] as a tar archive.
List<int> _tar(Map<String, String> files) {
  final out = BytesBuilder();
  for (final MapEntry(key: name, value: text) in files.entries) {
    final data = utf8.encode(text);
    final header = Uint8List(512);
    void put(int at, String value) => header.setAll(at, ascii.encode(value));
    put(0, name);
    put(100, '0000644\x00');
    put(108, '0000000\x000000000\x00');
    put(124, '${data.length.toRadixString(8).padLeft(11, '0')}\x00');
    put(136, '00000000000\x00');
    put(148, '        ');
    put(156, '0');
    put(257, 'ustar\x0000');
    final sum = header.fold(0, (a, b) => a + b);
    put(148, '${sum.toRadixString(8).padLeft(6, '0')}\x00 ');
    out
      ..add(header)
      ..add(data)
      ..add(Uint8List(-data.length % 512));
  }
  return (out..add(Uint8List(1024))).takeBytes();
}
