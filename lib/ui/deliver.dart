import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

bool get isMobile => Platform.isAndroid || Platform.isIOS;

/// Hands a finished file to the user: the share sheet on phones and tablets
/// (which includes "Save to Files"), a Save dialog on desktop.
Future<void> deliver(
  BuildContext context,
  Future<File> Function() makeFile, {
  required String mimeType,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final box = context.findRenderObject() as RenderBox?;
  final file = await makeFile();
  final name = file.uri.pathSegments.last;
  if (isMobile) {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: mimeType, name: name)],
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
    return;
  }
  final extension = name.substring(name.lastIndexOf('.') + 1);
  final location = await getSaveLocation(
    suggestedName: name,
    acceptedTypeGroups: [
      XTypeGroup(label: extension.toUpperCase(), extensions: [extension]),
    ],
  );
  if (location == null) return;
  await file.copy(location.path);
  messenger.showSnackBar(SnackBar(content: Text('Saved to ${location.path}')));
}
