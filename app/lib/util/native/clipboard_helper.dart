import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:logging/logging.dart';
import 'package:pasteboard/pasteboard.dart';

final _logger = Logger('ClipboardHelper');

/// Copies [text] to the system clipboard.
/// Used to make received messages available for an immediate paste.
Future<void> copyTextToSystemClipboard(String text) async {
  if (text.isEmpty) {
    return;
  }

  try {
    await Clipboard.setData(ClipboardData(text: text));
  } catch (e) {
    _logger.warning('Could not copy text to the system clipboard', e);
  }
}

/// Copies the image at [path] to the system clipboard.
/// Flutter can only write text on its own, so the desktop platforms use their
/// native clipboard tools. Windows uses PowerShell (STA) because it can put
/// image data on the clipboard without an additional package.
Future<void> copyImageFileToSystemClipboard(String path) async {
  if (!checkPlatformIsDesktop()) {
    return;
  }

  try {
    if (checkPlatform([TargetPlatform.windows])) {
      await _copyImageOnWindows(path);
      return;
    }

    // Other desktops: put the image file on the clipboard (best effort).
    final success = await Pasteboard.writeFiles([path]);
    if (!success) {
      _logger.warning('Could not copy the image file to the system clipboard');
    }
  } catch (e) {
    _logger.warning('Could not copy the image to the system clipboard', e);
  }
}

Future<void> _copyImageOnWindows(String path) async {
  final escapedPath = path.replaceAll("'", "''");
  final script =
      '''
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
\$image = [System.Drawing.Image]::FromFile('$escapedPath')
try {
  [System.Windows.Forms.Clipboard]::SetImage(\$image)
} finally {
  \$image.Dispose()
}
''';

  final result = await Process.run(
    'powershell.exe',
    ['-NoProfile', '-NonInteractive', '-STA', '-WindowStyle', 'Hidden', '-Command', script],
  );
  if (result.exitCode != 0) {
    throw Exception('PowerShell failed with exit code ${result.exitCode}: ${result.stderr}');
  }
}
