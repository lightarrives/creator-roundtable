import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' show Cookie;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zhiban_ui/widgets/ui_icon_button.dart';
import 'package:zhiban_ui/widgets/ui_input.dart';
import 'package:zhiban_ui/widgets/ui_sheet_header.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:creator_roundtable/config/client_assets.dart';
import 'package:creator_roundtable/widgets/ui/ui_network_image.dart';
import 'package:creator_roundtable/pages/creator_roundtable/creator_asset_dialog.dart';
import 'package:creator_roundtable/pages/creator_roundtable/creator_import_feedback.dart';
import 'package:creator_roundtable/pages/creator_roundtable/creator_roundtable_chat.dart';
import 'package:creator_roundtable/pages/creator_roundtable/creator_roundtable_page.dart';
import 'package:creator_roundtable/pages/creator_roundtable/creator_roundtable_style.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/creator_asset_workflow.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/creator_expert_workflow.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/creator_remote_media.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/creator_seat_portrait.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/douyin_creator_runtime.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/douyin_creator_service.dart';
import 'package:creator_roundtable/app/roundtable_app.dart';
import 'package:creator_roundtable/pages/local_workspace/local_workspace_controller.dart';
import 'package:creator_roundtable/pages/local_workspace/services/local_workspace_store.dart';
import 'package:creator_roundtable/pages/local_workspace/services/local_model_client.dart';
import 'package:creator_roundtable/pages/model_service/models/ai_endpoint_type.dart';
import 'package:creator_roundtable/pages/model_service/models/ai_model_config.dart';
import 'package:creator_roundtable/pages/model_service/models/ai_provider_config.dart';
import 'package:creator_roundtable/pages/model_service/providers/model_service_providers.dart';
import 'package:creator_roundtable/pages/model_service/services/model_catalog_loader.dart';
import 'package:creator_roundtable/pages/model_service/services/model_service_store.dart';
import 'package:zhiban_ui/widgets/ui_select.dart';

class _RoundtableStore extends Fake implements LocalWorkspaceStore {
  _RoundtableStore(this.creators, this.works, this.assets);
  final List<LocalRow> creators;
  final List<LocalRow>? works;
  final List<LocalRow> assets;
  final Map<String, List<Map<String, Object?>>> _activityLogs = {};

  @override
  Future<void> saveCreatorActivityLogs(
    String creatorId,
    List<Map<String, Object?>> logs, {
    int maxEntries = 200,
  }) async {
    _activityLogs[creatorId] = logs.length > maxEntries
        ? logs.sublist(logs.length - maxEntries)
        : List<Map<String, Object?>>.from(logs);
  }

  @override
  Future<List<Map<String, Object?>>> loadCreatorActivityLogs(
          String creatorId) async =>
      _activityLogs[creatorId] ?? const [];

  @override
  Future<Map<String, List<Map<String, Object?>>>>
      loadAllCreatorActivityLogs() async =>
          Map<String, List<Map<String, Object?>>>.from(_activityLogs);

  @override
  Future<List<LocalRow>> creatorProfiles() async => creators;

  @override
  Future<List<LocalRow>> creatorAssets() async => assets;

  @override
  Future<LocalRow?> lastResumableCreatorAssetJob(String kind) async => null;

  @override
  Future<LocalRow?> latestCreatorExpert(String creatorId) async => null;

  @override
  Future<LocalRow?> lastCreatorExpertJob(String creatorId) async => null;

  @override
  Future<LocalRow?> nextQueuedCreatorExpertJob() async => null;

  @override
  Future<LocalRow?> lastResumableCreatorSyncJob(String creatorId) async => null;

  final importJobs = <String, LocalRow>{};

  @override
  Future<LocalRow?> lastResumableCreatorImport(String creatorId) async {
    final job = importJobs[creatorId];
    return const {'paused', 'interrupted', 'failed'}.contains(job?['status'])
        ? job
        : null;
  }

  @override
  Future<({String creatorId, String jobId})> beginCreatorImport(
      Map<String, dynamic> author,
      List<Map<String, dynamic>> works,
      Map<String, Object?> checkpoint,
      {required bool fullProfile,
      String? adoptSyncJob}) async {
    final saved = await importCreatorWorks(author, works);
    final id = saved.creatorId;
    importJobs[id] = {
      'id': id,
      'status': 'running',
      'stage': checkpoint['next_cursor'] == null ? 'downloading' : 'saving',
      'request_payload': jsonEncode({'full_profile': fullProfile}),
      'result_payload': jsonEncode(checkpoint),
    };
    return (creatorId: id, jobId: id);
  }

  @override
  Future<void> resumeCreatorImport(String jobId) async {
    importJobs[jobId] = {
      ...importJobs[jobId]!,
      'status': 'running',
      'error': null
    };
  }

  @override
  Future<void> saveCreatorImportPage(String jobId, Map<String, dynamic> author,
      List<Map<String, dynamic>> works, Map<String, Object?> checkpoint) async {
    await importCreatorWorks(author, works);
    importJobs[jobId] = {
      ...importJobs[jobId]!,
      'stage': checkpoint['next_cursor'] == null ? 'downloading' : 'saving',
      'result_payload': jsonEncode(checkpoint),
    };
  }

  @override
  Future<void> updateCreatorImport(String jobId,
      {String? stage, String? status, String? error}) async {
    importJobs[jobId] = {
      ...importJobs[jobId]!,
      if (stage != null) 'stage': stage,
      if (status != null) 'status': status,
      'error': error,
    };
  }

  @override
  Future<List<LocalRow>> creatorWorks(String creatorId) async =>
      works ??
      [
        {
          'id': 'first',
          'title': '测试作品',
          'likes': 2,
          'comments': 0,
          'collects': 0,
          'source_url': 'https://www.douyin.com/video/1234567890123456789'
        },
        {
          'id': 'second',
          'title': '第二条作品',
          'likes': 3,
          'comments': 1,
          'collects': 0,
          'transcript': '第二条作品的逐字稿',
          'source_url': 'https://www.douyin.com/video/1234567890123456790'
        },
      ];
}

class _PublishedRoundtableStore extends _RoundtableStore {
  _PublishedRoundtableStore(List<LocalRow> works)
      : super(
            [
              {'id': 'a', 'name': '测试博主', 'channel': 'douyin', 'work_count': 2}
            ],
            works,
            []);

  @override
  Future<LocalRow?> latestCreatorExpert(String creatorId) async => {
        'id': creatorId,
        'name': '测试博主',
        'version': 1,
        'content': '{"methods":[]}',
        'evidence': jsonEncode(creatorEvidence(works!)),
      };
}

class _RoundtableDraftStore extends _RoundtableStore {
  _RoundtableDraftStore(
      [List<LocalRow> creators = const [
        {'id': 'a', 'name': '测试博主'}
      ]])
      : super(creators, null, []);

  @override
  Future<List<LocalRow>> roundtableChats() async => [];

  @override
  Future<LocalRow?> latestCreatorExpert(String creatorId) async =>
      {'id': creatorId, 'version': 1};
}

class _RunningSyncStore extends _RoundtableStore {
  _RunningSyncStore([List<LocalRow>? works])
      : super(
            [
              {
                'id': 'a',
                'channel': 'douyin',
                'source_account_id': 'author',
                'name': '后台同步博主',
              },
            ],
            works,
            []);

  int started = 0;
  Object? failure;

  @override
  Future<String> beginCreatorSyncJob(
    String creatorId, {
    required int? latest,
    required String? model,
    String? resumeId,
  }) async {
    started++;
    return 'active-job';
  }

  @override
  Future<void> checkpointCreatorSyncJob(
      String id, Map<String, Object?> checkpoint) async {}

  @override
  Future<({String creatorId, int added})> importCreatorWorks(
      Map<String, dynamic> author, List<Map<String, dynamic>> works,
      {String channel = 'douyin', String? syncJobId}) async {
    return (creatorId: 'a', added: works.length);
  }

  @override
  Future<void> failCreatorJob(String id, String message) async {
    failure = (id, message);
  }
}

class _QueuedSyncStore extends _RunningSyncStore {
  _QueuedSyncStore() {
    creators.add({
      'id': 'b',
      'channel': 'douyin',
      'source_account_id': 'original',
      'name': '正在蒸馏的博主',
    });
  }

  LocalRow? task;

  @override
  Future<List<LocalRow>> creatorWorks(String creatorId) async => [
        {
          'id': 'work-$creatorId',
          'creator_id': creatorId,
          'source_work_id': '1234567890123456789',
          'title': '取证作品',
          'source_url': 'https://www.douyin.com/video/1234567890123456789',
          'source_version': 1,
          'metadata': '{"article_body":"先核对原始收据，再确认已付费用。"}',
        }
      ];

  @override
  Future<String> beginCreatorExpertJob(String creatorId,
      Map<String, Object> model, List<Map<String, Object>> evidence,
      {bool fromSync = false,
      LocalRow? creatorIdentity,
      bool queued = false}) async {
    expect(creatorId, 'a');
    expect(queued, isTrue);
    expect(fromSync, isTrue);
    task = {
      'id': 'queued-job',
      'status': 'queued',
      'model_snapshot': jsonEncode(model),
      'source_snapshot': jsonEncode(evidence),
      'request_payload': jsonEncode({
        'creator_ids': [creatorId],
        'trigger': 'work-sync',
        'creator_identity': creatorIdentity,
      }),
      'result_payload': '{}',
    };
    return 'queued-job';
  }

  @override
  Future<LocalRow?> nextQueuedCreatorExpertJob() async =>
      task?['status'] == 'queued' ? task : null;

  @override
  Future<LocalRow?> lastCreatorExpertJob(String creatorId) async =>
      creatorId == 'a' ? task : null;

  @override
  Future<void> resumeCreatorExpertJob(String id) async {
    expect(id, 'queued-job');
    task = {...task!, 'status': 'running'};
  }

  @override
  Future<void> failCreatorJob(String id, String message) async {
    expect(id, 'queued-job');
    task = {...task!, 'status': 'failed', 'error': message};
  }
}

class _QueuedSyncCredentials extends Fake implements ModelServiceStore {
  final active = Completer<String?>();
  int requested = 0;

  @override
  Future<bool> hasApiKey(String providerId) async => true;

  @override
  Future<String?> getApiKey(String providerId) async {
    expect(providerId, 'test');
    return ++requested == 1 ? active.future : null;
  }
}

class _ParallelPortraitCredentials extends Fake implements ModelServiceStore {
  final active = Completer<String?>();

  @override
  Future<bool> hasApiKey(String providerId) async => true;

  @override
  Future<String?> getApiKey(String providerId) async {
    if (providerId == 'images') return 'test-image-key';
    return active.future;
  }
}

class _WaitingSyncAdapter extends DouyinCreatorService {
  final request = Completer<Map<String, dynamic>>();
  final nextRequest = Completer<Map<String, dynamic>>();
  int reads = 0;

  @override
  Future<Map<String, dynamic>> readAuthorPage({
    required String cookie,
    required String authorId,
    required int cursor,
    int count = 20,
    required void Function(String) onStatus,
  }) {
    reads++;
    onStatus('正在读取公开作品…');
    return cursor == 0 ? request.future : nextRequest.future;
  }

  @override
  void close() {
    if (reads == 0) return;
    final current = reads == 1 ? request : nextRequest;
    if (!current.isCompleted) {
      current.completeError(const DouyinCreatorException('连接已关闭'));
    }
  }
}

class _WaitingCaptionAdapter implements HttpClientAdapter {
  final secondRequest = Completer<ResponseBody>();
  bool requestedSecond = false;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream,
      Future<void>? cancelFuture) async {
    if (options.uri.path == '/second') {
      requestedSecond = true;
      return secondRequest.future;
    }
    return ResponseBody.fromString(
        'WEBVTT\n\n00:00:00.200 --> 00:00:01.500\n第一条新保存的逐字稿\n', 200);
  }

  @override
  void close({bool force = false}) {}
}

class _TranscriptSyncStore extends _RunningSyncStore {
  _TranscriptSyncStore() : super([
    for (var i = 1; i <= 2; i++) {
      'id': 'work-$i', 'source_work_id': '10000000000$i', 'source_version': 1,
      'title': '视频 $i', 'transcript': '', 'metadata': '{}', 'channel': 'douyin',
    },
  ]);

  @override
  Future<List<LocalRow>> creatorWorks(String creatorId) async =>
      List<LocalRow>.of(works!);

  @override
  Future<void> saveCreatorTranscript({required String workId, required int sourceVersion,
      required String transcript, required List<Map<String, Object>> cues,
      String source = 'local_subtitle', String? archivedMedia}) async {
    final rows = works!;
    final index = rows.indexWhere((row) => row['id'] == workId);
    rows[index] = {...rows[index], 'transcript': transcript};
  }
}

class _PendingSyncStore extends _RoundtableStore {
  _PendingSyncStore()
      : super(
            const [
              {
                'id': 'a',
                'channel': 'douyin',
                'source_account_id': 'author',
                'name': '断点博主',
              },
            ],
            null,
            []);

  @override
  Future<LocalRow?> lastResumableCreatorSyncJob(String creatorId) async => {
        'id': 'job',
        'status': 'interrupted',
        'request_payload': '{"creator_id":"a","latest":7}',
        'result_payload':
            '{"author_id":"author","next_cursor":3,"cursors":[0],"works":{}}',
      };
}

class _AssetResumeStore extends _RoundtableStore {
  _AssetResumeStore() : super([], [], []);

  bool resumed = false;
  Map<String, Object>? candidate, draft;
  String? publishedFile, failure;

  @override
  Future<LocalRow?> lastResumableCreatorAssetJob(String kind) async => {
        'id': 'asset-original',
        'stage': draft != null
            ? 'render'
            : candidate != null
                ? 'review'
                : 'generate_review',
        'model_snapshot':
            '{"provider_id":"original","model_id":"model-original"}',
        'source_snapshot': '[{"expert_id":"author","version":1,"name":"原名"}]',
        'request_payload': '{"title":"原任务名称"}',
        if (draft != null || candidate != null)
          'result_payload': jsonEncode(draft ?? candidate),
      };

  @override
  Future<LocalRow?> publishedCreatorExpertVersion(
      String creatorId, int version) async {
    expect(creatorId, 'author');
    expect(version, 1);
    return {
      'id': 'author',
      'version': version,
      'name': '当前名称',
      'content':
          '{"methods":[{"id":"old","steps":[{"evidence_ids":["old-evidence"]}]}]}',
      'evidence':
          '[{"id":"old-evidence","text":"冻结原文","url":"https://www.douyin.com/video/1234567890123456789","start_ms":10,"end_ms":200}]',
    };
  }

  @override
  Future<void> resumeCreatorAssetJob(String id, String kind) async {
    expect(id, 'asset-original');
    expect(kind, 'web');
    resumed = true;
  }

  @override
  Future<void> checkpointCreatorAssetCandidate(
      String id, String kind, Map<String, Object> value) async {
    expect(id, 'asset-original');
    expect(kind, 'web');
    expect(candidate, isNull);
    candidate = value;
  }

  @override
  Future<void> checkpointCreatorAssetJob(
      String id, String kind, Map<String, Object> draft) async {
    expect(id, 'asset-original');
    expect(kind, 'web');
    this.draft = draft;
  }

  @override
  Future<void> saveCreatorAsset({
    required String id,
    required String kind,
    required String title,
    required String fileName,
    required Map<String, Object> model,
    required List<LocalRow> sources,
    String? jobId,
  }) async {
    expect(id, 'asset-original');
    expect(jobId, id);
    expect(title, '原任务名称');
    expect(model['model_id'], 'model-original');
    expect(sources.first, {'expert_id': 'author', 'version': 1, 'name': '原名'});
    expect(sources.last['id'], 'old-evidence');
    publishedFile = fileName;
  }

  @override
  Future<void> failCreatorJob(String id, String message) async {
    failure = message;
  }
}

class _NewAssetStore extends _RoundtableStore {
  _NewAssetStore() : super([], [], []);

  String? savedFileName;

  @override
  Future<String> beginCreatorAssetJob(
    String kind,
    String title,
    Map<String, Object> model,
    List<LocalRow> sources,
  ) async =>
      'asset-new';

  @override
  Future<void> checkpointCreatorAssetCandidate(
      String id, String kind, Map<String, Object> value) async {}

  @override
  Future<void> checkpointCreatorAssetJob(
      String id, String kind, Map<String, Object> draft) async {}

  @override
  Future<void> saveCreatorAsset({
    required String id,
    required String kind,
    required String title,
    required String fileName,
    required Map<String, Object> model,
    required List<LocalRow> sources,
    String? jobId,
  }) async {
    savedFileName = fileName;
  }

  @override
  Future<void> failCreatorJob(String id, String message) async {}
}

class _ExpertRecoveryStore extends _RoundtableStore {
  _ExpertRecoveryStore(
    LocalRow work, {
    LocalRow? archivedWork,
    this.responseDetails,
    this.jobStatus = 'failed',
    this.jobError,
  }) : super(
          [
            {'id': 'a', 'name': '专家恢复样本', 'channel': 'douyin'},
          ],
          [work, if (archivedWork != null) archivedWork],
          [],
        );

  final Map<String, Object>? responseDetails;
  final String jobStatus;
  final String? jobError;

  @override
  Future<LocalRow?> lastCreatorExpertJob(String creatorId) async => {
        'status': jobStatus,
        'source_snapshot': jsonEncode(creatorEvidence(works!)),
        'request_payload': jsonEncode({'trigger': 'work-sync'}),
        'error': jobError ??
            (responseDetails == null ? '模型服务暂不可用' : '模型没有返回有效的结构化结果。'),
        if (responseDetails != null)
          'result_payload':
              jsonEncode({'model_response_error': responseDetails}),
      };
}

class _ImportStore extends _RoundtableStore {
  _ImportStore() : super([], [], []);

  @override
  Future<({String creatorId, int added})> importCreatorWorks(
    Map<String, dynamic> author,
    List<Map<String, dynamic>> incoming, {
    String channel = 'douyin',
    String? syncJobId,
  }) async {
    if (creators.isEmpty) {
      creators.add({
        'id': 'a',
        'name': author['name'],
        'source_account_id': author['id'],
        'avatar_url': author['avatar'],
        'work_count': incoming.length,
        'channel': channel,
      });
    }
    works!.addAll(incoming.map((work) => <String, Object?>{...work}));
    return (creatorId: 'a', added: incoming.length);
  }
}

class _ProfileImportStore extends _ImportStore {
  _ProfileImportStore({this.pendingSyncJob});
  final LocalRow? pendingSyncJob;
  final checkpoints = <Map<String, Object?>>[];
  String? adoptedSyncJob;

  @override
  Future<LocalRow?> lastResumableCreatorSyncJob(String creatorId) async =>
      pendingSyncJob;

  @override
  Future<({String creatorId, String jobId})> beginCreatorImport(
      Map<String, dynamic> author,
      List<Map<String, dynamic>> works,
      Map<String, Object?> checkpoint,
      {required bool fullProfile,
      String? adoptSyncJob}) {
    adoptedSyncJob = adoptSyncJob;
    checkpoints.add(checkpoint);
    return super.beginCreatorImport(author, works, checkpoint,
        fullProfile: fullProfile, adoptSyncJob: adoptSyncJob);
  }

  @override
  Future<void> saveCreatorImportPage(String jobId, Map<String, dynamic> author,
      List<Map<String, dynamic>> works, Map<String, Object?> checkpoint) {
    checkpoints.add(checkpoint);
    return super.saveCreatorImportPage(jobId, author, works, checkpoint);
  }
}

class _ProfileImportAdapter extends DouyinCreatorService {
  final fetchedCursors = <int>[];

  @override
  Future<Map<String, dynamic>> read({
    required String cookie,
    required String link,
    required DouyinReadProgress onStatus,
  }) async {
    expect(link, 'https://v.douyin.com/VJEKll0I_Co/');
    return {
      'author': {
        'id': 'MS4wLjABAAAA9mmcPZPaFIqlaHXNroR0LZ2fzmQIgqEg8dk9StS-YYM',
        'name': '主页测试博主',
        'works': 25,
      },
      'posts': [
        {
          'id': '100000000001',
          'title': '第一页作品',
          'published_at': 20,
        },
      ],
      'next_cursor': 20,
    };
  }

  @override
  Future<Map<String, dynamic>> readAuthorPage({
    required String cookie,
    required String authorId,
    required int cursor,
    int count = 20,
    required void Function(String) onStatus,
  }) async {
    fetchedCursors.add(cursor);
    return {
      'author': {'id': authorId, 'profile_complete': false},
      'posts': [
        {
          'id': '100000000002',
          'title': '第二页作品',
          'published_at': 10,
        },
      ],
      'next_cursor': null,
    };
  }
}

class _PausedImportStore extends _ImportStore {
  final worksReady = Completer<void>();

  @override
  Future<List<LocalRow>> creatorWorks(String creatorId) async {
    await worksReady.future;
    return super.creatorWorks(creatorId);
  }
}

class _WaitingArchiveAdapter extends DouyinCreatorService {
  final requested = Completer<String>();
  final detail = Completer<Map<String, dynamic>>();

  @override
  Future<Map<String, dynamic>> readSyncedWork({
    required String cookie,
    required String authorId,
    required String workId,
    required void Function(String) onStatus,
  }) {
    requested.complete(workId);
    return detail.future;
  }
}

class _ImportAdapter extends DouyinCreatorService {
  _ImportAdapter({this.avatar, this.articleBody, this.cover, this.posts});
  final String? avatar;
  final String? articleBody;
  final String? cover;
  final List<Map<String, Object>>? posts;
  int reads = 0;
  final installation = Completer<void>();

  @override
  Future<Map<String, dynamic>> read({
    required String cookie,
    required String link,
    required DouyinReadProgress onStatus,
  }) async {
    reads++;
    expect(link, 'https://v.douyin.com/QSOW49trZuA/');
    if (reads == 1) {
      onStatus(DouyinReadStep.installationTool, '正在下载安装工具 · 34%');
      await installation.future;
      onStatus(DouyinReadStep.localEnvironment, '正在准备本机环境…');
      throw const DouyinCreatorException('抖音解析组件准备超时，请重试。');
    }
    onStatus(DouyinReadStep.reading, '正在读取博主和作品…');
    return {
      'author': {
        'id': 'author-1',
        'name': '单条导入博主',
        if (avatar != null) 'avatar': avatar,
        'followers': 10,
        'works': 15,
        'bio': '测试博主的简介。',
      },
      if (posts == null)
        'work': {
          'id': '1234567890123456789',
          'title': '单条验收作品',
          if (cover != null) 'cover': cover,
          if (articleBody != null) ...{
            'article_body': articleBody,
            'source_url': 'https://www.douyin.com/note/1234567890123456789',
            'source_version': 1,
            'metadata': jsonEncode({'article_body': articleBody}),
          },
        },
      'posts': posts ??
          [
            {'id': '1234567890123456790', 'title': '这条不随单视频导入'}
          ],
    };
  }
}

class _RoundtableModels extends ModelProvidersNotifier {
  @override
  Future<List<AiProviderConfig>> build() async => const [
        AiProviderConfig(id: 'test', name: '测试模型服务', enabled: true, models: [
          AiModelConfig(id: 'a', modelId: 'gpt-test-a', displayName: '文本模型 A'),
          AiModelConfig(id: 'b', modelId: 'gpt-test-b', displayName: '文本模型 B'),
          AiModelConfig(id: 'c', modelId: 'whisper-test', displayName: '语音模型'),
        ]),
        AiProviderConfig(
          id: 'images',
          name: '测试图片服务',
          enabled: true,
          imageEditBaseUrl: 'https://images.example/v1',
          models: [
            AiModelConfig(
                id: 'edit', modelId: 'gpt-image-1', displayName: '测试图片编辑'),
            AiModelConfig(
                id: 'edit-alt',
                modelId: 'gpt-image-1.5',
                displayName: '另一张图模型'),
          ],
        ),
      ];
}

class _PortraitTestCredentials extends Fake implements ModelServiceStore {
  _PortraitTestCredentials({this.includeTextKey = true});

  final bool includeTextKey;

  @override
  Future<bool> hasApiKey(String providerId) async =>
      (await getApiKey(providerId))?.trim().isNotEmpty == true;

  @override
  Future<String?> getApiKey(String providerId) async => switch (providerId) {
        'images' => 'test-image-key',
        'test' => includeTextKey ? 'test-text-key' : null,
        _ => null,
      };
}

class _RoundtablePortraitFixture extends Fake
    implements CreatorSeatPortraitService {
  _RoundtablePortraitFixture(this.png, {this.allReady = false});

  final File png;
  final bool allReady;
  final response = Completer<void>();
  bool generated = false;
  final requestedModels = <String>[];
  final requestedGenders = <String>[];
  int get requests => requestedModels.length;

  @override
  Future<File?> load(
          Directory root, String creatorId, String avatar, int slot) async =>
      allReady || (generated && creatorId == 'a' && slot == 0) ? png : null;

  @override
  Future<File> generate({
    required Directory root,
    required String creatorId,
    required String avatar,
    required int slot,
    required AiProviderConfig provider,
    required String model,
    required String key,
    required CancelToken cancel,
    String gender = '',
  }) async {
    requestedModels.add(model);
    requestedGenders.add(gender);
    expect(creatorId, 'a');
    expect(avatar, 'https://p3.douyinpic.com/creator.png');
    expect(slot, 0);
    expect(provider.id, 'images');
    expect(key, 'test-image-key');
    await response.future;
    generated = true;
    return png;
  }
}

final _creatorPanel = find.byKey(const ValueKey('roundtable-creators-panel'));
final _creatorPanelButton =
    find.byKey(const ValueKey('roundtable-open-creators'));

Future<void> _openCreatorPanel(WidgetTester tester) async {
  if (_creatorPanel.evaluate().isEmpty) {
    await tester.tap(_creatorPanelButton);
    await tester.pumpAndSettle();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final cache = Directory.systemTemp.createTempSync('roundtable-image-cache-');
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    messenger.setMockMethodCallHandler(paths, (_) async => cache.path);
  });
  tearDownAll(() {
    messenger.setMockMethodCallHandler(paths, null);
    cache.deleteSync(recursive: true);
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    final previous = ClientAssets.packageName;
    ClientAssets.packageName = null;
    addTearDown(() => ClientAssets.packageName = previous);
  });

  Future<void> open(WidgetTester tester, Size size,
      {List<LocalRow> creators = const [],
      bool configureModels = false,
      CreatorSeatPortraitService? portraits,
      ModelServiceStore? credentials,
      LocalModelClient? modelClient,
      String? douyinSession,
      DouyinCreatorService Function()? adapter,
      CreatorRemoteMedia Function()? archiver,
      Duration Function(int)? pagePause,
      Duration Function()? mediaPause,
      LocalWorkspaceStore? store,
      Future<Directory> Function()? mediaDirectory,
      List<LocalRow>? works,
      List<LocalRow> assets = const [],
      double sidebarWidth = 0,
      bool standalone = false}) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = LocalWorkspaceController(
        store ?? _RoundtableStore(creators, works, assets));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        localWorkspaceProvider.overrideWith((ref) async => controller),
        if (configureModels)
          modelProvidersProvider.overrideWith(_RoundtableModels.new),
        if (configureModels)
          modelCatalogProvider.overrideWith((_) async =>
              const ModelCatalog(providers: [], modelsByProviderId: {})),
        if (modelClient != null)
          creatorRoundtableModelClientProvider.overrideWithValue(modelClient),
        if (portraits != null)
          creatorSeatPortraitServiceProvider.overrideWithValue(portraits),
        if (credentials != null || portraits != null || configureModels)
          modelServiceStoreProvider
              .overrideWithValue(credentials ?? _PortraitTestCredentials()),
        if (mediaDirectory != null)
          creatorAssetDirectoryProvider.overrideWithValue(mediaDirectory),
        if (adapter != null)
          creatorDouyinAdapterProvider.overrideWithValue(adapter),
        if (archiver != null)
          creatorRemoteMediaProvider.overrideWithValue(archiver),
        creatorDouyinPagePauseProvider
            .overrideWithValue(pagePause ?? (_) => Duration.zero),
        creatorDouyinMediaPauseProvider
            .overrideWithValue(mediaPause ?? () => Duration.zero),
        if (douyinSession != null)
          creatorDouyinSessionProvider
              .overrideWithValue(() async => douyinSession),
      ],
      child: standalone
          ? const RoundtableApp()
          : MaterialApp(
              home: Scaffold(
                body: Row(
                  children: [
                    SizedBox(width: sidebarWidth),
                    const Expanded(child: CreatorRoundtablePage()),
                  ],
                ),
              ),
            ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('独立圆桌标题和首个标签与场景左边缘对齐，右栏贴边', (tester) async {
    const size = Size(1080, 800);
    await open(tester, size, standalone: true, creators: [
      {'id': 'a', 'name': '测试博主', 'work_count': 1},
    ]);
    final brand = find.byKey(const ValueKey('roundtable-brand'));
    final title = find.text('博主蒸馏');
    final firstTab = find.text('博主圆桌');
    final scene = find.byKey(const ValueKey('roundtable-scene'));
    final sceneLeft = tester.getTopLeft(scene).dx;
    expect(sceneLeft, closeTo(21, 1.5));
    expect(tester.getTopLeft(brand).dx, closeTo(20, 1));
    expect(tester.getTopLeft(title).dx, greaterThan(tester.getTopLeft(brand).dx));
    expect(tester.getTopLeft(firstTab).dx, greaterThanOrEqualTo(20));
    expect(tester.getRect(_creatorPanel).right, closeTo(size.width - 20, 1));
    final creatorRow = find.widgetWithText(ListTile, '测试博主');
    expect(tester.getSize(creatorRow).height, inInclusiveRange(50, 62));
    final addLabel = find.text('+ 添加博主');
    final addButton = find.widgetWithText(FilledButton, '+ 添加博主');
    expect(
        tester.getCenter(find.text('配置渠道')).dy, tester.getCenter(addLabel).dy);
    final channelButton = find.ancestor(
      of: find.text('配置渠道'),
      matching: find.byWidgetPredicate((widget) => widget is OutlinedButton),
    );
    final channelStyle = tester.widget<OutlinedButton>(channelButton).style!;
    expect(channelStyle.backgroundColor!.resolve({}), Colors.white);
    expect(tester.widget<FilledButton>(addButton).style!.shape!.resolve({}),
        channelStyle.shape!.resolve({}));

    await tester.tap(find.byTooltip('收起博主列表'));
    await tester.pumpAndSettle();
    final rail = find.byKey(const ValueKey('roundtable-compact-creators'));
    expect(tester.getRect(rail).right, closeTo(size.width - 20, 1));
    expect(tester.getTopLeft(scene).dx, sceneLeft);
    await tester.tap(find.text('知识资产'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(brand).dx, closeTo(20, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('博主列表收起与弹窗关闭使用各自的图标，悬停不弹提示', (tester) async {
    await open(tester, const Size(1200, 800),
        configureModels: true, douyinSession: 'fixture');
    await _openCreatorPanel(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    addTearDown(mouse.removePointer);

    Future<Finder> verifyControl(String label) async {
      final finder = find.byWidgetPredicate(
          (widget) => widget is UiIconButton && widget.tooltip == label);
      expect(finder, findsOneWidget);
      final button = tester.widget<UiIconButton>(finder);
      if (label == '收起博主列表') {
        expect(button.iconWidget, isA<SvgPicture>());
      } else {
        expect(button.icon, CupertinoIcons.xmark);
        expect(button.iconSize, 16);
      }
      expect(button.showTooltip, isFalse);
      expect(tester.getSize(finder), const Size.square(32));
      await mouse.moveTo(tester.getCenter(finder));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text(label), findsNothing);
      return finder;
    }

    await verifyControl('收起博主列表');
    await tester.tap(await verifyControl('关闭引导'));
    await tester.pumpAndSettle();
    expect(find.textContaining('快速开始'), findsNothing);
    await tester.tap(find.text('+ 添加博主'));
    await tester.pumpAndSettle();
    await tester.tap(await verifyControl('关闭'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('roundtable-add-link')), findsNothing);
    await _openCreatorPanel(tester);
    await tester.tap(find.byTooltip('收起博主列表'));
    await tester.pumpAndSettle();
    expect(_creatorPanel, findsNothing);
  });

  testWidgets('博主蒸馏页右上角无论是否已有模型均显示「配置」入口', (tester) async {
    await open(tester, const Size(1280, 800), configureModels: true);
    final button = find.byKey(const ValueKey('roundtable-configure-model'));
    expect(button, findsOneWidget);
    expect(find.descendant(of: button, matching: find.text('配置')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('roundtable-model-selector')),
        findsNothing);
    await tester.tap(find.text('知识资产'));
    await tester.pumpAndSettle();
    expect(button, findsOneWidget);
    expect(find.descendant(of: button, matching: find.text('配置')),
        findsOneWidget);
  });

  testWidgets('初次进入展示实景、两项标签、引导和底部提问栏', (tester) async {
    await open(tester, const Size(1280, 800));
    final stage = find.byKey(const ValueKey('roundtable-scene'));
    expect(stage, findsOneWidget);
    expect(tester.getSize(stage).width, greaterThan(850));
    expect(find.text('博主圆桌'), findsOneWidget);
    expect(find.text('知识资产'), findsOneWidget);
    final brand = find.byKey(const ValueKey('roundtable-brand'));
    final firstTabIcon = find.byIcon(CupertinoIcons.person_2);
    expect(tester.getTopLeft(firstTabIcon).dx,
        greaterThan(tester.getTopLeft(brand).dx));
    await tester.binding.setSurfaceSize(const Size(900, 800));
    await tester.pumpAndSettle();
    final stageRect = tester.getRect(stage);
    final composer = find.byKey(const ValueKey('roundtable-stage-composer'));
    expect(stageRect.left, closeTo(21, 1.5));
    expect(tester.getRect(composer).bottom, stageRect.bottom - 12);
    expect(tester.getRect(composer).center.dx, closeTo(stageRect.center.dx, 1));
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    await tester.pumpAndSettle();
    expect(find.text('作品与逐字稿'), findsNothing);
    expect(find.byTooltip('展开博主列表'), findsOneWidget);
    expect(find.text('向圆桌专家提问…'), findsOneWidget);
    await _openCreatorPanel(tester);
    await tester.tap(find.byTooltip('关闭引导'));
    await tester.pumpAndSettle();
    expect(find.textContaining('快速开始'), findsNothing);
    expect(
        (await SharedPreferences.getInstance())
            .getBool('creator_roundtable.guide_dismissed.v1'),
        isTrue);
    await tester.tap(find.byTooltip('收起博主列表'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('知识资产'));
    await tester.pumpAndSettle();
    expect(stage, findsNothing);
    expect(find.text('暂无知识图谱'), findsOneWidget);
    await tester.tap(find.text('博主圆桌'));
    await tester.pumpAndSettle();
    expect(stage, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('首页新手引导包含基础配置、渠道配置、添加博主三步且直接点下一步推进', (tester) async {
    await open(tester, const Size(1280, 800));
    expect(find.text('快速开始 · 1 / 3'), findsOneWidget);
    expect(find.text('基础配置'), findsOneWidget);
    expect(find.textContaining('API Key'), findsOneWidget);
    expect(find.textContaining('默认模型'), findsOneWidget);
    expect(find.textContaining('博主媒体的本机存储位置'), findsOneWidget);
    expect(find.text('下一步'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('roundtable-guide-next')));
    await tester.pumpAndSettle();
    expect(find.text('快速开始 · 2 / 3'), findsOneWidget);
    expect(find.text('连接自媒体渠道'), findsOneWidget);
    expect(_creatorPanel, findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('roundtable-guide-next')));
    await tester.pumpAndSettle();
    expect(find.text('快速开始 · 3 / 3'), findsOneWidget);
    expect(find.text('添加第一位博主'), findsOneWidget);
    expect(find.text('开始使用'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('roundtable-guide-next')));
    await tester.pumpAndSettle();
    expect(find.textContaining('快速开始'), findsNothing);
    expect(
        (await SharedPreferences.getInstance())
            .getBool('creator_roundtable.guide_dismissed.v1'),
        isTrue);
  });

  testWidgets('未配置模型或渠道时点击添加博主必须先提示完成配置', (tester) async {
    await open(tester, const Size(1100, 780));
    await tester.tap(find.byTooltip('关闭引导'));
    await tester.pumpAndSettle();
    await _openCreatorPanel(tester);
    await tester.tap(find.text('+ 添加博主'));
    await tester.pumpAndSettle();
    expect(find.text('添加博主前请先完成配置'), findsOneWidget);
    expect(find.text('未配置'), findsOneWidget);
    expect(find.text('未授权'), findsOneWidget);
    expect(find.byKey(const ValueKey('roundtable-require-model-go')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('roundtable-add-link')), findsNothing);
    await tester.tap(find.text('暂不配置'));
    await tester.pumpAndSettle();

    // 仅启用服务商但未填写 API Key 时，仍应提示未配置模型
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await open(tester, const Size(1100, 780),
        configureModels: true,
        credentials: _PortraitTestCredentials(includeTextKey: false),
        douyinSession: 'fixture');
    await _openCreatorPanel(tester);
    await tester.tap(find.text('+ 添加博主'));
    await tester.pumpAndSettle();
    expect(find.text('添加博主前请先完成配置'), findsOneWidget);
    expect(find.text('未配置'), findsOneWidget);
    expect(find.text('已授权'), findsOneWidget);
    expect(find.byKey(const ValueKey('roundtable-require-model-go')),
        findsOneWidget);
    await tester.tap(find.text('暂不配置'));
    await tester.pumpAndSettle();

    // 已配置模型但未授权渠道时，提示去配置渠道
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await open(tester, const Size(1100, 780), configureModels: true);
    await _openCreatorPanel(tester);
    await tester.tap(find.text('+ 添加博主'));
    await tester.pumpAndSettle();
    expect(find.text('添加博主前请先完成配置'), findsOneWidget);
    expect(find.text('已配置'), findsOneWidget);
    expect(find.text('未授权'), findsOneWidget);
    expect(find.byKey(const ValueKey('roundtable-require-channel-go')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('roundtable-add-link')), findsNothing);
    await tester.tap(find.text('暂不配置'));
    await tester.pumpAndSettle();
  });

  testWidgets('添加博主弹窗支持取消和非法链接提示', (tester) async {
    await open(tester, const Size(1100, 780),
        configureModels: true, douyinSession: 'fixture');
    await _openCreatorPanel(tester);
    await tester.tap(find.text('+ 添加博主'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    expect(dialog, findsOneWidget);
    final title = find.descendant(of: dialog, matching: find.text('添加博主'));
    final read = find.widgetWithText(FilledButton, '读取作品');
    final cancel = find.widgetWithText(TextButton, '取消');
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(7)),
    );
    expect(tester.widget<FilledButton>(read).style!.shape!.resolve({}), shape);
    expect(tester.widget<TextButton>(cancel).style!.shape!.resolve({}), shape);
    expect(tester.getSize(read).width - tester.getSize(find.text('读取作品')).width,
        28);
    expect(tester.getSize(cancel).width - tester.getSize(find.text('取消')).width,
        28);
    const hint = '粘贴单条视频时，仅导入该视频。';
    final info = find.byTooltip(hint);
    final label = find.text('粘贴链接或分享文案 *');
    expect(info, findsOneWidget);
    expect(
        tester.getTopLeft(info).dx, greaterThan(tester.getTopRight(label).dx));
    expect(find.text(hint), findsNothing);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(tester.getCenter(info));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text(hint), findsOneWidget);
    await mouse.removePointer();
    await tester.pumpAndSettle();

    expect(
        tester.getBottomLeft(find.text('读取作品')).dy -
            tester.getTopLeft(title).dy,
        lessThan(320));
    await tester.tap(find.text('读取作品'));
    await tester.pumpAndSettle();
    expect(find.text('请粘贴一条抖音作品链接或分享文本。'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('完整分享文案可重试，提取短链并只导入当前作品', (tester) async {
    final store = _DistillableImportStore();
    const cover = 'https://example.com/douyin-preview.png';
    final adapter = _ImportAdapter(cover: cover);
    await open(
      tester,
      const Size(1200, 850),
      store: store,
      configureModels: true,
      adapter: () => adapter,
      douyinSession: 'fixture',
    );
    await _openCreatorPanel(tester);
    await tester.tap(find.text('+ 添加博主'));
    await tester.pumpAndSettle();
    const link =
        r'0.51 Q@K.wf :1pm 04/01 VlP:/ 风里雨里挣口饭，运费低的没法干，广西来宾到北京一车低价货走起# 记录卡车生活 # 货车司机  https\://v.douyin.com/QSOW49trZuA/ 复制此链接，打开Dou音搜索，直接观看视频！';
    final field = find.descendant(
      of: find.byKey(const ValueKey('roundtable-add-link')),
      matching: find.byType(EditableText),
    );
    await tester.enterText(field, link);
    await tester.tap(find.text('读取作品'));
    await tester.pump();
    expect(find.text('正在下载安装工具 · 34%'), findsOneWidget);
    expect(find.text('安装工具'), findsOneWidget);
    expect(find.text('本机环境'), findsOneWidget);
    expect(find.text('抖音解析依赖'), findsOneWidget);
    adapter.installation.complete();
    await tester.pumpAndSettle();
    expect(find.text('抖音解析组件准备超时，请重试。'), findsOneWidget);
    expect(store.works, isEmpty);
    expect(tester.widget<EditableText>(field).controller.text, link);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    final preview =
        find.byKey(const ValueKey('roundtable-import-preview-dialog'));
    final confirm = find.widgetWithText(FilledButton, '开始蒸馏');
    expect(
        tester.widget<FilledButton>(confirm).style!.shape!.resolve({}),
        const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(7)),
        ));
    expect(tester.getSize(preview).width, lessThanOrEqualTo(640));
    expect(tester.getSize(preview).height, lessThan(500));
    await tester.tap(find.text('查看读取进度'));
    await tester.pumpAndSettle();
    expect(find.text('抖音组件已就绪'), findsOneWidget);
    expect(find.text('安装工具'), findsNothing);
    await tester.tap(find.text('查看读取进度'));
    await tester.pumpAndSettle();
    expect(find.text('1 条作品'), findsOneWidget);
    expect(find.text('这条不随单视频导入'), findsNothing);
    expect(find.text('测试博主的简介。'), findsNothing);
    expect(find.byTooltip('测试博主的简介。'), findsOneWidget);
    final thumbnail = tester.widget<UiNetworkImage>(
      find.descendant(of: preview, matching: find.byType(UiNetworkImage)),
    );
    expect(thumbnail.imageUrl, cover);
    expect(thumbnail.httpHeaders, isEmpty);
    expect(
        tester.getTopLeft(confirm).dy -
            tester.getBottomLeft(find.text('单条验收作品')).dy,
        lessThan(100));
    await tester.tap(find.text('开始蒸馏'));
    await tester.pumpAndSettle();
    expect(find.text('作品资料已保存'), findsOneWidget);
    expect(find.textContaining('专家待补充作品'), findsOneWidget);
    expect(find.text('已保存 1 条作品资料。'), findsOneWidget);
    expect(find.text('已发布博主专家'), findsNothing);
    expect(store.works!.map((row) => row['title']), ['单条验收作品']);
    await tester.tap(find.text('查看作品'));
    await tester.pumpAndSettle();
    expect(find.text('原片尚未下载到本机 · 暂无逐字稿'), findsOneWidget);
    expect(find.text('博主专家 · 待补充作品'), findsNothing);
    expect(find.text('生成专家'), findsNothing);
    expect(find.text('继续生成'), findsNothing);
  });

  testWidgets('多条作品预览显示数量并可展开，图文使用首图', (tester) async {
    const firstImage = 'https://example.com/douyin-first-image.png';
    final adapter = _ImportAdapter(posts: [
      for (var index = 1; index <= 4; index++)
        {
          'id': '123456789012345678$index',
          'title': '第 $index 条导入作品',
          if (index == 1) 'images': [firstImage],
        },
    ])
      ..reads = 1;
    await open(
      tester,
      const Size(900, 700),
      store: _ImportStore(),
      configureModels: true,
      adapter: () => adapter,
      douyinSession: 'fixture',
    );
    await tester.tap(find.byTooltip('关闭引导'));
    await tester.pumpAndSettle();
    await _openCreatorPanel(tester);
    await tester.tap(find.text('+ 添加博主'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('roundtable-add-link')),
      'https://v.douyin.com/QSOW49trZuA/',
    );
    await tester.tap(find.text('读取作品'));
    await tester.pumpAndSettle();
    final preview =
        find.byKey(const ValueKey('roundtable-import-preview-dialog'));
    expect(find.text('4 条作品'), findsOneWidget);
    expect(find.text('第 3 条导入作品'), findsOneWidget);
    expect(find.byTooltip('第 3 条导入作品'), findsNothing);
    expect(find.text('第 4 条导入作品'), findsNothing);
    expect(
      tester
          .widget<UiNetworkImage>(
            find.descendant(of: preview, matching: find.byType(UiNetworkImage)),
          )
          .imageUrl,
      firstImage,
    );
    await tester.tap(find.text('查看全部 4 条'));
    await tester.pumpAndSettle();
    expect(find.text('第 4 条导入作品'), findsOneWidget);
    expect(find.text('开始蒸馏').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('后台任务成功结束后收起状态行', (tester) async {
    final store = _PausedImportStore();
    final adapter = _ImportAdapter()..reads = 1;
    await open(
      tester,
      const Size(900, 750),
      store: store,
      configureModels: true,
      adapter: () => adapter,
      douyinSession: 'fixture',
    );
    await tester.tap(find.byTooltip('关闭引导'));
    await tester.pumpAndSettle();
    await _openCreatorPanel(tester);
    await tester.tap(find.text('+ 添加博主'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('roundtable-add-link')),
      'https://v.douyin.com/QSOW49trZuA/',
    );
    await tester.tap(find.text('读取作品'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始蒸馏'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text('后台处理'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('查看进度'), findsOneWidget);

    store.worksReady.complete();
    await tester.pumpAndSettle();
    expect(find.text('单条导入博主'), findsWidgets);
    expect(find.text('查看进度'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('后台蒸馏只显示简短状态，可以重开同一次进度', (tester) async {
    SharedPreferences.setMockInitialValues({
      'creator_roundtable.model.v1': '["test","gpt-test-a"]',
    });
    final credentials = _QueuedSyncCredentials();
    final adapter = _ImportAdapter(articleBody: '先核对原始收据，再确认已付费用。')..reads = 1;
    await open(
      tester,
      const Size(900, 750),
      store: _ImportStore(),
      configureModels: true,
      credentials: credentials,
      adapter: () => adapter,
      douyinSession: 'fixture',
    );
    await tester.tap(find.byTooltip('关闭引导'));
    await tester.pumpAndSettle();
    await _openCreatorPanel(tester);
    await tester.tap(find.text('+ 添加博主'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('roundtable-add-link')),
      'https://v.douyin.com/QSOW49trZuA/',
    );
    await tester.tap(find.text('读取作品'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始蒸馏'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(credentials.requested, 1);
    expect(find.text('正在准备作品…'), findsOneWidget);

    await tester.tap(find.text('后台处理'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('单条导入博主'), findsWidgets);
    expect(find.text('蒸馏中'), findsOneWidget);
    expect(find.text('正在准备作品…'), findsNothing);
    await tester.tap(find.text('+ 添加博主'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const ValueKey('roundtable-add-link')), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    await tester.tap(find.text('查看进度'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('正在准备作品…'), findsWidgets);
    expect(find.text('收起日志'), findsOneWidget);
    expect(credentials.requested, 1);
    await tester.tap(find.byTooltip('返回博主列表'));
    await tester.pump();

    credentials.active.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('需配置模型'), findsOneWidget);
    expect(find.text('蒸馏中'), findsNothing);
    await tester.tap(find.text('去查看'));
    await tester.pumpAndSettle();
    expect(find.textContaining('API Key'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('不可问的席位直达蒸馏恢复入口', (tester) async {
    SharedPreferences.setMockInitialValues({
      'creator_roundtable.display_seats.v1': ['a'],
      'creator_roundtable.model.v1': jsonEncode(['test', 'gpt-test-a']),
    });
    final work = {
      'id': 'work',
      'creator_id': 'a',
      'source_version': 1,
      'source_url': 'https://www.douyin.com/video/1234567890123456789',
      'title': '可引用的作品',
      'transcript': '先核对凭证再发布结论。',
      'metadata': jsonEncode({
        'transcript_cues': [
          {'start_ms': 0, 'end_ms': 4000, 'text': '先核对凭证再发布结论。'},
        ],
      }),
    };
    final root = Directory.systemTemp.createTempSync('roundtable-expert-prep-');
    addTearDown(() => root.deleteSync(recursive: true));
    await open(tester, const Size(1280, 820),
        store: _ExpertRecoveryStore(work, archivedWork: {
          'id': 'missing-file',
          'creator_id': 'a',
          'source_version': 1,
          'source_work_id': '1234567890123456790',
          'source_url': 'https://www.douyin.com/video/1234567890123456790',
          'title': '待转写的归档作品',
          'metadata': jsonEncode({
            'local_media_file': '01010101-0101-0101-0101-010101010101.mp4',
          }),
        }),
        configureModels: true,
        mediaDirectory: () async => root);
    final pendingSeat = find.descendant(
      of: find.byKey(const ValueKey('roundtable-seat-0')),
      matching: find.text('暂不可问'),
    );
    expect(pendingSeat, findsOneWidget);
    await tester.tap(pendingSeat);
    await tester.pumpAndSettle();
    expect(find.text('知识更新失败'), findsOneWidget);
    expect(
      find.textContaining('模型服务暂不可用（另有 1 条作品待转写，继续时会自动补齐）'),
      findsOneWidget,
    );
    expect(find.text('查看模型回复'), findsNothing);
    final retryButton = find.widgetWithText(TextButton, '重试知识更新');
    expect(retryButton, findsOneWidget);
    expect(find.text('继续生成'), findsNothing);
    expect(find.text('补齐逐字稿并蒸馏'), findsNothing);
    expect(find.text('补齐并蒸馏'), findsNothing);
    expect(find.text('转写本地音视频'), findsNothing);
    await tester.tap(retryButton);
    await tester.pump();
    await tester.runAsync(() async {
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while (
          retryButton.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();
    expect(retryButton, findsOneWidget);
  });

  testWidgets('专家失败记录可按需展开模型原文与解析原因', (tester) async {
    SharedPreferences.setMockInitialValues({
      'creator_roundtable.display_seats.v1': ['a'],
    });
    const body = '[{"methods":[]}]';
    const reason = '回复是有效的 JSON，但最外层是数组，程序要求最外层是对象。';
    final store = _ExpertRecoveryStore(
      {
        'id': 'work',
        'creator_id': 'a',
        'source_version': 1,
        'source_url': 'https://www.douyin.com/video/1234567890123456789',
        'title': '可引用的作品',
      },
      responseDetails: {'body': body, 'reason': reason, 'truncated': false},
    );
    await open(tester, const Size(1280, 820), store: store);
    await tester.tap(find.text('暂不可问'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextButton, '重试知识更新'), findsOneWidget);
    expect(find.text(body), findsNothing);
    await tester.tap(find.widgetWithText(TextButton, '查看模型回复'));
    await tester.pumpAndSettle();
    expect(find.text(reason), findsOneWidget);
    expect(find.widgetWithText(SelectableText, body), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('导入分享后自动入座并后台生成形象，窗口变化保持等比', (tester) async {
    SharedPreferences.setMockInitialValues({
      'creator_roundtable.model.v1': jsonEncode(['test', 'gpt-test-a']),
    });
    final root = Directory.systemTemp.createTempSync('roundtable-auto-seat-');
    addTearDown(() => root.delete(recursive: true));
    final png = File('assets/images/creator_roundtable_douyin.png')
        .copySync('${root.path}/portrait.png');
    final portraits = _RoundtablePortraitFixture(png);
    final store = _DistillableImportStore();
    final adapter =
        _ImportAdapter(avatar: 'https://p3.douyinpic.com/creator.png')
          ..reads = 1;
    await open(tester, const Size(1280, 820),
        store: store,
        adapter: () => adapter,
        douyinSession: 'fixture',
        configureModels: true,
        portraits: portraits,
        mediaDirectory: () async => root);
    await _openCreatorPanel(tester);
    await tester.tap(find.text('+ 添加博主'));
    await tester.pumpAndSettle();
    final field = find.descendant(
      of: find.byKey(const ValueKey('roundtable-add-link')),
      matching: find.byType(EditableText),
    );
    await tester.enterText(field, r'复制分享 https\://v.douyin.com/QSOW49trZuA/。');
    await tester.tap(find.text('读取作品'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始蒸馏'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('生成形象'), findsOneWidget);
    expect(find.textContaining('正在后台生成第 1 席形象'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('生成形象')).dy,
      lessThan(tester.getTopLeft(find.text('保存作品')).dy),
    );
    expect(find.text('已保存 1 条作品资料。'), findsOneWidget);
    expect(portraits.generated, isFalse);
    expect(portraits.requestedModels, ['gpt-image-1']);
    await tester.tap(find.widgetWithText(FilledButton, '完成').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('展示席位  0 / 8'), findsOneWidget);
    expect(find.text('人物入座'), findsNothing);
    expect(find.text('生成席位形象'), findsNothing);
    portraits.response.complete();
    await tester.pumpAndSettle();
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('展示席位  1 / 8'), findsOneWidget);
    expect(portraits.generated, isTrue,
        reason: tester
            .widgetList<SnackBar>(find.byType(SnackBar))
            .map((bar) => (bar.content as Text).data)
            .join(', '));
    expect(find.byKey(const ValueKey('generated-seat-0')), findsOneWidget);
    final scene = find.byKey(const ValueKey('roundtable-scene'));
    final portrait = find.byKey(const ValueKey('generated-seat-0'));
    final table = find.byKey(const ValueKey('roundtable-table-0'));
    final original = tester.getSize(scene);
    expect(tester.getSize(table).aspectRatio, closeTo(1586 / 992, .001));
    await tester.binding.setSurfaceSize(const Size(920, 630));
    await tester.pumpAndSettle();
    final resized = tester.getSize(scene);
    expect(resized.width, lessThan(original.width));
    expect(tester.getSize(table).aspectRatio, closeTo(1586 / 992, .001));
    expect(tester.getRect(scene).contains(tester.getCenter(portrait)), isTrue);
  });

  testWidgets('从博主名单进入作品详情并返回', (tester) async {
    const cover = 'https://example.com/cover.jpg';
    final works = await _RoundtableStore([], null, []).creatorWorks('a');
    await open(tester, const Size(1200, 750),
        store: _PublishedRoundtableStore([
          {...works.first, 'cover_url': cover},
          works.last,
        ]));
    await _openCreatorPanel(tester);
    await tester.tap(find.text('测试博主'));
    await tester.pumpAndSettle();
    final backButton = tester.getRect(find.byTooltip('返回博主列表'));
    expect(find.text('返回博主列表'), findsNothing);
    final creatorName = tester.getRect(find.text('测试博主'));
    final workCount = tester.getRect(find.text('2 个作品'));
    expect(find.text('博主专家 · v1'), findsNothing);
    expect(find.byTooltip('下载专家 Skill'), findsNothing);
    expect(backButton.right, lessThan(creatorName.left));
    expect(backButton.right, lessThan(workCount.left));
    expect(backButton.center.dy,
        closeTo(creatorName.expandToInclude(workCount).center.dy, 1));
    expect(find.text('逐字稿'), findsOneWidget);
    final openOriginal = find.ancestor(
        of: find.text('打开原地址'),
        matching: find.byWidgetPredicate((widget) => widget is OutlinedButton));
    final originalButton = tester.widget<OutlinedButton>(openOriginal);
    expect(originalButton.style?.backgroundColor?.resolve({}), Colors.white);
    expect(originalButton.style?.side?.resolve({})?.color,
        const Color(0xFFE2EAF0));
    expect(
        find.descendant(
            of: openOriginal,
            matching: find.byIcon(CupertinoIcons.arrow_up_right)),
        findsOneWidget);
    expect(find.text('暂无逐字稿'), findsOneWidget);
    final first = find.widgetWithText(ListTile, '测试作品');
    final second = find.widgetWithText(ListTile, '第二条作品');
    final worksList = find.ancestor(of: first, matching: find.byType(Column));
    expect(find.descendant(of: worksList.first, matching: find.byType(Divider)),
        findsNothing);
    final thumbnail = tester.widget<UiNetworkImage>(
        find.descendant(of: first, matching: find.byType(UiNetworkImage)));
    expect(thumbnail.imageUrl, cover);
    expect(tester.widget<ListTile>(first).leading, isA<SizedBox>());
    expect(find.byKey(const ValueKey('creator-work-image-0')), findsNothing);
    expect(find.descendant(of: second, matching: find.byType(Image)),
        findsOneWidget);
    expect(tester.widget<ListTile>(first).selected, isTrue);
    expect(tester.widget<ListTile>(second).selected, isFalse);
    await tester.tap(find.text('第二条作品'));
    await tester.pumpAndSettle();
    expect(find.text('第二条作品的逐字稿'), findsOneWidget);
    expect(tester.widget<ListTile>(first).selected, isFalse);
    expect(tester.widget<ListTile>(second).selected, isTrue);
    await tester.tap(find.byTooltip('返回博主列表'));
    await tester.pumpAndSettle();
    expect(find.text('测试博主'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('作品长标题默认两行，可展开、收起和随作品切换重置', (tester) async {
    final longTitle = List.filled(12, '这是一段用于验证作品标题折叠的文字。').join();
    await open(tester, const Size(1200, 950), creators: [
      {'id': 'a', 'name': '标题验收博主', 'work_count': 2}
    ], works: [
      {
        'id': 'long',
        'title': longTitle,
        'source_url': 'https://www.douyin.com/video/1234567890123456789',
      },
      {
        'id': 'short',
        'title': '短标题',
        'source_url': 'https://www.douyin.com/video/1234567890123456790',
      },
    ]);
    await _openCreatorPanel(tester);
    await tester.tap(find.text('标题验收博主'));
    await tester.pumpAndSettle();

    final longItem = find.widgetWithText(ListTile, longTitle);
    final title = find.text(longTitle).last;
    final expand = find.widgetWithText(TextButton, '展开全文');
    final collapse = find.widgetWithText(TextButton, '收起');
    expect(tester.widget<Text>(title).maxLines, 2);
    expect(tester.widget<Text>(title).overflow, TextOverflow.ellipsis);
    expect(
      find.descendant(
          of: expand, matching: find.byIcon(CupertinoIcons.chevron_down)),
      findsOneWidget,
    );
    final collapsedHeight = tester.getSize(title).height;
    await tester.tap(expand);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(title).maxLines, isNull);
    expect(tester.getSize(title).height, greaterThan(collapsedHeight));
    expect(
      tester
          .widget<AnimatedRotation>(
            find.descendant(
              of: collapse,
              matching: find.byType(AnimatedRotation),
            ),
          )
          .turns,
      0.5,
    );
    await tester.tap(collapse);
    await tester.pumpAndSettle();
    expect(tester.getSize(title).height, collapsedHeight);

    await tester.tap(expand);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '短标题'));
    await tester.pumpAndSettle();
    expect(expand, findsNothing);
    expect(collapse, findsNothing);
    await tester.tap(longItem);
    await tester.pumpAndSettle();
    expect(expand, findsOneWidget);
    expect(tester.getSize(title).height, collapsedHeight);
  });

  testWidgets('同步失败保留最近成功时间，重开恢复最新条数', (tester) async {
    await open(tester, const Size(1200, 750), douyinSession: '', creators: [
      {
        'id': 'a',
        'channel': 'douyin',
        'source_account_id': 'author',
        'name': '同步验收博主',
        'last_synced': DateTime(2026, 11, 23, 9).millisecondsSinceEpoch,
      },
    ]);

    await _openCreatorPanel(tester);
    await tester.tap(find.text('同步验收博主'));
    await tester.pumpAndSettle();
    final lastSuccess = find.textContaining('最近完成 11 月 23 日');
    expect(lastSuccess, findsOneWidget);

    expect(find.text('立即同步'), findsNothing);
    final sync = find.byKey(const ValueKey('roundtable-sync-action'));
    final original = find.ancestor(
        of: find.text('打开原地址'),
        matching: find.byWidgetPredicate((widget) => widget is OutlinedButton));
    final syncStyle = tester.widget<OutlinedButton>(sync).style!;
    final originalStyle = tester.widget<OutlinedButton>(original).style!;
    expect(syncStyle.backgroundColor?.resolve({}),
        originalStyle.backgroundColor?.resolve({}));
    expect(syncStyle.foregroundColor?.resolve({}),
        originalStyle.foregroundColor?.resolve({}));
    expect(syncStyle.side?.resolve({}), originalStyle.side?.resolve({}));
    expect(syncStyle.shape?.resolve({}), originalStyle.shape?.resolve({}));
    await tester.tap(sync);
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(UiSheetHeader, '继续同步'),
      findsOneWidget,
    );
    final quantity = find.byKey(const ValueKey('roundtable-sync-quantity'));
    await tester.tap(find.text('最新作品'));
    await tester.pumpAndSettle();
    await tester.enterText(quantity, '3');
    await tester.tap(find.text('开始同步'));
    await tester.pumpAndSettle();
    expect(find.text('重新连接抖音'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(lastSuccess, findsOneWidget);
    expect(find.text('请先重新连接抖音账号。'), findsOneWidget);
    expect(find.text('测试作品'), findsWidgets);
    expect(
        find.descendant(of: sync, matching: find.text('重新授权')), findsOneWidget);
    await tester.tap(sync);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<RadioGroup<bool>>(find.byType(RadioGroup<bool>))
            .groupValue,
        false);
    expect(tester.widget<TextField>(quantity).controller?.text, '3');
    expect(tester.takeException(), isNull);
  });

  testWidgets('另一位博主蒸馏期间同步作品，直接并行开始知识更新而不互相阻塞', (tester) async {
    SharedPreferences.setMockInitialValues({
      'creator_roundtable.model.v1': '["test","gpt-test-a"]',
    });
    final store = _QueuedSyncStore();
    final credentials = _QueuedSyncCredentials();
    final adapter = _WaitingSyncAdapter();
    await open(tester, const Size(1200, 750),
        store: store,
        configureModels: true,
        credentials: credentials,
        douyinSession: 'fixture',
        adapter: () => adapter);
    await _openCreatorPanel(tester);
    await tester.tap(find.text('正在蒸馏的博主'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续生成'));
    await tester.pumpAndSettle();
    expect(credentials.requested, 1);
    await tester.tap(find.byTooltip('返回博主列表'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('后台同步博主'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('立即同步'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始同步'));
    await tester.pumpAndSettle();
    adapter.request.complete({
      'author': {'id': 'author'},
      'posts': [
        {'id': '1234567890123456789', 'published_at': 1},
      ],
      'next_cursor': null,
    });
    await tester.pumpAndSettle();

    expect(jsonDecode(store.task!['model_snapshot'] as String),
        {'provider_id': 'test', 'model_id': 'gpt-test-a'});
    // 第一位博主尚未结束时，第二位博主已直接并行触发蒸馏（不再串行阻塞）。
    expect(credentials.requested, 2);
    await tester.tap(find.text('完成').hitTestable());
    await tester.pumpAndSettle();
    credentials.active.complete(null);
    await tester.pumpAndSettle();

    expect(store.task?['status'], 'failed');
    expect(find.text('重试知识更新'), findsOneWidget);
  });

  testWidgets('同步期间可以切换旧作品和返回圆桌，取消后释放原任务', (tester) async {
    final store = _RunningSyncStore();
    final adapter = _WaitingSyncAdapter();
    await open(tester, const Size(1200, 750),
        store: store, douyinSession: 'fixture', adapter: () => adapter);
    await _openCreatorPanel(tester);
    await tester.tap(find.text('后台同步博主'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, '立即同步'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始同步'));
    await tester.pumpAndSettle();

    final progress = find.byKey(const ValueKey('roundtable-sync-progress'));
    Finder status(String text) =>
        find.descendant(of: progress, matching: find.textContaining(text));
    expect(find.text('同步范围'), findsNothing);
    expect(status('第 1 页 ·'), findsOneWidget);
    expect(status('已核对 0 页 · 已读取 0 条作品'), findsOneWidget);
    adapter.request.complete({
      'author': {'id': 'author'},
      'posts': [
        {'id': '100000000001', 'published_at': 1},
        {'id': '100000000001', 'published_at': 1},
      ],
      'next_cursor': 20,
    });
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(status('第 2 页 ·'), findsOneWidget);
    expect(status('已核对 1 页 · 已读取 1 条作品'), findsOneWidget);

    await tester.tap(find.text('后台继续'));
    await tester.pumpAndSettle();
    expect(progress, findsNothing);
    expect(find.text('停止同步'), findsOneWidget);
    await tester.tap(find.text('第二条作品'));
    await tester.pumpAndSettle();
    expect(find.text('第二条作品的逐字稿'), findsOneWidget);
    await tester.tap(find.byTooltip('返回博主列表'));
    await tester.pumpAndSettle();
    expect(find.text('查看进度'), findsOneWidget);
    await tester.tap(find.text('查看进度'));
    await tester.pumpAndSettle();
    expect(find.textContaining('第 2 页 ·'), findsWidgets);
    expect(adapter.reads, 2);
    expect(store.started, 1);

    await tester.tap(find.text('停止同步'));
    await tester.pumpAndSettle();
    expect(store.failure, ('active-job', '同步已取消，可重新打开后继续。'));
    expect(find.widgetWithText(OutlinedButton, '重试'), findsOneWidget);
    expect(find.text('停止同步'), findsNothing);
  });

  testWidgets('保存作品后仍可打开同一次同步查看媒体阶段', (tester) async {
    final store = _RunningSyncStore();
    final adapter = _WaitingSyncAdapter();
    final mediaDirectory = Completer<Directory>();
    await open(tester, const Size(1200, 750),
        store: store,
        douyinSession: 'fixture',
        adapter: () => adapter,
        mediaDirectory: () => mediaDirectory.future);
    await _openCreatorPanel(tester);
    await tester.tap(find.text('后台同步博主'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('立即同步'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始同步'));
    await tester.pumpAndSettle();
    adapter.request.complete({
      'author': {'id': 'author'},
      'posts': [
        {
          'id': '100000000001',
          'published_at': 1,
          'media_url': 'https://example.invalid/fixture.mp4',
        },
      ],
      'next_cursor': null,
    });
    await tester.pumpAndSettle();
    final progress = find.byKey(const ValueKey('roundtable-sync-progress'));
    Finder inProgress(String text) =>
        find.descendant(of: progress, matching: find.text(text));
    expect(inProgress('正在下载作品媒体…'), findsOneWidget);
    expect(inProgress('已同步 1 条新作品。'), findsOneWidget);
    expect(inProgress('取消同步'), findsNothing);

    await tester.tap(inProgress('后台继续'));
    await tester.pumpAndSettle();
    expect(find.text('正在下载作品媒体…'), findsWidgets);
    expect(
      tester
          .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, '停止同步'))
          .onPressed,
      isNull,
    );
    expect(store.started, 1);

    mediaDirectory.completeError(StateError('fixture unavailable'));
    await tester.pumpAndSettle();
    expect(find.textContaining('媒体下载未完成，可再次同步。'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  test('历史同步日志的长标签按两个字显示', () {
    for (final (tag, label) in [
      ('转写恢复', '恢复'), ('蒸馏进度', '进度'),
      ('转写组件', '组件'), ('防风控', '限速'), ('归档', '归档'),
    ]) {
      final entry = CreatorSyncLogEntry.fromJson({'tag': tag, 'text': '日志正文'});
      expect(entry?.label, label);
      expect(entry?.text, '日志正文');
    }
  });

  testWidgets('一条字幕保存后立即更新当前作品，后续作品仍可继续归档', (tester) async {
    final store = _TranscriptSyncStore();
    await store.saveCreatorActivityLogs('a', [
      const CreatorSyncLogEntry(
        time: '11:39:23', tag: '归档', text: '本轮新增归档 2 个视频',
      ).toJson(),
    ]);
    final adapter = _WaitingSyncAdapter();
    final captions = _WaitingCaptionAdapter();
    await open(tester, const Size(1200, 750), store: store,
        douyinSession: 'fixture', adapter: () => adapter,
        archiver: () => CreatorRemoteMedia(adapter: captions));
    await _openCreatorPanel(tester);
    await tester.tap(find.text('后台同步博主'));
    await tester.pumpAndSettle();
    expect(find.text('暂无逐字稿'), findsOneWidget);
    await tester.tap(find.text('立即同步'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始同步'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('后台继续'));
    await tester.pumpAndSettle();
    adapter.request.complete({
      'author': {'id': 'author'},
      'posts': [
        {'id': '100000000001', 'published_at': 2,
          'subtitle_url': 'https://sf1.douyinstatic.com/first'},
        {'id': '100000000002', 'published_at': 1,
          'subtitle_url': 'https://sf1.douyinstatic.com/second'},
      ],
      'next_cursor': null,
    });
    await tester.pumpAndSettle();
    expect(captions.requestedSecond, isTrue);
    expect(captions.secondRequest.isCompleted, isFalse);
    expect(find.text('第一条新保存的逐字稿'), findsOneWidget);
    final progress = tester.widget<CreatorSyncStatusBar>(
        find.byType(CreatorSyncStatusBar));
    expect(progress.statusLabel, '下载归档 1 / 2 条');
    expect(progress.subtitle, '逐字稿提取 1 / 2 条');
    expect(progress.progress, 0.5);
    expect(progress.logs.map((entry) => entry.text),
        isNot(anyElement(startsWith('本轮新增'))));
    expect(progress.logs.where((entry) => entry.state == CreatorSyncLogState.active),
        [progress.logs.last]);
    expect(progress.logs.last.text, '下载归档 1 / 2 条 · 逐字稿提取 1 / 2 条');
    expect(find.text('…'), findsOneWidget);
    captions.secondRequest.complete(ResponseBody.fromString('', 404));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('同步弹窗恢复已读页和原范围，更换范围显示新任务', (tester) async {
    await open(tester, const Size(1200, 750), store: _PendingSyncStore());
    await _openCreatorPanel(tester);
    await tester.tap(find.text('断点博主'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, '立即同步'));
    await tester.pumpAndSettle();
    final quantity = find.byKey(const ValueKey('roundtable-sync-quantity'));
    expect(tester.widget<TextField>(quantity).controller?.text, '7');
    expect(find.text('继续上次同步'), findsOneWidget);
    expect(find.textContaining('已读取 1 页'), findsOneWidget);
    const help = '按发布时间从新到旧选取作品，跳过已导入的作品。'
        '更新专家时，所选模型会收到作品内容及已有图谱的规则摘要。';
    final info = find.byTooltip(help);
    expect(tester.getTopLeft(info).dx,
        greaterThan(tester.getTopRight(find.text('同步范围')).dx));
    expect(find.text(help), findsNothing);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(tester.getCenter(info));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text(help), findsOneWidget);
    await mouse.removePointer();
    await tester.pumpAndSettle();

    await tester.enterText(quantity, '8');
    await tester.pumpAndSettle();
    expect(find.text('开始同步'), findsOneWidget);
    expect(find.text('继续上次同步'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('长逐字稿在卡片内滚动并可读到最后一行', (tester) async {
    await open(tester, const Size(1240, 900), creators: [
      {'id': 'a', 'name': '逐字稿验收博主'},
    ], works: [
      {
        'id': 'long',
        'title': '长视频',
        'transcript': '逐字稿',
        'metadata': jsonEncode({
          'transcript_cues': [
            for (var i = 0; i < 30; i++)
              {'start_ms': i * 1000, 'text': '稿件行 ${i + 1}'},
          ],
        }),
        'source_url': 'https://www.douyin.com/video/1234567890123456789',
      },
    ]);
    await _openCreatorPanel(tester);
    await tester.tap(find.text('逐字稿验收博主'));
    await tester.pumpAndSettle();
    final transcript = find.byKey(const ValueKey('roundtable-transcript-long'));
    expect(transcript, findsOneWidget);
    expect(tester.getSize(transcript).height, lessThanOrEqualTo(360));
    expect(find.text('稿件行 1').hitTestable(), findsOneWidget);
    expect(find.text('稿件行 30').hitTestable(), findsNothing);
    final titlePosition = tester.getTopLeft(find.text('长视频').last);
    await tester.drag(transcript, const Offset(0, -1500));
    await tester.pumpAndSettle();
    expect(find.text('稿件行 30').hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(find.text('长视频').last), titlePosition);
  });

  testWidgets('作品内展开音频，文件缺失时可切回同一逐字稿', (tester) async {
    await open(tester, const Size(1240, 850),
        creators: [
          {'id': 'a', 'name': '音频博主', 'work_count': 1},
        ],
        works: [
          {
            'id': 'audio',
            'title': '音频验收作品',
            'transcript': '原稿仍可读取。',
            'metadata': jsonEncode({
              'local_media_file': '00000000-0000-0000-0000-000000000000.m4a',
            }),
            'source_url': 'https://www.douyin.com/video/1234567890123456789',
          },
        ],
        mediaDirectory: () async => throw StateError('本机目录不可读'));
    await _openCreatorPanel(tester);
    await tester.tap(find.text('音频博主'));
    await tester.pumpAndSettle();
    final tabs = find.byKey(const ValueKey('roundtable-work-view'));
    final transcriptTab = find.descendant(
        of: tabs, matching: find.widgetWithText(RoundtableSegmentItem, '逐字稿'));
    final audioTab = find.descendant(
        of: tabs, matching: find.widgetWithText(RoundtableSegmentItem, '音频'));
    expect(tester.widget<RoundtableSegmentItem>(transcriptTab).selected, isTrue);
    expect(tester.widget<RoundtableSegmentItem>(audioTab).selected, isFalse);
    expect(tester.getCenter(audioTab).dy, tester.getCenter(transcriptTab).dy);
    expect(tester.getRect(audioTab).right,
        lessThan(tester.getRect(transcriptTab).left));
    expect(find.text('原稿仍可读取。'), findsOneWidget);
    await tester.tap(audioTab);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('本机媒体不可播放，可打开原作品或查看逐字稿。'), findsOneWidget);
    expect(find.text('打开原地址'), findsOneWidget);
    expect(find.text('原稿仍可读取。'), findsNothing);
    expect(tester.widget<RoundtableSegmentItem>(audioTab).selected, isTrue);
    expect(
        tester.widget<RoundtableSegmentItem>(transcriptTab).selected, isFalse);
    await tester.tap(transcriptTab);
    await tester.pumpAndSettle();
    expect(tester.widget<RoundtableSegmentItem>(transcriptTab).selected, isTrue);
    expect(tester.widget<RoundtableSegmentItem>(audioTab).selected, isFalse);
    expect(find.text('原稿仍可读取。'), findsOneWidget);
    expect(find.text('音频验收作品'), findsWidgets);
  });

  testWidgets('图文要点卡和正文沿用原段落序号，窄窗口重排', (tester) async {
    const body = '试点前的三个信号\n\n最近一次：问清具体时间。\n'
        '已有成本：查发票。\n谁来付款：核实预算负责人。\n保留原始访谈记录。';
    await open(tester, const Size(1240, 900), creators: [
      {'id': 'a', 'name': '图文博主', 'work_count': 1}
    ], works: [
      {
        'id': 'article',
        'title': body,
        'likes': 1,
        'comments': 2,
        'collects': 3,
        'metadata': jsonEncode({'article_body': body}),
        'source_url': 'https://www.douyin.com/note/1234567890123456789',
      }
    ]);
    await _openCreatorPanel(tester);
    await tester.tap(find.text('图文博主'));
    await tester.pumpAndSettle();
    expect(find.text('抖音图文'), findsOneWidget);
    expect(find.text('试点前的三个信号'), findsOneWidget);
    expect(find.text('正文第 2 段'), findsOneWidget);
    expect(find.text('正文第 4 段'), findsOneWidget);
    expect(find.text('保留原始访谈记录。'), findsOneWidget);
    expect(tester.getTopLeft(find.text('已有成本')).dy,
        tester.getTopLeft(find.text('最近一次')).dy);
    expect(tester.getTopLeft(find.text('试点前的三个信号')).dx,
        greaterThan(tester.getTopRight(find.text('作品列表')).dx));
    await tester.binding.setSurfaceSize(const Size(780, 900));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('已有成本')).dy,
        greaterThan(tester.getTopLeft(find.text('最近一次')).dy));
    await tester.binding.setSurfaceSize(const Size(650, 900));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('试点前的三个信号')).dy,
        greaterThan(tester.getBottomLeft(find.text('作品列表')).dy));
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄窗口可展开博主侧栏而且没有溢出', (tester) async {
    await open(tester, const Size(580, 650), creators: [
      {'id': 'a', 'name': '测试博主', 'work_count': 631},
    ]);
    await _openCreatorPanel(tester);
    expect(tester.getSize(_creatorPanel).width, 176);
    expect(tester.getTopLeft(find.text('+ 添加博主')).dy,
        greaterThan(tester.getTopLeft(find.text('配置渠道')).dy));
    expect(find.text('631 个作品'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('复核前继续资产使用原模型、原名称和版本证据', (tester) async {
    final store = _AssetResumeStore();
    final directory = Directory.systemTemp.createTempSync('roundtable-resume-');
    addTearDown(() => directory.deleteSync(recursive: true));
    var requests = 0;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        creatorAssetDirectoryProvider.overrideWithValue(() async => directory),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: CreatorAssetDialog(
            kind: CreatorAssetKind.web,
            experts: const [
              {'id': 'author', 'name': '当前名称', 'version': 2}
            ],
            store: store,
            canGenerate: true,
            resolveModel: (_) => throw StateError('不应使用当前模型'),
            resolveOriginalModel: (saved, _) async {
              expect(saved,
                  {'provider_id': 'original', 'model_id': 'model-original'});
              return (
                snapshot: saved,
                complete: (_, payload) async {
                  requests++;
                  final data = payload as Map;
                  expect((data['evidence'] as Map).keys, ['old-evidence']);
                  if (requests == 1) {
                    throw const CreatorWorkflowException('模型服务暂时不可用');
                  }
                  expect(data['title'], '原任务名称');
                  return jsonEncode({
                    'sections': [
                      for (final title in CreatorAssetKind.web.sections)
                        {
                          'heading': title,
                          'text': '冻结原文',
                          'evidence_ids': ['old-evidence']
                        },
                    ]
                  });
                },
              );
            },
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('继续上次生成'));
    await tester.tap(find.text('继续上次生成'));
    await tester.pumpAndSettle();
    expect(store.failure, '模型服务暂时不可用');
    expect(store.candidate, isNull);
    expect(store.draft, isNull);
    expect(requests, 1);
    store.failure = null;
    await tester.tap(find.text('重试'));
    for (var attempt = 0;
        attempt < 50 && store.publishedFile == null && store.failure == null;
        attempt++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(store.failure, isNull);
    final fileName = store.publishedFile;
    await tester.pumpAndSettle();
    expect(store.resumed, isTrue);
    expect(requests, 2);
    expect((store.draft!['sources'] as Map).keys, ['old-evidence']);
    expect(fileName, 'asset-original.html');
    final contents = File('${directory.path}/$fileName').readAsStringSync();
    expect(contents, contains('原任务名称'));
    expect(contents, contains('冻结原文'));
  });

  testWidgets('生成失败后可恢复原资产名称与来源选择', (tester) async {
    final reply = Completer<RoundtableModel>();
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: CreatorAssetDialog(
            kind: CreatorAssetKind.skill,
            experts: const [
              {'id': 'a', 'name': '预算博主', 'version': 1},
              {'id': 'b', 'name': '项目博主', 'version': 2},
            ],
            store: _RoundtableStore(const [], null, const []),
            canGenerate: true,
            resolveModel: (_) => reply.future,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final title = find.byKey(const ValueKey('roundtable-asset-title'));
    final titleField =
        find.descendant(of: title, matching: find.byType(TextField));
    final format = find.text('ZIP');
    final sourceLabel = find.text('来源博主 *');
    final selectAll = find.widgetWithText(TextButton, '全选');
    expect(find.byType(TextField), findsOneWidget);
    expect(
        find.byKey(const ValueKey('roundtable-asset-prompt')), findsNothing);
    expect(tester.getCenter(sourceLabel).dy, tester.getCenter(selectAll).dy);
    expect(tester.getTopRight(sourceLabel).dx, tester.getTopLeft(selectAll).dx);
    expect(tester.getRect(titleField).right,
        lessThan(tester.getRect(format).left));
    expect(tester.getRect(format).bottom,
        lessThan(tester.getRect(sourceLabel).top));
    final sourceList = find.byType(ListView);
    expect(tester.getSize(sourceList).height, lessThan(180));
    final count = find.text('已选 2 / 2 位');
    final firstChip = find.widgetWithText(InputChip, '预算博主');
    expect(
        tester.getCenter(count).dy, closeTo(tester.getCenter(firstChip).dy, 1));
    final source = find.widgetWithText(CheckboxListTile, '项目博主');
    final avatar =
        find.descendant(of: source, matching: find.byType(CircleAvatar));
    final sourceName = find.descendant(of: source, matching: find.text('项目博主'));
    expect(
        find.descendant(of: avatar, matching: find.text('项')), findsOneWidget);
    expect(tester.getSize(avatar), const Size.square(28));
    expect(tester.getRect(avatar).right,
        lessThan(tester.getRect(sourceName).left));
    await tester.enterText(titleField, '试点手册');
    await tester.tap(source);
    await tester.pumpAndSettle();

    await tester.tap(find.text('生成'));
    await tester.pump();
    expect(find.text('正在生成技能'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(title, findsNothing);

    reply.completeError(const CreatorWorkflowException('所选模型不可用。'));
    await tester.pumpAndSettle();
    expect(find.text('生成失败'), findsOneWidget);
    expect(find.text('所选模型不可用。'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);

    await tester.tap(find.text('修改参数'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(titleField).controller?.text, '试点手册');
    expect(find.text('已选 1 / 2 位'), findsOneWidget);
    expect(
        tester
            .widget<CheckboxListTile>(
                find.widgetWithText(CheckboxListTile, '项目博主'))
            .value,
        false);
  });

  testWidgets('复核未通过时展示问题区块、调整建议与可折叠工作日志', (tester) async {
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: CreatorAssetDialog(
            kind: CreatorAssetKind.ebook,
            experts: const [
              {'id': 'a', 'name': '预算博主', 'version': 1},
            ],
            store: _RoundtableStore(const [], null, const []),
            canGenerate: true,
            resolveModel: (_) async => throw CreatorAssetReviewRejected(
              reason: '「案例」缺少原文数据依据',
              failedSections: const ['案例', '实操清单'],
              suggestion: '建议先补充包含案例细节的视频或图文，再重新生成。',
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final titleField = find.descendant(
      of: find.byKey(const ValueKey('roundtable-asset-title')),
      matching: find.byType(TextField),
    );
    await tester.enterText(titleField, '实战手册');
    await tester.tap(find.text('生成'));
    await tester.pumpAndSettle();

    expect(find.text('生成失败'), findsOneWidget);
    expect(find.text('待完善部分：'), findsOneWidget);
    expect(find.textContaining('「案例」缺少原文数据依据'), findsOneWidget);
    expect(find.text('案例'), findsOneWidget);
    expect(find.text('实操清单'), findsOneWidget);
    expect(find.text('建议这样调整后重试'), findsOneWidget);
    expect(find.text('建议先补充包含案例细节的视频或图文，再重新生成。'), findsOneWidget);
    expect(find.text('查看本次工作日志'), findsOneWidget);

    await tester.tap(find.text('查看本次工作日志'));
    await tester.pumpAndSettle();
    expect(find.text('工作日志'), findsOneWidget);
    expect(find.textContaining('生成中断：'), findsOneWidget);
  });

  testWidgets('资产生成完成后关闭弹窗并返回新建资产记录用于默认打开预览', (tester) async {
    final directory =
        Directory.systemTemp.createTempSync('creator-asset-auto-preview-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final store = _NewAssetStore();
    final expertRow = {
      'id': 'author-1',
      'name': '预算博主',
      'version': 1,
      'evidence': jsonEncode([
        {
          'id': 'e1',
          'work_id': 'w1',
          'source_version': 1,
          'start_ms': 1000,
          'end_ms': 4000,
          'url': 'https://www.douyin.com/video/1234567890123456789',
          'text': '先核对已有支出',
        }
      ]),
      'content': jsonEncode({
        'methods': [
          {
            'id': 'm1',
            'problem': '核对预算',
            'steps': [
              {
                'action': '列出现有支出',
                'evidence_ids': ['e1'],
              }
            ],
          }
        ],
      }),
    };
    LocalRow? created;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        creatorAssetDirectoryProvider.overrideWithValue(() async => directory),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async {
                  created = await showDialog<LocalRow>(
                    context: context,
                    builder: (_) => CreatorAssetDialog(
                      kind: CreatorAssetKind.web,
                      experts: [expertRow],
                      store: store,
                      canGenerate: true,
                      resolveModel: (_) async => (
                        snapshot: const {'provider_id': 'deepseek'},
                        complete: (_, payload) async {
                          final data = payload as Map;
                          if (data.containsKey('sections')) {
                            return '{"approved":true}';
                          }
                          return jsonEncode({
                            'sections': [
                              for (final heading in CreatorAssetKind.web.sections)
                                {
                                  'heading': heading,
                                  'text': '先核对已有支出',
                                  'evidence_ids': ['e1'],
                                }
                            ],
                          });
                        },
                      ),
                    ),
                  );
                },
                child: const Text('打开生成弹窗'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('打开生成弹窗'));
    await tester.pumpAndSettle();

    final titleField = find.descendant(
      of: find.byKey(const ValueKey('roundtable-asset-title')),
      matching: find.byType(TextField),
    );
    await tester.enterText(titleField, '预算验证页');
    await tester.tap(find.text('生成'));
    for (var attempt = 0; attempt < 60 && created == null; attempt++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();

    expect(created, isNotNull);
    expect(created!['kind'], 'web');
    expect(created!['title'], '预算验证页');
    expect(created!['file_path'], endsWith('.html'));
    expect(File('${directory.path}/${created!['file_path']}').existsSync(),
        isTrue);
  });

  testWidgets('小窗滚动资产表单时底部操作可见，移除标签同步来源勾选', (tester) async {
    await tester.binding.setSurfaceSize(const Size(520, 360));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: CreatorAssetDialog(
            kind: CreatorAssetKind.ebook,
            experts: [
              for (var index = 0; index < 16; index++)
                {'id': 'author-$index', 'name': '来源博主 $index', 'version': 1},
            ],
            store: _RoundtableStore(const [], null, const []),
            canGenerate: true,
            resolveModel: (_) => throw StateError('这个用例只验证表单布局'),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final generate = find.widgetWithText(FilledButton, '生成');
    final cancel = find.widgetWithText(TextButton, '取消');
    expect(generate.hitTestable(), findsOneWidget);
    expect(cancel.hitTestable(), findsOneWidget);

    final source = find.widgetWithText(CheckboxListTile, '来源博主 0');
    expect(source, findsOneWidget);
    expect(tester.widget<CheckboxListTile>(source).value, isTrue);

    final chip = find.widgetWithText(InputChip, '来源博主 0');
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    expect(generate.hitTestable(), findsOneWidget);
    final delete =
        find.descendant(of: chip, matching: find.byIcon(Icons.close));
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(chip, findsNothing);
    expect(tester.widget<CheckboxListTile>(source).value, isFalse);
    expect(find.text('已选 15 / 16 位'), findsOneWidget);

    final selectAll = find.widgetWithText(TextButton, '全选');
    await tester.ensureVisible(selectAll);
    await tester.pumpAndSettle();
    await tester.tap(selectAll);
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(source).value, isTrue);
    expect(find.text('已选 16 / 16 位'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('三种完整资产列表分别显示类型、总数和操作', (tester) async {
    await open(tester, const Size(1400, 960), assets: [
      {'kind': 'ebook', 'title': '电子书甲', 'created': 1000},
      {'kind': 'web', 'title': '网页甲', 'created': 1000},
      {'kind': 'skill', 'title': '技能甲', 'created': 1000},
    ]);
    await tester.tap(find.text('知识资产'));
    await tester.pumpAndSettle();
    for (final (index, kind) in ['电子书', '网页', '技能'].indexed) {
      final more = find.text('查看更多').at(index);
      await tester.ensureVisible(more);
      await tester.tap(more);
      await tester.pumpAndSettle();
      final dialog = find.byType(Dialog);
      expect(find.descendant(of: dialog, matching: find.text('$kind资产')),
          findsOneWidget);
      expect(find.descendant(of: dialog, matching: find.text('1 项$kind')),
          findsOneWidget);
      expect(find.descendant(of: dialog, matching: find.text('$kind甲')),
          findsOneWidget);
      expect(find.descendant(of: dialog, matching: find.byTooltip('打开')),
          findsOneWidget);
      expect(find.descendant(of: dialog, matching: find.byTooltip('下载')),
          findsOneWidget);
      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('900×859 窄高窗口铺满背景并保持桌子比例和模型入口', (tester) async {
    // 社区版 900 宽窗口扣除 180 的应用导航。
    await open(tester, const Size(720, 859));
    final scene = find.byKey(const ValueKey('roundtable-scene'));
    final size = tester.getSize(scene);
    expect(size.height, greaterThan(600));
    final table = find.byKey(const ValueKey('roundtable-table-0'));
    expect(tester.getSize(table).aspectRatio, closeTo(1586 / 992, .001));
    expect(tester.widget<Image>(scene).fit, BoxFit.cover);
    expect(find.byTooltip('展开博主列表'), findsOneWidget);
    expect(tester.getCenter(_creatorPanelButton).dx,
        greaterThan(tester.getRect(scene).right));
    final configure = find.byKey(const ValueKey('roundtable-configure-model'));
    expect(configure, findsOneWidget);
    expect(tester.getCenter(configure).dy,
        closeTo(tester.getCenter(find.text('博主蒸馏')).dy, 4));
    expect(find.text('向圆桌专家提问…'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('博主列表在页面内展开，圆桌可操作且收起后恢复宽度', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 805);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await open(tester, const Size(900, 805), creators: [
      {'id': 'a', 'name': '测试博主', 'work_count': 1},
    ]);
    final scene = find.byKey(const ValueKey('roundtable-scene'));
    final rail = find.byKey(const ValueKey('roundtable-compact-creators'));
    final sceneRect = tester.getRect(scene);
    expect(sceneRect.width, greaterThan(760));
    expect(tester.getSize(rail).width, 52);
    expect(tester.getRect(rail).left, greaterThan(sceneRect.right));
    expect(find.byTooltip('添加博主'), findsOneWidget);
    expect(find.byTooltip('配置渠道'), findsOneWidget);
    final expandButton = tester.widget<IconButton>(_creatorPanelButton);
    final expandIcon = expandButton.icon as Transform;
    expect(expandIcon.transform.entry(0, 0), -1);
    expect(expandIcon.child, isA<SvgPicture>());
    expect(expandButton.style?.backgroundColor?.resolve({}), isNull);
    final addButton = find.byWidgetPredicate(
        (item) => item is IconButton && item.tooltip == '添加博主');
    final addFace = tester.widget<IconButton>(addButton).icon as Ink;
    expect((addFace.child as Icon).color, Colors.white);
    expect(_creatorPanel, findsNothing);

    await _openCreatorPanel(tester);
    final expandedScene = tester.getRect(scene);
    expect(expandedScene.width, lessThan(sceneRect.width));
    expect(expandedScene.height, sceneRect.height);
    expect(tester.getRect(_creatorPanel).left, greaterThan(expandedScene.right));
    final composer = find.byKey(const ValueKey('roundtable-stage-composer'));
    expect(tester.getRect(composer).bottom, expandedScene.bottom - 12);
    await tester.binding.setSurfaceSize(const Size(720, 805));
    await tester.pumpAndSettle();
    final narrowInput = tester.getRect(composer);
    final narrowStage = tester.getRect(scene);
    expect(narrowInput.top, greaterThan(narrowStage.center.dy));
    expect(narrowInput.bottom, narrowStage.bottom - 12);
    await tester.binding.setSurfaceSize(const Size(900, 805));
    await tester.pumpAndSettle();
    expect(tester.getRect(_creatorPanel).right, closeTo(880, 1));
    expect(find.byTooltip('放大圆桌').hitTestable(), findsOneWidget);
    expect(find.text('测试博主').hitTestable(), findsOneWidget);
    final knowledgeTab = find.text('知识资产');
    expect(tester.getTopLeft(_creatorPanel).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(knowledgeTab).dy));
    await tester.tap(knowledgeTab);
    await tester.pumpAndSettle();
    expect(_creatorPanel, findsNothing);
    await tester.tap(find.text('博主圆桌'));
    await tester.pumpAndSettle();
    expect(_creatorPanel, findsNothing);
    await _openCreatorPanel(tester);
    await tester.tapAt(const Offset(40, 400));
    await tester.pumpAndSettle();
    expect(_creatorPanel, findsOneWidget);
    final creatorRow = tester.getRect(find.widgetWithText(ListTile, '测试博主'));
    await tester.tapAt(Offset(creatorRow.left + 2, creatorRow.center.dy));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回博主列表'));
    await tester.pumpAndSettle();
    expect(_creatorPanel, findsOneWidget);
    await tester.tap(find.byTooltip('收起博主列表'));
    await tester.pumpAndSettle();
    expect(_creatorPanel, findsNothing);
    expect(tester.getRect(scene), sceneRect);
    await tester
        .tap(find.byKey(const ValueKey('roundtable-compact-creator-a')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('返回圆桌'), findsOneWidget);
    expect(find.text('测试作品'), findsWidgets);
    await tester.tap(find.byTooltip('返回圆桌'));
    await tester.pumpAndSettle();
    expect(_creatorPanel, findsNothing);
    expect(rail, findsOneWidget);
    expect(tester.getRect(scene), sceneRect);
    expect(tester.takeException(), isNull);
  });

  testWidgets('悬浮聊天按圆桌居中并隐藏重复提问栏', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await open(tester, const Size(1280, 800),
        store: _RoundtableDraftStore(), sidebarWidth: 180);
    final stage = find.byKey(const ValueKey('roundtable-scene'));
    final composer = find.byKey(const ValueKey('roundtable-stage-composer'));
    final stageInput = find.byKey(const ValueKey('roundtable-stage-question'));
    final stageExperts = find.byKey(const ValueKey('roundtable-stage-experts'));
    expect(find.descendant(of: stageExperts, matching: find.text('1 位专家')),
        findsOneWidget);
    expect(
        find.descendant(of: stageExperts, matching: find.byType(CircleAvatar)),
        findsOneWidget);
    Finder standardButton(String tooltip) => find.byWidgetPredicate(
        (widget) => widget is UiIconButton && widget.tooltip == tooltip);

    void expectStandardButton(Finder button, IconData icon) {
      expect(tester.getSize(button), const Size.square(32));
      final widget = tester.widget<UiIconButton>(button);
      expect(widget.iconSize, 16);
      expect(widget.icon, icon);
    }

    final stageExpand = standardButton('全屏展开对话');
    expectStandardButton(stageExpand, CupertinoIcons.fullscreen);

    void expectComposerAlignment(Finder input, List<Finder> controls) {
      final outline = find
          .descendant(of: input, matching: find.byType(InputDecorator))
          .first;
      final editor =
          find.descendant(of: input, matching: find.byType(EditableText));
      final fieldRect = tester.getRect(outline);
      final decoration = tester.widget<InputDecorator>(outline).decoration;
      final fieldBorder = decoration.enabledBorder! as OutlineInputBorder;
      final expertButton = find.descendant(
          of: controls.first, matching: find.byType(TextButton));
      final expertStyle = tester.widget<TextButton>(expertButton).style!;
      final expertShape =
          expertStyle.shape!.resolve({})! as RoundedRectangleBorder;
      expect(fieldBorder.borderRadius, BorderRadius.circular(10));
      expect(expertShape.borderRadius, fieldBorder.borderRadius);
      expect(expertStyle.side?.resolve({}), isNotNull);
      expect(fieldRect.height, 36);
      expect(tester.getCenter(editor).dy, closeTo(fieldRect.center.dy, 1));
      for (final control in controls) {
        final actual = tester.getRect(control);
        expect(actual.center.dy, closeTo(fieldRect.center.dy, 1));
      }
    }

    expectComposerAlignment(stageInput, [stageExperts, stageExpand]);
    final stageRect = tester.getRect(stageInput);
    await tester.tapAt(Offset(stageRect.center.dx, stageRect.top + 3));
    await tester.pumpAndSettle();
    final panel = find.byKey(const ValueKey('roundtable-chat-panel'));
    final stageZoom = find.byKey(const ValueKey('roundtable-zoom-reset'));
    final stageSeats = find.byKey(const ValueKey('roundtable-seat-settings'));
    expect(stageZoom, findsOneWidget);
    expect(stageSeats, findsOneWidget);
    expect(tester.getCenter(panel).dx, closeTo(tester.getCenter(stage).dx, 1));
    expect(tester.getSize(panel).width, greaterThan(800));
    expect(tester.getSize(panel).height, greaterThan(400));
    expect(
        tester.getRect(panel).bottom, lessThan(tester.getRect(stage).bottom));
    final send = find.byWidgetPredicate(
        (item) => item is IconButton && item.tooltip == '发送');
    final expand = standardButton('放大对话');
    expectStandardButton(expand, CupertinoIcons.fullscreen);
    expectStandardButton(standardButton('关闭'), CupertinoIcons.chevron_down);
    expectStandardButton(standardButton('开启新对话'), CupertinoIcons.pencil);
    final select = find.byKey(const ValueKey('roundtable-chat-experts'));
    expect(find.descendant(of: select, matching: find.text('1 位专家')),
        findsOneWidget);
    expect(find.descendant(of: select, matching: find.byType(CircleAvatar)),
        findsOneWidget);
    final selectButton =
        find.descendant(of: select, matching: find.byType(TextButton));
    final selectStyle = tester.widget<TextButton>(selectButton).style!;
    expect(selectStyle.backgroundColor?.resolve({}), const Color(0xFFEEF7F9));
    expect(selectStyle.side?.resolve({})?.color, const Color(0xFFD7EAEF));
    expect(selectStyle.foregroundColor!.resolve({}), const Color(0xFF193A46));
    final input = find.byKey(const ValueKey('roundtable-chat-question'));
    final disabledFace = tester.widget<IconButton>(send).icon as Ink;
    expect((disabledFace.child as Icon).icon, Icons.send_rounded);
    expect(
        tester.widget<UiInputField>(input).focusNode?.hasPrimaryFocus, isTrue);
    tester.testTextInput.enterText('验收输入');
    await tester.pumpAndSettle();
    final activeFace = tester.widget<IconButton>(send).icon as Ink;
    final sendFace = activeFace.decoration as BoxDecoration;
    expect(sendFace.color, const Color(0xFF182332));
    expect(sendFace.shape, BoxShape.circle);
    expect((activeFace.child as Icon).color, Colors.white);
    expect(tester.getSize(send), const Size.square(32));
    expectComposerAlignment(input, [select, send]);
    expect(
      tester.getCenter(expand).dy,
      closeTo(tester.getCenter(standardButton('关闭')).dy, 1),
    );
    expect(composer, findsNothing);
    await tester.binding.setSurfaceSize(const Size(1080, 810));
    await tester.pumpAndSettle();
    final stageBounds = tester.getRect(stage);
    final railBounds = tester
        .getRect(find.byKey(const ValueKey('roundtable-compact-creators')));
    expect(stageBounds.top, closeTo(railBounds.top, 1));
    expect(stageBounds.bottom, closeTo(railBounds.bottom, 1));
    expect(tester.getCenter(panel).dx, closeTo(stageBounds.center.dx, 1));
    expect(tester.getRect(panel).bottom, closeTo(stageBounds.bottom - 12, 1));
    final expandTarget =
        find.descendant(of: expand, matching: find.byType(GestureDetector));
    Focus.of(tester.element(expandTarget)).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(stageZoom, findsNothing);
    expect(stageSeats, findsNothing);
    expectStandardButton(
        standardButton('退出全屏对话'), CupertinoIcons.fullscreen_exit);
    expectStandardButton(standardButton('收起对话'), CupertinoIcons.chevron_down);
    expect(
        tester.widget<UiInputField>(input).focusNode?.hasPrimaryFocus, isTrue);
    expectComposerAlignment(input, [select, send]);
    await tester.tap(find.byTooltip('退出全屏对话'));
    await tester.pumpAndSettle();
    expect(stageZoom, findsOneWidget);
    expect(stageSeats, findsOneWidget);
    expect(
        tester.widget<UiInputField>(input).focusNode?.hasPrimaryFocus, isTrue);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(composer, findsOneWidget);
  });

  testWidgets('从输入栏直接全屏，收起再打开保留草稿', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await open(tester, const Size(1280, 800), store: _RoundtableDraftStore());
    final question = find.byKey(const ValueKey('roundtable-chat-question'));
    await tester.tap(find.byTooltip('全屏展开对话'));
    await tester.pumpAndSettle();
    expect(find.text('对话列表'), findsOneWidget);
    final stageZoom = find.byKey(const ValueKey('roundtable-zoom-reset'));
    final stageSeats = find.byKey(const ValueKey('roundtable-seat-settings'));
    expect(stageZoom, findsNothing);
    expect(stageSeats, findsNothing);
    expect(tester.widget<UiInputField>(question).enabled, isTrue);
    expect(tester.widget<UiInputField>(question).focusNode?.hasPrimaryFocus,
        isTrue);
    tester.testTextInput.enterText('保留这一段未发送的问题');
    await tester.pump();
    expect(
        tester.widget<UiInputField>(question).controller?.text, '保留这一段未发送的问题');
    await tester.tap(find.byTooltip('收起对话'));
    await tester.pump();
    expect(stageZoom, findsNothing);
    expect(stageSeats, findsNothing);
    await tester.pumpAndSettle();
    expect(find.byType(CreatorRoundtableChat), findsNothing);
    expect(stageZoom, findsOneWidget);
    expect(stageSeats, findsOneWidget);
    await tester.tap(find.byWidgetPredicate((widget) =>
        widget is TextField && widget.decoration?.hintText == '向圆桌专家提问…'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('放大对话'), findsOneWidget);
    expect(tester.widget<UiInputField>(question).focusNode?.hasPrimaryFocus,
        isTrue);
    expect(
        tester.widget<UiInputField>(question).controller?.text, '保留这一段未发送的问题');
  });

  for (final reducedMotion in [false, true]) {
    testWidgets('对话过渡与系统减少动态效果匹配 $reducedMotion', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: reducedMotion);
      addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await open(tester, const Size(1280, 800), store: _RoundtableDraftStore());
      await tester.tap(find.byTooltip('全屏展开对话'));
      await tester.pumpAndSettle();
      final chat = find.byType(CreatorRoundtableChat);
      final expected =
          reducedMotion ? Duration.zero : const Duration(milliseconds: 260);
      final route = ModalRoute.of(tester.element(chat))!;
      expect(route.transitionDuration, expected);
      expect(route.reverseTransitionDuration, expected);
      final content = find.byKey(const ValueKey('roundtable-chat-panel'));
      expect(tester.widget<AnimatedContainer>(content).duration, expected);
    });
  }

  testWidgets('席位名牌切换下一轮专家，选择面板立即回显，新对话默认全选', (tester) async {
    SharedPreferences.setMockInitialValues({
      'creator_roundtable.display_seats.v1': ['a', 'b'],
    });
    await open(
      tester,
      const Size(1280, 800),
      store: _RoundtableDraftStore(const [
        {'id': 'a', 'name': '第一位博主'},
        {'id': 'b', 'name': '第二位博主'},
      ]),
    );
    final firstSeat = find.descendant(
      of: find.byKey(const ValueKey('roundtable-seat-0')),
      matching: find.text('第一位博主'),
    );
    await tester.tap(firstSeat);
    await tester.pumpAndSettle();
    expect(find.text('展示席位  2 / 8'), findsOneWidget);
    final picker = find.byKey(const ValueKey('roundtable-stage-experts'));
    expect(find.descendant(of: picker, matching: find.text('1 位专家')),
        findsOneWidget);
    expect(find.descendant(of: picker, matching: find.byType(CircleAvatar)),
        findsOneWidget);
    await tester.binding.setSurfaceSize(const Size(580, 650));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    await tester.pumpAndSettle();
    await tester.tap(picker);
    await tester.pumpAndSettle();
    final selectAll = find.widgetWithText(TextButton, '全选');
    final clear = find.widgetWithText(TextButton, '清空');
    final header = find.widgetWithText(UiSheetHeader, '选择专家');
    final composer = find.byKey(const ValueKey('roundtable-stage-composer'));
    final firstExpertRow = find.widgetWithText(ListTile, '第一位博主');
    expect(tester.getRect(firstExpertRow).bottom,
        lessThan(tester.getRect(composer).top));
    final close =
        find.descendant(of: header, matching: find.byType(UiIconButton));
    final allRect = tester.getRect(selectAll);
    final clearRect = tester.getRect(clear);
    final closeRect = tester.getRect(close);
    expect(allRect.height, 28);
    expect(clearRect.size, allRect.size);
    expect(closeRect.size, const Size.square(32));
    expect(tester.widget<UiIconButton>(close).icon, CupertinoIcons.xmark);
    expect(tester.widget<UiIconButton>(close).tooltip, '关闭');
    expect(clearRect.center.dy, allRect.center.dy);
    expect(closeRect.center.dy, allRect.center.dy);
    expect(clearRect.left - allRect.right, closeTo(4, .01));
    expect(closeRect.left - clearRect.right, closeTo(8, .01));
    final firstExpert = find.widgetWithText(ListTile, '第一位博主');
    expect(tester.widget<ListTile>(firstExpert).selected, isFalse);
    final secondExpert = find.widgetWithText(ListTile, '第二位博主');
    expect(tester.widget<ListTile>(secondExpert).selected, isTrue);
    expect(
        find.byKey(const ValueKey('roundtable-chat-question')), findsNothing);
    expect(tester.widget<ListTile>(firstExpert).leading, isA<CircleAvatar>());
    final selectedRow = tester.widget<ListTile>(secondExpert);
    expect(selectedRow.selectedTileColor, isNotNull);
    final check = find.descendant(
        of: secondExpert, matching: find.byIcon(Icons.check_rounded));
    expect(tester.getSize(check), const Size.square(18));
    expect(
        find.descendant(
            of: firstExpert, matching: find.byIcon(Icons.check_rounded)),
        findsNothing);
    await tester.tap(firstExpert);
    await tester.pumpAndSettle();
    expect(tester.widget<ListTile>(firstExpert).selected, isTrue);
    expect(tester.widget<TextButton>(selectAll).onPressed, isNull);
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(tester.widget<ListTile>(secondExpert).selected, isFalse);
    expect(tester.widget<TextButton>(clear).onPressed, isNull);
    await tester.tap(selectAll);
    await tester.pumpAndSettle();
    expect(tester.widget<ListTile>(secondExpert).selected, isTrue);
    await tester.tap(clear);
    await tester.pumpAndSettle();
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(find.descendant(of: picker, matching: find.text('选择专家')),
        findsOneWidget);
    await tester.tap(find.byTooltip('全屏展开对话'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('开启新对话'));
    await tester.pumpAndSettle();
    final chatPicker = find.byKey(const ValueKey('roundtable-chat-experts'));
    expect(find.descendant(of: chatPicker, matching: find.text('2 位专家')),
        findsOneWidget);
    expect(find.descendant(of: chatPicker, matching: find.byType(CircleAvatar)),
        findsNWidgets(2));
    await tester.tap(chatPicker);
    await tester.pumpAndSettle();
    expect(tester.widget<ListTile>(firstExpert).selected, isTrue);
    expect(tester.widget<ListTile>(secondExpert).selected, isTrue);
    await tester.tap(find.byTooltip('收起对话'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: picker, matching: find.text('2 位专家')),
        findsOneWidget);
    expect(find.text('展示席位  2 / 8'), findsOneWidget);
  });

  testWidgets('展示席位切换即时生效，关闭弹窗或重新打开后保持已保存状态', (tester) async {
    const creators = [
      {
        'id': 'a',
        'name': '席位测试博主',
        'avatar_url': 'https://p3.douyinpic.com/creator.png',
        'work_count': 1,
      },
    ];
    final root = Directory.systemTemp.createTempSync('roundtable-seat-save-');
    addTearDown(() => root.deleteSync(recursive: true));
    final png = File('assets/images/creator_roundtable_douyin.png')
        .copySync('${root.path}/portrait.png');
    final portraits = _RoundtablePortraitFixture(png, allReady: true);
    await open(
      tester,
      const Size(880, 760),
      creators: creators,
      portraits: portraits,
      mediaDirectory: () async => root,
    );
    final settings = find.byKey(const ValueKey('roundtable-seat-settings'));
    await tester.tap(settings);
    await tester.pumpAndSettle();
    await tester.tap(find.text('未展示'));
    await tester.pumpAndSettle();
    expect(find.textContaining('已展示 1 / 8 席'), findsOneWidget);
    // 无需点击「完成」，直接关闭弹窗后变更已生效并持久化
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('展示席位  1 / 8'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await open(
      tester,
      const Size(880, 760),
      creators: creators,
      portraits: portraits,
      mediaDirectory: () async => root,
    );
    expect(find.text('展示席位  1 / 8'), findsOneWidget);
    expect(find.text('席位测试博主'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('设置展示席位支持多位博主并行生成形象并自动分配不同席位', (tester) async {
    const creators = [
      {
        'id': 'a',
        'name': '并行博主甲',
        'avatar_url': 'https://p3.douyinpic.com/a.png',
        'work_count': 1,
      },
      {
        'id': 'b',
        'name': '并行博主乙',
        'avatar_url': 'https://p3.douyinpic.com/b.png',
        'work_count': 1,
      },
    ];
    final root =
        Directory.systemTemp.createTempSync('roundtable-seat-parallel-');
    addTearDown(() => root.deleteSync(recursive: true));
    final png = File('assets/images/creator_roundtable_douyin.png')
        .copySync('${root.path}/portrait.png');
    final portraits = _ParallelSeatPortraitFixture(png);
    await open(
      tester,
      const Size(920, 760),
      creators: creators,
      configureModels: true,
      portraits: portraits,
      mediaDirectory: () async => root,
    );

    await tester.tap(find.byKey(const ValueKey('roundtable-seat-settings')));
    await tester.pumpAndSettle();
    expect(find.text('一键并行生成'), findsOneWidget);

    await tester.tap(find.text('一键并行生成'));
    await tester.pump();
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    // 两位博主同时进入生成中，且分配到了互不冲突的 0 席和 1 席
    expect(portraits.inFlightSlots, {'a': 0, 'b': 1});
    expect(find.text('生成中…'), findsNWidgets(2));

    // 乱序完成（乙先完成、甲后完成），两者均自动入座
    portraits.complete('b');
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.textContaining('已展示 1 / 8 席'), findsOneWidget);

    portraits.complete('a');
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.textContaining('已展示 2 / 8 席'), findsOneWidget);

    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('展示席位  2 / 8'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('旧席位缺图时自动补生成，重绘或重开复用已保存形象', (tester) async {
    SharedPreferences.setMockInitialValues({
      'creator_roundtable.display_seats.v1': ['a'],
    });
    final root =
        Directory.systemTemp.createTempSync('roundtable-seat-backfill-');
    addTearDown(() => root.delete(recursive: true));
    final png = File('assets/images/creator_roundtable_douyin.png')
        .copySync('${root.path}/portrait.png');
    final portraits = _RoundtablePortraitFixture(png);
    Future<void> openPage() => open(
          tester,
          const Size(1024, 768),
          configureModels: true,
          portraits: portraits,
          mediaDirectory: () async => root,
          creators: const [
            {
              'id': 'a',
              'name': '旧席位',
              'avatar_url': 'https://p3.douyinpic.com/creator.png',
            }
          ],
        );
    await openPage();
    expect(portraits.requests, 1);
    expect(find.text('生成席位形象'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(portraits.requests, 1);
    portraits.response.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('generated-seat-0')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await openPage();
    expect(find.byKey(const ValueKey('generated-seat-0')), findsOneWidget);
    expect(portraits.requests, 1);
  });

  testWidgets('从圆桌发起生成，保存后仅对应博主入座，重开后保留形象', (tester) async {
    const creators = [
      {
        'id': 'a',
        'name': '席位测试博主',
        'avatar_url': 'https://p3.douyinpic.com/creator.png',
      },
      {'id': 'b', 'name': '暂无头像的博主'},
    ];
    final root = Directory.systemTemp.createTempSync('roundtable-portrait-ui-');
    addTearDown(() => root.delete(recursive: true));
    final png = File('assets/images/creator_roundtable_douyin.png')
        .copySync('${root.path}/portrait.png');
    final portraits = _RoundtablePortraitFixture(png);
    Future<void> openPage() => open(
          tester,
          const Size(1024, 768),
          configureModels: true,
          creators: creators,
          portraits: portraits,
          mediaDirectory: () async => root,
        );
    await openPage();
    expect(find.text('人物入座'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('roundtable-seat-settings')));
    await tester.pumpAndSettle();
    // 未生成形象前不能开启上桌
    await tester.tap(find.text('未展示').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('已展示 0 / 8 席'), findsOneWidget);
    expect(find.text('暂无公开头像'), findsOneWidget);
    expect(find.text('需先生成形象后再上桌'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '生成形象'));
    await tester.pumpAndSettle();
    expect(find.text('生成席位形象'), findsOneWidget);
    expect(find.text('席位测试博主 · 第 1 席'), findsOneWidget);
    expect(find.textContaining('将公开头像发送给所选图片服务'), findsOneWidget);
    final imageModelSelect = find.byType(UiSelect<int>);
    final select = tester.widget<UiSelect<int>>(imageModelSelect);
    expect(select.options.map((option) => option.label), ['测试图片编辑', '另一张图模型']);
    expect(select.value, 0);
    await tester.tap(find.widgetWithText(FilledButton, '生成形象'));
    await tester.pumpAndSettle();
    expect(find.text('生成中…'), findsOneWidget);
    portraits.response.complete();
    await tester.pumpAndSettle();
    // 生成完成后自动开启上桌并可重新生成
    expect(find.textContaining('已展示 1 / 8 席'), findsOneWidget);
    final regenerate = find.widgetWithText(TextButton, '重新生成');
    expect(regenerate, findsOneWidget);
    await tester.tap(regenerate);
    await tester.pumpAndSettle();
    await tester.tap(imageModelSelect);
    await tester.pumpAndSettle();
    await tester.tap(find.text('另一张图模型'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '生成形象'));
    await tester.pumpAndSettle();
    expect(portraits.requestedModels, ['gpt-image-1', 'gpt-image-1.5']);
    await tester.tap(find.widgetWithText(FilledButton, '完成'));
    await tester.pumpAndSettle();

    void expectSeatedPortrait() {
      expect(find.text('展示席位  1 / 8'), findsOneWidget);
      final image =
          tester.widget<Image>(find.byKey(const ValueKey('generated-seat-0')));
      expect((image.image as FileImage).file.path, png.path);
      expect(find.byKey(const ValueKey('generated-seat-1')), findsNothing);
    }

    expectSeatedPortrait();
    await tester.pumpWidget(const SizedBox.shrink());
    await openPage();
    expectSeatedPortrait();
  });

  testWidgets('人数变化后保留其他博主的原席号，重开后恢复', (tester) async {
    const creators = [
      {
        'id': 'a',
        'name': '第一席',
        'avatar_url': 'https://p3.douyinpic.com/a.png',
        'work_count': 1,
      },
      {
        'id': 'b',
        'name': '第二席',
        'avatar_url': 'https://p3.douyinpic.com/b.png',
        'work_count': 1,
      },
      {
        'id': 'c',
        'name': '新博主',
        'avatar_url': 'https://p3.douyinpic.com/c.png',
        'work_count': 1,
      },
    ];
    final root = Directory.systemTemp.createTempSync('roundtable-seat-order-');
    addTearDown(() => root.deleteSync(recursive: true));
    final png = File('assets/images/creator_roundtable_douyin.png')
        .copySync('${root.path}/portrait.png');
    final portraits = _RoundtablePortraitFixture(png, allReady: true);
    const size = Size(880, 760);
    await open(
      tester,
      size,
      creators: creators,
      portraits: portraits,
      mediaDirectory: () async => root,
    );
    final settings = find.byKey(const ValueKey('roundtable-seat-settings'));
    final first = find.byKey(const ValueKey('roundtable-seat-0'));
    final second = find.byKey(const ValueKey('roundtable-seat-1'));

    Future<void> edit(List<String> names) async {
      await tester.tap(settings);
      await tester.pumpAndSettle();
      for (final name in names) {
        await tester.tap(find.descendant(
          of: find.widgetWithText(ListTile, name).last,
          matching: find.byWidgetPredicate((widget) =>
              widget is Text && (widget.data == '未展示' || widget.data == '已上桌')),
        ));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();
    }

    await edit(['第一席', '第二席']);
    await edit(['第一席']);
    expect(first, findsNothing);
    expect(find.descendant(of: second, matching: find.text('第二席')),
        findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await open(
      tester,
      size,
      creators: creators,
      portraits: portraits,
      mediaDirectory: () async => root,
    );
    expect(first, findsNothing);
    expect(find.descendant(of: second, matching: find.text('第二席')),
        findsOneWidget);
    await edit(['新博主']);
    expect(
        find.descendant(of: first, matching: find.text('新博主')), findsOneWidget);
  });

  testWidgets('配置默认圆桌形象模型后，自动生成优先使用所选图片模型', (tester) async {
    final root = Directory.systemTemp.createTempSync('roundtable-default-p-');
    addTearDown(() => root.deleteSync(recursive: true));
    final png = File('assets/images/creator_roundtable_douyin.png')
        .copySync('${root.path}/portrait.png');
    final portraits = _RoundtablePortraitFixture(png);
    SharedPreferences.setMockInitialValues({
      'creator_roundtable.display_seats.v1': ['a'],
      'creator_roundtable.default_models.v1': jsonEncode({
        'portraitModel': jsonEncode(['images', 'gpt-image-1.5']),
      }),
    });
    await open(
      tester,
      const Size(1200, 800),
      configureModels: true,
      portraits: portraits,
      mediaDirectory: () async => root,
      creators: [
        {
          'id': 'a',
          'name': '默认形象博主',
          'avatar_url': 'https://cdn.example/a.png',
          'work_count': 1,
        },
      ],
    );
    expect(portraits.requestedModels, ['gpt-image-1.5']);
    portraits.response.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('独立博主圆桌进入配置页后展示蜂桥、深度求索、默认模型与媒体存储位置入口', (tester) async {
    await open(tester, const Size(1100, 800), standalone: true);
    await tester.tap(find.byKey(const ValueKey('roundtable-configure-model')));
    await tester.pump();
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pumpAndSettle();
    expect(find.text('配置'), findsOneWidget);
    expect(find.text('博主圆桌'), findsOneWidget);
    expect(find.text('BeeBridge'), findsWidgets);
    expect(find.text('深度求索'), findsOneWidget);
    expect(find.text('默认模型'), findsOneWidget);
    expect(find.text('媒体存储位置'), findsOneWidget);
    expect(find.text('添加服务商'), findsNothing);
    expect(find.text('OpenAI'), findsNothing);
  });

  testWidgets('粘贴博主主页分享文案默认全量分页拉取、防风控休眠并逐页落库记录断点', (tester) async {
    final store = _ProfileImportStore();
    final adapter = _ProfileImportAdapter();
    final pauseCalls = <int>[];
    await open(
      tester,
      const Size(1200, 850),
      store: store,
      configureModels: true,
      adapter: () => adapter,
      pagePause: (completedPages) {
        pauseCalls.add(completedPages);
        return const Duration(seconds: 4);
      },
      douyinSession: 'fixture',
    );
    await _openCreatorPanel(tester);
    await tester.tap(find.text('+ 添加博主'));
    await tester.pumpAndSettle();

    const shareText =
        '7- 长按复制此条消息，打开抖音搜索，查看TA的更多作品。 https://v.douyin.com/VJEKll0I_Co/ 5@7.com :9pm';
    final field = find.descendant(
      of: find.byKey(const ValueKey('roundtable-add-link')),
      matching: find.byType(EditableText),
    );
    await tester.enterText(field, shareText);
    await tester.tap(find.text('读取作品'));
    await tester.pumpAndSettle();

    expect(find.text('主页测试博主'), findsOneWidget);
    expect(find.textContaining('全部公开作品'), findsOneWidget);
    expect(find.textContaining('防风控随机休眠与断点续蒸'), findsOneWidget);

    await tester.tap(find.text('开始蒸馏'));
    await tester.pump();
    // 处于第 1 页后的防风控随机休眠期间，尚未拉取第 2 页
    expect(pauseCalls, [1]);
    expect(adapter.fetchedCursors, isEmpty);
    expect(find.textContaining('防风控随机休眠 4 秒'), findsOneWidget);

    // 休眠结束后自动继续拉取第 2 页并逐页落库完成同步任务
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(adapter.fetchedCursors, [20]);
    expect(store.importJobs['a']?['status'], 'complete');
    expect(store.checkpoints.first['persisted'], isTrue);
    expect(store.checkpoints.first['next_cursor'], 20);
    expect(store.checkpoints.last['next_cursor'], isNull);
    expect(store.works!.map((w) => w['id']), ['100000000001', '100000000002']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('添加博主在分页等待期间暂停，返回列表后从原页继续', (tester) async {
    final store = _ProfileImportStore();
    final adapter = _ProfileImportAdapter();
    await open(tester, const Size(1200, 850),
        store: store,
        configureModels: true,
        adapter: () => adapter,
        douyinSession: 'fixture',
        pagePause: (_) => const Duration(seconds: 4));
    await _openCreatorPanel(tester);
    await tester.tap(find.text('+ 添加博主'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('roundtable-add-link')),
        'https://v.douyin.com/VJEKll0I_Co/');
    await tester.tap(find.text('读取作品'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始蒸馏'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.widgetWithText(TextButton, '暂停'));
    await tester.pumpAndSettle();
    expect(find.text('已暂停 · 同步作品'), findsWidgets);
    expect(find.text('已暂停 · 同步作品 1 / 25 条，已保存 1 页。'),
        findsOneWidget);
    expect(store.importJobs['a']?['status'], 'paused');
    expect(adapter.fetchedCursors, isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, '继续同步'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(CreatorImportFeedback), findsNothing);
    expect(find.byType(CreatorSyncStatusBar), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(adapter.fetchedCursors, [20]);
    expect(store.works!.map((work) => work['id']),
        ['100000000001', '100000000002']);
    expect(store.importJobs['a']?['status'], 'complete');
    expect(tester.takeException(), isNull);
  });

  testWidgets('恢复归档时先记录剩余作品数，首条进度使用同一分母', (tester) async {
    final root = Directory.systemTemp.createTempSync('roundtable-archive-count-');
    addTearDown(() => root.deleteSync(recursive: true));
    const archivedFile = '12345678-1234-1234-1234-123456789abc.mp4';
    const archivedImage = '12345678-1234-1234-1234-123456789abc.jpg';
    const imageSource = 'https://p3.douyinpic.com/fixture.jpg';
    File('${root.path}/media/$archivedFile')
      ..createSync(recursive: true)
      ..writeAsBytesSync([0]);
    File('${root.path}/images/$archivedImage')
      ..createSync(recursive: true)
      ..writeAsBytesSync([0]);
    final store = _ImportStore();
    store.creators.add({
      'id': 'a', 'name': '归档恢复样本', 'channel': 'douyin',
      'source_account_id': 'archive-author', 'work_count': 4,
    });
    for (final i in [1, 2, 3]) {
      store.works!.add({
        'id': 'work-$i', 'source_work_id': '10000000000$i',
        'title': '视频 $i',
        'metadata': jsonEncode({if (i == 1) 'local_media_file': archivedFile}),
        if (i == 1) 'transcript': '已有逐字稿',
      });
    }
    store.works!.add({
      'id': 'work-4', 'source_work_id': '100000000004', 'title': '已归档图文',
      'metadata': jsonEncode({
        'images': [imageSource],
        'local_images': {'0': {'source': imageSource, 'file': archivedImage}},
      }),
    });
    store.importJobs['a'] = {
      'id': 'a', 'status': 'paused', 'stage': 'downloading',
      'result_payload': jsonEncode({
        'author_id': 'archive-author', 'cursors': [0], 'persisted': true,
        'works': {for (final i in [1, 2, 3, 4]) '10000000000$i': i},
      }),
    };
    final adapter = _WaitingArchiveAdapter();
    await open(tester, const Size(1200, 850), store: store,
        mediaDirectory: () async => root, adapter: () => adapter,
        douyinSession: 'fixture');
    await _openCreatorPanel(tester);
    await tester.tap(find.widgetWithText(TextButton, '继续处理'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 20 && !adapter.requested.isCompleted; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    final bar = tester.widget<CreatorSyncStatusBar>(
        find.byType(CreatorSyncStatusBar));
    expect(bar.statusLabel, startsWith('下载归档 2 / 4 条'));
    expect(bar.subtitle, '逐字稿提取 1 / 3 条');
    expect(bar.progress, 0.5);
    expect(adapter.requested.isCompleted, isTrue);
    expect(await adapter.requested.future, '100000000002');
    final restored = bar.logs[bar.logs.length - 2];
    expect(restored.text, '下载归档 2 / 4 条，剩余 2 条。');
    expect(restored.label, '恢复');
    expect(bar.logs.last.state, CreatorSyncLogState.active);
    expect(bar.logs.last.text, '${bar.statusLabel} · ${bar.subtitle}');
    expect(find.text('…'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('roundtable-sync-action')));
    await tester.pumpAndSettle();
    final stopped = tester.widget<CreatorSyncStatusBar>(
        find.byType(CreatorSyncStatusBar));
    expect(stopped.status, CreatorSyncVisualStatus.paused);
    expect(stopped.logs.last.label, '暂停');
    expect(stopped.logs.last.state, CreatorSyncLogState.warning);
    expect(stopped.logs.last.text, '已暂停 · 下载归档 2 / 4 条 · 逐字稿提取 1 / 3 条。');
    expect(stopped.logs.any((entry) => entry.state == CreatorSyncLogState.active),
        isFalse);
    expect(find.text('…'), findsNothing);
    adapter.detail.completeError(const DouyinCreatorException('测试结束'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('暂停的蒸馏任务在详情状态标签和提示区都使用黄色', (tester) async {
    final store = _DistillableImportStore();
    store.creators.add({
      'id': 'a', 'name': '暂停配色样本', 'channel': 'douyin',
      'source_account_id': 'paused-author', 'work_count': 1,
    });
    store.works!.add({'id': 'work', 'title': '测试作品', 'metadata': '{}'});
    store.importJobs['a'] = {'status': 'paused', 'stage': 'analyzing'};
    store._job = {
      'status': 'paused', 'source_snapshot': '[]', 'request_payload': '{}',
      'error': '已暂停，可继续蒸馏。',
    };
    await open(tester, const Size(1200, 850), store: store);
    await _openCreatorPanel(tester);
    await tester.tap(find.text('暂停配色样本'));
    await tester.pumpAndSettle();
    final bar = tester.widget<CreatorSyncStatusBar>(find.byType(CreatorSyncStatusBar));
    expect(bar.status, CreatorSyncVisualStatus.paused);
    for (final label in ['已暂停 · 蒸馏专家', '已暂停']) {
      expect(tester.widget<Text>(find.text(label)).style?.color,
          RoundtablePalette.warningInk);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('重开后更换默认模型，继续蒸馏只处理未保存批次并记录模型', (tester) async {
    SharedPreferences.setMockInitialValues({
      'creator_roundtable.default_models.v1': jsonEncode({
        'distillModel': jsonEncode(['test', 'gpt-test-b']),
      }),
    });
    final store = _DistillableImportStore();
    store.creators.add({
      'id': 'a',
      'name': '待续跑博主',
      'channel': 'douyin',
      'source_account_id': 'author-resume',
      'work_count': 2
    });
    final evidence = [
      for (final i in [1, 2])
        <String, Object>{
          'id': 'e$i',
          'work_id': 'w$i',
          'text': '先核对原始收据，再确认已付费用。',
        },
    ];
    store.importJobs['a'] = {
      'id': 'a',
      'status': 'interrupted',
      'stage': 'analyzing',
      'request_payload': '{"full_profile":true}',
      'result_payload':
          '{"author_id":"author-resume","cursors":[0],"works":{}}',
    };
    store._job = {
      'id': 'stored-expert',
      'status': 'interrupted',
      'request_payload': '{"creator_ids":["a"]}',
      'model_snapshot':
          '{"provider_id":"test","model_id":"gpt-test-a","model_name":"文本模型 A"}',
      'source_snapshot': jsonEncode(evidence),
      'result_payload': jsonEncode({
        'evidence_offset': 1,
        'batch': 1,
        'completed_groups': [0],
        'accepted_methods': [
          {
            'id': 'previous',
            'problem': '原有方法',
            'applies_when': '条件',
            'limits': '边界',
            'steps': [
              {
                'action': '核对原始收据',
                'evidence_ids': ['e1']
              }
            ]
          },
        ],
      }),
    };
    final client = _FakeDistillModelClient();
    await open(tester, const Size(1200, 850),
        store: store,
        configureModels: true,
        modelClient: client,
        douyinSession: 'fixture');
    await _openCreatorPanel(tester);
    expect(find.text('已中断 · 蒸馏专家'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '继续蒸馏'));
    await tester.pumpAndSettle();
    expect(find.byType(CreatorImportFeedback), findsNothing);
    expect(find.text('收起日志'), findsOneWidget);
    final bar = tester.widget<CreatorSyncStatusBar>(find.byType(CreatorSyncStatusBar));
    final messages = bar.logs.map((entry) => entry.text).join(' ');
    expect(messages, contains('蒸馏已完成 1 / 2 批，剩余 1 批。'));
    expect(messages, contains('默认模型已从 文本模型 A 改为 文本模型 B'));
    expect(messages, contains('蒸馏已完成 2 / 2 批。'));
    expect(messages, contains('蒸馏已完成，可在会话中选择该博主提问。'));
    expect(client.extractions, [('gpt-test-b', 'e2')]);
    final payload = jsonDecode(store._job!['result_payload'] as String) as Map;
    expect(payload['batch_models']['0']['model_id'], 'gpt-test-a');
    expect(payload['batch_models']['1']['model_id'], 'gpt-test-b');
    expect(store._job?['id'], 'stored-expert');
    expect(store.importJobs['a']?['status'], 'complete');
    expect(tester.takeException(), isNull);
  });

  testWidgets('图谱生成时暂停只记录一条已保存批次摘要', (tester) async {
    final store = _DistillableImportStore();
    store.creators.add({
      'id': 'a', 'name': '图谱暂停博主', 'channel': 'douyin',
      'source_account_id': 'graph-author',
    });
    store.importJobs['a'] = {
      'id': 'a', 'status': 'paused', 'stage': 'analyzing',
      'result_payload': jsonEncode({
        'author_id': 'graph-author', 'cursors': [0], 'works': {},
      }),
    };
    store._job = {
      'id': 'expert-job', 'status': 'paused',
      'request_payload': '{"creator_ids":["a"]}',
      'model_snapshot': '{"provider_id":"test","model_id":"gpt-test-a"}',
      'source_snapshot': jsonEncode([
        {'id': 'e1', 'work_id': 'w1', 'text': '先核对原始收据，再确认已付费用。'},
      ]),
      'result_payload': jsonEncode({
        'completed_groups': [0],
        'accepted_methods': [
          {
            'id': 'method', 'problem': '费用核对',
            'steps': [{'action': '核对收据', 'evidence_ids': ['e1']}],
          },
        ],
      }),
    };
    final topicResponse = Completer<String>();
    await open(tester, const Size(1200, 850),
        store: store, configureModels: true, douyinSession: 'fixture',
        modelClient: _FakeDistillModelClient(topicResponse: topicResponse.future));
    await _openCreatorPanel(tester);
    await tester.tap(find.widgetWithText(TextButton, '继续蒸馏'));
    await tester.pumpAndSettle();
    CreatorSyncStatusBar bar() => tester.widget(find.byType(CreatorSyncStatusBar));
    expect(bar().statusLabel, '知识图谱 · 主题归类 0 / 1 批');

    await tester.tap(find.byKey(const ValueKey('roundtable-sync-action')));
    await tester.pump();
    expect(bar().logs.last.text, '正在保存断点…');
    expect(bar().logs.last.state, CreatorSyncLogState.active);
    topicResponse.complete('{"memberships":[]}');
    await tester.pumpAndSettle();

    expect(store._job?['status'], 'paused');
    expect(store.importJobs['a']?['status'], 'paused');
    final pauses = bar().logs.where((entry) => entry.label == '暂停');
    expect(pauses.single.text, '已暂停 · 知识图谱 · 主题归类 0 / 1 批。');
    expect(pauses.single.state, CreatorSyncLogState.warning);
    expect(bar().logsOpen, isTrue);
  });

  testWidgets('再次添加已上桌博主的主页分享时提示已在圆桌中并自动接续已有断点', (tester) async {
    const authorId = 'MS4wLjABAAAA9mmcPZPaFIqlaHXNroR0LZ2fzmQIgqEg8dk9StS-YYM';
    final store = _ProfileImportStore(
      pendingSyncJob: {
        'id': 'old-sync-job',
        'status': 'failed',
        'request_payload': jsonEncode({'creator_id': 'a', 'latest': null}),
        'model_snapshot': jsonEncode({'selection': null}),
        'result_payload': jsonEncode({
          'author_id': authorId,
          'next_cursor': 60,
          'cursors': [0, 20],
          'persisted': true,
          'works': {'100000000001': 20, '100000000009': 15},
        }),
      },
    )..creators.add({
        'id': 'a',
        'name': '主页测试博主',
        'source_account_id': authorId,
        'work_count': 25,
        'channel': 'douyin',
      });
    final adapter = _ProfileImportAdapter();
    await open(
      tester,
      const Size(1200, 850),
      store: store,
      configureModels: true,
      adapter: () => adapter,
      douyinSession: 'fixture',
    );
    await _openCreatorPanel(tester);
    await tester.tap(find.text('+ 添加博主'));
    await tester.pumpAndSettle();

    const shareText =
        '7- 长按复制此条消息，打开抖音搜索，查看TA的更多作品。 https://v.douyin.com/VJEKll0I_Co/ 5@7.com :9pm';
    final field = find.descendant(
      of: find.byKey(const ValueKey('roundtable-add-link')),
      matching: find.byType(EditableText),
    );
    await tester.enterText(field, shareText);
    await tester.tap(find.text('读取作品'));
    await tester.pumpAndSettle();

    expect(find.text('已在圆桌中'), findsOneWidget);
    expect(find.textContaining('检测到上次同步断点（已读 2 页 · 2 条）'), findsOneWidget);

    await tester.tap(find.text('开始蒸馏'));
    await tester.pumpAndSettle();

    expect(store.adoptedSyncJob, 'old-sync-job');
    expect(store.importJobs['a']?['status'], 'complete');
    expect(adapter.fetchedCursors, [60]);
    expect(store.creators.length, 1);
    expect(tester.takeException(), isNull);
  });

  test('formatDouyinCookieHeader 优先精确域名去重并校验登录态字段', () {
    expect(
      formatDouyinCookieHeader([
        Cookie(name: 'ttwid', value: 'root', domain: '.douyin.com'),
        Cookie(name: 'other', value: 'x', domain: 'example.com'),
      ]),
      isEmpty,
    );
    final header = formatDouyinCookieHeader([
      Cookie(name: 'sessionid', value: 'old-wildcard', domain: '.douyin.com'),
      Cookie(name: 'sessionid', value: 'exact-host', domain: 'www.douyin.com'),
      Cookie(name: 'sessionid', value: 'sub-later', domain: '.douyin.com'),
      Cookie(name: 'ttwid', value: 'abc', domain: '.douyin.com'),
      Cookie(name: 'evil', value: 'ignored', domain: 'notdouyin.com'),
      Cookie(name: 'bad\n', value: 'v\r\n', domain: 'www.douyin.com'),
    ]);
    expect(header, 'sessionid=exact-host; ttwid=abc');
  });

  testWidgets('蒸馏新博主时首步展示生成形象并与后台蒸馏并行更新状态', (tester) async {
    SharedPreferences.setMockInitialValues({
      'creator_roundtable.model.v1': jsonEncode(['test', 'gpt-test-a']),
    });
    final root = Directory.systemTemp.createTempSync('roundtable-portrait-step-');
    addTearDown(() => root.delete(recursive: true));
    final png = File('assets/images/creator_roundtable_douyin.png')
        .copySync('${root.path}/portrait.png');
    final portraits = _RoundtablePortraitFixture(png);
    final credentials = _ParallelPortraitCredentials();
    final adapter = _ImportAdapter(
      avatar: 'https://p3.douyinpic.com/creator.png',
      articleBody: '先核对原始收据，再确认已付费用。',
    )..reads = 1;
    await open(
      tester,
      const Size(1200, 800),
      store: _ImportStore(),
      configureModels: true,
      credentials: credentials,
      portraits: portraits,
      mediaDirectory: () async => root,
      adapter: () => adapter,
      douyinSession: 'fixture',
    );
    await tester.tap(find.byTooltip('关闭引导'));
    await tester.pumpAndSettle();
    await _openCreatorPanel(tester);
    await tester.tap(find.text('+ 添加博主'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('roundtable-add-link')),
      'https://v.douyin.com/QSOW49trZuA/',
    );
    await tester.tap(find.text('读取作品'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始蒸馏'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    // 首步展示生成形象，同时蒸馏已在后台并行推进
    expect(find.text('生成形象'), findsOneWidget);
    expect(find.textContaining('正在后台生成第 1 席形象'), findsOneWidget);
    expect(find.text('正在准备作品…'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('生成形象')).dy,
      lessThan(tester.getTopLeft(find.text('保存作品')).dy),
    );

    // 切到后台处理后，博主列表同时反馈蒸馏与形象生成状态
    await tester.tap(find.text('后台处理'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('蒸馏中 · 生成形象中'), findsOneWidget);

    // 形象先生成完成，自动入座并实时更新列表与进度弹窗状态
    portraits.response.complete();
    await tester.pump();
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(find.text('蒸馏中'), findsOneWidget);
    expect(find.text('蒸馏中 · 生成形象中'), findsNothing);
    expect(find.text('展示席位  1 / 8'), findsOneWidget);

    await tester.tap(find.text('查看进度'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('圆桌形象已生成，已安排第 1 席。'), findsOneWidget);
    await tester.tap(find.byTooltip('返回博主列表'));
    await tester.pump();

    credentials.active.complete(null);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('博主详情处于媒体或蒸馏处理中时默认展开日志并实时追加进度', (tester) async {
    SharedPreferences.setMockInitialValues({
      'creator_roundtable.model.v1': jsonEncode(['test', 'gpt-test-a']),
    });
    final credentials = _QueuedSyncCredentials();
    final adapter = _ImportAdapter(
      articleBody: '先核对原始收据，再确认已付费用。',
    )..reads = 1;
    await open(
      tester,
      const Size(1200, 800),
      store: _ImportStore(),
      configureModels: true,
      credentials: credentials,
      adapter: () => adapter,
      douyinSession: 'fixture',
    );
    await tester.tap(find.byTooltip('关闭引导'));
    await tester.pumpAndSettle();
    await _openCreatorPanel(tester);
    await tester.tap(find.text('+ 添加博主'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('roundtable-add-link')),
      'https://v.douyin.com/QSOW49trZuA/',
    );
    await tester.tap(find.text('读取作品'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始蒸馏'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text('后台处理'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    // 点开博主详情，当前正在蒸馏处理中，应默认展开日志且展示实时蒸馏日志
    await tester.tap(find.text('单条导入博主').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('收起日志'), findsOneWidget);
    expect(find.text('正在准备作品…'), findsWidgets);

    // 手动可收起日志
    await tester.tap(find.text('收起日志'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('查看日志'), findsOneWidget);

    credentials.active.complete(null);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('作品列表向下滚动时右侧作品详情吸顶并可就地切换作品', (tester) async {
    await open(
      tester,
      const Size(1200, 750),
      creators: [
        {'id': 'a', 'name': '吸顶测试博主', 'work_count': 20},
      ],
      works: [
        for (var i = 1; i <= 20; i++)
          {
            'id': 'w$i',
            'title': '测试作品 $i',
            'source_url': 'https://www.douyin.com/video/123456789012345678$i',
          },
      ],
    );
    await _openCreatorPanel(tester);
    await tester.tap(find.text('吸顶测试博主'));
    await tester.pumpAndSettle();

    final scroll = find.byKey(const ValueKey('roundtable-works-scroll'));
    final viewportTop = tester.getTopLeft(scroll).dy;
    final detailFinder = find.byKey(const ValueKey('work-detail-w1'));
    expect(detailFinder, findsOneWidget);
    final initialDetailTop = tester.getTopLeft(detailFinder).dy;
    expect(initialDetailTop, greaterThan(viewportTop + 40));

    // 向下滚动超过顶部同步卡片高度后，右侧作品详情应吸附在视口顶部
    await tester.drag(scroll, const Offset(0, -650));
    await tester.pumpAndSettle();
    final stickyDetailTop = tester.getTopLeft(detailFinder).dy;
    expect(stickyDetailTop, inInclusiveRange(viewportTop, viewportTop + 12));

    // 点击列表中下方作品，右侧吸顶详情原地更新且仍位于视口顶部
    await tester.tap(find.text('测试作品 12').first);
    await tester.pumpAndSettle();
    final switchedDetail = find.byKey(const ValueKey('work-detail-w12'));
    expect(switchedDetail, findsOneWidget);
    expect(
      tester.getTopLeft(switchedDetail).dy,
      inInclusiveRange(viewportTop, viewportTop + 12),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('详情页发起的同步与蒸馏状态实时同步到外层博主列表，点查看进度直达详情', (tester) async {
    SharedPreferences.setMockInitialValues({
      'creator_roundtable.model.v1': jsonEncode(['test', 'gpt-test-a']),
    });
    final store = _QueuedSyncStore();
    final credentials = _QueuedSyncCredentials();
    final adapter = _WaitingSyncAdapter();
    await open(
      tester,
      const Size(1200, 750),
      store: store,
      configureModels: true,
      credentials: credentials,
      douyinSession: 'fixture',
      adapter: () => adapter,
    );
    await _openCreatorPanel(tester);
    await tester.tap(find.text('正在蒸馏的博主'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续生成'));
    await tester.pumpAndSettle();

    // 返回外层圆桌，右侧博主列表同步显示「蒸馏中」和「查看进度」
    await tester.tap(find.byTooltip('返回博主列表'));
    await tester.pumpAndSettle();
    expect(find.text('蒸馏中'), findsOneWidget);
    expect(find.text('查看进度'), findsOneWidget);

    // 点外层「查看进度」直接进入详情页且日志已展开
    await tester.tap(find.text('查看进度'));
    await tester.pumpAndSettle();
    expect(find.text('收起日志'), findsOneWidget);

    credentials.active.complete(null);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('重启后中断任务显示已暂停并可直接继续，失败任务则展示失败原因与查看原因', (tester) async {
    SharedPreferences.setMockInitialValues({
      'creator_roundtable.model.v1': jsonEncode(['test', 'gpt-test-a']),
    });
    final credentials = _QueuedSyncCredentials();
    final work = {
      'id': 'work',
      'creator_id': 'a',
      'source_version': 1,
      'source_url': 'https://www.douyin.com/video/1234567890123456789',
      'title': '可引用的作品',
      'transcript': '先核对凭证再发布结论。',
      'metadata': jsonEncode({
        'transcript_cues': [
          {'start_ms': 0, 'end_ms': 4000, 'text': '先核对凭证再发布结论。'},
        ],
      }),
    };
    await open(
      tester,
      const Size(1200, 750),
      store: _ExpertRecoveryStore(
        work,
        jobStatus: 'interrupted',
        jobError: '客户端退出，任务未发布。',
      ),
      configureModels: true,
      credentials: credentials,
    );
    await _openCreatorPanel(tester);
    expect(find.text('已暂停'), findsOneWidget);
    expect(find.text('客户端退出，任务未发布。'), findsNothing);
    expect(find.widgetWithText(TextButton, '继续蒸馏'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, '继续蒸馏'));
    await tester.pumpAndSettle();
    expect(credentials.requested, 1);
    expect(find.byType(CreatorImportFeedback), findsNothing);
    final progress = tester.widget<CreatorSyncStatusBar>(find.byType(CreatorSyncStatusBar));
    expect(progress.statusLabel, '正在准备作品…');
    expect(progress.logsOpen, isTrue);
    expect(progress.actionLabel, '暂停');

    credentials.active.complete(null);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('蒸馏失败或缺少素材时外层列表直接展示真实状态与原因，不误导继续蒸馏', (tester) async {
    final work = {
      'id': 'work',
      'creator_id': 'a',
      'source_version': 1,
      'source_url': 'https://www.douyin.com/video/1234567890123456789',
      'title': '缺少逐字稿的作品',
      'transcript': '',
      'metadata': '{}',
    };
    await open(
      tester,
      const Size(1200, 750),
      store: _ExpertRecoveryStore(
        work,
        jobStatus: 'failed',
        jobError: '没有可引用的内容，请先添加逐字稿或识别图片文字。',
      ),
    );
    await _openCreatorPanel(tester);
    expect(find.text('待补充素材'), findsOneWidget);
    expect(find.text('没有可引用的内容，请先添加逐字稿或识别图片文字。'), findsNothing);
    expect(find.widgetWithText(TextButton, '去查看'), findsOneWidget);
    expect(find.text('继续蒸馏'), findsNothing);
    await tester.tap(find.widgetWithText(TextButton, '去查看'));
    await tester.pumpAndSettle();
    expect(find.text('待补充素材'), findsOneWidget);
    expect(find.text('没有可引用的内容，请先添加逐字稿或识别图片文字。'), findsOneWidget);
    expect(find.text('继续蒸馏'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('不可问博主即使尚无蒸馏任务记录，外层列表也显示已暂停状态并支持直接继续蒸馏', (tester) async {
    SharedPreferences.setMockInitialValues({
      'creator_roundtable.model.v1': jsonEncode(['test', 'gpt-test-a']),
    });
    final credentials = _QueuedSyncCredentials();
    await open(
      tester,
      const Size(1200, 750),
      creators: [
        {'id': 'a', 'name': '已暂停博主', 'work_count': 12},
      ],
      works: [
        {
          'id': 'w1',
          'title': '待整理作品',
          'source_version': 1,
          'source_url': 'https://www.douyin.com/video/1234567890123456789',
          'transcript': '先核对凭证再下结论。',
          'metadata': jsonEncode({
            'transcript_cues': [
              {'start_ms': 0, 'end_ms': 4000, 'text': '先核对凭证再下结论。'},
            ],
          }),
        },
      ],
      configureModels: true,
      credentials: credentials,
    );
    await _openCreatorPanel(tester);
    expect(find.text('已暂停'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '继续蒸馏'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, '继续蒸馏'));
    await tester.pumpAndSettle();
    expect(credentials.requested, 1);
    expect(find.byType(CreatorImportFeedback), findsNothing);
    final progress = tester.widget<CreatorSyncStatusBar>(find.byType(CreatorSyncStatusBar));
    expect(progress.statusLabel, '正在准备作品…');
    expect(progress.logsOpen, isTrue);
    expect(progress.actionLabel, '暂停');

    credentials.active.complete(null);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('同步存在未完成断点时外层博主列表显示同步未完成状态与去同步入口', (tester) async {
    await open(
      tester,
      const Size(1200, 750),
      store: _PendingSyncStore(),
    );
    await _openCreatorPanel(tester);
    expect(find.text('同步未完成'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '去同步'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('分页同步刷新列表期间页面保持稳定不闪回加载动画', (tester) async {
    final store = _DelayedProfileRefreshStore();
    await open(
      tester,
      const Size(1200, 850),
      store: store,
      configureModels: true,
      adapter: () => _ProfileImportAdapter(),
      douyinSession: 'fixture',
    );
    await _openCreatorPanel(tester);
    await tester.tap(find.text('+ 添加博主'));
    await tester.pumpAndSettle();
    final field = find.descendant(
      of: find.byKey(const ValueKey('roundtable-add-link')),
      matching: find.byType(EditableText),
    );
    await tester.enterText(field, 'https://v.douyin.com/VJEKll0I_Co/');
    await tester.tap(find.text('读取作品'));
    await tester.pumpAndSettle();

    store.delayNextProfileRead = true;
    await tester.tap(find.text('开始蒸馏'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // 当异步重新读取 creatorProfiles() 尚未返回时，不应销毁整页闪出居中 loading 指示器
    expect(find.byType(CupertinoActivityIndicator), findsNothing);
    expect(find.text('博主圆桌'), findsWidgets);

    store.completePendingProfileRead();
    await tester.pumpAndSettle();
    expect(find.text('主页测试博主'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('配置渠道弹窗在异步校验抖音授权期间先展示检查中再同步最终状态', (tester) async {
    final pendingSession = Completer<String>();
    final controller = LocalWorkspaceController(_DelayedProfileRefreshStore());
    await tester.binding.setSurfaceSize(const Size(1100, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localWorkspaceProvider.overrideWith((ref) async => controller),
          creatorDouyinSessionProvider
              .overrideWithValue(() => pendingSession.future),
        ],
        child: const MaterialApp(
          home: Scaffold(body: CreatorRoundtablePage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('关闭引导'));
    await tester.pumpAndSettle();
    await _openCreatorPanel(tester);
    await tester.tap(find.text('配置渠道'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('检查中…'), findsOneWidget);
    expect(find.text('未授权'), findsNothing);

    pendingSession.complete('sessionid=hydrated-cookie');
    await tester.pumpAndSettle();

    expect(find.text('检查中…'), findsNothing);
    expect(find.text('已授权'), findsOneWidget);
    expect(find.text('重新授权'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('生成资产弹窗按类型命名、默认填充博主名称且尊重用户输入', (tester) async {
    const creators = [
      {'id': 'a', 'name': '预算博主', 'version': 1},
      {'id': 'b', 'name': '项目博主', 'version': 2},
    ];
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: CreatorAssetDialog(
            key: const ValueKey('single-creator-asset-dialog'),
            kind: CreatorAssetKind.ebook,
            experts: const [
              {'id': 'a', 'name': '猫趣横生', 'version': 1},
            ],
            scopedCreator: const {'id': 'a', 'name': '猫趣横生'},
            store: _RoundtableStore(const [], null, const []),
            canGenerate: true,
            resolveModel: (_) => throw StateError('本测试不调用模型'),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('电子书名称 *'), findsOneWidget);
    final singleField = find.descendant(
      of: find.byKey(const ValueKey('roundtable-asset-title')),
      matching: find.byType(TextField),
    );
    expect(
      tester.widget<TextField>(singleField).controller?.text,
      matches(RegExp(r'^猫趣横生_\d{8}_\d{4}$')),
    );
    await tester.enterText(singleField, '');
    await tester.tap(find.widgetWithText(FilledButton, '生成'));
    await tester.pumpAndSettle();
    expect(find.text('请填写电子书名称并选择至少一位博主。'), findsOneWidget);

    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: CreatorAssetDialog(
            key: const ValueKey('multi-creator-asset-dialog'),
            kind: CreatorAssetKind.skill,
            experts: creators,
            store: _RoundtableStore(const [], null, const []),
            canGenerate: true,
            resolveModel: (_) => throw StateError('本测试不调用模型'),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('技能名称 *'), findsOneWidget);
    final multiField = find.descendant(
      of: find.byKey(const ValueKey('roundtable-asset-title')),
      matching: find.byType(TextField),
    );
    expect(
      tester.widget<TextField>(multiField).controller?.text,
      matches(RegExp(r'^预算博主、项目博主_\d{8}_\d{4}$')),
    );
    await tester.tap(find.widgetWithText(CheckboxListTile, '项目博主'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(multiField).controller?.text,
      matches(RegExp(r'^预算博主_\d{8}_\d{4}$')),
    );

    await tester.enterText(multiField, '自定义技能手册');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, '项目博主'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(multiField).controller?.text,
      '自定义技能手册',
    );
  });

  test('视频播放器视图将控制栏置于底部并提供画中播放暂停覆盖按钮', () {
    final html = File('assets/file_preview/viewer.html').readAsStringSync();
    expect(html, contains('body.video-preview #tools'));
    expect(html, contains('order: 2'));
    expect(html, contains('.video-overlay-toggle'));
    expect(html, contains('enhanceVideoStage'));
  });

  testWidgets('知识资产开始生成与生成按钮永不置灰，缺少前提时在工作日志中展示原因', (tester) async {
    Future<void> openKnowledgeTab({
      required LocalWorkspaceStore store,
      bool configureModels = false,
    }) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await open(
        tester,
        const Size(1200, 1000),
        store: store,
        configureModels: configureModels,
      );
      await tester.tap(find.text('知识资产'));
      await tester.pumpAndSettle();
    }

    // 1. 暂无已蒸馏博主：点击「开始生成」直接打开弹窗，点击「生成」在工作日志记录原因
    await openKnowledgeTab(
      store: _RoundtableStore(const [], null, const []),
      configureModels: false,
    );
    final generateBtn = find.byKey(const ValueKey('creator-generate-ebook'));
    expect(generateBtn, findsOneWidget);
    await tester.ensureVisible(generateBtn);
    await tester.pumpAndSettle();
    await tester.tap(generateBtn);
    await tester.pumpAndSettle();
    expect(find.text('生成电子书'), findsOneWidget);
    await tester.tap(find.text('生成'));
    await tester.pumpAndSettle();
    expect(find.text('生成失败'), findsOneWidget);
    expect(
      find.text('生成中断：当前还没有完成蒸馏的博主，请先完成博主蒸馏后再生成。'),
      findsOneWidget,
    );
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();

    // 2. 有已蒸馏博主但未配置模型：点击「开始生成」与「生成」后在工作日志记录原因
    await openKnowledgeTab(
      store: _PublishedRoundtableStore(const []),
      configureModels: false,
    );
    await tester.ensureVisible(generateBtn);
    await tester.pumpAndSettle();
    await tester.tap(generateBtn);
    await tester.pumpAndSettle();
    expect(find.text('生成电子书'), findsOneWidget);
    await tester.tap(find.text('生成'));
    await tester.pumpAndSettle();
    expect(find.text('生成失败'), findsOneWidget);
    expect(find.text('生成中断：请先在「配置」中启用可用模型。'), findsOneWidget);
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('生成资产弹窗关闭调试提示词输入框，默认按单轮提示词直接生成', (tester) async {
    final directory =
        Directory.systemTemp.createTempSync('roundtable-custom-prompt-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final store = _NewAssetStore();
    String? sentInstruction;
    var modelCalls = 0;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        creatorAssetDirectoryProvider.overrideWithValue(() async => directory),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: CreatorAssetDialog(
            kind: CreatorAssetKind.web,
            experts: const [
              {
                'id': 'author-1',
                'name': '预算博主',
                'version': 1,
                'content':
                    '{"methods":[{"id":"m1","steps":[{"evidence_ids":["e1"]}]}]}',
                'evidence':
                    '[{"id":"e1","work_id":"w1","title":"预算实战","text":"先核对已有支出","url":"https://www.douyin.com/video/1234567890123456789","start_ms":10,"end_ms":200}]',
              },
            ],
            store: store,
            canGenerate: true,
            resolveModel: (_) async => (
              snapshot: const {'provider_id': 'deepseek', 'model_id': 'chat'},
              complete: (instruction, _) async {
                modelCalls++;
                sentInstruction = instruction;
                return jsonEncode({
                  'sections': [
                    for (final heading in CreatorAssetKind.web.sections)
                      {
                        'heading': heading,
                        'text': '先核对已有支出',
                        'evidence_ids': ['e1'],
                      }
                  ],
                });
              },
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(
        find.byKey(const ValueKey('roundtable-asset-prompt')), findsNothing);
    expect(find.text('恢复默认'), findsNothing);

    await tester.tap(find.text('生成'));
    for (var attempt = 0; attempt < 50 && sentInstruction == null; attempt++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(modelCalls, 1);
    expect(sentInstruction, defaultCreatorAssetPrompt(CreatorAssetKind.web));
  });

  testWidgets('未配置生图模型时，导入日志明确提示暂未检测到生图模型并跳过，蒸馏完成后再次提示用户',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'creator_roundtable.model.v1': jsonEncode(['deepseek', 'deepseek-chat']),
    });
    final root = Directory.systemTemp.createTempSync('roundtable-no-img-');
    addTearDown(() => root.delete(recursive: true));
    final store = _DistillableImportStore();
    final adapter = _ImportAdapter(
      avatar: 'https://p3.douyinpic.com/creator.png',
      articleBody: '先核对原始收据，再确认已付费用。',
    )..reads = 1;
    final controller = LocalWorkspaceController(store);
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ProviderScope(
      overrides: [
        localWorkspaceProvider.overrideWith((ref) async => controller),
        modelProvidersProvider.overrideWith(
          () => _TextOnlyModels('https://api.deepseek.com'),
        ),
        modelCatalogProvider.overrideWith((_) async =>
            const ModelCatalog(providers: [], modelsByProviderId: {})),
        modelServiceStoreProvider
            .overrideWithValue(_TextOnlyCredentials()),
        creatorRoundtableModelClientProvider
            .overrideWithValue(_FakeDistillModelClient()),
        creatorAssetDirectoryProvider.overrideWithValue(() async => root),
        creatorDouyinAdapterProvider.overrideWithValue(() => adapter),
        creatorDouyinPagePauseProvider.overrideWithValue((_) => Duration.zero),
        creatorDouyinMediaPauseProvider.overrideWithValue(() => Duration.zero),
        creatorDouyinSessionProvider.overrideWithValue(() async => 'fixture'),
      ],
      child: const MaterialApp(
        home: Scaffold(body: CreatorRoundtablePage()),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('关闭引导'));
    await tester.pumpAndSettle();
    await _openCreatorPanel(tester);
    await tester.tap(find.text('+ 添加博主'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('roundtable-add-link')),
      'https://v.douyin.com/QSOW49trZuA/',
    );
    await tester.tap(find.text('读取作品'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始蒸馏'));

    // 等待导入与蒸馏完整结束
    for (var attempt = 0; attempt < 60; attempt++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
      if (find.textContaining('蒸馏已完成：生成形象需要有生图模型').evaluate().isNotEmpty) {
        break;
      }
    }

    // 1. 蒸馏完成时底部提示再次提醒用户
    expect(
      find.text('蒸馏已完成：生成形象需要有生图模型，暂未检测到，暂未生成圆桌形象。'),
      findsOneWidget,
    );
    // 2. 展示席位仍为 0 / 8
    expect(find.text('展示席位  0 / 8'), findsOneWidget);
    // 3. 关闭导入弹窗，打开博主详情日志可见明确的「暂未检测到生图模型并跳过」记录
    if (find.text('完成').evaluate().isNotEmpty) {
      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('单条导入博主').first);
    await tester.pumpAndSettle();
    if (find.text('查看日志').evaluate().isNotEmpty) {
      await tester.tap(find.text('查看日志'));
      await tester.pumpAndSettle();
    }
    expect(
      find.textContaining('生成形象需要有生图模型，暂未检测到，已跳过'),
      findsWidgets,
    );
    expect(tester.takeException(), isNull);
  });
}

class _FakeDistillModelClient extends Fake implements LocalModelClient {
  _FakeDistillModelClient({this.topicResponse});

  final Future<String>? topicResponse;
  final extractions = <(String, String)>[];

  @override
  Future<String> complete({
    required AiProviderConfig provider,
    required AiEndpointType protocol,
    required String model,
    required String apiKey,
    required String system,
    required List<Map<String, Object?>> messages,
    CancelToken? cancelToken,
  }) async {
    final userContent = messages.map((m) => '${m['content'] ?? ''}').join('\n');
    final evidenceId =
        RegExp(r'"id"\s*:\s*"([^"]+)"').firstMatch(userContent)?.group(1) ??
            'c1';
    if (system.contains('supported')) {
      return jsonEncode({
        'supported': [0]
      });
    }
    if (system.contains('主题') || system.contains('topic')) {
      if (topicResponse case final response?) return response;
      return jsonEncode({'topics': []});
    }
    if (system.contains('前置') || system.contains('precedence')) {
      return jsonEncode({'edges': []});
    }
    if (system.startsWith('你从逐字稿')) extractions.add((model, evidenceId));
    return jsonEncode({
      'methods': [
        {
          'problem': '费用核对流程',
          'steps': [
            {
              'action': '先核对原始收据，再确认已付费用',
              'evidence_ids': [evidenceId],
            }
          ],
        }
      ]
    });
  }
}

class _DistillableImportStore extends _ImportStore {
  LocalRow? _expert;
  LocalRow? _job;

  @override
  Future<void> failCreatorJob(String id, String error) async {}

  @override
  Future<void> pauseCreatorExpertJob(String id, {bool interrupted = false}) async {
    expect(id, _job!['id']);
    _job = {..._job!, 'status': interrupted ? 'interrupted' : 'paused'};
  }

  @override
  Future<LocalRow?> latestCreatorExpert(String creatorId) async => _expert;

  @override
  Future<List<LocalRow>> publishedCreatorExperts() async =>
      _expert == null ? const [] : [_expert!];

  @override
  Future<LocalRow?> lastCreatorExpertJob(String creatorId) async => _job;

  @override
  Future<String> beginCreatorExpertJob(
    String creatorId,
    Map<String, Object> model,
    List<Map<String, Object>> evidence, {
    bool fromSync = false,
    LocalRow? creatorIdentity,
    bool queued = false,
  }) async {
    _job = {
      'id': 'distill-job-1',
      'status': queued ? 'queued' : 'running',
      'model_snapshot': jsonEncode(model),
      'source_snapshot': jsonEncode(evidence),
      'request_payload': jsonEncode({
        'creator_ids': [creatorId],
        'trigger': fromSync ? 'work-sync' : 'manual',
        'creator_identity': creatorIdentity,
      }),
      'result_payload': '{}',
    };
    return 'distill-job-1';
  }

  @override
  Future<void> resumeCreatorExpertWithModel(
      String id,
      Map<String, Object> model,
      Map<String, Map<String, Object?>> batchModels) async {
    expect(id, _job!['id']);
    _job = {..._job!, 'status': 'running', 'model_snapshot': jsonEncode(model)};
  }

  @override
  Future<void> checkpointCreatorExpertJob(
    String jobId,
    int evidenceOffset,
    int batch,
    List<Map<String, Object>> acceptedMethods, {
    List<int>? completedGroups,
    Map<String, Map<String, Object?>>? batchModels,
  }) async {
    _job = {
      ..._job!,
      'result_payload': jsonEncode({
        'evidence_offset': evidenceOffset,
        'batch': batch,
        'accepted_methods': acceptedMethods,
        'completed_groups': completedGroups,
        'batch_models': batchModels,
      })
    };
  }

  @override
  Future<void> checkpointCreatorGraphBatch(String id, {required bool topics,
      required String key, required List<Map<String, Object>> result}) async {
    final saved = jsonDecode(_job!['result_payload'] as String) as Map<String, dynamic>;
    final field = topics ? 'graph_topic_batches' : 'graph_precedence_batches';
    final batches = (saved[field] as Map?) ?? {};
    saved[field] = {...batches, key: result};
    _job = {..._job!, 'result_payload': jsonEncode(saved)};
  }

  @override
  Future<int> publishCreatorExpert({
    required String creatorId,
    required String jobId,
    required List<Map<String, Object>> methods,
    required List<Map<String, Object>> evidence,
    Map<String, Object?>? skillProfile,
    List<Map<String, Object>> graphTopics = const [],
    List<Map<String, Object>>? graphPrecedence,
    int? expectedBaseVersion,
  }) async {
    final nextVersion = (expectedBaseVersion ?? 0) + 1;
    _expert = {
      'id': 'expert-1',
      'creator_id': creatorId,
      'version': nextVersion,
      'content': jsonEncode({'methods': methods, 'evidence': evidence}),
      'skill_profile': jsonEncode(skillProfile ?? const {}),
      'status': 'published',
    };
    _job = {...?_job, 'status': 'complete'};
    return nextVersion;
  }
}

class _TextOnlyModels extends ModelProvidersNotifier {
  _TextOnlyModels(this._baseUrl);

  final String _baseUrl;

  @override
  Future<List<AiProviderConfig>> build() async => [
        AiProviderConfig(
          id: 'deepseek',
          name: '深度求索',
          catalogId: 'deepseek',
          baseUrl: _baseUrl,
          enabled: true,
          models: const [
            AiModelConfig(
              id: 'ds-chat',
              modelId: 'deepseek-chat',
              displayName: 'DeepSeek Chat',
              enabled: true,
            ),
          ],
        ),
      ];
}

class _TextOnlyCredentials extends Fake implements ModelServiceStore {
  @override
  Future<bool> hasApiKey(String providerId) async => providerId == 'deepseek';

  @override
  Future<String?> getApiKey(String providerId) async =>
      providerId == 'deepseek' ? 'sk-deepseek-test' : null;
}

class _ParallelSeatPortraitFixture extends Fake
    implements CreatorSeatPortraitService {
  _ParallelSeatPortraitFixture(this.png);

  final File png;
  final Map<String, int> inFlightSlots = <String, int>{};
  final Map<String, Completer<void>> _gates = <String, Completer<void>>{};
  final Set<String> _ready = <String>{};

  void complete(String creatorId) {
    _ready.add(creatorId);
    _gates[creatorId]?.complete();
  }

  @override
  Future<File?> load(
          Directory root, String creatorId, String avatar, int slot) async =>
      _ready.contains(creatorId) ? png : null;

  @override
  Future<File> generate({
    required Directory root,
    required String creatorId,
    required String avatar,
    required int slot,
    required AiProviderConfig provider,
    required String model,
    required String key,
    required CancelToken cancel,
    String gender = '',
  }) async {
    inFlightSlots[creatorId] = slot;
    final gate = _gates.putIfAbsent(creatorId, Completer<void>.new);
    await gate.future;
    return png;
  }
}

class _DelayedProfileRefreshStore extends _ProfileImportStore {
  bool delayNextProfileRead = false;
  Completer<List<LocalRow>>? _pendingRead;

  @override
  Future<List<LocalRow>> creatorProfiles() {
    if (delayNextProfileRead && creators.isNotEmpty) {
      delayNextProfileRead = false;
      final completer = Completer<List<LocalRow>>();
      _pendingRead = completer;
      return completer.future;
    }
    return super.creatorProfiles();
  }

  void completePendingProfileRead() {
    final pending = _pendingRead;
    _pendingRead = null;
    pending?.complete(List<LocalRow>.from(creators));
  }
}
