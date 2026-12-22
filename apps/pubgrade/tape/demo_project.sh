#!/bin/sh
# Makes the project for pubgrade.tape in /tmp/weather: locked to old versions,
# with a test that http 1.x breaks (it made ByteStream a final class).
set -eu
rm -rf /tmp/weather && mkdir -p /tmp/weather/test /tmp/pubgrade_demo && cd /tmp/weather
# A cache and an SDK of its own, so that no home folder shows up in the
# recording: `dart test` prints where its SDK is.
sdk=/tmp/pubgrade_demo/sdk
if [ ! -x "$sdk/bin/dart" ]; then
  echo 'import "dart:io"; void main() => print(Platform.resolvedExecutable);' > /tmp/pubgrade_demo/where.dart
  cp -R "$(dirname "$(dirname "$(dart run /tmp/pubgrade_demo/where.dart)")")" "$sdk"
fi
export PATH=$sdk/bin:$PATH
export PUB_CACHE=/tmp/pubgrade_demo/cache

pubspec() {
  cat > pubspec.yaml <<EOF
name: weather
environment:
  sdk: ^3.5.0

dependencies:
  crypto: 3.0.5 # keep in step with the server
  http: $1
  path: $2
  yaml: $3

dev_dependencies:
  lints: $4
  test: $5
EOF
}
# Lock the old versions first, then loosen the constraints.
pubspec 0.13.5 1.9.0 3.1.2 2.1.1 1.26.3
dart pub get
pubspec ^0.13.5 ^1.9.0 '">=3.1.0 <4.0.0"' '^2.1.0' ^1.26.3
dart pub get

cat > test/stream_test.dart <<'EOF'
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

class Readings extends http.ByteStream {
  Readings() : super(Stream.value([18, 21, 19]));
}

void main() {
  test('reads the stream', () async {
    expect(await Readings().toBytes(), [18, 21, 19]);
  });
}
EOF
