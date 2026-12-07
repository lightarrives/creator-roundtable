import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'attachment_preview_target.dart';

class AttachmentPreviewLoader {
  AttachmentPreviewLoader();

  final _dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 60)));
  final _cancel = CancelToken();

  void dispose() {
    _cancel.cancel();
    _dio.close(force: true);
  }

  Future<String> resolve(String raw) async {
    raw = raw.trim();
    if (raw.isEmpty) throw const FormatException('文件地址为空');
    if (Platform.isWindows &&
        RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(raw) &&
        await File(raw).exists()) {
      return File(raw).uri.toString();
    }
    if (await File(raw).exists()) return raw;
    final parsed = tryParsePreviewUri(raw);
    if (parsed == null) throw const FormatException('文件地址格式无效');
    if (parsed.scheme == 'file' ||
        parsed.scheme == 'http' ||
        parsed.scheme == 'https') {
      return raw;
    }
    throw const FormatException('不支持的文件地址');
  }

  Future<Uint8List> read(AttachmentPreviewTarget target, String format,
      {int? maxBytes}) async {
    final limit = maxBytes ?? attachmentPreviewLimit(format);
    final resolved = await resolve(target.url);
    final localFile = File(resolved);
    if (await localFile.exists()) {
      if (await localFile.length() > limit) {
        throw StateError('文件超过 ${limit ~/ (1024 * 1024)} MiB，请下载查看');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in localFile.openRead()) {
        if (_cancel.isCancelled) throw StateError('预览已取消');
        if (bytes.length + chunk.length > limit) {
          throw StateError('文件超过 ${limit ~/ (1024 * 1024)} MiB，请下载查看');
        }
        bytes.add(chunk);
      }
      return bytes.takeBytes();
    }
    final uri = tryParsePreviewUri(resolved);
    if (uri == null) throw const FormatException('文件地址格式无效');
    Stream<List<int>> stream;
    if (uri.scheme == 'file' || !uri.hasScheme) {
      final file = uri.scheme == 'file' ? File.fromUri(uri) : File(resolved);
      if (await file.length() > limit) {
        throw StateError('文件超过 ${limit ~/ (1024 * 1024)} MiB，请下载查看');
      }
      stream = file.openRead();
    } else {
      final response = await _dio.get<ResponseBody>(resolved,
          cancelToken: _cancel,
          options: Options(
              responseType: ResponseType.stream,
              headers: const {},
              followRedirects: true));
      final body = response.data!;
      final length = int.tryParse(body.headers['content-length']?.first ?? '');
      if (length != null && length > limit) {
        await body.stream.listen((_) {}).cancel();
        throw StateError('文件超过 ${limit ~/ (1024 * 1024)} MiB，请下载查看');
      }
      stream = body.stream;
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      if (_cancel.isCancelled) throw StateError('预览已取消');
      if (bytes.length + chunk.length > limit) {
        throw StateError('文件超过 ${limit ~/ (1024 * 1024)} MiB，请下载查看');
      }
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }
}

class AttachmentPreviewRefresh extends ChangeNotifier {
  static final instance = AttachmentPreviewRefresh();
  String? url;
  void validatedRead(String source) {
    url = source;
    notifyListeners();
  }
}
