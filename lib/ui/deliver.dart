import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Hands a finished file to the user: through the share sheet on a phone,
/// which includes saving it there, and into the Downloads folder on a
/// computer.
Future<void> deliver(
  BuildContext context,
  Future<File> Function() makeFile, {
  required String mimeType,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final box = context.findRenderObject() as RenderBox?;
  final file = await makeFile();
  final name = file.uri.pathSegments.last;
  if (Platform.isMacOS || Platform.isWindows) {
    try {
      final downloads = await getDownloadsDirectory();
      if (downloads == null) throw const FileSystemException('no folder');
      await file.copy('${downloads.path}${Platform.pathSeparator}$name');
      messenger.showSnackBar(
        SnackBar(content: Text('Saved in Downloads as $name')),
      );
    } on FileSystemException catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not save $name (${error.message}).')),
      );
    }
    return;
  }
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: mimeType, name: name)],
      sharePositionOrigin: box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size,
    ),
  );
}
