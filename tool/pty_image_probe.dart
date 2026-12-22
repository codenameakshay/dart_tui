import 'package:dart_tui/dart_tui.dart';

import '../example/image.dart';

/// Runs the example's page for tool/pty_image_test.py. The protocol comes from
/// the environment, as in an app.
Future<void> main() => Program(options: [withAltScreen()]).run(PageModel(
      ImageModel(bytes: sunsetPng(48, 32), width: 12, alt: 'Sunset'),
    ));
