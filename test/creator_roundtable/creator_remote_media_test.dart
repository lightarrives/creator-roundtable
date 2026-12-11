import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/creator_remote_media.dart';
import 'package:creator_roundtable/pages/local_workspace/services/local_workspace_store.dart';

class _MediaAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  final bytes = [0, 0, 0, 12, ...ascii.encode('ftypisom')];
  final image = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGNgAAAAAgABSK+kcQAAAABJRU5ErkJggg==');

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    if (options.uri.path == '/image') {
      return ResponseBody.fromBytes(image, 200);
    }
    if (options.uri.path == '/caption') {
      return ResponseBody.fromString(
          'WEBVTT\n\n00:00:00.200 --> 00:00:01.500\n作品原有字幕\n', 200);
    }
    if (options.uri.path == '/redirect') {
      return ResponseBody.fromString('', 302, headers: {
        'location': ['https://unrelated.invalid/video'],
      });
    }
    return ResponseBody.fromBytes(
        options.uri.path == '/bad' ? List.filled(12, 0) : bytes, 200);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  test('归档直链 MP4，复用已存文件并能补回丢失的副本', () async {
    final store = await LocalWorkspaceStore.open(
        factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    addTearDown(store.db.close);
    final root =
        await Directory.systemTemp.createTemp('roundtable-media-test-');
    addTearDown(() => root.delete(recursive: true));
    final adapter = _MediaAdapter();
    final media = CreatorRemoteMedia(adapter: adapter);
    addTearDown(media.close);
    final works = [
      {
        'id': '1234567890123456789',
        'title': '可归档',
        'media_url': 'https://v5-dy-ov-experiment.zjcdn.com/video?signature=ephemeral',
        'subtitle_url': 'https://sf1.douyinstatic.com/caption'
      },
      {
        'id': '1234567890123456790',
        'title': '不可信跳转',
        'media_url': 'https://v.douyinvod.com/redirect'
      },
      {
        'id': '1234567890123456791',
        'title': '非视频',
        'media_url': 'https://v.douyinvod.com/bad'
      },
    ];
    final saved =
        await store.importCreatorWorks({'id': 'test', 'name': '测试博主'}, works);

    Future<CreatorMediaReport> archive(List<Map<String, dynamic>> input) =>
        media.archive(
          store: store,
          creatorId: saved.creatorId,
          works: input,
          root: root,
          maxBytes: 64,
          cancel: CancelToken(),
        );
    Future<LocalRow> archivedWork() async =>
        (await store.creatorWorks(saved.creatorId))
            .singleWhere((work) => work['title'] == '可归档');

    expect(await archive(works), (
      archived: 1,
      failed: 2,
      transcripts: 1,
      failedSubtitles: 0,
      images: 0,
      failedImages: 0
    ));
    expect(adapter.requests, hasLength(4));
    expect(
        adapter.requests.every((request) =>
            ['v.douyinvod.com', 'sf1.douyinstatic.com', 'v5-dy-ov-experiment.zjcdn.com']
                .contains(request.uri.host) &&
            request.followRedirects == false &&
            !request.headers.keys.any((key) => key.toLowerCase() == 'cookie')),
        isTrue);
    final row = await archivedWork();
    final metadata = row['metadata'] as String;
    expect(row['transcript'], '作品原有字幕');
    expect(jsonDecode(metadata)['transcript_cues'], [
      {'start_ms': 200, 'end_ms': 1500, 'text': '作品原有字幕'},
    ]);
    expect(metadata, isNot(contains('signature')));
    final path = '${root.path}/media';
    final name = creatorArchivedMediaName(jsonDecode(metadata) as Map)!;
    final file = File('$path/$name');
    expect(await file.readAsBytes(), adapter.bytes);
    expect(await Directory(path).list().length, 1);
    expect(await archive([works.first]), (
      archived: 0,
      failed: 0,
      transcripts: 0,
      failedSubtitles: 0,
      images: 0,
      failedImages: 0
    ));
    expect(adapter.requests, hasLength(4));
    await file.delete();
    expect(await archive([works.first]), (
      archived: 1,
      failed: 0,
      transcripts: 0,
      failedSubtitles: 0,
      images: 0,
      failedImages: 0
    ));
    final repaired = await archivedWork();
    expect(repaired['source_version'], row['source_version']);
    expect(await Directory(path).list().length, 1);
  });

  test('图文只归档有效图片，副本丢失可恢复并保持证据版本', () async {
    final store = await LocalWorkspaceStore.open(
        factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    addTearDown(store.db.close);
    final root =
        await Directory.systemTemp.createTemp('roundtable-image-test-');
    addTearDown(() => root.delete(recursive: true));
    final adapter = _MediaAdapter();
    final media = CreatorRemoteMedia(adapter: adapter);
    addTearDown(media.close);
    const source = 'https://p3.douyinpic.com/image';
    final works = [
      {
        'id': '1234567890123456789',
        'title': '图文',
        'images': [source, 'https://p3.douyinpic.com/bad']
      },
    ];
    final archived = await store.importCreatorWorks({'id': 'test'}, works);
    Future<CreatorMediaReport> archive() => media.archive(
          store: store,
          creatorId: archived.creatorId,
          works: works,
          root: root,
          maxBytes: 64,
          cancel: CancelToken(),
        );
    Future<LocalRow> work() async =>
        (await store.creatorWorks(archived.creatorId)).single;
    final report = await archive();
    expect(report.images, 1);
    expect(report.failedImages, 1);
    final row = await work();
    final metadata = jsonDecode(row['metadata'] as String) as Map;
    final first = creatorArchivedImageName(metadata, 0, source)!;
    expect(creatorArchivedImageName(metadata, 1, source), isNull);
    expect(creatorArchivedImageName(metadata, 0, '$source?changed'), isNull);
    final file = File('${root.path}/images/$first');
    expect(await file.readAsBytes(), adapter.image);
    expect((await archive()).images, 0);
    await file.delete();
    expect((await archive()).images, 1);
    expect((await work())['source_version'], row['source_version']);
  });

  test('恢复时先归档第一条再请求下一条地址，暂停后跳过已落盘的媒体', () async {
    final store = await LocalWorkspaceStore.open(
        factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    addTearDown(store.db.close);
    final root = await Directory.systemTemp.createTemp('roundtable-resume-lazy-');
    addTearDown(() => root.delete(recursive: true));
    final adapter = _MediaAdapter();
    final media = CreatorRemoteMedia(adapter: adapter);
    addTearDown(media.close);
    const first = '1234567890123456781';
    const second = '1234567890123456782';
    final (:creatorId, added: _) = await store.importCreatorWorks({'id': 'test'}, [
      {'id': first, 'published_at': 2}, {'id': second, 'published_at': 1},
    ]);
    final events = <String>[];
    final token = CancelToken();
    Map<String, dynamic> resolved(String id) => {'id': id,
      'media_url': 'https://v26.douyinvod.com/video$id'};
    final firstRun = await media.archive(store: store, creatorId: creatorId,
        works: [for (final id in [first, second]) {'id': id, 'restore_media': true}],
        root: root, cancel: token,
        resolveWork: (id) async { events.add('读$id'); return resolved(id); },
        onVideoReady: (id) { events.add('已保存$id'); token.cancel(); });
    expect(firstRun.archived, 1);
    expect(events, ['读$first', '已保存$first']);
    events.clear();
    final secondRun = await media.archive(store: store, creatorId: creatorId,
        works: [{'id': second, 'restore_media': true}], root: root, cancel: CancelToken(),
        resolveWork: (id) async { events.add('读$id'); return resolved(id); },
        onVideoReady: (id) => events.add('已保存$id'));
    expect(secondRun.archived, 1);
    expect(events, ['读$second', '已保存$second']);
  });

  test('下载期间暂停后，继续只下载尚未落盘的媒体', () async {
    final store = await LocalWorkspaceStore.open(
        factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    addTearDown(store.db.close);
    final root =
        await Directory.systemTemp.createTemp('roundtable-media-resume-');
    addTearDown(() => root.delete(recursive: true));
    final adapter = _MediaAdapter();
    final archiver = CreatorRemoteMedia(adapter: adapter);
    addTearDown(archiver.close);
    final works = [
      for (final number in [1, 2])
        {
          'id': '123456789012345678$number',
          'title': '视频$number',
          'media_url': 'https://v26.douyinvod.com/video$number'
        },
    ];
    final (:creatorId, added: _) =
        await store.importCreatorWorks({'id': 'test'}, works);
    Future<CreatorMediaReport> archive(CancelToken cancel,
            {void Function(String)? onReady}) =>
        archiver.archive(
            store: store,
            creatorId: creatorId,
            works: works,
            root: root,
            cancel: cancel,
            onVideoReady: onReady);
    final token = CancelToken();
    expect((await archive(token, onReady: (_) => token.cancel())).archived, 1);
    final first = adapter.requests.single.uri.path;
    adapter.requests.clear();
    expect((await archive(CancelToken())).archived, 1);
    expect(adapter.requests.single.uri.path, isNot(first));
    expect(
        (await store.creatorWorks(creatorId)).where((row) =>
            creatorArchivedMediaName(
                jsonDecode(row['metadata'] as String) as Map) !=
            null),
        hasLength(2));
  });

  test('视频归档成功后立即触发 onVideoReady，重复同步命中本地缓存也会触发', () async {
    final store = await LocalWorkspaceStore.open(
        factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    addTearDown(store.db.close);
    final root =
        await Directory.systemTemp.createTemp('roundtable-ready-test-');
    addTearDown(() => root.delete(recursive: true));
    final adapter = _MediaAdapter();
    final media = CreatorRemoteMedia(adapter: adapter);
    addTearDown(media.close);
    final works = [
      {
        'id': '1234567890123456781',
        'title': '视频1',
        'media_url': 'https://v26.douyinvod.com/ok',
      },
      {
        'id': '1234567890123456782',
        'title': '视频2',
        'media_url': 'https://v26.douyinvod.com/ok',
      },
    ];
    final archived = await store.importCreatorWorks({'id': 'test'}, works);
    final events = <String>[];
    final processed = <int>[];
    final firstReport = await media.archive(
      store: store,
      creatorId: archived.creatorId,
      works: works,
      root: root,
      maxBytes: 64,
      cancel: CancelToken(),
      onWork: (current, _) => events.add('work:$current'),
      onVideoReady: (sourceWorkId) => events.add('ready:$sourceWorkId'),
      onWorkProcessed: processed.add,
    );
    expect(firstReport.archived, 2);
    expect(processed, [1, 2]);
    // 第一条视频下载完后应立刻触发 ready，而不是等第二条下载完才触发
    expect(events, hasLength(4));
    expect(events[0], 'work:1');
    expect(events[1], startsWith('ready:'));
    expect(events[2], 'work:2');
    expect(events[3], startsWith('ready:'));
    expect(
      {events[1], events[3]},
      {'ready:1234567890123456781', 'ready:1234567890123456782'},
    );

    final cachedReady = <String>[];
    processed.clear();
    final secondReport = await media.archive(
      store: store,
      creatorId: archived.creatorId,
      works: works,
      root: root,
      maxBytes: 64,
      cancel: CancelToken(),
      onVideoReady: cachedReady.add,
      onWorkProcessed: processed.add,
    );
    expect(secondReport.archived, 0);
    expect(processed, [1, 2]);
    expect(
      cachedReady.toSet(),
      {'1234567890123456781', '1234567890123456782'},
    );
  });
}
