import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/creator_expert_workflow.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/creator_media_transcriber.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/creator_transcription_runtime.dart';

import 'package:creator_roundtable/pages/local_workspace/services/local_workspace_store.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  final ffmpeg = Platform.environment['ROUNDTABLE_TEST_FFMPEG'];
  final model = Platform.environment['ROUNDTABLE_TEST_WHISPER_MODEL'];
  final speech = Platform.environment['ROUNDTABLE_TEST_SPEECH'];
  final whisper = Platform.environment['ROUNDTABLE_TEST_WHISPER_CLI'];
  CreatorMediaTranscriber transcriber({bool failModel = false}) =>
      CreatorMediaTranscriber(
        runtime: _FixtureRuntime(ffmpeg!, whisper, failModel ? null : model),
      );
  test('空缓存自动下载组件和模型，转写后再次使用缓存', () async {
    final directory =
        await Directory.systemTemp.createTemp('roundtable-asr-install-');
    addTearDown(() => directory.delete(recursive: true));
    final runtime = CreatorTranscriptionRuntime(supportDirectory: directory);
    final service = CreatorMediaTranscriber(runtime: runtime);
    addTearDown(service.dispose);
    final progress = <String>[];
    final result =
        await service.transcribe(media: speech!, progress: progress.add);
    expect(result.source, 'local_asr');
    expect(result.cues.map((cue) => cue.text).join(' ').toLowerCase(),
        contains('country'));
    expect(
        progress.where((message) => message.startsWith('正在校验')), hasLength(3));
    progress.clear();
    await runtime.ffmpeg(progress.add);
    await runtime.whisper(progress.add);
    await runtime.model(progress.add);
    expect(progress, isEmpty);
  },
      timeout: const Timeout(Duration(minutes: 12)),
      skip: Platform.environment['ROUNDTABLE_TEST_MANAGED_RUNTIME'] != '1' ||
              speech == null
          ? 'Enable the real runtime downloads and provide the JFK sample'
          : false);

  test('无字幕语音使用真实 whisper.cpp 转写并保留时标', () async {
    final service = transcriber();
    addTearDown(service.dispose);
    final result = await service.transcribe(media: speech!, progress: (_) {});
    expect(result.source, 'local_asr');
    expect(result.cues.every((cue) => cue.endMs > cue.startMs), isTrue);
    final content = result.cues.map((cue) => cue.text).join(' ').toLowerCase();
    expect(content, contains('country'));
  },
      skip: ffmpeg == null || whisper == null || model == null || speech == null
          ? 'Provide the official whisper.cpp test model and JFK sample'
          : false);
  test('自动转写归档音频，逐字稿绑定当前归档文件且重复执行跳过', () async {
    final store = await LocalWorkspaceStore.open(
        factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    addTearDown(store.db.close);
    final root = await Directory.systemTemp.createTemp('roundtable-local-asr-');
    addTearDown(() => root.delete(recursive: true));
    const id = '1234567890123456789';
    const name = '01010101-0101-0101-0101-010101010101.m4a';
    final media = Directory('${root.path}/media');
    await media.create();
    final generated = await Process.run(ffmpeg!, [
      '-nostdin',
      '-loglevel',
      'error',
      '-i',
      speech!,
      '-c:a',
      'aac',
      '${media.path}/$name',
    ]);
    expect(generated.exitCode, 0, reason: generated.stderr.toString());
    final creator = await store.importCreatorWorks(
      {'id': 'test'},
      [
        {'id': id, 'title': '带语音的归档'}
      ],
    );
    Future<LocalRow> row() async =>
        (await store.creatorWorks(creator.creatorId)).single;
    final work = await row();
    await store.saveCreatorMedia(
      workId: work['id'] as String,
      sourceVersion: work['source_version'] as int,
      fileName: name,
      digest: 'sample',
    );
    final service = transcriber();
    addTearDown(service.dispose);
    Future<({int saved, int failed, String? failureReason})> transcribe(
            CreatorMediaTranscriber transcriber) =>
        transcriber.transcribeArchivedWorks(
          store: store,
          creatorId: creator.creatorId,
          workIds: {id},
          root: root,
          progress: (_) {},
        );
    final unavailable = transcriber(failModel: true);
    addTearDown(unavailable.dispose);
    final missing = await transcribe(unavailable);
    expect(missing.failed, 1);
    expect(missing.saved, 0);
    expect(missing.failureReason, '测试模型不可用。');
    expect((await row())['transcript'], isEmpty);
    expect(await File('${media.path}/$name').exists(), isTrue);
    expect(
        await transcribe(service), (saved: 1, failed: 0, failureReason: null));
    final after = await row();
    expect((after['transcript'] as String).toLowerCase(), contains('country'));
    final metadata = jsonDecode(after['metadata'] as String) as Map;
    expect(metadata['transcript_source'], 'local_asr');
    expect(metadata['transcript_media_file'], name);
    expect(metadata['transcript_cues'], isNotEmpty);
    expect(
        await transcribe(service), (saved: 0, failed: 0, failureReason: null));
    expect(await row(), after);
  },
      skip: ffmpeg == null || whisper == null || model == null || speech == null
          ? 'Provide FFmpeg, the official whisper.cpp test model and JFK sample'
          : false);

  test('从真实视频容器提取内嵌字幕，保留时间码', () async {
    final directory =
        await Directory.systemTemp.createTemp('roundtable-media-test-');
    addTearDown(() => directory.delete(recursive: true));
    final subtitle = File('${directory.path}/test.srt');
    await subtitle.writeAsString('1\n00:00:00,200 --> 00:00:01,500\n先核对已有支出\n');
    final video = '${directory.path}/test.mkv';
    final generated = await Process.run(ffmpeg!, [
      '-nostdin',
      '-loglevel',
      'error',
      '-f',
      'lavfi',
      '-i',
      'color=s=40x40:d=2',
      '-i',
      subtitle.path,
      '-c:v',
      'mpeg4',
      '-c:s',
      'srt',
      video,
    ]);
    expect(generated.exitCode, 0, reason: generated.stderr.toString());
    final service = transcriber();
    addTearDown(service.dispose);
    final result = await service.transcribe(
      media: video,
      progress: (_) {},
    );
    expect(result.source, 'embedded_subtitle');
    expect(result.cues.single, (startMs: 200, endMs: 1500, text: '先核对已有支出'));
  },
      skip: ffmpeg == null
          ? 'Set ROUNDTABLE_TEST_FFMPEG to enable native FFmpeg test'
          : false);

  test('归档期间不显示转写总量，归档完成后固定总数并按视频统计重试', () {
    final progress = CreatorTranscriptionProgress();
    expect(progress.message, isNull);
    progress.start('first');
    expect(progress.message, '正在转写第 1 个视频，已保存 0 份逐字稿');
    progress.finish('first', true);
    progress.start('second');
    expect(progress.message, '正在转写第 2 个视频，已保存 1 份逐字稿');
    progress.finish('second', false);
    progress.start('third');
    progress.plan(['second', 'third', 'fourth']);
    expect(progress.message, '正在转写 · 已处理 2 / 4 个视频，已保存 1 份逐字稿，1 个失败');
    expect(progress.fractionCompleted, 0.5);
    progress.finish('third', true);
    progress.start('second');
    progress.finish('second', true);
    expect(progress.message, '转写 已处理 3 / 4 个视频，已保存 3 份逐字稿');
    progress.start('fourth');
    progress.finish('fourth', true);
    expect(progress.message, '转写 已处理 4 / 4 个视频，已保存 4 份逐字稿');
  });

  test('待转写范围只包含有本地文件且尚无逐字稿的视频', () async {
    final store = await LocalWorkspaceStore.open(
        factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    addTearDown(store.db.close);
    final root = await Directory.systemTemp
        .createTemp('roundtable-transcription-count-');
    addTearDown(() => root.delete(recursive: true));
    final media = await Directory('${root.path}/media').create();
    final ids = [for (var i = 1; i <= 4; i++) '123456789012345678$i'];
    final creator = await store.importCreatorWorks({
      'id': 'test'
    }, [
      for (final id in ids) {'id': id, 'title': '作品$id'},
    ]);
    final rows = {
      for (final row in await store.creatorWorks(creator.creatorId))
        row['source_work_id']: row
    };
    for (final (index, id) in ids.take(3).indexed) {
      final row = rows[id]!;
      final filename = '01010101-0101-0101-0101-01010101010$index.mp4';
      if (index != 2) await File('${media.path}/$filename').create();
      await store.saveCreatorMedia(
          workId: row['id'] as String,
          sourceVersion: row['source_version'] as int,
          fileName: filename,
          digest: id);
    }
    final completed = (await store.creatorWorks(creator.creatorId))
        .singleWhere((row) => row['source_work_id'] == ids[1]);
    await store.saveCreatorTranscript(
        workId: completed['id'] as String,
        sourceVersion: completed['source_version'] as int,
        transcript: '已有平台字幕',
        cues: const [],
        source: 'platform_subtitle');
    final transcriber = CreatorMediaTranscriber();
    addTearDown(transcriber.dispose);
    expect(
        await transcriber.pendingWorkIds(
            store: store,
            creatorId: creator.creatorId,
            root: root,
            fallbackRoots: const []),
        [ids.first]);
  });

  test('formatBatchProgress 合并单条视频转写子步骤为一条，且不污染模型下载提示', () {
    expect(
      CreatorMediaTranscriber.formatBatchProgress(3, 18, '正在检查媒体中的字幕…'),
      '正在转写第 3/18 个视频…',
    );
    expect(
      CreatorMediaTranscriber.formatBatchProgress(3, 18, '正在提取音轨…'),
      '正在转写第 3/18 个视频…',
    );
    expect(
      CreatorMediaTranscriber.formatBatchProgress(3, 18, '正在本机转写语音…'),
      '正在转写第 3/18 个视频…',
    );
    expect(
      CreatorMediaTranscriber.formatBatchProgress(
          3, 18, '正在下载本机多语种语音识别模型（51%）'),
      '正在下载本机多语种语音识别模型（51%）',
    );
    expect(
      CreatorMediaTranscriber.formatBatchProgress(3, 18, '正在准备本机多语种语音识别模型…'),
      '正在准备本机多语种语音识别模型…',
    );
  });
}

class _FixtureRuntime extends CreatorTranscriptionRuntime {
  _FixtureRuntime(this.ffmpegPath, this.whisperPath, this.modelPath);

  final String ffmpegPath;
  final String? whisperPath;
  final String? modelPath;

  @override
  Future<String> ffmpeg(void Function(String) progress) async => ffmpegPath;

  @override
  Future<String> whisper(void Function(String) progress) async => whisperPath!;

  @override
  Future<String> model(void Function(String) progress) async =>
      modelPath ?? (throw const CreatorWorkflowException('测试模型不可用。'));
}
