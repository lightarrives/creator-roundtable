import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import 'attachment_preview_loader.dart';
import 'attachment_preview_target.dart';

AttachmentPreviewTarget artifactDownloadTarget(
        AttachmentPreviewTarget target) =>
    AttachmentPreviewTarget(
        url: (target.downloadUrl?.trim().isNotEmpty ?? false)
            ? target.downloadUrl!.trim()
            : target.url,
        name: target.name,
        mime: target.mime);

Future<void> downloadChatArtifact(
    BuildContext context, AttachmentPreviewTarget target,
    {bool openAfterSave = false}) async {
  final name = target.name.isEmpty ? '附件' : target.name;
  final location = await getSaveLocation(suggestedName: name);
  if (location == null) return;
  final loader = AttachmentPreviewLoader();
  try {
    final bytes = await loader.read(artifactDownloadTarget(target),
        attachmentPreviewFormat(target.name, target.url, target.mime),
        maxBytes: 128 * 1024 * 1024);
    await XFile.fromData(bytes, name: name).saveTo(location.path);
    if (openAfterSave) {
      if (Platform.isMacOS) {
        final result = await Process.run('open', [location.path]);
        if (result.exitCode != 0) throw StateError('无法打开已保存的文件');
      } else if (!await launchUrl(Uri.file(location.path),
          mode: LaunchMode.externalApplication)) {
        throw StateError('无法打开已保存的文件');
      }
    }
  } finally {
    loader.dispose();
  }
}
