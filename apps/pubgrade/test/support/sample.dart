import 'helpers.dart';

/// A project that has a bit of everything, for the screens.
const samplePubspec = '''
name: my_app
environment:
  sdk: ^3.5.0

dependencies:
  collection: ^1.17.0
  http: ^0.13.0 # 1.0 renames the client
  local_kit:
    path: ../local_kit
  old_thing: ^1.0.0
  pinned_thing: 2.1.0 # 2.2 breaks printing
  yaml: ">=3.0.0 <3.1.2"

dev_dependencies:
  lints: ^2.0.0
  stuck: ^1.0.0
''';

List<Map<String, Object?>> sampleOutdated() => [
      pub('collection', '1.17.0', upgradable: '1.19.1', resolvable: '1.19.1'),
      pub('http', '0.13.6', resolvable: '1.7.0'),
      pub('old_thing', '1.0.0',
          upgradable: '1.0.4',
          resolvable: '1.0.4',
          discontinued: true,
          replacedBy: 'new_thing'),
      pub('pinned_thing', '2.1.0', resolvable: '2.2.0'),
      pub('yaml', '3.1.1', resolvable: '3.1.4', advisory: true),
      pub('lints', '2.1.1', kind: 'dev', resolvable: '6.1.0'),
      pub('stuck', '1.0.0', kind: 'dev', resolvable: '1.0.0', latest: '3.0.0'),
      pub('transitive', '1.0.0', kind: 'transitive', resolvable: '2.0.0'),
    ];
