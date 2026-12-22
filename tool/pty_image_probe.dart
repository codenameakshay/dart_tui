import 'package:dart_tui/dart_tui.dart';

import '../example/image.dart';

/// Runs the example's page for tool/pty_image_test.py. The protocol comes from
/// the environment, as in an app.
Future<void> main() => Program(options: [withAltScreen()]).run(_ProbeModel(
      PageModel(ImageModel(bytes: sunsetPng(48, 32), width: 12, alt: 'Sunset')),
    ));

final class _ProbeModel extends Model {
  _ProbeModel(this.inner);
  final Model inner;

  @override
  Cmd? init() => inner.init();

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is KeyPressMsg && msg.key == 'ctrl+z') return (this, suspend);
    final (next, cmd) = inner.update(msg);
    return (_ProbeModel(next), cmd);
  }

  @override
  View view() => inner.view();
}
