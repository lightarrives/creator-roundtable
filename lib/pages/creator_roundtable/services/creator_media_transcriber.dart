import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../local_workspace/services/local_workspace_store.dart';
import 'creator_expert_workflow.dart';
import 'creator_remote_media.dart' show creatorArchivedMediaName;
import 'creator_subtitles.dart';
import 'creator_transcription_runtime.dart';

/// Counts each video once even if the final pass retries a failed transcription.
class CreatorTranscriptionProgress {
  final _started = <String, int>{};
  final _outcomes = <String, bool>{};
  int _saved = 0;
  int? _total;
  int? _current;

  int get saved => _saved;
  int get failed => _outcomes.length - saved;
  double? get fractionCompleted {
    final total = _total;
    return total == null || total == 0 ? null : _outcomes.length / total;
  }

  void plan(Iterable<String> pending) {
    _total ??= {..._started.keys, ...pending}.length;
  }

  void start(String id) {
    _current = _started.putIfAbsent(id, () => _started.length + 1);
  }

  void finish(String id, bool saved) {
    if (_outcomes[id] == true) _saved--;
    if (saved) _saved++;
    _outcomes[id] = saved;
    _current = null;
  }

  String? get message {
    final total = _total;
    if (total == null) {
      if (_current case final current?) {
        return '正在转写第 $current 个视频，已保存 $saved 份逐字稿';
      }
      return _outcomes.isEmpty ? null : '已保存 $saved 份逐字稿';
    }
    if (total == 0) return null;
    final failures = failed == 0 ? '' : '，$failed 个失败';
    final action = _current == null ? '转写' : '正在转写 ·';
    final processed = _outcomes.length;
    return '$action 已处理 $processed / $total 个视频，已保存 $saved 份逐字稿$failures';
  }
}

class CreatorMediaTranscriber {
  CreatorMediaTranscriber({CreatorTranscriptionRuntime? runtime})
      : _runtime = runtime ?? CreatorTranscriptionRuntime();

  final CreatorTranscriptionRuntime _runtime;
  Process? _process;
  bool _disposed = false;

  void dispose() {
    _disposed = true;
    _process?.kill();
  }

  static String formatBatchProgress(int current, int total, String message) {
    if (message.startsWith('正在下载') ||
        message.startsWith('正在校验') ||
        message.startsWith('正在切换') ||
        message.startsWith('正在准备')) {
      return message;
    }
    return '正在转写第 $current/$total 个视频…';
  }

  Future<List<String>> pendingWorkIds({
    required LocalWorkspaceStore store,
    required String creatorId,
    Set<String>? workIds,
    required Directory root,
    required List<Directory> fallbackRoots,
  }) async =>
      [
        for (final item in await _pendingMedia(
            store, creatorId, workIds, root, fallbackRoots))
          item.work['source_work_id'] as String,
      ];

  Future<List<({LocalRow work, String fileName, File media})>> _pendingMedia(
    LocalWorkspaceStore store,
    String creatorId,
    Set<String>? workIds,
    Directory root,
    List<Directory> fallbackRoots,
  ) async {
    Future<File?> findMedia(String fileName) async {
      final primary = File('${root.path}/media/$fileName');
      if (await primary.exists()) return primary;
      for (final fallback in fallbackRoots) {
        final candidate = File('${fallback.path}/media/$fileName');
        if (await candidate.exists()) return candidate;
      }
      return null;
    }

    final pending = <({LocalRow work, String fileName, File media})>[];
    for (final work in await store.creatorWorks(creatorId)) {
      if (_disposed) break;
      if ((workIds != null && !workIds.contains(work['source_work_id'])) ||
          (work['transcript'] as String?)?.isNotEmpty == true) {
        continue;
      }
      final metadata = jsonDecode(work['metadata'] as String) as Map;
      final fileName = creatorArchivedMediaName(metadata);
      if (fileName == null) continue;
      final media = await findMedia(fileName);
      if (media == null) continue;
      pending.add((work: work, fileName: fileName, media: media));
    }

    return pending;
  }

  Future<({int saved, int failed, String? failureReason})>
      transcribeArchivedWorks({
    required LocalWorkspaceStore store,
    required String creatorId,
    Set<String>? workIds,
    required Directory root,
    List<Directory> fallbackRoots = const [],
    required void Function(String) progress,
    void Function(String workId)? onWorkStarted,
    void Function(String workId, bool saved)? onWorkFinished,
  }) async {
    var saved = 0;
    var failed = 0;
    String? failureReason;
    final pending =
        await _pendingMedia(store, creatorId, workIds, root, fallbackRoots);
    final total = pending.length;
    String? lastMessage;
    for (final (index, item) in pending.indexed) {
      if (_disposed) break;
      final work = item.work;
      final sourceId = work['source_work_id'] as String;
      onWorkStarted?.call(sourceId);
      var succeeded = false;
      try {
        final result = await transcribe(
          media: item.media.path,
          progress: (message) {
            final formatted = formatBatchProgress(index + 1, total, message);
            if (formatted == lastMessage) return;
            lastMessage = formatted;
            progress(formatted);
          },
        );
        if (_disposed) break;
        await store.saveCreatorTranscript(
          workId: work['id'] as String,
          sourceVersion: work['source_version'] as int,
          archivedMedia: item.fileName,
          source: result.source,
          transcript: result.cues.map((cue) => cue.text).join('\n'),
          cues: [
            for (final cue in result.cues)
              {'start_ms': cue.startMs, 'end_ms': cue.endMs, 'text': cue.text},
          ],
        );
        saved++;
        succeeded = true;
      } on CreatorWorkflowException catch (error) {
        if (!_disposed) {
          failed++;
          failureReason ??= error.message;
        }
      } on Exception {
        if (!_disposed) failed++;
      } on StateError {
        if (!_disposed) failed++;
      } finally {
        if (succeeded || !_disposed) onWorkFinished?.call(sourceId, succeeded);
      }
    }
    return (saved: saved, failed: failed, failureReason: failureReason);
  }

  Future<({List<CreatorSubtitle> cues, String source})> transcribe({
    required String media,
    required void Function(String) progress,
  }) async {
    final ffmpeg = await _runtime.ffmpeg(progress);
    final directory =
        await Directory.systemTemp.createTemp('creator-transcription-');
    try {
      final base = '${directory.path}/speech';
      final subtitles = File('$base.srt');
      final ffmpegInput = [
        '-nostdin',
        '-y',
        '-loglevel',
        'error',
        '-protocol_whitelist',
        'file',
        '-format_whitelist',
        'mov,matroska,webm,mp3,wav,flac,aac,ogg',
        '-i',
        File(media).absolute.path,
      ];
      progress('正在检查媒体中的字幕…');
      final embedded = await _run(
          ffmpeg,
          [...ffmpegInput, '-map', '0:s:0', '-c:s', 'srt', subtitles.path],
          const Duration(minutes: 2));
      if (embedded == 0 &&
          await subtitles.exists() &&
          await subtitles.length() > 0) {
        final cues = await _cues(subtitles);
        return (cues: cues, source: 'embedded_subtitle');
      }
      if (_disposed) throw const CreatorWorkflowException('已取消本机转写。');
      final whisper = await _runtime.whisper(progress);
      if (_disposed) throw const CreatorWorkflowException('已取消本机转写。');
      final model = await _runtime.model(progress);
      if (_disposed) {
        throw const CreatorWorkflowException('已取消本机转写。');
      }
      final audio = '${directory.path}/speech.wav';
      progress('正在提取音轨…');
      if (await _run(
              ffmpeg,
              [
                ...ffmpegInput,
                '-map',
                '0:a:0',
                '-vn',
                '-ar',
                '16000',
                '-ac',
                '1',
                '-c:a',
                'pcm_s16le',
                audio
              ],
              const Duration(minutes: 5)) !=
          0) {
        throw const CreatorWorkflowException('没有可读取的音轨，或本机无法解码此文件。');
      }
      progress('正在本机转写语音…');
      if (await _run(
                  whisper,
                  [
                    '-m',
                    File(model).absolute.path,
                    '-f',
                    audio,
                    '-l',
                    'auto',
                    '--prompt',
                    '以下是普通话的句子，请使用简体中文输出。',
                    '-osrt',
                    '-of',
                    base
                  ],
                  const Duration(minutes: 30)) !=
              0 ||
          !await subtitles.exists()) {
        throw const CreatorWorkflowException('本机语音转写失败，请检查模型文件及本机组件。');
      }
      return (cues: await _cues(subtitles), source: 'local_asr');
    } finally {
      await directory.delete(recursive: true);
    }
  }

  Future<List<CreatorSubtitle>> _cues(File file) async {
    if (await file.length() > maxCreatorSubtitleBytes) {
      throw const CreatorWorkflowException('转出的字幕太长，请拆分媒体文件后再试。');
    }
    return parseCreatorSubtitles(await file.readAsString());
  }

  Future<int> _run(
      String executable, List<String> arguments, Duration timeout) async {
    if (_disposed) throw const CreatorWorkflowException('已取消本机转写。');
    final Process process;
    try {
      process = await Process.start(executable, arguments, runInShell: false);
    } on ProcessException {
      throw const CreatorWorkflowException('无法启动本机转写组件，可重试或导入字幕。');
    }
    _process = process;
    if (_disposed) process.kill();
    final drained = Future.wait(
        [process.stdout.drain<void>(), process.stderr.drain<void>()]);
    try {
      final status = await process.exitCode.timeout(timeout);
      await drained;
      if (_disposed) throw const CreatorWorkflowException('已取消本机转写。');
      return status;
    } on TimeoutException {
      process.kill();
      await process.exitCode;
      await drained;
      throw const CreatorWorkflowException('本机转写超时。');
    } finally {
      _process = null;
    }
  }
}
