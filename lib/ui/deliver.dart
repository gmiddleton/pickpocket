import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

/// Hands a finished file to the user through the share sheet, which includes
/// saving it to the phone.
Future<void> deliver(
  BuildContext context,
  Future<File> Function() makeFile, {
  required String mimeType,
}) async {
  final box = context.findRenderObject() as RenderBox?;
  final file = await makeFile();
  final name = file.uri.pathSegments.last;
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: mimeType, name: name)],
      sharePositionOrigin: box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size,
    ),
  );
}
