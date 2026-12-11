import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:creator_roundtable/pages/preview/attachment_preview_panel.dart';
import 'package:creator_roundtable/pages/preview/attachment_preview_target.dart';
import 'package:creator_roundtable/pages/preview/native_media_player_panel.dart';
import 'package:creator_roundtable/pages/local_workspace/local_model_picker.dart';
import 'package:creator_roundtable/pages/local_workspace/local_workspace_controller.dart';
import 'package:creator_roundtable/config/client_assets.dart';
import 'package:creator_roundtable/pages/local_workspace/services/local_workspace_store.dart';
import 'package:creator_roundtable/pages/local_workspace/services/local_model_client.dart';
import 'package:creator_roundtable/pages/model_service/models/ai_endpoint_type.dart';
import 'package:creator_roundtable/pages/model_service/models/ai_provider_config.dart';
import 'package:creator_roundtable/pages/model_service/models/roundtable_default_models.dart';
import 'package:creator_roundtable/pages/model_service/providers/model_service_providers.dart';
import 'package:creator_roundtable/pages/model_service/services/model_modality_classifier.dart';
import 'package:creator_roundtable/pages/model_service/services/roundtable_media_storage.dart';
import 'package:creator_roundtable/routes/route_paths.dart';
import 'package:creator_roundtable/widgets/ui/ui_network_image.dart';
import 'package:zhiban_ui/zhiban_ui.dart';

import 'services/douyin_creator_runtime.dart';
import 'services/douyin_creator_service.dart';
import 'services/creator_subtitles.dart';
import 'services/creator_expert_workflow.dart';
import 'services/creator_graph_topics.dart';
import 'services/creator_graph_checkpoint.dart';
import 'services/creator_graph_precedence.dart';
import 'creator_skill_preview.dart';
import 'creator_roundtable_chat.dart';
import 'creator_roundtable_controls.dart';
import 'creator_roundtable_graph.dart';
import 'creator_roundtable_guide.dart';
import 'creator_roundtable_scene.dart';
import 'creator_roundtable_seat_layer.dart';
import 'creator_roundtable_style.dart';
import 'creator_asset_dialog.dart';
import 'creator_import_feedback.dart';
import 'creator_task_timeline.dart';
import 'services/creator_asset_workflow.dart';
import 'services/creator_media_transcriber.dart';
import 'services/creator_image_ocr.dart';
import 'services/creator_remote_media.dart';
import 'services/creator_seat_portrait.dart';

final _legacyTranscriberInstallHint = RegExp(
  r'没有找到 (?:whisper-cli|ffmpeg)(?:\.exe)?。请安装本机组件并将它加入 PATH。',
);

String? _visibleMediaSummary(String? summary) {
  final text = summary?.replaceAll(_legacyTranscriberInstallHint, '').trim();
  return text == null || text.isEmpty ? null : text;
}

const _modelPreference = 'creator_roundtable.model.v1';
const _guidePreference = 'creator_roundtable.guide_dismissed.v1';
const _seatsPreference = 'creator_roundtable.display_seats.v1';

final _creatorManagementActionStyle = roundtableCreatorActionStyle.copyWith(
  padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
);

Widget _creatorPanelIcon(Color color) => SvgPicture.string(
      '''<svg viewBox="0 0 24 24" fill="none" stroke="black" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round">
        <rect x="3" y="4" width="18" height="16" rx="2"/>
        <path d="M15 4v16m3-10v4"/>
      </svg>''',
      width: 17,
      height: 17,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );

Widget _creatorChannelIcon(Color color, {double size = 17}) =>
    SvgPicture.string(
      '''<svg viewBox="0 0 24 24" fill="none" stroke="black" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round">
        <circle cx="12" cy="12" r="3"/>
        <path d="M10 3h4l.6 2.6 2 .9 2.5-1.1 2 3.5-2 1.7v2.8l2 1.7-2 3.5-2.5-1.1-2 .9L14 21h-4l-.6-2.6-2-.9-2.5 1.1-2-3.5 2-1.7v-2.8l-2-1.7 2-3.5 2.5 1.1 2-.9z"/>
      </svg>''',
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );

final creatorRoundtableModelClientProvider =
    Provider<LocalModelClient>((ref) => LocalModelClient());
final creatorSeatPortraitServiceProvider =
    Provider<CreatorSeatPortraitService>((ref) => CreatorSeatPortraitService());

final creatorRemoteMediaProvider =
    Provider<CreatorRemoteMedia Function()>((ref) => CreatorRemoteMedia.new);

final creatorDouyinAdapterProvider = Provider<DouyinCreatorService Function()>(
    (ref) => DouyinCreatorService.new);

final creatorDouyinPagePauseProvider =
    Provider<Duration Function(int completedPages)>(
        (ref) => douyinAntiBanPageDelay);

final creatorDouyinMediaPauseProvider =
    Provider<Duration Function()>((ref) => douyinAntiBanMediaDelay);

final creatorDouyinSessionProvider =
    Provider<Future<String> Function()>((ref) => _douyinLoginCookie);

String formatDouyinCookieHeader(Iterable<Cookie> cookies) {
  final deduped = <String, ({String value, bool exactHost})>{};
  for (final cookie in cookies) {
    final domain = (cookie.domain ?? '').replaceFirst(RegExp(r'^\.'), '');
    if (domain != 'douyin.com' && !domain.endsWith('.douyin.com')) continue;
    final rawName = cookie.name;
    final rawValue = '${cookie.value ?? ''}';
    final name = rawName.trim();
    final value = rawValue.trim();
    if (name.isEmpty ||
        value.isEmpty ||
        rawName.contains(RegExp(r'[=;\r\n]')) ||
        rawValue.contains(RegExp(r'[\r\n]'))) {
      continue;
    }
    final exactHost = domain == 'www.douyin.com';
    final existing = deduped[name];
    if (existing == null || (!existing.exactHost && exactHost)) {
      deduped[name] = (value: value, exactHost: exactHost);
    }
  }
  final signedIn =
      deduped.containsKey('sessionid') || deduped.containsKey('sessionid_ss');
  if (!signedIn) return '';
  return deduped.entries.map((entry) => '${entry.key}=${entry.value.value}').join('; ');
}

Future<void>? _macOsCookieStoreReady;

Future<void> _ensureMacOsCookieStoreReady() {
  if (!Platform.isMacOS) return Future.value();
  return _macOsCookieStoreReady ??= () async {
    try {
      await const MethodChannel('cn.qkfintech.zhiban/local-documents')
          .invokeMethod<bool>('ensureWebKitCookieStoreReady');
    } on MissingPluginException {
      // Widget tests or environments without the macOS runner skip warmup.
    } on PlatformException {
      // Fall back to direct CookieManager lookup below.
    }
  }();
}

Future<String> _douyinLoginCookie() async {
  if (InAppWebViewPlatform.instance == null) {
    throw MissingPluginException('当前环境不支持内置抖音登录');
  }
  await _ensureMacOsCookieStoreReady();
  final manager = CookieManager.instance();
  final url = WebUri('https://www.douyin.com/');
  final first = formatDouyinCookieHeader(await manager.getCookies(url: url));
  if (first.isNotEmpty) return first;
  // macOS WKHTTPCookieStore can transiently return empty right after launch or
  // WebView teardown before hydrating persistent cookies from disk.
  await Future<void>.delayed(const Duration(milliseconds: 150));
  return formatDouyinCookieHeader(await manager.getCookies(url: url));
}

enum _CreatorRailTone { running, warning, error }

({
  Color bg,
  Color border,
  Color divider,
  Color dot,
  Color text,
  Color buttonFg,
  Color buttonBorder,
}) _creatorStatusColors(_CreatorRailTone tone) => switch (tone) {
      _CreatorRailTone.error => (
          bg: const Color(0xFFFFF6F7),
          border: const Color(0xFFF5D0D6),
          divider: const Color(0xFFF7E0E4),
          dot: const Color(0xFFCF3348),
          text: const Color(0xFFB4233B),
          buttonFg: const Color(0xFFB4233B),
          buttonBorder: const Color(0xFFF0BFC7),
        ),
      _CreatorRailTone.warning => (
          bg: RoundtablePalette.warningSurface,
          border: const Color(0xFFF2DFB6),
          divider: const Color(0xFFF7EAD0),
          dot: RoundtablePalette.warningDot,
          text: RoundtablePalette.warningInk,
          buttonFg: const Color(0xFF8A4F04),
          buttonBorder: const Color(0xFFEBD0A0),
        ),
      _CreatorRailTone.running => (
          bg: const Color(0xFFF3FAFC),
          border: const Color(0xFFD2ECF2),
          divider: const Color(0xFFE0F1F5),
          dot: const Color(0xFF0099B3),
          text: RoundtablePalette.accent,
          buttonFg: RoundtablePalette.ink,
          buttonBorder: const Color(0xFFCCE4EA),
        ),
    };

bool _isMissingMaterialError(String errorText) =>
    errorText.contains('逐字稿') ||
    errorText.contains('可引用的内容') ||
    errorText.contains('图片文字') ||
    errorText.contains('补充作品') ||
    errorText.contains('缺少有效作品内容') ||
    errorText.contains('缺少有效作品证据');

bool _isMissingModelError(String errorText) =>
    errorText.contains('API Key') ||
    errorText.contains('模型配置') ||
    errorText.contains('模型已停用') ||
    errorText.contains('配置可用模型');

({String label, _CreatorRailTone tone, String actionLabel})
    _failedDistillRailStatus(String errorText) {
  final trimmed = errorText.trim();
  if (_isMissingMaterialError(trimmed)) {
    return (
      label: '待补充素材',
      tone: _CreatorRailTone.warning,
      actionLabel: '去查看',
    );
  }
  if (_isMissingModelError(trimmed)) {
    return (
      label: '需配置模型',
      tone: _CreatorRailTone.error,
      actionLabel: '去查看',
    );
  }
  return (
    label: '蒸馏失败',
    tone: _CreatorRailTone.error,
    actionLabel: '查看原因',
  );
}

class CreatorRoundtablePage extends ConsumerStatefulWidget {
  const CreatorRoundtablePage({
    super.key,
    this.compactHeader = false,
    this.initialCreatorListExpanded = false,
  });

  final bool compactHeader;
  final bool initialCreatorListExpanded;

  @visibleForTesting
  static ValueChanged<InAppWebViewController>? debugOnLoginPageLoaded;

  @override
  ConsumerState<CreatorRoundtablePage> createState() =>
      _CreatorRoundtablePageState();
}

class _CreatorRoundtablePageState extends ConsumerState<CreatorRoundtablePage> {
  int _tab = 0;
  int _creatorDetailTab = 0;
  int _revision = 0;
  int _assetRevision = 0;
  ({
    LocalWorkspaceStore store,
    int revision,
    Future<List<LocalRow>> rows
  })? _profileRead;
  ({
    LocalWorkspaceStore store,
    List<LocalRow> creators,
    Future<List<LocalRow>> rows
  })? _roundtableExpertRead;
  ({
    LocalWorkspaceStore store,
    int revision,
    String scopeKey,
    Future<List<LocalRow>> rows
  })? _knowledgeExpertRead;
  ({
    LocalWorkspaceStore store,
    int revision,
    Future<List<LocalRow>> rows
  })? _assetListRead;
  ({
    LocalWorkspaceStore store,
    int revision,
    String id,
    Future<List<LocalRow>> rows
  })? _workRead;
  final _backgroundImports = <String, _CreatorImportRun>{};
  final _syncMessages = <String, String>{};
  final _syncFailures = <String, _CreatorSyncFailure>{};
  final _syncLogs = <String, List<CreatorSyncLogEntry>>{};
  final _syncLogsOpen = <String>{};
  final _syncLogSaveTimers = <String, Timer>{};
  LocalWorkspaceStore? _loadedSyncLogsStore;
  final _openSyncDialogs = <String>{};
  final _runningSyncs = <String, _CreatorSyncRun>{};
  final _syncKnowledgeRequests = <String, Object>{};
  final _mediaMessages = <String, String>{};
  final _mediaActivity = <String, _CreatorMediaActivity>{};
  final _mediaJobs = <String, CancelToken>{};
  final _portraitJobs = <String, CancelToken>{};
  final _portraitJobChanges = ValueNotifier(0);
  final _portraitFiles = <String, Future<File?>>{};
  final _seatExperts = <(LocalWorkspaceStore, String), Future<LocalRow?>>{};
  final _creatorRailStates =
      <(LocalWorkspaceStore, String), Future<_CreatorRailJobs>>{};

  Future<_CreatorRailJobs> _readCreatorRailJobs(
          LocalWorkspaceStore store, String id) =>
      _creatorRailStates.putIfAbsent((store, id), () async {
        final [expert, task, pendingSync, pendingImport] =
            await Future.wait<LocalRow?>([
          store.latestCreatorExpert(id),
          store.lastCreatorExpertJob(id),
          store.lastResumableCreatorSyncJob(id),
          store.lastResumableCreatorImport(id),
        ]);
        return (
          expert: expert,
          task: task,
          pendingSync: pendingSync,
          pendingImport: pendingImport
        );
      });

  void _invalidateCreatorRailState(LocalWorkspaceStore store, String id) {
    _creatorRailStates.remove((store, id));
  }

  final _autoPortraitAttempts = <String, String>{};
  final _pendingSeatWrites = <String>{};
  final _reservedSeatSlots = <int, String>{};

  int _reservedSlotFor(String creatorId) {
    for (final entry in _reservedSeatSlots.entries) {
      if (entry.value == creatorId) return entry.key;
    }
    return -1;
  }

  int _firstAvailableSeatSlot(List<String> seats, String creatorId) {
    final existing = seats.indexOf(creatorId);
    if (existing >= 0) return existing;
    final reserved = _reservedSlotFor(creatorId);
    if (reserved >= 0) return reserved;
    for (var i = 0; i < seats.length; i++) {
      if (seats[i].isEmpty && !_reservedSeatSlots.containsKey(i)) return i;
    }
    return -1;
  }
  final _chatSession = RoundtableChatSession();
  late bool _creatorListExpanded;
  final _stageFrameKey = GlobalKey();
  final _stageComposerKey = GlobalKey();
  bool? _chatExpanded;
  bool _importingSubtitles = false;
  CreatorMediaTranscriber? _transcriber;
  String? _transcriptionProgress;
  final _expertCancels = <String, CancelToken>{};
  final _expertProgress = <String, double>{};
  Future<void> _topicPublishLock = Future<void>.value();
  LocalWorkspaceStore? _checkedExpertQueue;
  bool _drainingExpertQueue = false;
  bool _recheckExpertQueue = false;
  static const _expertQueuedMessage = '已排队，当前专家任务结束后自动更新知识。';
  final _expertMessages = <String, String>{};

  @override
  void dispose() {
    for (final entry in _syncLogSaveTimers.entries) {
      entry.value.cancel();
      final logs = _syncLogs[entry.key];
      final store = _loadedSyncLogsStore;
      if (store != null && logs != null && logs.isNotEmpty) {
        unawaited(_persistCreatorLogsNow(store, entry.key, logs));
      }
    }
    _syncLogSaveTimers.clear();
    _transcriber?.dispose();
    for (final cancel in _expertCancels.values) {
      cancel.cancel();
    }
    _expertCancels.clear();
    for (final run in _backgroundImports.values) {
      run.cancel.cancel();
      unawaited(run.processing.whenComplete(run.status.dispose));
    }
    for (final run in _runningSyncs.values) {
      run.cancel();
    }
    for (final job in _mediaJobs.values) {
      job.cancel();
    }
    for (final job in _portraitJobs.values) {
      job.cancel();
    }
    _portraitJobChanges.dispose();
    _chatSession.expertsChanged.dispose();
    super.dispose();
  }

  String? _selectedCreator;
  String? _selectedWork;
  String? _playingWork;
  String? _model;
  List<String> _seatIds = const [];
  bool _guide = false;
  CreatorRoundtableGuideStep _guideStep = CreatorRoundtableGuideStep.model;

  @override
  void initState() {
    super.initState();
    _creatorListExpanded = widget.initialCreatorListExpanded;
    unawaited(_loadPreferences());
  }

  Future<void> _loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _model = prefs.getString(_modelPreference);
        _guide = !(prefs.getBool(_guidePreference) ?? false);
        final seen = <String>{};
        _seatIds = [
          for (final id
              in (prefs.getStringList(_seatsPreference) ?? const <String>[])
                  .take(creatorRoundtableMaxSeats))
            if (id.isNotEmpty && seen.add(id)) id else '',
        ];
      });
    }
  }

  Future<List<LocalRow>> _profilesFor(LocalWorkspaceStore store) {
    final read = _profileRead;
    if (read != null &&
        identical(read.store, store) &&
        read.revision == _revision) {
      return read.rows;
    }
    final rows = store.creatorProfiles();
    _profileRead = (store: store, revision: _revision, rows: rows);
    return rows;
  }

  Future<List<LocalRow>> _worksFor(LocalWorkspaceStore store, String id) {
    final read = _workRead;
    if (read != null &&
        identical(read.store, store) &&
        read.revision == _revision &&
        read.id == id) {
      return read.rows;
    }
    final rows = store.creatorWorks(id);
    _workRead = (store: store, revision: _revision, id: id, rows: rows);
    return rows;
  }

  void _refreshTranscribedWorks(LocalWorkspaceStore store, String creatorId) {
    final cached = _workRead;
    if (mounted && cached != null && identical(cached.store, store) &&
        cached.id == creatorId) {
      setState(() => _workRead = null);
    }
  }

  Future<bool> _isDouyinChannelConnected() async {
    try {
      return (await ref.read(creatorDouyinSessionProvider)()).isNotEmpty;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> _hasConfiguredModel(String? selectedModel) async {
    if (selectedModel == null) return false;
    try {
      final decoded = jsonDecode(selectedModel);
      if (decoded is! List || decoded.isEmpty || decoded.first is! String) {
        return false;
      }
      return await ref.read(modelServiceStoreProvider).hasApiKey(decoded.first);
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<void> _addCreator(
      LocalWorkspaceStore store, String? selectedModel) async {
    final hasModel = await _hasConfiguredModel(selectedModel);
    final hasChannel = await _isDouyinChannelConnected();
    if (!mounted) return;
    if (!hasModel || !hasChannel) {
      final action = await showRoundtableDialog<String>(
        context: context,
        builder: (dialogContext) {
          Widget requirementRow({
            required String title,
            required String subtitle,
            required bool ready,
            required String readyLabel,
            required String pendingLabel,
          }) =>
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: ready
                      ? const Color(0xFFF3FBF6)
                      : RoundtablePalette.inputFill,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: ready
                        ? const Color(0xFFBCE6CC)
                        : RoundtablePalette.line,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 22,
                      height: 22,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: ready
                            ? const Color(0xFF0E9F6E)
                            : RoundtablePalette.surface,
                        border: ready
                            ? null
                            : Border.all(color: RoundtablePalette.inputBorder),
                      ),
                      child: Icon(
                        ready
                            ? CupertinoIcons.check_mark
                            : CupertinoIcons.exclamationmark,
                        size: 12,
                        color: ready ? Colors.white : RoundtablePalette.muted,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: RoundtablePalette.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            style: const TextStyle(
                              fontSize: 12,
                              color: RoundtablePalette.secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: ready
                            ? const Color(0xFFE5F5EB)
                            : RoundtablePalette.surface,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: ready
                              ? const Color(0xFFBCE6CC)
                              : RoundtablePalette.line,
                        ),
                      ),
                      child: Text(
                        ready ? readyLabel : pendingLabel,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: ready
                              ? const Color(0xFF0E7A50)
                              : RoundtablePalette.secondary,
                        ),
                      ),
                    ),
                  ],
                ),
              );

          return UiContentDialog(
            size: UiDialogSize.compact,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  UiSheetHeader(
                    showCloseTooltip: false,
                    title: '添加博主前请先完成配置',
                    onClose: () => Navigator.of(dialogContext).pop(),
                  ),
                  const Divider(height: 20),
                  const Text(
                    '导入博主作品并自动蒸馏方法论，需要先完成以下两项准备：',
                    style: TextStyle(
                      fontSize: 13,
                      color: RoundtablePalette.secondary,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 12),
                  requirementRow(
                    title: '配置 AI 模型',
                    subtitle: '启用蜂桥或 DeepSeek 并填写 API Key',
                    ready: hasModel,
                    readyLabel: '已配置',
                    pendingLabel: '未配置',
                  ),
                  const SizedBox(height: 8),
                  requirementRow(
                    title: '连接自媒体渠道（抖音）',
                    subtitle: '授权后可读取并同步博主作品列表',
                    ready: hasChannel,
                    readyLabel: '已授权',
                    pendingLabel: '未授权',
                  ),
                  const Divider(height: 20),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    children: [
                      TextButton(
                        style: roundtableTextControlStyle,
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        child: const Text('暂不配置'),
                      ),
                      if (!hasModel)
                        FilledButton(
                          key: const ValueKey('roundtable-require-model-go'),
                          style: roundtableTextControlStyle,
                          onPressed: () =>
                              Navigator.of(dialogContext).pop('model'),
                          child: const Text('去配置模型'),
                        )
                      else
                        FilledButton(
                          key: const ValueKey('roundtable-require-channel-go'),
                          style: roundtableTextControlStyle,
                          onPressed: () =>
                              Navigator.of(dialogContext).pop('channel'),
                          child: const Text('去配置渠道'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      );
      if (!mounted) return;
      if (action == 'model') {
        context.go('${RoutePaths.modelService}?scope=roundtable');
      } else if (action == 'channel') {
        await _configureChannel();
      }
      return;
    }
    final result = await showRoundtableDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AddDouyinCreatorDialog(distill: true, store: store),
    );
    if (!mounted || result == null) return;
    final author = result['author'] as Map<String, dynamic>;
    final sourceId = (author['id'] as String? ?? '').trim();
    if (sourceId.isEmpty) return;
    final profiles = await store.creatorProfiles();
    final creator = profiles
        .where((row) =>
            row['source_account_id'] == sourceId && row['channel'] == 'douyin')
        .firstOrNull;
    final id = creator?['id'] as String?;
    final pending =
        id == null ? null : await store.lastResumableCreatorImport(id);
    if (!mounted) return;
    _openCreatorImport(store, sourceId, selectedModel,
        creator: creator,
        pending: pending,
        preview: pending == null ? result : null,
        showInitialProgress: creator == null);
  }

  String? _currentDistillModel(String? fallback) =>
      ref.read(roundtableDefaultModelsProvider).value?.distillModel ?? fallback;

  void _openCreatorImport(
      LocalWorkspaceStore store, String sourceId, String? model,
      {LocalRow? creator,
      LocalRow? pending,
      Map<String, dynamic>? preview,
      bool restoreStoredWorks = false,
      bool showInitialProgress = false}) {
    final current = _backgroundImports[sourceId];
    if (current?.status.value.stage.inProgress == true) {
      if (creator != null) _openCreatorWorks(creator, showLogs: true);
      return;
    }
    if (current?.dialogOpen == true) return;
    final id = creator?['id'];
    if (_runningSyncs.containsKey(id) ||
        _mediaJobs.containsKey(id) ||
        _expertCancels.containsKey(id) ||
        _openSyncDialogs.contains(id)) {
      _showNotice('该博主已有任务在进行中，请稍后继续。');
      return;
    }
    final run = current ?? _CreatorImportRun();
    _startCreatorImport(store, sourceId, run, model,
        creator: creator,
        pending: pending,
        preview: preview,
        restoreStoredWorks: restoreStoredWorks);
    if (showInitialProgress) {
      unawaited(_showCreatorImport(store, sourceId, run, model));
    } else if (creator != null) {
      _openCreatorWorks(creator, showLogs: true);
    }
  }

  void _startCreatorImport(LocalWorkspaceStore store, String sourceId,
      _CreatorImportRun run, String? model,
      {LocalRow? creator,
      LocalRow? pending,
      Map<String, dynamic>? preview,
      bool restoreStoredWorks = false}) {
    run.reset(_importStage(pending?['stage']), creator?['id'] as String?,
        pending != null);
    setState(() {
      _backgroundImports[sourceId] = run;
      _creatorListExpanded = true;
    });
    run.processing = _finishCreatorImport(
        store, run, _currentDistillModel(model),
        creator: creator,
        pending: pending,
        preview: preview,
        restoreStoredWorks: restoreStoredWorks);
  }

  Future<void> _showCreatorImport(LocalWorkspaceStore store, String sourceId,
      _CreatorImportRun run, String? model) async {
    if (run.dialogOpen) return;
    run.dialogOpen = true;
    try {
      await showRoundtableDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => CreatorImportFeedback(
          status: run.status,
          mediaActivity: (id) {
            final activity = _mediaActivity[id];
            return (
              archive: activity?.archive,
              transcription: activity?.transcription,
              archiveDone: activity?.archiveDone ?? false,
              restored: activity?.restored,
            );
          },
          logs: (id) => _syncLogs[id] ?? const [],
          onPause: run.pause,
          onResume: () async {
            final id = run.status.value.creatorId;
            if (id == null || run.status.value.stage.inProgress) return;
            final profiles = await store.creatorProfiles();
            final pending = await store.lastResumableCreatorImport(id);
            final creator =
                profiles.where((row) => row['id'] == id).firstOrNull;
            if (!mounted || !dialogContext.mounted ||
                pending == null ||
                creator == null ||
                run.status.value.stage.inProgress) {
              return;
            }
            _startCreatorImport(store, sourceId, run, model,
                creator: creator, pending: pending);
            Navigator.of(dialogContext).pop(false);
            _openCreatorWorks(creator, showLogs: true);
          },
          onConfigure: _openDistillSettings,
          onOpenWorks: (id) => _openCreatorWorks({'id': id}, showLogs: true),
        ),
      );
    } finally {
      run.dialogOpen = false;
    }
  }

  void _openDistillSettings() =>
      context.go('${RoutePaths.modelService}?scope=roundtable');

  Future<void> _finishCreatorImport(
      LocalWorkspaceStore store, _CreatorImportRun run, String? selectedModel,
      {LocalRow? creator,
      LocalRow? pending,
      Map<String, dynamic>? preview,
      bool restoreStoredWorks = false}) async {
    final cancel = run.cancel;
    String? id = creator?['id'] as String?;
    String? jobId;
    DouyinCreatorService? adapter;
    String? session;
    String? pauseSummary;
    var expertPauseSaved = true;
    void checkActive() {
      if (cancel.isCancelled) throw const CreatorWorkflowException('任务已暂停。');
    }

    void report(CreatorImportStage stage, String message) {
      if (mounted && !cancel.isCancelled) run.update(stage, message: message);
    }

    void log(String tag, String message,
        {CreatorSyncLogState state = CreatorSyncLogState.done}) {
      final creatorId = id;
      if (mounted && creatorId != null) {
        _appendCreatorSyncLog(creatorId, tag, message, state: state);
      }
    }

    DouyinCreatorService connect() {
      checkActive();
      if (adapter case final service?) return service;
      final service = adapter = ref.read(creatorDouyinAdapterProvider)();
      unawaited(cancel.whenCancel.then((_) => service.close()));
      return service;
    }

    Future<String> readCookie() async {
      checkActive();
      if (session case final cookie?) return cookie;
      final cookie = await Future.any<String>([
        ref.read(creatorDouyinSessionProvider)().timeout(
          const Duration(seconds: 15),
          onTimeout: () => throw const DouyinCreatorException(
              '读取抖音登录状态超时，请重试或重新连接抖音。'),
        ),
        cancel.whenCancel.then<String>((_) =>
            throw const CreatorWorkflowException('任务已暂停。')),
      ]);
      checkActive();
      if (cookie.isEmpty) {
        throw const DouyinCreatorException('请先重新连接抖音账号，再继续任务。');
      }
      return session = cookie;
    }

    try {
      final author = preview?['author'] as Map<String, dynamic>? ??
          {
            'id': creator!['source_account_id'],
            'name': creator['name'],
            'bio': creator['bio'],
            'avatar': creator['avatar_url'],
            'followers': creator['followers'],
            'works': creator['work_count'],
          };
      final authorId = author['id'] as String;
      final incoming = <Map<String, dynamic>>[
        if (preview?['work'] case final Map<String, dynamic> single)
          single
        else if (preview?['posts'] case final List posts)
          ...posts.cast<Map<String, dynamic>>(),
      ];
      final fullProfile = (preview?['work']) == null;
      final declaredTotal = fullProfile && !restoreStoredWorks
          ? (author['works'] as num?)?.toInt()
          : null;
      void recordSavedPages(Map<String, dynamic> checkpoint) {
        final saved = (checkpoint['works'] as Map).length;
        final pages = (checkpoint['cursors'] as List).length;
        pauseSummary = declaredTotal != null && declaredTotal > 0 &&
                declaredTotal >= saved
            ? '同步作品 $saved / $declaredTotal 条，已保存 $pages 页'
            : '同步作品，已保存 $saved 条作品、$pages 页';
      }
      String? adoptedSyncId;
      Map<String, dynamic> checkpoint;
      if (restoreStoredWorks) {
        final savedWorks = await store.creatorWorks(id!);
        checkpoint = {
          'author_id': authorId,
          'next_cursor': null,
          'cursors': <int>[],
          'persisted': true,
          'works': {
            for (final work in savedWorks)
              if (work['source_work_id'] case final String sourceId)
                sourceId: (work['published_at'] as int? ?? 0) ~/ 1000,
          },
        };
        final savedImport = await store.beginCreatorImport(
            author, const [], checkpoint,
            fullProfile: false);
        jobId = savedImport.jobId;
      } else if (pending != null) {
        checkpoint = _syncCheckpoint(pending)!;
        final activeJob = pending['id'] as String;
        await store.resumeCreatorImport(activeJob);
        jobId = activeJob;
      } else {
        final prior = id != null && fullProfile
            ? await store.lastResumableCreatorSyncJob(id)
            : null;
        final saved = prior != null && _syncLatest(prior) == null
            ? _syncCheckpoint(prior)
            : null;
        if (saved?['persisted'] == true && saved?['author_id'] == authorId) {
          adoptedSyncId = prior!['id'] as String;
        }
        checkpoint = {
          if (adoptedSyncId != null) ...saved!,
          'author_id': authorId,
          'next_cursor': adoptedSyncId != null
              ? saved!['next_cursor']
              : (preview?['next_cursor']),
          'cursors': adoptedSyncId != null ? saved!['cursors'] : [0],
          'persisted': true,
          'works': <String, Object?>{
            if (adoptedSyncId != null)
              ...((saved!['works'] as Map).cast<String, Object?>()),
            for (final work in incoming)
              work['id'] as String: work['published_at'] ?? 0,
          },
        };
        final savedImport = await store.beginCreatorImport(
            author, incoming, checkpoint,
            fullProfile: fullProfile, adoptSyncJob: adoptedSyncId);
        final isNew = id == null;
        id = savedImport.creatorId;
        jobId = savedImport.jobId;
        if (mounted) {
          run.update(run.status.value.stage, creatorId: id);
          setState(() {
            _selectedCreator = id;
            _invalidateCreatorRailState(store, savedImport.creatorId);
            _revision++;
          });
          if (isNew && !cancel.isCancelled) {
            unawaited(_seatImportedCreator({
              'id': id,
              'name': author['name'],
              'avatar_url': author['avatar'],
              'gender': author['gender'],
            }, onStatus: (state, message) {
              if (mounted) run.updatePortrait(state, message);
            }));
          }
        }
      }
      final activeCreator = id!;
      final activeJob = jobId;
      final byId = {for (final work in incoming) work['id'] as String: work};
      if (run.status.value.activeStage == CreatorImportStage.saving) {
        recordSavedPages(checkpoint);
      }
      checkActive();
      if (pending != null || adoptedSyncId != null) {
        final stage = adoptedSyncId != null && checkpoint['next_cursor'] == null
            ? CreatorImportStage.downloading : _importStage(pending?['stage']);
        if (stage != CreatorImportStage.analyzing) {
          final savedWorks = (checkpoint['works'] as Map).length;
          final pages = (checkpoint['cursors'] as List).length;
          log('恢复', '已保留 $savedWorks 条作品（$pages 页），继续${stage.stepLabel}。');
        }
      }
      if (checkpoint['next_cursor'] is int) {
        report(CreatorImportStage.saving, '正在读取抖音登录状态…');
        final cookie = await readCookie();
        final service = connect();
        var pages = (checkpoint['cursors'] as List).length;
        Future<void> waitBeforePage(Duration delay, int completedPages) async {
          checkActive();
          final seconds = (delay.inMilliseconds / 1000).ceil();
          report(CreatorImportStage.saving,
              '已读取第 $completedPages 页，防风控随机休眠 $seconds 秒…');
          await waitDouyinPause(delay, cancel.whenCancel.then<void>((_) {}));
          checkActive();
        }

        final pageDelay = ref.read(creatorDouyinPagePauseProvider);
        final delay = pageDelay(pages);
        if (delay > Duration.zero) await waitBeforePage(delay, pages);
        await collectDouyinWorks(
          authorId: authorId,
          checkpoint: checkpoint,
          archivedAuthor: author,
          fetch: (cursor, count) {
            checkActive();
            pages++;
            report(CreatorImportStage.saving, '正在读取第 $pages 页公开作品…');
            return service.readAuthorPage(
                cookie: cookie,
                authorId: authorId,
                cursor: cursor,
                count: count,
                onStatus: (message) =>
                    report(CreatorImportStage.saving, '第 $pages 页 · $message'));
          },
          onPersistPage: (pageAuthor, pageWorks, progress) async {
            checkActive();
            await store.saveCreatorImportPage(
                activeJob, pageAuthor, pageWorks, progress);
            checkpoint = Map<String, dynamic>.from(progress);
            recordSavedPages(checkpoint);
            byId.addEntries(
                pageWorks.map((work) => MapEntry(work['id'] as String, work)));
            if (mounted) {
              final count = (progress['works'] as Map).length;
              run.update(run.status.value.stage, workCount: count);
              setState(() => _revision++);
              log('同步', '第 $pages 页已保存，累计 $count 条作品。');
            }
          },
          pageDelay: pageDelay,
          onPause: waitBeforePage,
        );
      }
      checkActive();
      final workIds = (checkpoint['works'] as Map).keys.cast<String>().toSet();
      if (mounted) {
        run.update(run.status.value.stage, workCount: workIds.length);
      }
      if (pending?['stage'] != 'analyzing') {
        final mediaStage = pending?['stage'] == 'transcribing'
            ? CreatorImportStage.transcribing
            : CreatorImportStage.downloading;
        pauseSummary = null;
        report(mediaStage, '正在检查已归档的媒体和逐字稿…');
        final needsRestore =
            pending != null || adoptedSyncId != null || restoreStoredWorks;
        final (mediaInputs, archivedWorks) = needsRestore
            ? await _restoreCreatorMediaInputs(
                store, activeCreator, workIds, byId, cancel)
            : (byId.values.where((work) =>
                work.containsKey('media_url') ||
                work.containsKey('subtitle_url') ||
                (work['images'] as List?)?.isNotEmpty == true).toList(), 0);
        checkActive();
        final summary = await _archiveRemoteMedia(
            store, activeCreator, mediaInputs,
            workIds: workIds,
            transcribeAllArchived: true,
            cancellation: cancel,
            resuming: needsRestore,
            archivedWorks: archivedWorks,
            onPaused: (summary) => pauseSummary = summary,
            resolveWork: needsRestore ? (workId, reportStatus) async {
              if (session == null) reportStatus('正在准备获取作品媒体地址…');
              final cookie = await readCookie();
              checkActive();
              final service = connect();
              return Future.any<Map<String, dynamic>>([
                service.readSyncedWork(cookie: cookie, authorId: authorId,
                    workId: workId, onStatus: reportStatus).timeout(
                  const Duration(seconds: 90),
                  onTimeout: () {
                    service.close();
                    throw const DouyinCreatorException('获取作品媒体地址超时，可继续重试。');
                  },
                ),
                cancel.whenCancel.then<Map<String, dynamic>>((_) =>
                    throw const CreatorWorkflowException('任务已暂停。')),
              ]);
            } : null,
            onProgress: (message) {
              if (run.status.value.activeStage !=
                  CreatorImportStage.transcribing) {
                report(CreatorImportStage.downloading, message);
              }
            },
            onTranscribing: (message) =>
                report(CreatorImportStage.transcribing, message),
            onDownloadsComplete: () async {
              await store.updateCreatorImport(activeJob, stage: 'transcribing');
              if (run.status.value.activeStage != CreatorImportStage.transcribing) {
                report(CreatorImportStage.transcribing, '正在检查待转写作品…');
              }
            },
            requireMedia: true);
        checkActive();
        if (mounted) run.update(run.status.value.stage, mediaSummary: summary);
        await store.updateCreatorImport(activeJob, stage: 'analyzing');
      }
      checkActive();
      final works = await store.creatorWorks(activeCreator);
      final current = await store.latestCreatorExpert(activeCreator);
      final expertTask = await store.lastCreatorExpertJob(activeCreator);
      checkActive();
      final evidence = creatorEvidence(works);
      final resumeExpert = _canResumeDistill(expertTask) &&
          (pending?['stage'] == 'analyzing' ||
              !creatorEvidenceHasChanged(
                  evidence, expertTask!['source_snapshot'] as String));
      var message = '已提炼方法并发布专家，可参与圆桌问答。';
      var finished = CreatorImportStage.published;
      if (!resumeExpert &&
          current != null &&
          !creatorEvidenceHasChanged(
              evidence, current['evidence'] as String? ?? '[]')) {
        finished = CreatorImportStage.saved;
        message = '沿用此前发布的专家版本，可参与圆桌问答。';
      } else if (!resumeExpert && evidence.isEmpty) {
        finished = CreatorImportStage.saved;
        message = '专家待补充作品。请先转写归档媒体、导入字幕或补充图文内容。';
      } else {
        pauseSummary = null;
        report(CreatorImportStage.analyzing, '正在准备蒸馏…');
        final published = await _distillCreator(
            store, {'id': activeCreator}, works, selectedModel,
            retry: resumeExpert ? expertTask : null,
            cancellation: cancel,
            requireComplete: true,
            resumeWithDefault: resumeExpert,
            onPaused: (summary, saved) {
              pauseSummary = summary;
              expertPauseSaved = saved;
            },
            onProgress: (message) =>
                report(CreatorImportStage.analyzing, message));
        if (!published) {
          checkActive();
          final reason = _expertMessages[activeCreator] ?? '请在博主详情查看任务结果。';
          if (!reason.contains('暂未提炼出可复用的方法/观点')) {
            throw CreatorWorkflowException(reason);
          }
          finished = CreatorImportStage.saved;
          message = reason;
        }
      }
      await store.updateCreatorImport(activeJob, status: 'complete');
      if (mounted) run.update(finished, message: message);
    } catch (error) {
      final pauseRequested = cancel.isCancelled && run.pauseRequested;
      final paused = pauseRequested && expertPauseSaved && jobId != null;
      var message = pauseRequested
          ? paused
              ? '已暂停 · ${pauseSummary ?? run.status.value.activeStage.stepLabel}。'
              : jobId == null
                  ? '已停止，添加任务尚未建立。'
                  : '无法保存任务状态，请重新打开应用后继续。'
          : switch (error) {
              StateError(:final message) => message,
              CreatorWorkflowException(:final message) => message,
              DouyinCreatorException(:final message) => message,
              _ => '处理未完成，请检查网络及本机存储后重试。',
            };
      var savedPause = paused;
      if (jobId != null) {
        try {
          await store.updateCreatorImport(jobId,
              status: paused
                  ? 'paused'
                  : (cancel.isCancelled ? 'interrupted' : 'failed'),
              error: paused ? null : message);
        } catch (_) {
          savedPause = false;
          message = '无法保存任务状态，请重新打开应用后继续。';
        }
      }
      if (mounted) {
        if (savedPause && id != null && !_syncLogsOpen.contains('closed:$id')) {
          _syncLogsOpen.add(id);
        }
        log(savedPause ? '暂停' : '中断', message,
            state: savedPause
                ? CreatorSyncLogState.warning
                : CreatorSyncLogState.error);
        run.update(
            savedPause ? CreatorImportStage.paused : CreatorImportStage.failed,
            message: message,
            canResume: jobId != null,
            needsModel: _isDistillModelSetupError(message));
      }
    } finally {
      adapter?.close();
      if (mounted && id != null) {
        setState(() {
          _invalidateCreatorRailState(store, id!);
          _revision++;
        });
      }
    }
  }

  Future<(List<Map<String, dynamic>>, int)> _restoreCreatorMediaInputs(
    LocalWorkspaceStore store,
    String creatorId,
    Set<String> workIds,
    Map<String, Map<String, dynamic>> available,
    CancelToken cancel,
  ) async {
    final (:activeRoot, :fallbackRoots) = await _mediaStorageDirectories();
    final roots = [activeRoot, ...fallbackRoots];
    final inputs = {...available};
    var archivedWorks = 0;
    Future<bool> archivedFileExists(String directory, String name) async {
      for (final root in roots) {
        if (await File('${root.path}/$directory/$name').exists()) return true;
      }
      return false;
    }

    for (final work in await store.creatorWorks(creatorId)) {
      if (cancel.isCancelled) break;
      final id = work['source_work_id'];
      if (id is! String || !workIds.contains(id)) {
        continue;
      }
      final metadata = _creatorWorkMetadata(work);
      final images = (metadata['images'] as List? ?? const []).cast<String>();
      if (images.isNotEmpty) {
        var complete = true;
        for (final (index, source) in images.indexed) {
          final name = creatorArchivedImageName(metadata, index, source);
          if (name == null || !await archivedFileExists('images', name)) {
            complete = false;
            inputs.putIfAbsent(id, () => {'id': id, 'images': images});
            break;
          }
        }
        if (complete) {
          archivedWorks++;
          inputs.remove(id);
        }
        continue;
      }
      if ((metadata['article_body'] as String? ?? '').trim().isNotEmpty) {
        inputs.remove(id);
        continue;
      }
      final archived = creatorArchivedMediaName(metadata);
      if (archived != null && await archivedFileExists('media', archived)) {
        archivedWorks++;
        inputs.remove(id);
        continue;
      }
      if (cancel.isCancelled) break;
      inputs.putIfAbsent(id, () => {'id': id, 'restore_media': true});
    }
    return (inputs.values.toList(), archivedWorks);
  }

  Map _creatorWorkMetadata(LocalRow work) {
    final raw = work['metadata'];
    if (raw is! String || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? decoded : const {};
    } on FormatException {
      return const {};
    }
  }

  bool _hasImportedArticle(LocalRow work) =>
      (_creatorWorkMetadata(work)['article_body'] as String? ?? '')
          .trim()
          .isNotEmpty;

  bool _canResumeDistill(LocalRow? task) =>
      const {'failed', 'interrupted', 'paused'}.contains(task?['status']);

  bool _hasDistillCheckpoint(LocalRow job) {
    try {
      final result =
          jsonDecode(job['result_payload'] as String? ?? '{}') as Map;
      return (result['evidence_offset'] as int? ?? 0) > 0 ||
          (result['batch'] as int? ?? 0) > 0;
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final workspace = ref.watch(localWorkspaceProvider);
    final providers = ref.watch(modelProvidersProvider);
    final defaultModels = ref.watch(roundtableDefaultModelsProvider).value ??
        const RoundtableDefaultModels();
    final store = workspace.value?.store;
    if (store != null && !identical(_loadedSyncLogsStore, store)) {
      _loadedSyncLogsStore = store;
      unawaited(_hydrateSyncLogs(store));
    }
    if (store != null &&
        providers.hasValue &&
        !identical(_checkedExpertQueue, store)) {
      _checkedExpertQueue = store;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_drainExpertQueue(store));
      });
    }
    final models = localTextModelOptions(providers.value ?? const []);
    final imageModels = [
      for (final provider in providers.value ?? const [])
        if (provider.enabled)
          for (final model in provider.models)
            if (model.enabled &&
                classifyModelId(model.modelId) == ModelModality.image)
              [
                provider.id,
                provider.baseUrl,
                provider.imageEditBaseUrl,
                model.modelId
              ],
    ];
    final portraitConfiguration = imageModels.isEmpty
        ? null
        : jsonEncode([defaultModels.portraitModel, imageModels]);
    final defaultDistillModel =
        models.any((item) => item.id == defaultModels.distillModel)
            ? defaultModels.distillModel
            : null;
    final selectedModel = models.any((item) => item.id == _model)
        ? _model
        : (defaultDistillModel ?? models.firstOrNull?.id);
    final distillModel = defaultDistillModel ?? selectedModel;
    return ColoredBox(
      color: widget.compactHeader
          ? Colors.transparent
          : RoundtablePalette.canvas,
      child: workspace.when(
        loading: () => const Center(child: CupertinoActivityIndicator()),
        error: (_, __) => const Center(child: Text('本地工作区打开失败，请重试')),
        data: (controller) => FutureBuilder<List<LocalRow>>(
          key: ObjectKey(controller.store),
          future: _profilesFor(controller.store),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Center(child: Text('博主列表读取失败'));
            }
            if (!snapshot.hasData) {
              return const Center(child: CupertinoActivityIndicator());
            }
            final creators = snapshot.data!;
            if (portraitConfiguration != null) {
              _scheduleMissingPortraits(creators, portraitConfiguration);
            }
            if (_selectedCreator != null &&
                !creators.any((row) => row['id'] == _selectedCreator)) {
              _selectedCreator = null;
            }
            _selectedCreator ??=
                creators.isEmpty ? null : creators.first['id'] as String;
            final selected = creators
                .where((row) => row['id'] == _selectedCreator)
                .firstOrNull;
            return Column(children: [
              if (_tab != 1)
                _header(
                  showModelGuide: _guide &&
                      _tab == 0 &&
                      creators.isEmpty &&
                      _guideStep == CreatorRoundtableGuideStep.model,
                ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: widget.compactHeader ? 0 : 20,
                  ),
                  child: switch (_tab) {
                    0 => _roundtableTab(
                        creators,
                        controller.store,
                        selectedModel,
                        distillModel: distillModel,
                      ),
                    1 => _works(
                        selected, creators, controller.store, distillModel),
                    _ => _knowledge(
                        controller.store,
                        creators,
                        selectedModel,
                        distillModel: distillModel,
                      ),
                  },
                ),
              ),
            ]);
          },
        ),
      ),
    );
  }

  Widget _header({bool showModelGuide = false}) {
    final compact = widget.compactHeader;
    Widget configureModel = OutlinedButton.icon(
      style: roundtableSecondaryButtonStyle(minHeight: 34),
      key: const ValueKey('roundtable-configure-model'),
      onPressed: () =>
          context.go('${RoutePaths.modelService}?scope=roundtable'),
      icon: const Icon(CupertinoIcons.slider_horizontal_3, size: 15),
      label: const Text('配置'),
    );
    if (showModelGuide) {
      configureModel = CreatorRoundtableGuide(
        step: CreatorRoundtableGuideStep.model,
        onPrevious: _retreatGuide,
        onNext: () => unawaited(_advanceGuide()),
        onDismiss: () => unawaited(_skipGuide()),
        child: configureModel,
      );
    }
    final tabs = RoundtableCapsuleTabs(
      selectedIndex: _tab == 2 ? 1 : 0,
      onSelected: (index) => setState(() {
        _tab = index == 0 ? 0 : 2;
        if (index != 0) _creatorListExpanded = false;
      }),
      items: const [
        RoundtableTabItem(
          label: '博主圆桌',
          icon: CupertinoIcons.person_2,
        ),
        RoundtableTabItem(
          label: '知识资产',
          icon: CupertinoIcons.doc_text,
        ),
      ],
    );
    final title = Row(
      key: const ValueKey('roundtable-brand'),
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(7),
          child: Image.asset(
            'assets/images/creator_roundtable_brand.png',
            width: 28,
            height: 28,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
          ),
        ),
        const SizedBox(width: 9),
        Flexible(
          child: Text(
            '博主蒸馏',
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: RoundtablePalette.ink,
                ),
          ),
        ),
      ],
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        compact ? 0 : 20,
        Platform.isMacOS
            ? (compact ? 36 : 12)
            : (Platform.isWindows && compact ? 4 : 8),
        compact ? 0 : 20,
        6,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          height: 40,
          child: Row(children: [
            Expanded(child: title),
            configureModel,
          ]),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 34,
          child: Align(alignment: Alignment.centerLeft, child: tabs),
        ),
      ]),
    );
  }

  Widget _roundtable(List<LocalRow> creators, LocalWorkspaceStore store,
      String? selectedModel) {
    Rect? boundsOf(GlobalKey key) {
      final frame = key.currentContext?.findRenderObject();
      if (frame is! RenderBox || !frame.attached || !frame.hasSize) return null;
      return frame.localToGlobal(Offset.zero) & frame.size;
    }

    Future<void> openChat(
        {bool expanded = false, bool pickExperts = false}) async {
      if (_chatExpanded != null) return;
      final duration = CreatorRoundtableChat.transitionDuration(context);
      if (!pickExperts) setState(() => _chatExpanded = expanded);
      Future<void>? transitionCompleted;
      try {
        await showDialog<void>(
          context: context,
          useSafeArea: false,
          barrierColor: Colors.transparent,
          animationStyle: AnimationStyle(
            duration: duration,
            reverseDuration: duration,
          ),
          builder: (dialogContext) {
            transitionCompleted = ModalRoute.of<void>(dialogContext)?.completed;
            return CreatorRoundtableChat(
              store: store,
              creators: creators,
              initiallyExpanded: expanded,
              expertsOnly: pickExperts,
              avatarBuilder: roundtableCreatorAvatar,
              session: _chatSession,
              stageFrame: () => boundsOf(_stageFrameKey),
              composerFrame: () => boundsOf(_stageComposerKey),
              onExpandedChanged: (value) {
                if (mounted) setState(() => _chatExpanded = value);
              },
              onOpenEvidence: (evidence) => _showArchivedWork(store, evidence),
              resolveModel: (token) =>
                  _resolveRoundtableModel(selectedModel, token),
              resolveModelStream: (token) =>
                  _resolveRoundtableModelStream(selectedModel, token),
            );
          },
        );
        if (!pickExperts) await transitionCompleted;
      } finally {
        if (mounted) setState(() => _chatExpanded = null);
      }
    }

    final stageButtonStyle = FilledButton.styleFrom(
      fixedSize: const Size.fromHeight(34),
      minimumSize: const Size(0, 34),
      padding: const EdgeInsets.symmetric(horizontal: 13),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      backgroundColor: Colors.white.withValues(alpha: .88),
      foregroundColor: const Color(0xFF1B3440),
      disabledBackgroundColor: Colors.white.withValues(alpha: .72),
      disabledForegroundColor: const Color(0xFF5A6D7E),
      elevation: 0,
      side: BorderSide(color: Colors.white.withValues(alpha: .82)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
    );
    final byId = {for (final creator in creators) creator['id']: creator};
    final seats = {
      for (final (index, id) in _seatIds.indexed)
        if (byId[id] case final creator?) index: creator,
    };
    return LayoutBuilder(builder: (context, stage) {
      final hasComposerSpace = stage.maxWidth >= 280 && stage.maxHeight >= 175;
      return Stack(
        key: _stageFrameKey,
        fit: StackFit.expand,
        children: [
          CreatorRoundtableScene(
            bottomControlsHeight: hasComposerSpace ? 56 : 0,
            showZoomControls: _chatExpanded != true,
            portraits: {
              for (final seat in seats.entries)
                seat.key: _seatPortrait(seat.value, seat.key),
            },
            badges: {
              for (final seat in seats.entries)
                seat.key: _seatBadge(store, creators, seat.value),
            },
          ),
          if (_chatExpanded != true)
            Positioned(
              top: 12,
              right: 12,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x1F0F202C),
                      blurRadius: 12,
                      offset: Offset(0, 3),
                    ),
                  ],
                ),
                child: FilledButton.tonal(
                  key: const ValueKey('roundtable-seat-settings'),
                  style: stageButtonStyle,
                  onPressed: creators.isEmpty
                      ? null
                      : () => _configureSeats(creators, seats),
                  child: Text(
                      '展示席位  ${seats.length} / $creatorRoundtableMaxSeats'),
                ),
              ),
            ),
          if (_chatExpanded == null && hasComposerSpace)
            Positioned(
              bottom: 12,
              left: 12,
              right: 12,
              child: FutureBuilder<List<LocalRow>>(
                key: ObjectKey(store),
                future: _roundtableExpertsFor(store, creators),
                builder: (context, snapshot) => Center(
                  child: _stageComposer(
                    experts: [
                      for (final expert in snapshot.data ?? const <LocalRow>[])
                        if (_chatSession.includesExpert(expert['id'] as String))
                          expert,
                    ],
                    enabled: creators.isNotEmpty,
                    onOpen: openChat,
                    onExperts: () => openChat(pickExperts: true),
                    onExpand: () => openChat(expanded: true),
                  ),
                ),
              ),
            ),
        ],
      );
    });
  }

  Widget _compactCreatorRail(List<LocalRow> creators, LocalWorkspaceStore store,
      String? selectedModel) {
    final buttonStyle = roundtableIconControlStyle.copyWith(
      foregroundColor: const WidgetStatePropertyAll(RoundtablePalette.secondary),
      shape: roundtableCreatorActionShape,
    );
    return Container(
      key: const ValueKey('roundtable-compact-creators'),
      width: 52,
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: roundtableCardDecoration(),
      child: Column(
        children: [
          IconButton(
            key: const ValueKey('roundtable-open-creators'),
            style: buttonStyle,
            tooltip: '展开博主列表',
            onPressed: () => setState(() => _creatorListExpanded = true),
            icon: Transform.flip(
              flipX: true,
              child: _creatorPanelIcon(RoundtablePalette.secondary),
            ),
          ),
          const SizedBox(height: 8),
          IconButton(
            style: buttonStyle,
            tooltip: '添加博主',
            onPressed: () => _addCreator(store, selectedModel),
            icon: Ink(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: RoundtablePalette.ink,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(CupertinoIcons.add,
                  color: Colors.white, size: 16),
            ),
          ),
          const SizedBox(height: 8),
          IconButton(
            style: buttonStyle,
            tooltip: '配置渠道',
            onPressed: _configureChannel,
            icon: _creatorChannelIcon(RoundtablePalette.secondary),
          ),
          if (creators.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Divider(
                height: 1,
                indent: 8,
                endIndent: 8,
                color: Color(0xFFE6EEF4),
              ),
            ),
            Expanded(
              child: ListView.separated(
                primary: false,
                padding: EdgeInsets.zero,
                itemCount: creators.length,
                separatorBuilder: (_, __) => const SizedBox(height: 6),
                itemBuilder: (_, index) {
                  final creator = creators[index];
                  return Center(
                    child: IconButton(
                      key: ValueKey(
                          'roundtable-compact-creator-${creator['id']}'),
                      style: buttonStyle,
                      tooltip: '${creator['name']}',
                      onPressed: () => _openCreatorWorks(creator),
                      icon: roundtableCreatorAvatar(creator, 28),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _openCreatorWorks(LocalRow creator, {bool showLogs = false}) {
    if (!mounted) return;
    final id = creator['id'] as String;
    setState(() {
      if (showLogs) {
        _syncLogsOpen.add(id);
        _syncLogsOpen.remove('closed:$id');
      }
      if (_tab != 1 || _selectedCreator != id || !showLogs) {
        _selectedWork = null;
      }
      _selectedCreator = id;
      _creatorDetailTab = 0;
      _tab = 1;
    });
  }

  Widget _roundtableTab(List<LocalRow> creators, LocalWorkspaceStore store,
      String? selectedModel,
      {String? distillModel}) {
    final effectiveDistillModel = distillModel ?? selectedModel;
    return LayoutBuilder(builder: (context, constraints) {
      final railWidth = (constraints.maxWidth * .25).clamp(176.0, 312.0);
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  borderRadius:
                      BorderRadius.circular(RoundtablePalette.cardRadius),
                  border: Border.all(
                      color: RoundtablePalette.ink.withValues(alpha: .08)),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x12182332),
                      blurRadius: 20,
                      offset: Offset(0, 6),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: _roundtable(creators, store, selectedModel),
              ),
            ),
            const SizedBox(width: 14),
            if (_creatorListExpanded)
              SizedBox(
                width: railWidth,
                child: Container(
                  key: const ValueKey('roundtable-creators-panel'),
                  decoration: roundtableCardDecoration(),
                  clipBehavior: Clip.antiAlias,
                  child: Material(
                    type: MaterialType.transparency,
                    child: _creatorRail(
                      creators,
                      store: store,
                      model: effectiveDistillModel,
                      close: () => setState(() => _creatorListExpanded = false),
                      onConfigure: () => unawaited(_configureChannel()),
                      onAdd: () =>
                          unawaited(_addCreator(store, effectiveDistillModel)),
                      onSelect: _openCreatorWorks,
                    ),
                  ),
                ),
              )
            else
              _compactCreatorRail(creators, store, effectiveDistillModel),
          ],
        ),
      );
    });
  }

  Widget _stageComposer({
    required List<LocalRow> experts,
    required bool enabled,
    required VoidCallback onOpen,
    required VoidCallback onExperts,
    required VoidCallback onExpand,
  }) {
    return ConstrainedBox(
      key: _stageComposerKey,
      constraints: const BoxConstraints(maxWidth: 660),
      child: DecoratedBox(
        key: const ValueKey('roundtable-stage-composer'),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .94),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: .88)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x2E0F202C),
              blurRadius: 28,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                RoundtableExpertControl(
                  key: const ValueKey('roundtable-stage-experts'),
                  experts: experts,
                  avatarBuilder: roundtableCreatorAvatar,
                  onPressed: enabled ? onExperts : null,
                ),
                const SizedBox(width: roundtableComposerGap),
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: RoundtablePalette.inputFill,
                      borderRadius: BorderRadius.circular(
                          RoundtablePalette.controlRadius),
                      border:
                          Border.all(color: RoundtablePalette.inputBorder),
                    ),
                    child: UiInputField(
                      key: const ValueKey('roundtable-stage-question'),
                      height: roundtableControlHeight,
                      borderRadius: roundtableControlRadius,
                      hintText: roundtableQuestionHint,
                      enabled: enabled,
                      readOnly: true,
                      onTap: onOpen,
                    ),
                  ),
                ),
                const SizedBox(width: roundtableComposerGap),
                Tooltip(
                  message: '发送',
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: enabled ? onOpen : null,
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: enabled
                            ? RoundtablePalette.ink
                            : const Color(0xFFCBD5E1),
                      ),
                      child: const Icon(
                        Icons.send_rounded,
                        size: 14,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                UiIconButton(
                  onTap: enabled ? onExpand : null,
                  tooltip: '全屏展开对话',
                  icon: CupertinoIcons.fullscreen,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _toggleSeatExpert(LocalWorkspaceStore store,
      List<LocalRow> creators, LocalRow creator) async {
    final id = creator['id'] as String;
    try {
      final published = _chatSession.selected == null
          ? await _roundtableExpertsFor(store, creators)
          : [
              if (await creatorExpertForQuestions(store, id)
                  case final LocalRow expert)
                expert
            ];
      if (!mounted || _tab != 0) return;
      if (!published.any((expert) => expert['id'] == id)) {
        _openCreatorWorks(creator);
        return;
      }
      final selected = _chatSession.selected ??
          published.map((expert) => expert['id'] as String).toSet();
      setState(() {
        if (!selected.remove(id)) selected.add(id);
        _chatSession.selected = selected;
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('无法读取专家状态，请重试。')));
    }
  }

  Widget _seatBadge(
      LocalWorkspaceStore store, List<LocalRow> creators, LocalRow creator) {
    final id = creator['id'] as String;
    return FutureBuilder<LocalRow?>(
      key: ValueKey(id),
      future: _seatExperts
          .putIfAbsent((store, id), () => creatorExpertForQuestions(store, id)),
      builder: (context, snapshot) => _seatBadgeLabel(
        creator,
        ready: snapshot.hasData,
        pending: snapshot.connectionState == ConnectionState.done &&
            !snapshot.hasData &&
            !snapshot.hasError,
        onTap: () => _toggleSeatExpert(store, creators, creator),
      ),
    );
  }

  Widget _seatBadgeLabel(LocalRow creator,
      {required bool ready,
      required bool pending,
      required VoidCallback onTap}) {
    final selected =
        ready && _chatSession.includesExpert(creator['id'] as String);
    return Semantics(
      button: true,
      selected: selected,
      child: Opacity(
        opacity: selected ? 1 : .76,
        child: GestureDetector(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 124),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: selected
                    ? const Color(0xE00F3A46)
                    : const Color(0x9E14202E),
                border: Border.all(
                  color: selected
                      ? const Color(0xAD72E8F5)
                      : Colors.white.withValues(alpha: .24),
                ),
                borderRadius: BorderRadius.circular(999),
                boxShadow: [
                  BoxShadow(
                    color: selected
                        ? const Color(0x570A2028)
                        : const Color(0x3D0A1620),
                    blurRadius: 12,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: selected
                                ? const Color(0xFF5CE1F0)
                                : Colors.white.withValues(alpha: .42),
                            boxShadow: selected
                                ? const [
                                    BoxShadow(
                                      color: Color(0xCC5CE1F0),
                                      blurRadius: 6,
                                    ),
                                  ]
                                : null,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            '${creator['name']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: selected
                                  ? Colors.white
                                  : Colors.white.withValues(alpha: .84),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (pending || ready)
                      Text(pending ? '暂不可问' : '可问',
                          style: const TextStyle(color: Colors.white70, fontSize: 10)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  bool _hasSeatAvatar(LocalRow creator) =>
      (creator['avatar_url'] as String? ?? '').trim().isNotEmpty;

  Future<File?>? _seatPortrait(LocalRow creator, int slot) {
    if (!_hasSeatAvatar(creator)) return null;
    final avatar = (creator['avatar_url'] as String).trim();
    final id = creator['id'] as String;
    final key = creatorPortraitKey(id, avatar, slot);
    return _portraitFiles.putIfAbsent(key, () async {
      final service = ref.read(creatorSeatPortraitServiceProvider);
      final root = await ref.read(creatorAssetDirectoryProvider)();
      return service.load(root, id, avatar, slot);
    });
  }

  void _scheduleMissingPortraits(
      List<LocalRow> creators, String configuration) {
    for (final (slot, id) in _seatIds.indexed) {
      if (id.isEmpty || _pendingSeatWrites.contains(id)) continue;
      final creator = creators.where((row) => row['id'] == id).firstOrNull;
      if (creator == null || !_hasSeatAvatar(creator)) continue;
      final avatar = (creator['avatar_url'] as String).trim();
      final key = creatorPortraitKey(id, avatar, slot);
      if (_autoPortraitAttempts[key] == configuration) continue;
      _autoPortraitAttempts[key] = configuration;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted || slot >= _seatIds.length || _seatIds[slot] != id) return;
        try {
          if (await _seatPortrait(creator, slot) != null ||
              !mounted ||
              slot >= _seatIds.length ||
              _seatIds[slot] != id) {
            return;
          }
          await _generateSeatPortrait(creator, slot, automatic: true);
        } catch (_) {
          // The stored portrait could not be checked. Leave the manual retry available.
        }
      });
    }
  }

  void _showNotice(String message) {
    if (!mounted || Scaffold.maybeOf(context) == null) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _seatImportedCreator(
    LocalRow creator, {
    void Function(CreatorTaskState state, String message)? onStatus,
  }) async {
    final creatorId = creator['id'] as String?;
    void emit(CreatorTaskState state, String message) {
      onStatus?.call(state, message);
      if (creatorId == null || creatorId.isEmpty || !mounted) return;
      final logState = switch (state) {
        CreatorTaskState.running => CreatorSyncLogState.active,
        CreatorTaskState.warning => CreatorSyncLogState.warning,
        CreatorTaskState.failed => CreatorSyncLogState.error,
        _ => CreatorSyncLogState.done,
      };
      if (state == CreatorTaskState.running) {
        _syncLogsOpen.remove('closed:$creatorId');
      }
      setState(() {
        _appendCreatorSyncLog(
          creatorId,
          '形象',
          message,
          state: logState,
          allowDuringSync: true,
        );
      });
    }

    if (!_hasSeatAvatar(creator)) {
      emit(CreatorTaskState.paused, '暂无公开头像，已跳过形象生成。');
      return;
    }
    try {
      final id = creator['id'] as String;
      if (_seatIds.contains(id)) {
        emit(CreatorTaskState.done, '圆桌形象已就绪。');
        return;
      }
      if (_pendingSeatWrites.contains(id)) {
        emit(
          CreatorTaskState.paused,
          '已有形象生成任务进行中，完成后自动入座。',
        );
        return;
      }
      final seats = List<String>.generate(
        creatorRoundtableMaxSeats,
        (index) => index < _seatIds.length ? _seatIds[index] : '',
      );
      final slot = _firstAvailableSeatSlot(seats, id);
      if (slot < 0) {
        emit(
          CreatorTaskState.paused,
          '展示席位已满 $creatorRoundtableMaxSeats 位，可在「展示席位」中手动调整。',
        );
        return;
      }
      emit(
        CreatorTaskState.running,
        '正在后台生成第 ${slot + 1} 席形象，与作品处理并行…',
      );
      _pendingSeatWrites.add(id);
      _reservedSeatSlots[slot] = id;
      _portraitJobChanges.value++;
      try {
        final existing = await _seatPortrait(creator, slot);
        if (!mounted) return;
        CreatorTaskState failureState = CreatorTaskState.failed;
        String? failureMessage;
        final ready = existing != null ||
            await _generateSeatPortrait(
              creator,
              slot,
              automatic: true,
              onOutcome: (state, message) {
                failureState = state;
                failureMessage = message;
              },
            );
        if (!mounted) return;
        if (!ready) {
          emit(
            failureState,
            failureMessage ?? '未能生成圆桌形象，可在「展示席位」中重试。',
          );
          return;
        }
        final prefs = await SharedPreferences.getInstance();
        if (!mounted) return;
        final latestSeats = List<String>.generate(
          creatorRoundtableMaxSeats,
          (index) => index < _seatIds.length ? _seatIds[index] : '',
        );
        if (latestSeats.contains(id)) {
          emit(CreatorTaskState.done, '圆桌形象已就绪。');
          return;
        }
        final targetSlot = latestSeats[slot].isEmpty
            ? slot
            : _firstAvailableSeatSlot(latestSeats, id);
        if (targetSlot < 0) {
          emit(
            CreatorTaskState.paused,
            '展示席位已满 $creatorRoundtableMaxSeats 位，形象已保留，可在「展示席位」中手动调整。',
          );
          return;
        }
        if (targetSlot != slot) {
          if (_reservedSeatSlots[slot] == id) _reservedSeatSlots.remove(slot);
          _reservedSeatSlots[targetSlot] = id;
          _portraitJobChanges.value++;
          emit(
            CreatorTaskState.running,
            '正在后台生成第 ${targetSlot + 1} 席形象…',
          );
          final movedReady = await _seatPortrait(creator, targetSlot) != null ||
              await _generateSeatPortrait(
                creator,
                targetSlot,
                automatic: true,
                onOutcome: (state, message) {
                  failureState = state;
                  failureMessage = message;
                },
              );
          if (!mounted) return;
          if (!movedReady) {
            emit(
              failureState,
              failureMessage ?? '未能生成圆桌形象，可在「展示席位」中重试。',
            );
            return;
          }
        }
        final commitSeats = List<String>.generate(
          creatorRoundtableMaxSeats,
          (index) => index < _seatIds.length ? _seatIds[index] : '',
        );
        if (commitSeats.contains(id)) {
          emit(CreatorTaskState.done, '圆桌形象已就绪。');
          return;
        }
        commitSeats[targetSlot] = id;
        setState(() => _seatIds = commitSeats);
        final saved = await prefs.setStringList(_seatsPreference, commitSeats);
        if (!saved) {
          if (mounted &&
              targetSlot < _seatIds.length &&
              _seatIds[targetSlot] == id) {
            setState(() => _seatIds = [..._seatIds]..[targetSlot] = '');
          }
          throw const CreatorWorkflowException('自动安排席位失败，可在展示席位重试。');
        }
        emit(
          CreatorTaskState.done,
          existing != null && targetSlot == slot
              ? '已复用本机形象，安排第 ${targetSlot + 1} 席。'
              : '圆桌形象已生成，已安排第 ${targetSlot + 1} 席。',
        );
        if (mounted) setState(() {});
      } finally {
        _reservedSeatSlots.removeWhere((_, owner) => owner == id);
        _pendingSeatWrites.remove(id);
        if (mounted) {
          _portraitJobChanges.value++;
          setState(() {});
        }
      }
    } catch (_) {
      emit(CreatorTaskState.failed, '自动安排席位失败，可在展示席位重试。');
      _showNotice('自动安排席位失败，可在展示席位重试。');
    }
  }

  Future<bool> _generateSeatPortrait(
    LocalRow creator,
    int slot, {
    bool automatic = false,
    VoidCallback? onOpenModelConfig,
    void Function(CreatorTaskState state, String message)? onOutcome,
  }) async {
    final id = creator['id'] as String;
    final avatar = (creator['avatar_url'] as String).trim();
    final portraitKey = creatorPortraitKey(id, avatar, slot);
    if (_portraitJobs.containsKey(portraitKey)) {
      onOutcome?.call(
        CreatorTaskState.paused,
        '已有形象生成任务进行中，完成后自动入座。',
      );
      return false;
    }
    final cancel = _portraitJobs[portraitKey] = CancelToken();
    _portraitJobChanges.value++;
    try {
      final providers = await ref.read(modelProvidersProvider.future);
      final catalog = await ref.read(modelCatalogProvider.future);
      final defaultPortrait =
          (await ref.read(roundtableDefaultModelsProvider.future))
              .portraitModel;
      if (!mounted) return false;
      final choices =
          <({AiProviderConfig provider, String model, String label})>[
        for (final provider in providers)
          if (provider.enabled &&
              (provider.imageEditBaseUrl.trim().isNotEmpty ||
                  catalog.endpointTypeFor(provider) ==
                      AiEndpointType.openaiCompatible))
            for (final model in provider.models)
              if (model.enabled &&
                  classifyModelId(model.modelId) == ModelModality.image)
                (
                  provider: provider,
                  model: model.modelId,
                  label: model.displayName
                ),
      ];
      if (automatic && choices.isEmpty) {
        onOutcome?.call(
          CreatorTaskState.warning,
          '生成形象需要有生图模型，暂未检测到，已跳过（可在配置中启用生图模型后于展示席位补充）。',
        );
        return false;
      }
      final defaultIndex = defaultPortrait == null
          ? -1
          : choices.indexWhere(
              (choice) =>
                  encodeRoundtableModelRef(choice.provider.id, choice.model) ==
                  defaultPortrait,
            );
      final preferredImageIndex = choices.indexWhere(
        (choice) => choice.model.toLowerCase().contains('gpt-image'),
      );
      final initialIndex = choices.isEmpty
          ? null
          : (defaultIndex >= 0
              ? defaultIndex
              : (preferredImageIndex >= 0 ? preferredImageIndex : 0));
      final initialGender = creatorProfileGender(creator);
      int? selection = initialIndex;
      var selectedGender = initialGender;
      const openConfigSentinel = -1;
      final chosen = automatic
          ? (initialIndex == null
              ? null
              : (index: initialIndex, gender: initialGender))
          : await showRoundtableDialog<({int index, String gender})>(
              context: context,
              builder: (_) => StatefulBuilder(builder: (context, update) {
                return UiContentDialog(
                  size: UiDialogSize.compact,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        UiSheetHeader(
                            showCloseTooltip: false,
                            title: '生成席位形象',
                            onClose: () => Navigator.pop(context)),
                        const SizedBox(height: 12),
                        Text('${creator['name']} · 第 ${slot + 1} 席'),
                        const SizedBox(height: 8),
                        if (choices.isEmpty)
                          const Text('请先在配置中启用支持图像编辑和透明 PNG 的图片模型（如蜂桥图片模型）。')
                        else ...[
                          const Text('将公开头像发送给所选图片服务，生成的 AI 形象保存在本机。'),
                          const SizedBox(height: 10),
                          UiSelect<int>(
                            value: selection,
                            options: [
                              for (final (index, choice) in choices.indexed)
                                UiSelectOption<int>(
                                  value: index,
                                  label: choice.label,
                                  group: choice.provider.name,
                                ),
                            ],
                            placeholder: '选择图片模型',
                            onChanged: (value) =>
                                update(() => selection = value),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              const Text(
                                '形象性别',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: RoundtablePalette.ink,
                                ),
                              ),
                              const Spacer(),
                              RoundtableSegmentedControl<String>(
                                value: selectedGender,
                                options: const [
                                  RoundtableSegmentOption(
                                      value: '', label: '自动'),
                                  RoundtableSegmentOption(
                                      value: 'male', label: '男'),
                                  RoundtableSegmentOption(
                                      value: 'female', label: '女'),
                                ],
                                onChanged: (value) =>
                                    update(() => selectedGender = value),
                              ),
                            ],
                          ),
                          if (initialGender.isEmpty) ...[
                            const SizedBox(height: 6),
                            const Text(
                              '抖音未公开性别，如需固定人物性别可手动选择。',
                              style: TextStyle(
                                fontSize: 12,
                                color: RoundtablePalette.muted,
                              ),
                            ),
                          ],
                        ],
                        const SizedBox(height: 14),
                        Align(
                          alignment: Alignment.centerRight,
                          child: choices.isEmpty
                              ? FilledButton(
                                  style: roundtableTextControlStyle,
                                  onPressed: () => Navigator.pop(
                                    context,
                                    (index: openConfigSentinel, gender: ''),
                                  ),
                                  child: const Text('去配置模型'),
                                )
                              : FilledButton(
                                  style: roundtableTextControlStyle,
                                  onPressed: selection == null
                                      ? null
                                      : () => Navigator.pop(
                                            context,
                                            (
                                              index: selection!,
                                              gender: selectedGender,
                                            ),
                                          ),
                                  child: const Text('生成形象'),
                                ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            );
      if (!mounted || chosen == null) return false;
      if (chosen.index == openConfigSentinel) {
        onOpenModelConfig?.call();
        if (mounted) {
          context.go('${RoutePaths.modelService}?scope=roundtable');
        }
        return false;
      }
      if (!automatic && chosen.gender != initialGender) {
        try {
          final store = ref.read(localWorkspaceProvider).value?.store;
          if (store != null) {
            await store.updateCreatorGender(id, chosen.gender);
            if (mounted) setState(() => _revision++);
          }
        } catch (error) {
          // Non-fatal in test/fake stores; still honor the chosen gender below.
          debugPrint(
              '[creator-roundtable] failed to persist creator gender: $error');
        }
      }
      final choice = choices[chosen.index];
      final service = ref.read(creatorSeatPortraitServiceProvider);
      final config = ref.read(modelServiceStoreProvider);
      final directory = ref.read(creatorAssetDirectoryProvider);
      final root = await directory();
      if (automatic && await service.load(root, id, avatar, slot) != null) {
        return true;
      }
      final key = await config.getApiKey(choice.provider.id);
      final file = await service.generate(
        root: root,
        creatorId: id,
        avatar: avatar,
        slot: slot,
        provider: choice.provider,
        model: choice.model,
        key: key ?? '',
        cancel: cancel,
        gender: chosen.gender,
      );
      await FileImage(file).evict();
      if (mounted) {
        setState(() {
          _portraitFiles[portraitKey] = Future.value(file);
        });
        _showNotice('席位形象已生成。');
      }
      return true;
    } catch (error) {
      final message =
          error is CreatorWorkflowException ? error.message : '生成席位形象失败，请重试。';
      onOutcome?.call(
        CreatorTaskState.failed,
        '$message（不影响蒸馏，可在展示席位重试）',
      );
      _showNotice(message);
      return false;
    } finally {
      _portraitJobs.remove(portraitKey);
      if (mounted) _portraitJobChanges.value++;
    }
  }

  Future<void> _configureSeats(
      List<LocalRow> creators, Map<int, LocalRow> seats) async {
    final limit = creatorRoundtableMaxSeats;
    final draft = List<String>.generate(
        limit, (index) => seats[index]?['id'] as String? ?? '');
    for (var i = 0; i < draft.length; i++) {
      final id = draft[i];
      if (id.isEmpty) continue;
      final creator = seats[i];
      if (creator == null ||
          !_hasSeatAvatar(creator) ||
          await _seatPortrait(creator, i) == null) {
        draft[i] = '';
      }
    }
    if (!mounted) return;
    Future<void> persistSeats(List<String> next) async {
      final snapshot = List<String>.of(next);
      final previous = List<String>.of(_seatIds);
      if (mounted) {
        setState(() => _seatIds = snapshot);
      }
      final prefs = await SharedPreferences.getInstance();
      final persisted = await prefs.setStringList(_seatsPreference, snapshot);
      if (!mounted) return;
      if (!persisted) {
        setState(() => _seatIds = previous);
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(const SnackBar(content: Text('展示席位保存失败')));
      }
    }

    Future<void> assignSeatAndPersist(int assignedSlot, String creatorId) async {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final next = List<String>.generate(
        limit,
        (index) => index < _seatIds.length ? _seatIds[index] : '',
      );
      if (next.contains(creatorId) || next[assignedSlot].isNotEmpty) return;
      next[assignedSlot] = creatorId;
      draft[assignedSlot] = creatorId;
      final previous = List<String>.of(_seatIds);
      setState(() => _seatIds = next);
      final persisted = await prefs.setStringList(_seatsPreference, next);
      if (!mounted) return;
      if (!persisted) {
        draft[assignedSlot] = '';
        setState(() => _seatIds = previous);
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(const SnackBar(content: Text('展示席位保存失败')));
      }
    }

    var dialogOpen = true;
    await showRoundtableDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => ListenableBuilder(
          listenable: _portraitJobChanges,
          builder: (context, _) {
            final occupied = draft.where((id) => id.isNotEmpty).length;
            final parallelCandidates = <LocalRow>[
              for (final creator in creators)
                if (_hasSeatAvatar(creator) &&
                    !draft.contains(creator['id']) &&
                    _reservedSlotFor(creator['id'] as String) < 0)
                  creator,
            ];
            final freeSlotsCount = [
              for (var i = 0; i < limit; i++)
                if (draft[i].isEmpty && !_reservedSeatSlots.containsKey(i)) i,
            ].length;
            final canBatchGenerate =
                parallelCandidates.length >= 2 && freeSlotsCount >= 2;
            return UiContentDialog(
              size: UiDialogSize.compact,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Text(
                          '设置展示席位',
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: RoundtablePalette.ink,
                                  ),
                        ),
                        const SizedBox(width: 6),
                        Tooltip(
                          message: '需先生成形象后再上桌，支持多位博主并行生成形象。',
                          child: Icon(
                            CupertinoIcons.info_circle,
                            size: 15,
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const Spacer(),
                        UiIconButton(
                          tooltip: '关闭',
                          showTooltip: false,
                          onTap: () => Navigator.pop(dialogContext),
                          icon: CupertinoIcons.xmark,
                          color: RoundtablePalette.muted,
                          hoverColor: RoundtablePalette.inputFill,
                        ),
                      ],
                    ),
                    const Divider(height: 20),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: RoundtablePalette.soft,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: RoundtablePalette.softLine),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Text(
                                '已展示 $occupied / $limit 席。支持多位博主并行生成形象。',
                                textHeightBehavior: const TextHeightBehavior(
                                  applyHeightToFirstAscent: false,
                                  applyHeightToLastDescent: false,
                                ),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: RoundtablePalette.selectedInk,
                                  height: 1.2,
                                ),
                              ),
                            ),
                            if (canBatchGenerate) ...[
                              const SizedBox(width: 8),
                              TextButton(
                                style: roundtableTextControlStyle.copyWith(
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  minimumSize: const WidgetStatePropertyAll(
                                    Size(0, 30),
                                  ),
                                  padding: const WidgetStatePropertyAll(
                                    EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                  ),
                                ),
                                onPressed: () {
                                  for (final candidate in parallelCandidates) {
                                    final cid = candidate['id'] as String;
                                    final assigned =
                                        _firstAvailableSeatSlot(draft, cid);
                                    if (assigned < 0) break;
                                    _reservedSeatSlots[assigned] = cid;
                                    _portraitJobChanges.value++;
                                    unawaited(() async {
                                      try {
                                        final ok = await _generateSeatPortrait(
                                          candidate,
                                          assigned,
                                          automatic: true,
                                        );
                                        if (ok) {
                                          await assignSeatAndPersist(
                                              assigned, cid);
                                          if (dialogOpen && mounted) {
                                            update(() {});
                                          }
                                        }
                                      } finally {
                                        if (_reservedSeatSlots[assigned] ==
                                            cid) {
                                          _reservedSeatSlots.remove(assigned);
                                        }
                                        if (mounted) {
                                          _portraitJobChanges.value++;
                                        }
                                      }
                                    }());
                                  }
                                },
                                child: const Text('一键并行生成'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: creators.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final creator = creators[index];
                          final id = creator['id'] as String;
                          final slot = draft.indexOf(id);
                          final hasAvatar = _hasSeatAvatar(creator);
                          final targetSlot = _firstAvailableSeatSlot(draft, id);
                          final canGenerate = hasAvatar && targetSlot >= 0;
                          final portrait = canGenerate
                              ? _seatPortrait(creator, targetSlot)
                              : null;
                          final generating = canGenerate &&
                              _portraitJobs.containsKey(creatorPortraitKey(
                                  id,
                                  (creator['avatar_url'] as String).trim(),
                                  targetSlot));
                          return FutureBuilder<File?>(
                            key: ObjectKey(portrait),
                            future: portrait,
                            builder: (_, snapshot) {
                              final hasPortrait = snapshot.data != null;
                              final isSeated = slot >= 0 && hasPortrait;
                              final canToggle = !generating &&
                                  (isSeated ||
                                      (hasPortrait && occupied < limit));
                              void toggleSeat(bool on) {
                                var changed = false;
                                update(() {
                                  if (on && hasPortrait) {
                                    if (slot == -1 && targetSlot >= 0) {
                                      draft[targetSlot] = id;
                                      changed = true;
                                    }
                                  } else if (slot >= 0) {
                                    draft[slot] = '';
                                    changed = true;
                                  }
                                });
                                if (changed) {
                                  unawaited(persistSeats(draft));
                                }
                              }

                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: roundtableCreatorAvatar(creator, 30),
                                title: Text('${creator['name']}'),
                                subtitle:
                                    !hasAvatar ? const Text('暂无公开头像') : null,
                                trailing: Wrap(
                                  alignment: WrapAlignment.end,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 6,
                                  children: [
                                    if (canGenerate)
                                      TextButton(
                                        style: roundtableTextControlStyle,
                                        onPressed: generating
                                            ? null
                                            : () async {
                                                final assigned = targetSlot;
                                                final reserved = slot == -1;
                                                if (reserved) {
                                                  _reservedSeatSlots[assigned] =
                                                      id;
                                                  _portraitJobChanges.value++;
                                                }
                                                try {
                                                  final ok =
                                                      await _generateSeatPortrait(
                                                    creator,
                                                    assigned,
                                                    onOpenModelConfig: () {
                                                      if (dialogOpen) {
                                                        Navigator.pop(
                                                            dialogContext);
                                                      }
                                                    },
                                                  );
                                                  if (ok &&
                                                      reserved &&
                                                      draft[assigned].isEmpty) {
                                                    await assignSeatAndPersist(
                                                        assigned, id);
                                                    if (dialogOpen && mounted) {
                                                      update(() {});
                                                    }
                                                  }
                                                } finally {
                                                  if (reserved &&
                                                      _reservedSeatSlots[
                                                              assigned] ==
                                                          id) {
                                                    _reservedSeatSlots
                                                        .remove(assigned);
                                                  }
                                                  if (mounted) {
                                                    _portraitJobChanges.value++;
                                                  }
                                                }
                                              },
                                        child: Text(generating
                                            ? '生成中…'
                                            : hasPortrait
                                                ? '重新生成'
                                                : '生成形象'),
                                      ),
                                    GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: canToggle
                                          ? () => toggleSeat(!isSeated)
                                          : null,
                                      child: Opacity(
                                        opacity: canToggle ? 1 : .45,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              isSeated ? '已上桌' : '未展示',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: isSeated
                                                    ? RoundtablePalette.accent
                                                    : const Color(0xFF6B7D8F),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Transform.scale(
                                              scale: 0.78,
                                              alignment: Alignment.centerRight,
                                              child: CupertinoSwitch(
                                                value: isSeated,
                                                activeTrackColor:
                                                    RoundtablePalette.accent,
                                                inactiveTrackColor:
                                                    const Color(0xFFD5E0E8),
                                                onChanged: canToggle
                                                    ? toggleSeat
                                                    : null,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
                    const Divider(height: 16),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton(
                        style: roundtablePrimaryButtonStyle(),
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('完成'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
    dialogOpen = false;
  }

  Widget _creatorRail(
    List<LocalRow> creators, {
    required LocalWorkspaceStore store,
    required String? model,
    required VoidCallback close,
    required VoidCallback onConfigure,
    required VoidCallback onAdd,
    required ValueChanged<LocalRow> onSelect,
  }) {
    final theme = Theme.of(context);
    Widget guideTarget({
      required Widget button,
      required CreatorRoundtableGuideStep step,
    }) {
      if (!_guide || _tab != 0 || creators.isNotEmpty || _guideStep != step) {
        return button;
      }
      return CreatorRoundtableGuide(
        step: step,
        onPrevious: _retreatGuide,
        onNext: () => unawaited(_advanceGuide()),
        onDismiss: () => unawaited(_skipGuide()),
        child: button,
      );
    }

    final actions = LayoutBuilder(builder: (context, constraints) {
      final narrow = constraints.maxWidth < 224;
      final channelButton = guideTarget(
        step: CreatorRoundtableGuideStep.channel,
        button: OutlinedButton.icon(
          style: roundtableSecondaryButtonStyle(
            minHeight: 34,
            padding: const EdgeInsets.symmetric(horizontal: 10),
          ),
          onPressed: onConfigure,
          icon: _creatorChannelIcon(RoundtablePalette.secondary, size: 14),
          label: const Text('配置渠道', maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      );
      final addButton = guideTarget(
        step: CreatorRoundtableGuideStep.creator,
        button: FilledButton(
          style: roundtablePrimaryButtonStyle(
            minHeight: 34,
            padding: const EdgeInsets.symmetric(horizontal: 10),
          ),
          onPressed: onAdd,
          child: const Text('+ 添加博主', maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      );
      if (narrow) {
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [channelButton, addButton],
        );
      }
      return Row(
        children: [
          Expanded(child: channelButton),
          const SizedBox(width: 8),
          Expanded(child: addButton),
        ],
      );
    });
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Row(children: [
              Flexible(
                child: Text(
                  '博主列表',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: RoundtablePalette.ink,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFFEEF4F7),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text(
                    '${creators.length} 位',
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: RoundtablePalette.secondary,
                    ),
                  ),
                ),
              ),
            ]),
          ),
          UiIconButton.custom(
            tooltip: '收起博主列表',
            showTooltip: false,
            onTap: close,
            icon: _creatorPanelIcon(RoundtablePalette.secondary),
          ),
        ]),
        const SizedBox(height: 12),
        actions,
        const SizedBox(height: 12),
        Expanded(
            child: ListView.separated(
          padding: EdgeInsets.zero,
          itemCount: creators.length,
          separatorBuilder: (_, __) => const SizedBox(height: 6),
          itemBuilder: (context, index) {
            final creator = creators[index];
            final tile = ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              horizontalTitleGap: 10,
              visualDensity: VisualDensity.standard,
              minLeadingWidth: 30,
              minTileHeight: 50,
              minVerticalPadding: 4,
              hoverColor: const Color(0xFFF2F8FA),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              leading: roundtableCreatorAvatar(creator, 30),
              title: Text('${creator['name']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                    color: RoundtablePalette.ink,
                  )),
              subtitle: Row(children: [
                Tooltip(
                  message: '抖音',
                  child: Container(
                    width: 18,
                    height: 18,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: const Color(0xFFE7EEF3)),
                    ),
                    child: Image.asset(
                      ClientAssets.path(
                          'assets/images/creator_roundtable_douyin.png'),
                      width: 12,
                      height: 12,
                      semanticLabel: '抖音',
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '${creator['work_count']} 个作品',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: RoundtablePalette.secondary,
                    ),
                  ),
                ),
              ]),
              trailing: const Icon(
                CupertinoIcons.chevron_right,
                size: 14,
                color: Color(0xFFA3B3C2),
              ),
              onTap: () => onSelect(creator),
            );
            final sourceAccountId = creator['source_account_id'];
            final progress = creator['channel'] == 'douyin'
                ? _backgroundImports[sourceAccountId]?.status
                : null;
            return _creatorRailItem(
              creator,
              tile,
              progress,
              store: store,
              model: model,
              onOpenDetail: () => _openCreatorWorks(creator, showLogs: true),
            );
          },
        )),
      ]),
    );
  }

  Widget _creatorRailItem(
    LocalRow creator,
    Widget tile,
    ValueNotifier<CreatorImportStatus>? importProgress, {
    required LocalWorkspaceStore store,
    required String? model,
    required VoidCallback onOpenDetail,
  }) {
    final id = creator['id'] as String;
    final run = _runningSyncs[id];
    final mediaRunning = _mediaJobs.containsKey(id);
    final distillRunning = _expertCancels.containsKey(id);
    final portraitRunning = _pendingSeatWrites.contains(id);
    final failure = _syncFailures[id];

    ButtonStyle compactActionStyle(_CreatorRailTone tone) {
      final colors = _creatorStatusColors(tone);
      return TextButton.styleFrom(
        minimumSize: const Size(0, 26),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        backgroundColor: Colors.white,
        foregroundColor: colors.buttonFg,
        side: BorderSide(color: colors.buttonBorder),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
      );
    }

    Widget wrapGroupedCard({
      required Widget footer,
      required _CreatorRailTone tone,
    }) {
      final colors = _creatorStatusColors(tone);
      return DecoratedBox(
        decoration: BoxDecoration(
          color: colors.bg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            tile,
            Divider(height: 1, thickness: 1, color: colors.divider),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
              child: footer,
            ),
          ],
        ),
      );
    }

    Widget buildGroupedStatus({
      required String label,
      required _CreatorRailTone tone,
      required String actionLabel,
      required VoidCallback? onAction,
    }) {
      final theme = Theme.of(context);
      final colors = _creatorStatusColors(tone);
      return wrapGroupedCard(
        tone: tone,
        footer: Row(
          children: [
            Container(
              width: 7,
              height: 7,
              margin: const EdgeInsets.only(left: 2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.dot,
                boxShadow: [
                  BoxShadow(
                    color: colors.dot.withValues(alpha: .28),
                    spreadRadius: 2.5,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: colors.text,
                ),
              ),
            ),
            const SizedBox(width: 6),
            TextButton(
              style: compactActionStyle(tone),
              onPressed: onAction,
              child: Text(actionLabel),
            ),
          ],
        ),
      );
    }

    Widget buildPersistedJobItem() {
      return FutureBuilder<_CreatorRailJobs>(
        key: ValueKey('creator-rail-job-$id'),
        future: _readCreatorRailJobs(store, id),
        builder: (context, snapshot) {
          final state = snapshot.data;
          if (state == null) return tile;
          if (state.pendingImport case final pending?) {
            final stage = _importStage(pending['stage']);
            if (_isDistillModelSetupError('${pending['error'] ?? ''}')) {
              return buildGroupedStatus(
                  label: '需配置模型',
                  tone: _CreatorRailTone.warning,
                  actionLabel: '去查看',
                  onAction: onOpenDetail);
            }
            return buildGroupedStatus(
              label: '${_importStatusLabel(pending)} · ${stage.stepLabel}',
              tone: _CreatorRailTone.warning,
              actionLabel: stage.resumeLabel,
              onAction: () => _openCreatorImport(
                  store, creator['source_account_id'] as String, model,
                  creator: creator, pending: pending),
            );
          }
          final task = state.task;
          final status = task?['status'];
          if (status == 'queued') {
            return buildGroupedStatus(
              label: '排队等待蒸馏',
              tone: _CreatorRailTone.running,
              actionLabel: '查看进度',
              onAction: onOpenDetail,
            );
          }
          final busy = _expertCancels.containsKey(id) ||
              _importingSubtitles ||
              _mediaJobs.containsKey(id) ||
              _runningSyncs.containsKey(id) ||
              _openSyncDialogs.contains(id);
          if (task != null &&
              const {'interrupted', 'paused'}.contains(status)) {
            return buildGroupedStatus(
              label: '已暂停',
              tone: _CreatorRailTone.warning,
              actionLabel: '继续蒸馏',
              onAction: busy
                  ? null
                  : () => unawaited(
                      _resumeCreatorFromList(store, creator, task, model)),
            );
          }
          if (task != null && status == 'failed') {
            final (:label, :tone, :actionLabel) =
                _failedDistillRailStatus('${task['error'] ?? ''}');
            return buildGroupedStatus(
              label: label,
              tone: tone,
              actionLabel: actionLabel,
              onAction: onOpenDetail,
            );
          }
          if (state.expert == null && state.pendingSync != null) {
            return buildGroupedStatus(
              label: '同步未完成',
              tone: _CreatorRailTone.error,
              actionLabel: '去同步',
              onAction: onOpenDetail,
            );
          }
          if (state.expert == null) {
            return buildGroupedStatus(
              label: '已暂停',
              tone: _CreatorRailTone.warning,
              actionLabel: '继续蒸馏',
              onAction: busy
                  ? null
                  : () => unawaited(
                      _resumeCreatorFromList(store, creator, null, model)),
            );
          }
          return tile;
        },
      );
    }

    Widget buildLiveItem() {
      String? label;
      var isError = false;
      if (_mediaActivity[id] case final activity?) {
        label = activity.transcription == null
            ? '归档中'
            : activity.archiveDone ? '转写中' : '归档与转写中';
      } else if (run != null) {
        final status = run.status;
        label = status.contains('转写') || status.contains('逐字稿')
            ? '转写中'
            : status.contains('归档') ||
                    status.contains('媒体') ||
                    status.contains('下载')
                ? '归档中'
                : status.contains('蒸馏') || status.contains('知识')
                    ? '蒸馏中'
                    : '同步中';
      } else if (mediaRunning) {
        final text = _mediaMessages[id] ?? _expertMessages[id] ?? '';
        label = text.contains('转写') ||
                text.contains('逐字稿') ||
                text.contains('音轨') ||
                text.contains('字幕')
            ? '转写中'
            : '归档中';
      } else if (distillRunning) {
        label = '蒸馏中';
      } else if (portraitRunning) {
        label = '生成形象中';
      } else if (failure != null) {
        isError = true;
        label = failure.requiresLogin ? '授权失效' : '同步中断';
      }
      if (label == null) return buildPersistedJobItem();
      if (portraitRunning && label != '生成形象中') {
        label = '$label · 生成形象中';
      }
      return buildGroupedStatus(
        label: label,
        tone: isError ? _CreatorRailTone.error : _CreatorRailTone.running,
        actionLabel: isError ? '查看原因' : '查看进度',
        onAction: onOpenDetail,
      );
    }

    if (importProgress != null) {
      return ValueListenableBuilder(
        valueListenable: importProgress,
        builder: (context, value, _) {
          final portraitActive =
              value.portrait?.state == CreatorTaskState.running;
          final failedStatus = value.stage == CreatorImportStage.failed
              ? (value.activeStage == CreatorImportStage.analyzing
                  ? _failedDistillRailStatus(value.message)
                  : (
                      label: '处理未完成',
                      tone: _CreatorRailTone.error,
                      actionLabel: '查看原因',
                    ))
              : null;
          final importLabel = switch (value.stage) {
            CreatorImportStage.saving => portraitActive ? '保存中 · 生成形象中' : '保存中',
            CreatorImportStage.downloading =>
              portraitActive ? '归档中 · 生成形象中' : '归档中',
            CreatorImportStage.transcribing =>
              portraitActive ? '转写中 · 生成形象中' : '转写中',
            CreatorImportStage.analyzing =>
              portraitActive ? '蒸馏中 · 生成形象中' : '蒸馏中',
            CreatorImportStage.pausing => '正在暂停…',
            CreatorImportStage.paused => '已暂停',
            CreatorImportStage.saved ||
            CreatorImportStage.published =>
              portraitActive ? '生成形象中' : null,
            CreatorImportStage.failed => failedStatus!.label,
          };
          if (value.canResume) return buildPersistedJobItem();
          if (importLabel != null) {
            return buildGroupedStatus(
              label: importLabel,
              tone: failedStatus?.tone ?? _CreatorRailTone.running,
              actionLabel: failedStatus?.actionLabel ?? '查看进度',
              onAction: onOpenDetail,
            );
          }
          if (run != null) {
            return ListenableBuilder(
                listenable: run, builder: (_, __) => buildLiveItem());
          }
          return buildLiveItem();
        },
      );
    }
    if (run != null) {
      return ListenableBuilder(
          listenable: run, builder: (_, __) => buildLiveItem());
    }
    return buildLiveItem();
  }

  void _retreatGuide() {
    final steps = CreatorRoundtableGuideStep.values;
    final prevIndex = _guideStep.index - 1;
    if (prevIndex < 0) return;
    setState(() {
      _guideStep = steps[prevIndex];
      if (_guideStep == CreatorRoundtableGuideStep.channel ||
          _guideStep == CreatorRoundtableGuideStep.creator) {
        _creatorListExpanded = true;
      }
    });
  }

  Future<void> _advanceGuide() async {
    final steps = CreatorRoundtableGuideStep.values;
    final nextIndex = _guideStep.index + 1;
    if (nextIndex >= steps.length) {
      await _skipGuide();
      return;
    }
    setState(() {
      _guideStep = steps[nextIndex];
      if (_guideStep == CreatorRoundtableGuideStep.channel ||
          _guideStep == CreatorRoundtableGuideStep.creator) {
        _creatorListExpanded = true;
      }
    });
  }

  Future<void> _skipGuide() async {
    setState(() => _guide = false);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_guidePreference, true);
  }

  Future<void> _configureChannel() async {
    await showRoundtableDialog<void>(
      context: context,
      builder: (_) => const _AddDouyinCreatorDialog(channelOnly: true),
    );
  }

  Widget _works(LocalRow? selected, List<LocalRow> creators,
      LocalWorkspaceStore store, String? model) {
    final compact = widget.compactHeader;
    final backTooltip = _creatorListExpanded ? '返回博主列表' : '返回圆桌';
    return FutureBuilder<List<LocalRow>>(
      future:
          selected == null ? null : _worksFor(store, selected['id'] as String),
      builder: (context, snapshot) {
        final works = snapshot.data;
        final header = Padding(
          padding: EdgeInsets.fromLTRB(
            0,
            Platform.isMacOS
                ? (compact ? 36 : 12)
                : (Platform.isWindows && compact ? 4 : 8),
            0,
            6,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 40,
                child: Row(
                  children: [
                    Tooltip(
                      message: backTooltip,
                      child: OutlinedButton.icon(
                        style: roundtableSecondaryButtonStyle(
                          minHeight: 34,
                          padding: const EdgeInsets.symmetric(horizontal: 11),
                        ),
                        onPressed: () => setState(() {
                          _tab = 0;
                          _creatorDetailTab = 0;
                        }),
                        icon: const Icon(CupertinoIcons.arrow_left, size: 14),
                        label: const Text('返回'),
                      ),
                    ),
                    if (selected != null) ...[
                      const SizedBox(width: 12),
                      roundtableCreatorAvatar(selected, 28),
                      const SizedBox(width: 9),
                      Flexible(
                        child: Text(
                          '${selected['name']}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: RoundtablePalette.ink,
                          ),
                        ),
                      ),
                      if (works != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEEF4F7),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${works.length} 个作品',
                            style: const TextStyle(
                              fontSize: 12,
                              color: RoundtablePalette.secondary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                height: 34,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: RoundtableCapsuleTabs(
                    selectedIndex: _creatorDetailTab,
                    onSelected: (index) =>
                        setState(() => _creatorDetailTab = index),
                    items: const [
                      RoundtableTabItem(
                        label: '博主作品',
                        icon: CupertinoIcons.play_rectangle,
                      ),
                      RoundtableTabItem(
                        label: '知识资产',
                        icon: CupertinoIcons.doc_text,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
        return Column(
          children: [
            header,
            Expanded(
              child: _creatorDetailTab == 1 && selected != null
                  ? _knowledge(
                      store,
                      [selected],
                      model,
                      scopedCreator: selected,
                    )
                  : switch ((selected, works)) {
                      (null, _) => _empty(
                          icon: CupertinoIcons.doc_text_search,
                          title: '暂无作品',
                          body: '添加博主后，真实作品会保存在本机。',
                        ),
                      _ when snapshot.hasError => const Center(
                          child: Text('作品列表读取失败'),
                        ),
                      (final LocalRow creator, final List<LocalRow> items) =>
                        _worksContent(creator, items, store, model),
                      _ => const Center(child: CupertinoActivityIndicator()),
                    },
            ),
          ],
        );
      },
    );
  }

  Widget _worksContent(
    LocalRow selected,
    List<LocalRow> works,
    LocalWorkspaceStore store,
    String? model,
  ) {
    final work = works.where((row) => row['id'] == _selectedWork).firstOrNull ??
        works.firstOrNull;
    final syncCard = _syncCard(selected, store, works, model);
    if (work == null) {
      return _StickyCreatorWorksLayout(
        key: ValueKey('works-layout-${selected['id']}'),
        syncCard: syncCard,
        listCard: null,
        detailCard: Container(
          decoration: roundtableCardDecoration(),
          padding: const EdgeInsets.all(24),
          child: const Text('暂无作品'),
        ),
      );
    }
    final listCard = Container(
      decoration: roundtableCardDecoration(),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    '作品列表',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: RoundtablePalette.ink,
                    ),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0F4F8),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    child: Text(
                      '全部渠道',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: RoundtablePalette.secondary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          for (final (index, item) in works.indexed) ...[
            if (index > 0) const SizedBox(height: 4),
            Material(
              color: item['id'] == work['id']
                  ? const Color(0xFFDEF4F8)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                selected: item['id'] == work['id'],
                selectedColor: RoundtablePalette.selectedInk,
                hoverColor: const Color(0xFFF2F8FA),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
                minTileHeight: 58,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 2,
                ),
                leading: _workThumbnail(item),
                title: Text(
                  '${item['title']}',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: item['id'] == work['id']
                        ? RoundtablePalette.selectedInk
                        : RoundtablePalette.ink,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  _workSubtitle(item),
                  style: const TextStyle(
                    fontSize: 12,
                    color: RoundtablePalette.secondary,
                  ),
                ),
                trailing: const Icon(
                  CupertinoIcons.chevron_right,
                  size: 14,
                  color: Color(0xFFA3B3C2),
                ),
                onTap: () => setState(() {
                  _selectedWork = item['id'] as String?;
                  _playingWork = null;
                }),
              ),
            ),
          ],
        ],
      ),
    );
    return _StickyCreatorWorksLayout(
      key: ValueKey('works-layout-${selected['id']}'),
      syncCard: syncCard,
      listCard: listCard,
      detailKey: ValueKey('work-detail-${work['id']}'),
      detailCard: _workDetail(work, store),
    );
  }

  Widget _syncKnowledgeActions(LocalWorkspaceStore store, LocalRow creator,
      List<LocalRow> works, String? model,
      {LocalRow? pendingImport}) {
    final id = creator['id'] as String;
    final evidence = creatorEvidence(works);
    final pendingMedia = <String>{};
    for (final work in works) {
      if (work['source_work_id'] case final String sourceId) {
        if ((work['transcript'] as String? ?? '').trim().isNotEmpty) continue;
        try {
          final rawMeta = work['metadata'];
          if (rawMeta is String && rawMeta.trim().isNotEmpty) {
            final meta = jsonDecode(rawMeta);
            if (meta is Map && creatorArchivedMediaName(meta) != null) {
              pendingMedia.add(sourceId);
            }
          }
        } catch (_) {
          // Ignore malformed metadata when scanning pending archived media.
        }
      }
    }
    final busy = _expertCancels.containsKey(id) ||
        _importingSubtitles ||
        _mediaJobs.containsKey(id) ||
        _runningSyncs.containsKey(id) ||
        _openSyncDialogs.contains(id);
    return FutureBuilder<List<LocalRow?>>(
      key: ValueKey('roundtable-expert-$id'),
      future: Future.wait([
        store.latestCreatorExpert(id),
        store.lastCreatorExpertJob(id),
      ]),
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data == null) return const SizedBox.shrink();
        final [published, task] = data;
        final activeDistill = _expertCancels.containsKey(id);
        final queued = !activeDistill && task?['status'] == 'queued';
        final running = activeDistill ||
            task?['status'] == 'running' ||
            _mediaJobs.containsKey(id) ||
            _runningSyncs.containsKey(id);
        if (running) return const SizedBox.shrink();
        final canResume =
            !activeDistill && task != null && _canResumeDistill(task);
        final sameUnfinishedEvidence = canResume &&
            !creatorEvidenceHasChanged(
                evidence, task['source_snapshot'] as String);
        final hasNewEvidence = evidence.isNotEmpty &&
            creatorEvidenceHasChanged(
                evidence, published?['evidence'] as String? ?? '[]');
        final canPrepare =
            !queued && published == null && pendingMedia.isNotEmpty;
        final canGenerate =
            hasNewEvidence && !sameUnfinishedEvidence && !queued;
        final request = canResume
            ? jsonDecode(task['request_payload'] as String) as Map
            : const {};
        final synced = request['trigger'] == 'work-sync';
        final responseDetails = task?['status'] == 'failed'
            ? (jsonDecode(task?['result_payload'] as String? ?? '{}')
                as Map)['model_response_error']
            : null;

        // Always render at most ONE clear action/status row below the sync bar,
        // matching the exact color tone of the outer creator list.
        Widget statusDot(Color color) => Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color,
                boxShadow: [
                  BoxShadow(
                    color: color.withValues(alpha: .26),
                    spreadRadius: 2.5,
                  ),
                ],
              ),
            );

        ButtonStyle tonedActionButton(_CreatorRailTone tone) {
          final colors = _creatorStatusColors(tone);
          return roundtableSecondaryButtonStyle(minHeight: 30).copyWith(
            backgroundColor: const WidgetStatePropertyAll(Colors.white),
            foregroundColor: WidgetStatePropertyAll(colors.buttonFg),
            side:
                WidgetStatePropertyAll(BorderSide(color: colors.buttonBorder)),
          );
        }

        if (queued) {
          final colors = _creatorStatusColors(_CreatorRailTone.running);
          return Container(
            decoration: BoxDecoration(
              color: colors.bg,
              border: Border(top: BorderSide(color: colors.divider)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            child: Row(
              children: [
                statusDot(colors.dot),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _expertQueuedMessage,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: colors.text,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        if (pendingImport != null && !canResume) return const SizedBox.shrink();
        if (canResume) {
          final hasCheckpoint = _hasDistillCheckpoint(task);
          final baseError = '${task['error'] ?? '可沿用已保存的蒸馏进度'}';
          final description = canPrepare && !hasCheckpoint
              ? '$baseError（另有 ${pendingMedia.length} 条作品待转写，继续时会自动补齐）'
              : baseError;
          final isFailed = task['status'] == 'failed';
          final missingMaterial =
              isFailed && _isMissingMaterialError(baseError);
          final tone = isFailed && !missingMaterial
              ? _CreatorRailTone.error
              : _CreatorRailTone.warning;
          final colors = _creatorStatusColors(tone);
          final title = missingMaterial
              ? '待补充素材'
              : synced
                  ? (isFailed ? '知识更新失败' : '知识更新未完成')
                  : (isFailed ? '蒸馏失败' : '已暂停');
          return Container(
            decoration: BoxDecoration(
              color: colors.bg,
              border: Border(top: BorderSide(color: colors.divider)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          statusDot(colors.dot),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              title,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: colors.text,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Padding(
                        padding: const EdgeInsets.only(left: 15),
                        child: Text(
                          description,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: RoundtablePalette.secondary,
                            height: 1.4,
                          ),
                        ),
                      ),
                      if (responseDetails is Map<String, dynamic>)
                        Padding(
                          padding: const EdgeInsets.only(left: 15, top: 4),
                          child: TextButton(
                            style: roundtableTextControlStyle.copyWith(
                              minimumSize:
                                  const WidgetStatePropertyAll(Size(0, 26)),
                              padding:
                                  const WidgetStatePropertyAll(EdgeInsets.zero),
                            ),
                            onPressed: () =>
                                _showCreatorModelResponse(responseDetails),
                            child: const Text('查看模型回复'),
                          ),
                        ),
                    ],
                  ),
                ),
                if (_isDistillModelSetupError(_expertMessages[id] ?? baseError))
                  TextButton(
                      onPressed: _openDistillSettings,
                      child: const Text('去配置')),
                if (pendingImport == null &&
                    (!missingMaterial || canPrepare)) ...[
                  const SizedBox(width: 12),
                  TextButton(
                    style: tonedActionButton(tone),
                    onPressed: busy
                        ? null
                        : canPrepare && model != null && !hasCheckpoint
                            ? () => _prepareAndDistillCreator(
                                store, creator, model, pendingMedia,
                                priorEvidence: sameUnfinishedEvidence
                                    ? task['source_snapshot'] as String
                                    : null,
                                retry: task)
                            : () {
                                _openCreatorWorks(creator, showLogs: true);
                                unawaited(_distillCreator(
                                  store, creator, works, model,
                                  retry: task, resumeWithDefault: true,
                                ));
                              },
                    child: Text(synced ? '重试知识更新' : '继续蒸馏'),
                  ),
                ],
              ],
            ),
          );
        }

        final subtitle = _expertMessages[id] ??
            (canPrepare
                ? '有 ${pendingMedia.length} 条作品模型无法提取视频中的声音生成逐字稿，请手动补充逐字稿并蒸馏。'
                : canGenerate
                    ? (published == null
                        ? '作品已就绪，可发送至所选文本模型生成专家。'
                        : '检测到新作品内容，可更新专家知识。')
                    : null);
        final showStatus = subtitle != null &&
            (canPrepare || canGenerate || _syncMessages.containsKey(id));
        if (!showStatus) return const SizedBox.shrink();
        final statusTone = published == null && (canPrepare || canGenerate)
            ? _CreatorRailTone.warning
            : _CreatorRailTone.running;
        final colors = _creatorStatusColors(statusTone);
        return Container(
          decoration: BoxDecoration(
            color: colors.bg,
            border: Border(top: BorderSide(color: colors.divider)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          child: Row(
            children: [
              statusDot(colors.dot),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: colors.text,
                    height: 1.4,
                  ),
                ),
              ),
              if (canPrepare || canGenerate) ...[
                const SizedBox(width: 12),
                TextButton(
                  style: tonedActionButton(statusTone),
                  onPressed: busy
                      ? null
                      : model == null
                          ? () => context
                              .go('${RoutePaths.modelService}?scope=roundtable')
                          : canPrepare
                              ? () => _prepareAndDistillCreator(
                                    store,
                                    creator,
                                    model,
                                    pendingMedia,
                                  )
                              : () =>
                                  _distillCreator(store, creator, works, model),
                  child: Text(model == null
                      ? '配置模型'
                      : canPrepare
                          ? '补齐并蒸馏'
                          : published == null
                              ? '继续生成'
                              : '更新专家'),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Future<void> _showCreatorModelResponse(Map<String, dynamic> details) {
    return showRoundtableDialog<void>(
      context: context,
      builder: (context) => UiContentDialog(
        size: UiDialogSize.wide,
        maxHeight: 560,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              UiSheetHeader(
                title: '模型回复',
                showCloseTooltip: false,
                onClose: () => Navigator.of(context).pop(),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(details['reason'] as String),
                      const SizedBox(height: 16),
                      Text(details['truncated'] == true ? '回复原文（已截断）' : '回复原文'),
                      const SizedBox(height: 6),
                      SelectableText(details['body'] as String),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _resumeCreatorFromList(
    LocalWorkspaceStore store,
    LocalRow creator,
    LocalRow? task,
    String? model,
  ) async {
    final id = creator['id'] as String;
    if (_expertCancels.containsKey(id) ||
        _mediaJobs.containsKey(id) ||
        _runningSyncs.containsKey(id) ||
        _openSyncDialogs.contains(id) ||
        _importingSubtitles) {
      return;
    }
    _openCreatorWorks(creator, showLogs: true);
    final works = await store.creatorWorks(id);
    final published = await store.latestCreatorExpert(id);
    if (!mounted) return;
    if (task == null &&
        published == null &&
        creator['channel'] == 'douyin' &&
        creator['source_account_id'] is String &&
        works.any((work) =>
            work['source_work_id'] is String &&
            (work['transcript'] as String? ?? '').trim().isEmpty &&
            !_hasImportedArticle(work))) {
      _openCreatorImport(store, creator['source_account_id'] as String, model,
          creator: creator, restoreStoredWorks: true);
      return;
    }
    final pendingMedia = <String>{};
    for (final work in works) {
      if (work['source_work_id'] case final String sourceId) {
        if ((work['transcript'] as String? ?? '').trim().isNotEmpty) continue;
        try {
          final rawMeta = work['metadata'];
          if (rawMeta is String && rawMeta.trim().isNotEmpty) {
            final meta = jsonDecode(rawMeta);
            if (meta is Map && creatorArchivedMediaName(meta) != null) {
              pendingMedia.add(sourceId);
            }
          }
        } catch (_) {
          // Ignore malformed metadata when scanning pending archived media.
        }
      }
    }
    final evidence = creatorEvidence(works);
    final sameUnfinishedEvidence = task != null &&
        !creatorEvidenceHasChanged(evidence, task['source_snapshot'] as String);
    final hasCheckpoint = task != null && _hasDistillCheckpoint(task);
    if (published == null &&
        pendingMedia.isNotEmpty &&
        model != null &&
        !hasCheckpoint) {
      await _prepareAndDistillCreator(
        store,
        creator,
        model,
        pendingMedia,
        priorEvidence:
            sameUnfinishedEvidence ? task['source_snapshot'] as String : null,
        retry: task,
      );
      return;
    }
    await _distillCreator(
      store,
      creator,
      works,
      model,
      retry: task,
      resumeWithDefault: task != null,
    );
  }

  Future<void> _prepareAndDistillCreator(
    LocalWorkspaceStore store,
    LocalRow creator,
    String model,
    Set<String> workIds, {
    String? priorEvidence,
    LocalRow? retry,
  }) async {
    final id = creator['id'] as String;
    if (_mediaJobs.containsKey(id) ||
        _runningSyncs.containsKey(id) ||
        _openSyncDialogs.contains(id) ||
        _importingSubtitles ||
        _expertCancels.containsKey(id)) {
      return;
    }
    final transcriber = CreatorMediaTranscriber();
    final cancel = CancelToken();
    final activity = _CreatorMediaActivity()..archiveDone = true;
    setState(() {
      _mediaJobs[id] = cancel;
      _mediaActivity[id] = activity;
      _mediaMessages[id] = '正在补齐作品逐字稿…';
      _expertMessages[id] = '正在补齐作品逐字稿…';
      _syncLogsOpen.remove('closed:$id');
      _appendCreatorSyncLog(id, '转写', '正在补齐作品逐字稿…');
    });
    unawaited(cancel.whenCancel.then((_) => transcriber.dispose()));
    try {
      final (:activeRoot, :fallbackRoots) = await _mediaStorageDirectories();
      final pending = await transcriber.pendingWorkIds(
          store: store, creatorId: id, workIds: workIds,
          root: activeRoot, fallbackRoots: fallbackRoots);
      if (!mounted || cancel.isCancelled) return;
      var savedCount = 0;
      void updateProgress() {
        if (!mounted || cancel.isCancelled || pending.isEmpty) return;
        setState(() {
          activity.transcription = '逐字稿提取 $savedCount / ${pending.length} 条';
          activity.transcriptionProgress = savedCount / pending.length;
        });
      }
      updateProgress();
      final report = await transcriber.transcribeArchivedWorks(
        store: store,
        creatorId: id,
        workIds: workIds,
        root: activeRoot,
        fallbackRoots: fallbackRoots,
        onWorkFinished: (_, saved) {
          if (!saved) return;
          savedCount++;
          _refreshTranscribedWorks(store, id);
          updateProgress();
        },
        progress: (message) {
          if (mounted && !cancel.isCancelled) {
            setState(() {
              _mediaMessages[id] = message;
              _expertMessages[id] = message;
            });
          }
        },
      );
      if (!mounted || cancel.isCancelled) return;
      final works = await store.creatorWorks(id);
      if (!mounted || cancel.isCancelled) return;
      setState(() {
        if (report.saved > 0) {
          final summary = '已生成 ${report.saved} 份逐字稿。'
              '${report.failed > 0 ? ' 转写失败 ${report.failed} 条。' : ''}';
          _mediaMessages[id] = summary;
          _appendCreatorSyncLog(
            id,
            '完成',
            summary,
            state: CreatorSyncLogState.done,
          );
          _revision++;
        } else {
          _mediaMessages.remove(id);
        }
      });
      final evidence = creatorEvidence(works);
      final evidenceUnchanged = priorEvidence != null &&
          !creatorEvidenceHasChanged(evidence, priorEvidence);
      if (evidence.isEmpty || (evidenceUnchanged && retry == null)) {
        setState(() {
          final summary = report.failureReason ?? '暂未取得新内容，可检查原片或补充字幕后再试。';
          _expertMessages[id] = summary;
          _appendCreatorSyncLog(
            id,
            '转写',
            summary,
            state: CreatorSyncLogState.done,
          );
        });
        return;
      }
      if (_expertCancels.containsKey(id)) {
        setState(() => _expertMessages[id] = '逐字稿已保存，当前专家任务结束后可继续生成。');
        return;
      }
      if (identical(_mediaJobs[id], cancel)) {
        setState(() {
          _mediaJobs.remove(id);
          _mediaActivity.remove(id);
        });
      }
      final resumePrevious = retry != null && evidenceUnchanged;
      await _distillCreator(
        store,
        creator,
        resumePrevious ? const [] : works,
        model,
        retry: resumePrevious ? retry : null,
        resumeWithDefault: resumePrevious,
      );
    } catch (_) {
      if (mounted && !cancel.isCancelled) {
        setState(() {
          _mediaMessages.remove(id);
          _expertMessages[id] = '补齐逐字稿未完成，可重新尝试。';
          _appendCreatorSyncLog(
            id,
            '错误',
            '补齐逐字稿未完成，可重新尝试。',
            state: CreatorSyncLogState.error,
          );
        });
      }
    } finally {
      transcriber.dispose();
      if (mounted && identical(_mediaJobs[id], cancel)) {
        setState(() {
          _mediaJobs.remove(id);
          _mediaActivity.remove(id);
        });
      }
    }
  }

  Future<RoundtableModel> _resolveRoundtableModel(
      String? selection, CancelToken cancel) async {
    if (selection == null) {
      throw const CreatorWorkflowException('请先在「配置」中启用可用模型。');
    }
    final config = ref.read(modelServiceStoreProvider);
    final configured = ref.read(modelProvidersProvider).value ?? [];
    final choice = jsonDecode(selection) as List;
    final provider = configured
        .where((entry) => entry.id == choice[0] && entry.enabled)
        .firstOrNull;
    final model = provider?.models
        .where((entry) =>
            entry.modelId == choice[1] &&
            entry.enabled &&
            classifyModelId(entry.modelId) == ModelModality.text)
        .firstOrNull;
    if (provider == null || model == null) {
      throw const CreatorWorkflowException('所选模型已停用，请切换模型后重试。');
    }
    final protocol =
        (await ref.read(modelCatalogProvider.future)).endpointTypeFor(provider);
    final key = await config.getApiKey(provider.id);
    if (key == null || key.trim().isEmpty) {
      throw const CreatorWorkflowException('请先在「配置」中填写模型 API Key。');
    }
    final client = ref.read(creatorRoundtableModelClientProvider);
    return (
      snapshot: {
        'provider_id': provider.id,
        'model_id': model.modelId,
        'model_name': model.displayName
      },
      complete: (instruction, data) async {
        try {
          return await runCreatorWithRetry(
            () => client.complete(
                provider: provider,
                protocol: protocol,
                model: model.modelId,
                apiKey: key,
                system: instruction,
                messages: [
                  {'role': 'user', 'content': jsonEncode(data)}
                ],
                cancelToken: cancel),
            maxAttempts: 3,
            isCancelled: () => cancel.isCancelled,
            shouldRetry: (error) =>
                error is LocalModelException && error.retryable,
            wait: (delay) async {
              final elapsed = Completer<void>();
              final timer = Timer(delay, () {
                if (!elapsed.isCompleted) elapsed.complete();
              });
              try {
                await Future.any<void>([
                  elapsed.future,
                  cancel.whenCancel.then<void>((_) {}, onError: (_, __) {}),
                ]);
              } finally {
                timer.cancel();
              }
            },
          );
        } on LocalModelException catch (error) {
          throw CreatorWorkflowException(error.message);
        }
      },
    );
  }

  Future<CreatorStreamCompletion?> _resolveRoundtableModelStream(
      String? selection, CancelToken cancel) async {
    if (selection == null) return null;
    final config = ref.read(modelServiceStoreProvider);
    final configured = ref.read(modelProvidersProvider).value ?? [];
    final choice = jsonDecode(selection) as List;
    final provider = configured
        .where((entry) => entry.id == choice[0] && entry.enabled)
        .firstOrNull;
    final model = provider?.models
        .where((entry) =>
            entry.modelId == choice[1] &&
            entry.enabled &&
            classifyModelId(entry.modelId) == ModelModality.text)
        .firstOrNull;
    if (provider == null || model == null) return null;
    final protocol =
        (await ref.read(modelCatalogProvider.future)).endpointTypeFor(provider);
    final key = await config.getApiKey(provider.id);
    if (key == null || key.trim().isEmpty) return null;
    final client = ref.read(creatorRoundtableModelClientProvider);
    return (instruction, data) async* {
      try {
        yield* client.completeStream(
          provider: provider,
          protocol: protocol,
          model: model.modelId,
          apiKey: key,
          system: instruction,
          messages: [
            {'role': 'user', 'content': jsonEncode(data)}
          ],
          cancelToken: cancel,
        );
      } on LocalModelException catch (error) {
        throw CreatorWorkflowException(error.message);
      }
    };
  }

  LocalRow _creatorExpertIdentity(LocalRow profile) => {
        'name': profile['name'],
        'bio': profile['bio'],
        'channel': profile['channel'],
        'source_account_id': profile['source_account_id'],
        'has_avatar': (profile['avatar_url'] as String?)?.isNotEmpty == true,
      };

  Future<T> _withTopicPublishLock<T>(Future<T> Function() action) {
    final previous = _topicPublishLock;
    final completer = Completer<void>();
    _topicPublishLock = completer.future;
    return previous.then((_) => action()).whenComplete(completer.complete);
  }

  Future<void> _drainExpertQueue(LocalWorkspaceStore store,
      {String? progressJob, ValueChanged<String>? onProgress}) async {
    if (_drainingExpertQueue) {
      _recheckExpertQueue = true;
      return;
    }
    _drainingExpertQueue = true;
    try {
      do {
        _recheckExpertQueue = false;
        while (mounted) {
          final job = await store.nextQueuedCreatorExpertJob();
          if (!mounted || job == null) break;
          final request = jsonDecode(job['request_payload'] as String) as Map;
          final id = (request['creator_ids'] as List).single as String;
          if (_expertCancels.containsKey(id)) break;
          await _distillCreator(store, {'id': id}, const [], null,
              retry: job,
              onProgress: progressJob == job['id'] ? onProgress : null);
        }
      } while (mounted && _recheckExpertQueue);
    } catch (error) {
      debugPrint(
          '[creator-roundtable] failed to process expert queue: ${error.runtimeType}');
    } finally {
      _drainingExpertQueue = false;
    }
  }

  Future<bool> _distillCreator(LocalWorkspaceStore store, LocalRow creator,
      List<LocalRow> works, String? selectedModel,
      {LocalRow? retry,
      ValueChanged<String>? onProgress,
      void Function(String summary, bool saved)? onPaused,
      CancelToken? cancellation,
      bool requireComplete = false,
      bool resumeWithDefault = false}) async {
    final id = creator['id'] as String;
    if (_expertCancels.containsKey(id)) return false;
    final cancel = cancellation ?? CancelToken();
    void reportDistill(String message, {bool log = true, double? progress}) {
      if (!mounted) return;
      setState(() {
        _expertMessages[id] = message;
        if (progress != null) _expertProgress[id] = progress;
        if (log) _appendCreatorSyncLog(id, '蒸馏', message, allowDuringSync: true);
      });
      onProgress?.call(message);
    }

    setState(() {
      _expertCancels[id] = cancel;
      _invalidateCreatorRailState(store, id);
      _syncLogsOpen.remove('closed:$id');
      _expertMessages[id] = '正在准备作品…';
      _appendCreatorSyncLog(id, '蒸馏', '正在准备作品…');
    });
    onProgress?.call('正在准备作品…');
    String? jobId;
    var resolvingModel = false;
    String? resumeCounts;
    var pauseSummary = '准备蒸馏';
    try {
      if (retry?['status'] == 'queued') {
        final queuedJob = retry!['id'] as String;
        await store.resumeCreatorExpertJob(queuedJob);
        jobId = queuedJob;
      }
      final checkpoint = retry == null
          ? <String, dynamic>{}
          : jsonDecode(retry['result_payload'] as String? ?? '{}')
              as Map<String, dynamic>;
      final evidence = retry == null
          ? creatorEvidence(works)
          : (jsonDecode(retry['source_snapshot'] as String) as List)
              .map((entry) => Map<String, Object>.from(entry as Map))
              .toList();
      if (evidence.isEmpty) {
        throw const CreatorWorkflowException('没有可引用的内容，请先添加逐字稿或识别图片文字。');
      }
      final originalModel = switch (retry?['model_snapshot']) {
        final String snapshot => jsonDecode(snapshot) as Map<String, dynamic>,
        _ => null,
      };
      final selection = resumeWithDefault
          ? _currentDistillModel(selectedModel)
          : originalModel == null
              ? selectedModel
              : jsonEncode(
                  [originalModel['provider_id'], originalModel['model_id']]);
      final offset = checkpoint['evidence_offset'] as int? ?? 0;
      final completedGroups =
          (checkpoint['completed_groups'] as List? ?? const [])
              .whereType<int>()
              .toSet();
      final progress =
          creatorDistillProgress(evidence, offset, completedGroups);
      final restored = progress.completed.length;
      pauseSummary = '蒸馏 $restored / ${progress.total} 批';
      final remaining = progress.total - restored;
      String modelName(Map model) =>
          (model['model_name'] ?? model['model_id']) as String;
      void logResume(String tag, String message,
          {CreatorSyncLogState state = CreatorSyncLogState.done}) {
        if (!mounted) return;
        setState(() => _appendCreatorSyncLog(id, tag, message,
            state: state, allowDuringSync: true));
        onProgress?.call(message);
      }

      if (retry != null && retry['status'] != 'queued') {
        resumeCounts = '$restored / ${progress.total} 批';
        logResume('恢复', '蒸馏已完成 $resumeCounts，剩余 $remaining 批。');
      }
      resolvingModel = true;
      final model = await _resolveRoundtableModel(selection, cancel);
      resolvingModel = false;
      final batchModels = <String, Map<String, Object?>>{
        for (final entry
            in (checkpoint['batch_models'] as Map? ?? const {}).entries)
          entry.key as String: Map<String, Object?>.from(entry.value as Map),
        if (originalModel != null)
          for (final group in progress.completed)
            if (!(checkpoint['batch_models'] as Map? ?? const {})
                .containsKey('$group'))
              '$group': Map<String, Object?>.from(originalModel),
      };
      if (resumeWithDefault) {
        final name = modelName(model.snapshot);
        final changed = originalModel != null &&
            (originalModel['model_id'] != model.snapshot['model_id'] ||
                originalModel['provider_id'] != model.snapshot['provider_id']);
        final message = remaining == 0
            ? '蒸馏批次已全部保存，使用 $name 完成发布。'
            : changed
                ? '默认模型已从 ${modelName(originalModel)} 改为 $name。'
                : '继续使用 $name 蒸馏。';
        logResume('模型', message);
      }
      if (cancel.isCancelled) {
        throw const CreatorWorkflowException('专家生成已中断。');
      }
      final request = retry == null
          ? const <String, dynamic>{}
          : jsonDecode(retry['request_payload'] as String)
              as Map<String, dynamic>;
      final savedIdentity =
          request['creator_identity'] as Map<String, dynamic>?;
      final LocalRow identity;
      if (savedIdentity != null) {
        identity = savedIdentity;
      } else {
        final profile = (await store.creatorProfiles())
            .where((row) => row['id'] == id)
            .firstOrNull;
        if (profile == null) throw StateError('该博主已移除。');
        identity = _creatorExpertIdentity(profile);
      }
      if (cancel.isCancelled) {
        throw const CreatorWorkflowException('专家生成已中断。');
      }
      if (retry == null) {
        jobId = await store.beginCreatorExpertJob(id, model.snapshot, evidence,
            creatorIdentity: identity);
      } else if (jobId == null) {
        final existing = retry['id'] as String;
        if (resumeWithDefault && originalModel != null) {
          await store.resumeCreatorExpertWithModel(
              existing, model.snapshot, batchModels);
        } else {
          await store.resumeCreatorExpertJob(existing);
        }
        jobId = existing;
      }
      final activeJob = jobId;
      var reported = restored;
      reportDistill('蒸馏 $reported / ${progress.total} 批',
          log: false, progress: reported / progress.total);
      final methods = await buildCreatorMethods(evidence, model.complete,
          resumeOffset: offset,
          resumeBatch: checkpoint['batch'] as int? ?? 0,
          acceptedMethods: (checkpoint['accepted_methods'] as List? ?? const [])
              .map((entry) => Map<String, Object>.from(entry as Map))
              .toList(),
          completedGroups: completedGroups,
          requireComplete: requireComplete || resumeWithDefault,
          isCancelled: () => cancel.isCancelled,
          onCheckpointProgress: (offset, batch, methods, groups) async {
            for (final group in groups) {
              batchModels.putIfAbsent('$group', () => model.snapshot);
            }
            await store.checkpointCreatorExpertJob(
                activeJob, offset, batch, methods,
                completedGroups: groups, batchModels: batchModels);
            if (batch > reported) {
              reported = batch;
              pauseSummary = '蒸馏 $batch / ${progress.total} 批';
              if (!cancel.isCancelled) {
                reportDistill(pauseSummary,
                    log: false, progress: batch / progress.total);
              }
            }
          });
      if (cancel.isCancelled) throw const CreatorWorkflowException('专家生成已中断。');
      logResume('进度', '蒸馏已完成 $reported / ${progress.total} 批。');
      final previous = await store.latestCreatorExpert(id);
      if (mounted && previous == null && reported == progress.total &&
          !cancel.isCancelled) {
        const readyMessage = '蒸馏已完成，可在会话中选择该博主提问。';
        setState(() {
          _seatExperts.remove((store, id));
          _roundtableExpertRead = null;
          final history = _runningSyncs[id]?.logs ?? _syncLogs[id];
          if (!(history?.any((entry) => entry.text == readyMessage) ?? false)) {
            _appendCreatorSyncLog(id, '问答', readyMessage,
                state: CreatorSyncLogState.done, allowDuringSync: true);
          }
        });
        _chatSession.expertsChanged.value++;
      }
      final baseVersion = previous?['version'] as int? ?? 0;
      final savedMethods = restored == progress.total &&
              checkpoint['reconciled_base_version'] == baseVersion
          ? checkpoint['reconciled_methods'] as List?
          : null;
      final List<Map<String, Object>> merged;
      if (savedMethods != null) {
        merged = savedMethods
            .map((method) => Map<String, Object>.from(method as Map))
            .toList();
      } else {
        if (mounted && previous != null) {
          reportDistill('正在核对新版和已发布的方法…');
        }
        merged = await reconcilePublishedCreatorMethods(
          current: methods,
          evidence: evidence,
          published: previous,
          complete: model.complete,
        );
        if (cancel.isCancelled) {
          throw const CreatorWorkflowException('专家生成已中断。');
        }
        if (previous != null) {
          await store.checkpointCreatorMethodReconciliation(
              activeJob, baseVersion, merged);
        }
      }
      if (cancel.isCancelled) throw const CreatorWorkflowException('专家生成已中断。');
      await _withTopicPublishLock(() async {
        void checkGraphActive() {
          if (cancel.isCancelled) {
            throw const CreatorWorkflowException('专家生成已中断。');
          }
        }

        CreatorGraphCheckpoint graphCheckpoint({required bool topics}) {
          final field = topics ? 'graph_topic_batches' : 'graph_precedence_batches';
          return CreatorGraphCheckpoint(checkpoint[field], save: (key, result) {
            checkGraphActive();
            return store.checkpointCreatorGraphBatch(activeJob,
                topics: topics, key: key, result: result);
          });
        }

        final graphProgress = <String, String>{};
        void recordGraphProgress(String label, int saved, int total) {
          graphProgress[label] = '$label $saved / $total 批';
          pauseSummary = '知识图谱 · ${graphProgress.values.join(' · ')}';
        }

        void reportGraphResume(String label, int saved, int total) {
          if (total == 0) return;
          recordGraphProgress(label, saved, total);
          final progress = '知识图谱 · $label $saved / $total 批';
          if (retry != null && retry['status'] != 'queued') {
            logResume('恢复', '$progress，剩余 ${total - saved} 批。');
          }
          reportDistill(progress, log: false, progress: saved / total);
        }

        void reportGraphProgress(String label, int done, int total) {
          recordGraphProgress(label, done, total);
          final message = '知识图谱 · $label $done / $total 批';
          reportDistill(message, log: false, progress: done / total);
          if (done == total) logResume('图谱', '$message 已完成。');
        }

        Future<String> completeGraph(String prompt, Object payload) async {
          checkGraphActive();
          final response = await model.complete(prompt, payload);
          checkGraphActive();
          return response;
        }

        checkGraphActive();
        List<Map<String, Object>> topics;
        try {
          topics = await buildCreatorGraphTopics(
            methods: merged,
            evidence: evidence,
            published: await store.publishedCreatorExperts(),
            previous: previous,
            complete: completeGraph,
            preserveReconciledTopics: true,
            checkpoint: graphCheckpoint(topics: true),
            onResume: (saved, total) {
              if (saved == 0 && total > 0 &&
                  checkpoint['graph_topic_batches'] != null) {
                logResume('图谱', '主题归类的输入已变化，重新核对本次主题归类。');
              }
              reportGraphResume('主题归类', saved, total);
            },
            onBatchSaved: (done, total) =>
                reportGraphProgress('主题归类', done, total),
          );
        } on CreatorWorkflowException catch (error) {
          if (cancel.isCancelled) rethrow;
          debugPrint(
              '[creator-roundtable] graph topics degraded to fallback: $error');
          topics = const [];
        }
        checkGraphActive();
        List<Map<String, Object>> precedence;
        try {
          precedence = await buildCreatorGraphPrecedence(
            methods: merged,
            evidence: evidence,
            previous: previous,
            complete: completeGraph,
            checkpoint: graphCheckpoint(topics: false),
            onResume: (saved, total) =>
                reportGraphResume('前置关系', saved, total),
            onBatchSaved: (done, total) =>
                reportGraphProgress('前置关系', done, total),
          );
        } on CreatorWorkflowException catch (error) {
          if (cancel.isCancelled) rethrow;
          debugPrint(
              '[creator-roundtable] graph precedence degraded to empty: $error');
          precedence = const [];
        }
        checkGraphActive();
        if (mounted) {
          reportDistill('正在发布专家版本…');
        }
        return store.publishCreatorExpert(
          creatorId: id,
          jobId: jobId!,
          methods: merged,
          evidence: evidence,
          graphTopics: topics,
          graphPrecedence: precedence,
          skillProfile: creatorExpertProfile(
            author: identity,
            methods: merged,
            evidence: evidence,
            previousVersion: previous?['version'] as int? ?? 0,
            previousMethods: previous == null
                ? const []
                : ((jsonDecode(previous['content'] as String) as Map)['methods']
                        as List)
                    .whereType<Map<String, dynamic>>()
                    .toList(),
          ),
          expectedBaseVersion: baseVersion,
        );
      });
      if (mounted) {
        final synced = request['trigger'] == 'work-sync';
        final summary = synced
            ? '知识更新完成，已提炼 ${merged.length} 条方法观点。'
            : '蒸馏完成，已提炼 ${merged.length} 条方法观点。';
        final doneMessage = '$summary 可在会话中选择该博主提问。';
        setState(() {
          _seatExperts.remove((store, id));
          _invalidateCreatorRailState(store, id);
          _roundtableExpertRead = null;
          _knowledgeExpertRead = null;
          _expertMessages[id] = doneMessage;
          _appendCreatorSyncLog(
            id,
            '完成',
            doneMessage,
            state: CreatorSyncLogState.done,
          );
        });
        _chatSession.expertsChanged.value++;
        if (!_seatIds.contains(id)) {
          final providers = ref.read(modelProvidersProvider).value ??
              const <AiProviderConfig>[];
          final catalog = ref.read(modelCatalogProvider).value;
          final hasImageModel = roundtablePortraitModelChoices(
            providers,
            catalog: catalog,
          ).isNotEmpty;
          if (!hasImageModel) {
            const noImageHint =
                '生成形象需要有生图模型，暂未检测到，已跳过（可在「配置」启用生图模型后于「展示席位」生成）。';
            setState(() {
              _appendCreatorSyncLog(
                id,
                '形象',
                noImageHint,
                state: CreatorSyncLogState.warning,
              );
            });
            _showNotice('蒸馏已完成：生成形象需要有生图模型，暂未检测到，暂未生成圆桌形象。');
          } else if (previous == null) {
            final profile = (await store.creatorProfiles())
                .where((row) => row['id'] == id)
                .firstOrNull;
            if (mounted && profile != null) {
              unawaited(_seatImportedCreator(profile));
            }
          }
        }
      }
      return true;
    } catch (error) {
      final paused = cancel.isCancelled;
      var savedPause = paused;
      var message = paused
          ? '已暂停 · $pauseSummary。'
          : switch (error) {
              CreatorWorkflowException() => error.message,
              StateError() => error.message.toString(),
              _ => '专家生成失败，请重试。',
            };
      if (retry?['status'] == 'queued' && jobId == null) rethrow;
      if (jobId != null) {
        if (paused) {
          try {
            await store.pauseCreatorExpertJob(jobId, interrupted: !mounted);
          } catch (_) {
            savedPause = false;
            message = '无法保存任务状态，请重新打开应用后继续。';
          }
        } else if (error is CreatorResponseParseException) {
          await store.failCreatorExpertResponse(jobId, message, error.details);
        } else {
          await store.failCreatorJob(jobId, message);
        }
      }
      if (paused) onPaused?.call(pauseSummary, savedPause);
      if (mounted) {
        setState(() {
          _invalidateCreatorRailState(store, id);
          _expertMessages[id] = message;
          if (paused && onPaused != null) return;
          if (savedPause && !_syncLogsOpen.contains('closed:$id')) {
            _syncLogsOpen.add(id);
          }
          _appendCreatorSyncLog(
            id,
            savedPause
                ? '暂停'
                : resolvingModel && resumeWithDefault
                    ? '模型'
                    : '失败',
            !paused && resolvingModel && resumeWithDefault
                ? '$message 已保留 $resumeCounts 的进度，配置后可继续。'
                : message,
            state: savedPause
                ? CreatorSyncLogState.warning
                : CreatorSyncLogState.error,
          );
        });
      }
      return false;
    } finally {
      if (mounted) {
        setState(() {
          _invalidateCreatorRailState(store, id);
          if (identical(_expertCancels[id], cancel)) {
            _expertCancels.remove(id);
            _expertProgress.remove(id);
          }
        });
        if (!_drainingExpertQueue) unawaited(_drainExpertQueue(store));
      }
    }
  }

  void _appendCreatorSyncLog(
    String id,
    String tag,
    String text, {
    CreatorSyncLogState state = CreatorSyncLogState.active,
    bool allowDuringSync = false,
  }) {
    final activeRun = _runningSyncs[id];
    if (activeRun != null) {
      if (!allowDuringSync) return;
      activeRun.recordExternalLog(tag, text, state);
      return;
    }
    final logs = _syncLogs.putIfAbsent(id, () => <CreatorSyncLogEntry>[]);
    appendCreatorSyncLogEntry(
      logs,
      time: _clockNow(),
      tag: tag,
      text: text,
      state: state,
      maxEntries: _CreatorSyncRun._maxLogEntries,
    );
    _schedulePersistCreatorLogs(
      id,
      logs,
      immediate: state != CreatorSyncLogState.active,
    );
  }

  void _attachCreatorSyncRunLogs(String creatorId, _CreatorSyncRun run) {
    final existingLogs = _syncLogs[creatorId];
    if (existingLogs != null &&
        existingLogs.isNotEmpty &&
        !identical(existingLogs, run.logs)) {
      run.logs.insertAll(0, existingLogs);
      if (run.logs.length > _CreatorSyncRun._maxLogEntries) {
        run.logs.removeRange(
          0,
          run.logs.length - _CreatorSyncRun._maxLogEntries,
        );
      }
    }
    run.addListener(() {
      _schedulePersistCreatorLogs(
        creatorId,
        run.logs,
        immediate: run.finished || run.cancelled,
      );
    });
    _schedulePersistCreatorLogs(creatorId, run.logs);
  }

  Future<void> _hydrateSyncLogs(LocalWorkspaceStore store) async {
    try {
      final stored = await store.loadAllCreatorActivityLogs();
      if (!mounted || stored.isEmpty) return;
      var changed = false;
      for (final entry in stored.entries) {
        final restored = <CreatorSyncLogEntry>[
          for (final item in entry.value)
            if (CreatorSyncLogEntry.fromJson(item, settleActive: true)
                case final parsed?)
              parsed,
        ];
        if (restored.isEmpty) continue;
        final current = _syncLogs[entry.key];
        if (current == null || current.isEmpty) {
          _syncLogs[entry.key] = restored;
          changed = true;
        }
      }
      if (changed && mounted) setState(() {});
    } catch (_) {
      // Persisted activity logs are best-effort UI history.
    }
  }

  void _schedulePersistCreatorLogs(
    String creatorId,
    List<CreatorSyncLogEntry> logs, {
    bool immediate = false,
  }) {
    final store =
        ref.read(localWorkspaceProvider).value?.store ?? _loadedSyncLogsStore;
    if (store == null || creatorId.isEmpty) return;
    _syncLogSaveTimers.remove(creatorId)?.cancel();
    if (immediate) {
      unawaited(_persistCreatorLogsNow(store, creatorId, logs));
      return;
    }
    _syncLogSaveTimers[creatorId] = Timer(const Duration(milliseconds: 250), () {
      _syncLogSaveTimers.remove(creatorId);
      final latest = _syncLogs[creatorId] ?? logs;
      unawaited(_persistCreatorLogsNow(store, creatorId, latest));
    });
  }

  Future<void> _persistCreatorLogsNow(
    LocalWorkspaceStore store,
    String creatorId,
    List<CreatorSyncLogEntry> logs,
  ) async {
    try {
      final snapshot = [for (final entry in logs) entry.toJson()];
      await store.saveCreatorActivityLogs(
        creatorId,
        snapshot,
        maxEntries: _CreatorSyncRun._maxLogEntries,
      );
    } catch (_) {
      // Activity log persistence is best-effort and must never fail sync/distill.
    }
  }

  String _syncLabel(LocalRow creator) =>
      creator['last_synced'] == null ? '立即同步' : '继续同步';

  Widget _syncCard(LocalRow creator, LocalWorkspaceStore store,
      List<LocalRow> works, String? model) {
    final id = creator['id'] as String;
    final open = _openSyncDialogs.contains(id);
    final failure = _syncFailures[id];
    final synced = creator['last_synced'] as int?;
    final date =
        synced == null ? null : DateTime.fromMillisecondsSinceEpoch(synced);
    final time =
        date == null ? null : TimeOfDay.fromDateTime(date).format(context);
    final run = _runningSyncs[id];
    final mediaRunning = _mediaJobs.containsKey(id);
    final distillCancel = _expertCancels[id];
    final distillRunning = distillCancel != null;
    final backgroundImport = creator['channel'] == 'douyin'
        ? _backgroundImports[creator['source_account_id']]?.status
        : null;

    Widget buildBar(_CreatorRailJobs? jobs) {
      final pendingImport = jobs?.pendingImport;
      final pausedExpert = jobs?.task?['status'] == 'paused';
      final liveImport = backgroundImport?.value;
      final importPaused = liveImport?.stage == CreatorImportStage.paused;
      final activity = _mediaActivity[id];
      final importRunning = liveImport?.stage.inProgress ?? false;
      final pendingStage =
          pendingImport == null ? null : _importStage(pendingImport['stage']);
      final importRun = _backgroundImports[creator['source_account_id']];
      final importFailed =
          backgroundImport?.value.stage == CreatorImportStage.failed;
      final importMissingMaterial = importFailed &&
          backgroundImport?.value.activeStage == CreatorImportStage.analyzing &&
          _isMissingMaterialError(backgroundImport?.value.message ?? '');
      final syncCardImportFailed = importFailed && !importMissingMaterial;
      final portraitRunning = _pendingSeatWrites.contains(id) ||
          (backgroundImport?.value.portrait?.state == CreatorTaskState.running);
      final isProcessing = (run != null && !run.finished) ||
          mediaRunning ||
          distillRunning ||
          importRunning ||
          (pendingImport == null && portraitRunning && !importPaused);
      final pendingError = pendingImport?['error'] as String?;
      final pausing = liveImport?.stage == CreatorImportStage.pausing ||
          distillCancel?.isCancelled == true;
      final message = (pausing ? '正在暂停…' : null) ??
          (activity?.archiveDone == true ? activity?.transcription : null) ??
          activity?.archive ?? activity?.transcription ??
          (importRunning ? liveImport?.message : null) ??
          (pendingStage == null
              ? null
              : '${_importStatusLabel(pendingImport!)} · ${pendingStage.stepLabel}'
                  '${pendingError == null || pendingError.isEmpty ? '' : ' · $pendingError'}') ??
          (distillRunning ? _expertMessages[id] : null) ??
          run?.status ??
          (mediaRunning ? (_mediaMessages[id] ?? _expertMessages[id]) : null) ??
          (importRunning ? backgroundImport?.value.message : null) ??
          (importPaused ? '已暂停 · ${liveImport!.activeStage.stepLabel}' : null) ??
          (portraitRunning
              ? (backgroundImport?.value.portrait?.message ?? '正在后台生成圆桌形象…')
              : null) ??
          failure?.message ??
          (syncCardImportFailed ? backgroundImport?.value.message : null) ??
          (pausedExpert ? '已暂停 · 蒸馏专家' : null) ??
          _syncMessages[id] ??
          (date == null ? '尚未同步' : '已同步作品');
      final action = failure == null
          ? _syncLabel(creator)
          : failure.requiresLogin
              ? '重新授权'
              : '重试';
      final visualStatus = switch ((isProcessing, pendingImport?['status'])) {
        (true, _) => CreatorSyncVisualStatus.running,
        (false, _) when importPaused => CreatorSyncVisualStatus.paused,
        (false, 'paused' || 'interrupted') => CreatorSyncVisualStatus.paused,
        (false, null) when pausedExpert => CreatorSyncVisualStatus.paused,
        _ when pendingImport != null || failure != null || syncCardImportFailed =>
          CreatorSyncVisualStatus.failed,
        _ when date != null => CreatorSyncVisualStatus.success,
        _ => CreatorSyncVisualStatus.idle,
      };
      final subtitleParts = <String>[
        if (activity == null) ...[
          if (run?.savedSummary case final summary?) summary,
          if (date != null) '最近完成 ${date.month} 月 ${date.day} 日 $time',
          if (_visibleMediaSummary(_mediaMessages[id]) case final media?
              when media != message) media,
        ] else ...[
          if (activity.transcription case final transcription?
              when transcription != message) transcription,
        ],
      ];
      final subtitle = activity != null || subtitleParts.isNotEmpty
          ? subtitleParts.join(' · ')
          : isProcessing
              ? '实时拉取并转写作品逐字稿'
              : '增量同步博主新发布作品，并自动整理逐字稿与知识图谱';
      final history = run != null
          ? run.logs
          : (_syncLogs[id] ??
              (failure != null
                  ? [
                      CreatorSyncLogEntry(
                        time: _clockNow(),
                        tag: '错误',
                        text: failure.message,
                        state: CreatorSyncLogState.error,
                      ),
                    ]
                  : const <CreatorSyncLogEntry>[]));
      final logs = history.where((entry) {
        if (entry.state == CreatorSyncLogState.active) return false;
        if (entry.tag == '归档') {
          return !entry.text.startsWith('本轮新增归档 ');
        }
        if (entry.tag == '转写') return !entry.text.startsWith('本轮新增 ');
        if (entry.tag == '进度' && entry.text.startsWith('本次已完成 ')) {
          return false;
        }
        return true;
      }).toList();
      if (isProcessing) {
        final parallelTranscription = activity != null &&
                !activity.archiveDone && activity.archive == message
            ? activity.transcription
            : null;
        final current = history.lastOrNull;
        final tag = switch (liveImport?.activeStage) {
          _ when pausing => '暂停',
          _ when parallelTranscription != null => '进度',
          _ when activity?.archive == message => '归档',
          _ when activity?.transcription == message => '提取',
          _ when message.startsWith('知识图谱') => '图谱',
          _ when message == '正在发布专家版本…' => '发布',
          _ when distillRunning => '蒸馏',
          CreatorImportStage.downloading when importRunning => '归档',
          CreatorImportStage.transcribing when importRunning => '提取',
          CreatorImportStage.analyzing when importRunning => '蒸馏',
          _ when mediaRunning => '提取',
          _ when portraitRunning && !importRunning && run == null => '形象',
          _ => '同步',
        };
        logs.add(CreatorSyncLogEntry(
          time: current?.state == CreatorSyncLogState.active &&
                  current?.text == message
              ? current!.time
              : _clockNow(),
          tag: tag,
          text: pausing
              ? '正在保存断点…'
              : parallelTranscription == null
                  ? message
                  : '$message · $parallelTranscription',
          state: CreatorSyncLogState.active,
        ));
      }
      final logsOpen = isProcessing
          ? !_syncLogsOpen.contains('closed:$id')
          : _syncLogsOpen.contains(id);
      double? processingProgress() {
        if (activity != null) return activity.progress;
        if (distillRunning) return _expertProgress[id] ?? 0.0;
        if (run != null) {
          return run.saving
              ? 0.88
              : (0.18 + run.pages * 0.14).clamp(0.18, 0.82);
        }
        if (mediaRunning) return 0.65;
        if (importRunning) return 0.35;
        if (portraitRunning) return 0.45;
        return null;
      }

      final canStopSync = run != null &&
          !run.finished &&
          !run.saving &&
          !run.cancelled &&
          run.savedSummary == null;
      final stoppingSync = run != null && run.cancelled && !run.finished;

      return CreatorSyncStatusBar(
        status: visualStatus,
        statusLabel: message,
        subtitle: subtitle,
        actionKey: const ValueKey('roundtable-sync-action'),
        actionLabel: importRunning || distillRunning
            ? (pausing ? '正在暂停…' : '暂停')
            : pendingStage?.resumeLabel ??
                (run == null ? action : (stoppingSync ? '正在停止…' : '停止同步')),
        progress: processingProgress(),
        logs: logs,
        logsOpen: logsOpen,
        onToggleLogs: logs.isEmpty
            ? null
            : () => setState(() {
                  if (isProcessing) {
                    final closedKey = 'closed:$id';
                    if (!_syncLogsOpen.remove(closedKey)) {
                      _syncLogsOpen.add(closedKey);
                    }
                  } else if (!_syncLogsOpen.remove(id)) {
                    _syncLogsOpen.add(id);
                  }
                }),
        onAction: importRunning || distillRunning
            ? (pausing ? null : () {
                if (importRunning) {
                  importRun?.pause();
                } else if (distillCancel != null) {
                  setState(() => distillCancel.cancel());
                }
              })
            : pendingImport != null
                ? () => _openCreatorImport(
                    store, creator['source_account_id'] as String, model,
                    creator: creator, pending: pendingImport)
                : run != null
                    ? (canStopSync ? () => run.cancel() : null)
                    : (open ||
                            _mediaJobs.containsKey(id) ||
                            creator['channel'] != 'douyin'
                        ? null
                        : () => _syncCreator(creator, store, model)),
        footer: liveImport?.needsModel == true ||
                (pendingImport != null &&
                    _isDistillModelSetupError(
                        '${pendingImport['error'] ?? ''}'))
            ? Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                    onPressed: _openDistillSettings, child: const Text('去配置')))
            : creator['channel'] == 'douyin' &&
                    !importRunning &&
                    (pendingImport == null ||
                        pendingImport['stage'] == 'analyzing')
                ? _syncKnowledgeActions(store, creator, works, model,
                    pendingImport: pendingImport)
                : null,
      );
    }

    final listenables = <Listenable>[
      if (run != null) run,
      if (backgroundImport != null) backgroundImport,
    ];
    return FutureBuilder<_CreatorRailJobs>(
      future: _readCreatorRailJobs(store, id),
      builder: (context, snapshot) {
        if (listenables.isEmpty) return buildBar(snapshot.data);
        return ListenableBuilder(
          listenable: Listenable.merge(listenables),
          builder: (_, __) => buildBar(snapshot.data),
        );
      },
    );
  }

  Future<void> _syncCreator(
      LocalRow creator, LocalWorkspaceStore store, String? model) async {
    final id = creator['id'] as String;
    if (_openSyncDialogs.contains(id) ||
        (_runningSyncs[id] == null && _mediaJobs.containsKey(id))) {
      return;
    }
    setState(() => _openSyncDialogs.add(id));
    try {
      final current = _runningSyncs[id];
      final pending =
          current == null ? await store.lastResumableCreatorSyncJob(id) : null;
      if (!mounted) return;
      await showRoundtableDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _SyncCreatorDialog(
          title: _syncLabel(creator),
          pending: pending,
          initialRun: current,
          initialFailure: _syncFailures[id],
          onFailure: (failure) {
            if (mounted) setState(() => _syncFailures[id] = failure);
          },
          onStart: (request) {
            final run = _CreatorSyncRun(
              ref.read(creatorDouyinAdapterProvider)(),
              latest: request.latest,
            );
            _attachCreatorSyncRunLogs(id, run);
            setState(() {
              _runningSyncs[id] = run;
              _syncFailures.remove(id);
              _syncLogs[id] = run.logs;
              _syncLogsOpen.remove('closed:$id');
            });
            unawaited(
                _runCreatorSync(creator, store, model, pending, request, run));
            return run;
          },
          onCancel: (run) => setState(run.cancel),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法读取已保存的同步进度。')));
      }
    } finally {
      if (mounted) setState(() => _openSyncDialogs.remove(id));
    }
  }

  Future<void> _runCreatorSync(
    LocalRow creator,
    LocalWorkspaceStore store,
    String? selectedModel,
    LocalRow? pending,
    _CreatorSyncRequest request,
    _CreatorSyncRun run,
  ) async {
    final id = creator['id'] as String;
    final authorId = creator['source_account_id'] as String?;
    void progress(String status) {
      if (mounted && !run.cancelled) setState(() => run.update(status));
    }

    String? jobId;
    try {
      if (authorId == null || authorId.isEmpty) {
        throw const DouyinCreatorException('缺少抖音博主标识，请重新导入该博主。');
      }
      final resume = pending != null && _syncLatest(pending) == request.latest;
      final checkpoint = resume ? _syncCheckpoint(pending) : null;
      final model = resume
          ? (jsonDecode(pending['model_snapshot'] as String)
              as Map)['selection'] as String?
          : selectedModel;
      final activeJob = await store.beginCreatorSyncJob(
        id,
        latest: request.latest,
        model: model,
        resumeId: resume ? pending['id'] as String : null,
      );
      jobId = activeJob;
      run.recordCheckpoint(checkpoint);
      var pages = run.pages;
      var restored = 0;
      var totalAdded = 0;
      final persistedIds = <String>{};
      final syncedWorks = <String, Map<String, dynamic>>{};
      final pageDelay = ref.read(creatorDouyinPagePauseProvider);
      final missingMediaSourceIds = <String>{};
      if (checkpoint?['persisted'] == true) {
        for (final existing in await store.creatorWorks(id)) {
          final sourceId = existing['source_work_id'];
          if (sourceId is! String || sourceId.isEmpty) continue;
          final transcript = (existing['transcript'] as String? ?? '').trim();
          if (transcript.isNotEmpty) continue;
          Map meta = const {};
          try {
            final rawMeta = existing['metadata'];
            if (rawMeta is String && rawMeta.trim().isNotEmpty) {
              final decoded = jsonDecode(rawMeta);
              if (decoded is Map) meta = decoded;
            }
          } catch (_) {
            // Treat unreadable metadata as missing media so resume can re-fetch.
          }
          final hasLocalMedia = creatorArchivedMediaName(meta) != null;
          final hasImages = (meta['images'] as List?)?.isNotEmpty == true;
          final hasArticle =
              (meta['article_body'] as String? ?? '').trim().isNotEmpty;
          if (!hasLocalMedia && !hasImages && !hasArticle) {
            missingMediaSourceIds.add(sourceId);
          }
        }
      }

      final result = await collectDouyinWorks(
        authorId: authorId,
        latest: request.latest,
        checkpoint: checkpoint,
        archivedAuthor: {
          'id': authorId,
          'name': creator['name'],
          'bio': creator['bio'],
          'avatar': creator['avatar_url'],
          'followers': creator['followers'],
          'works': creator['work_count'],
        },
        fetch: (cursor, count) async {
          run.checkActive();
          pages++;
          progress('第 $pages 页 · 正在读取公开作品…');
          return run.adapter.readAuthorPage(
            cookie: request.cookie,
            authorId: authorId,
            cursor: cursor,
            count: count,
            onStatus: (status) => progress('第 $pages 页 · $status'),
          );
        },
        onPageWorks: request.latest != null
            ? null
            : (pageAuthor, pageWorks) async {
                run.checkActive();
                final pageSaved = await store.importCreatorWorks(
                  pageAuthor,
                  pageWorks,
                );
                totalAdded += pageSaved.added;
                for (final work in pageWorks) {
                  if (work['id'] case final String workId) {
                    persistedIds.add(workId);
                    syncedWorks[workId] = work;
                  }
                }
                if (mounted) setState(() => _revision++);
              },
        onPage: (checkpoint) async {
          run.checkActive();
          await store.checkpointCreatorSyncJob(activeJob, checkpoint);
          run.recordCheckpoint(checkpoint);
        },
        pageDelay: pageDelay,
        onPause: (delay, completedPages) async {
          run.checkActive();
          final seconds = (delay.inMilliseconds / 1000).ceil();
          final batchCooldown = completedPages > 0 && completedPages % 5 == 0;
          progress(batchCooldown
              ? '已读取第 $completedPages 页，防风控冷却休眠 $seconds 秒…'
              : '已读取第 $completedPages 页，防风控随机休眠 $seconds 秒…');
          await waitDouyinPause(delay, run.cancelledFuture);
          run.checkActive();
        },
        shouldRestorePersistedWork: missingMediaSourceIds.isEmpty
            ? null
            : missingMediaSourceIds.contains,
        restoreWork: (workId) async {
          run.checkActive();
          restored++;
          progress('正在补取已读取页的第 $restored 条作品详情…');
          return run.adapter.readSyncedWork(
            cookie: request.cookie,
            authorId: authorId,
            workId: workId,
            onStatus: (_) {},
          );
        },
      );
      run.checkActive();
      run.saving = true;
      final remainingWorks = [
        for (final work in result.works)
          if (!persistedIds.contains(work['id'])) work,
      ];
      for (final work in remainingWorks) {
        if (work['id'] case final String workId) syncedWorks[workId] = work;
      }
      progress('正在完成 ${syncedWorks.length} 条作品入库…');
      final saved = await store.importCreatorWorks(
        result.author,
        remainingWorks,
        syncJobId: activeJob,
      );
      totalAdded += saved.added;
      if (!mounted) return;
      final message =
          totalAdded == 0 ? '暂无新作品，已核对所选范围。' : '已同步 $totalAdded 条新作品。';
      setState(() {
        _syncMessages[id] = message;
        _revision++;
      });
      run.savedSummary = message;
      await _updateSyncedKnowledge(
          creator, store, model, syncedWorks.values.toList(), run,
          resuming: resume);
      if (mounted) run.finish(_expertMessages[id] ?? '同步处理完成。');
    } catch (error) {
      var message = run.cancelled
          ? _CreatorSyncRun.cancelledMessage
          : switch (error) {
              DouyinCreatorException(:final message) => message,
              StateError(:final message) => message.toString(),
              _ => '作品同步失败，请确认抖音登录状态和网络后重试。',
            };
      if (jobId != null) {
        try {
          await store.failCreatorJob(jobId, message);
        } catch (_) {
          message = '无法保存同步状态，请重开应用后检查进度。';
        }
      }
      if (mounted) {
        run.finish(message, failed: true);
        setState(() => _syncFailures[id] = (
              message: message,
              requiresLogin: !run.cancelled &&
                  error is DouyinCreatorException &&
                  error.requiresLogin,
              latest: request.latest,
            ));
      }
    } finally {
      run.adapter.close();
      if (mounted) {
        setState(() {
          _runningSyncs.remove(id);
          _invalidateCreatorRailState(store, id);
        });
      }
    }
  }

  Future<void> _updateSyncedKnowledge(
      LocalRow creator,
      LocalWorkspaceStore store,
      String? model,
      List<Map<String, dynamic>> synced,
      _CreatorSyncRun run, {required bool resuming}) async {
    final id = creator['id'] as String;
    final request = _syncKnowledgeRequests[id] = Object();
    bool active() => mounted && identical(_syncKnowledgeRequests[id], request);
    const checking = '正在检查可更新的作品…';
    try {
      if (!_expertCancels.containsKey(id)) {
        setState(() => _expertMessages[id] = checking);
      }
      run.mediaSummary = await _archiveRemoteMedia(store, id, synced,
          transcribeAllArchived: true, resuming: resuming);
      if (!active()) return;
      run.update(checking);
      final works = await store.creatorWorks(id);
      final evidence = creatorEvidence(works);
      final published = await store.latestCreatorExpert(id);
      if (!active()) return;
      if (evidence.isEmpty) {
        setState(() => _expertMessages[id] = '暂无可更新的作品，可补充逐字稿或图片文字。');
        return;
      }
      if (!creatorEvidenceHasChanged(
          evidence, published?['evidence'] as String? ?? '[]')) {
        setState(() => _expertMessages[id] = '知识已是当前版本。');
        return;
      }
      final pending = await store.lastCreatorExpertJob(id);
      if (!active()) return;
      if (pending != null &&
          !creatorEvidenceHasChanged(
              evidence, pending['source_snapshot'] as String)) {
        final status = pending['status'];
        if (status == 'queued' || status == 'running') {
          setState(() => _expertMessages[id] = switch (status) {
                'queued' => _expertQueuedMessage,
                _ => '正在更新知识…',
              });
          return;
        }
        if (_canResumeDistill(pending)) {
          if (!_expertCancels.containsKey(id)) {
            run.update('检测到上次蒸馏断点，正在继续蒸馏…');
            await _distillCreator(store, creator, const [], model,
                retry: pending,
                onProgress: run.update,
                resumeWithDefault: true);
            return;
          }
          setState(() => _expertMessages[id] = '已有未完成的知识任务，可直接重试。');
          return;
        }
      }
      if (model == null) {
        setState(() => _expertMessages[id] = '有新作品内容，选择可用模型后可更新知识。');
        return;
      }
      final choice = jsonDecode(model) as List;
      final jobId = await store.beginCreatorExpertJob(
          id,
          {'provider_id': choice[0] as String, 'model_id': choice[1] as String},
          evidence,
          creatorIdentity: _creatorExpertIdentity(creator),
          fromSync: true,
          queued: true);
      if (!active()) return;
      setState(() {
        _invalidateCreatorRailState(store, id);
        _expertMessages[id] = _expertQueuedMessage;
      });
      run.update(_expertQueuedMessage);
      await _drainExpertQueue(store,
          progressJob: jobId, onProgress: run.update);
    } catch (_) {
      if (active()) {
        setState(() => _expertMessages[id] = '已保存作品，知识暂未更新，可手动重试。');
      }
    } finally {
      if (active() && _expertMessages[id] == checking) {
        setState(() => _expertMessages[id] = '作品已同步，可在专家任务结束后更新知识。');
      }
      if (identical(_syncKnowledgeRequests[id], request)) {
        _syncKnowledgeRequests.remove(id);
      }
    }
  }

  Future<String?> _archiveRemoteMedia(
      LocalWorkspaceStore store, String id, List<Map<String, dynamic>> works,
      {bool transcribeAllArchived = false,
      Set<String>? workIds,
      CancelToken? cancellation,
      Future<void> Function()? onDownloadsComplete,
      bool requireMedia = false,
      bool resuming = false,
      int archivedWorks = 0,
      ValueChanged<String?>? onPaused,
      Future<Map<String, dynamic>> Function(String workId, ValueChanged<String> onStatus)? resolveWork,
      ValueChanged<String>? onTranscribing,
      ValueChanged<String>? onProgress}) async {
    final hasRemoteMedia = works.any((work) =>
        work.containsKey('media_url') ||
        work['restore_media'] == true ||
        work.containsKey('subtitle_url') ||
        (work['images'] as List?)?.isNotEmpty == true);
    if (!hasRemoteMedia && !transcribeAllArchived) {
      await onDownloadsComplete?.call();
      return null;
    }
    _mediaJobs[id]?.cancel();
    final cancel = _mediaJobs[id] = cancellation ?? CancelToken();
    _syncLogsOpen.remove('closed:$id');
    final sync = _runningSyncs[id];
    final activity = _mediaActivity[id] = _CreatorMediaActivity(
      archive: hasRemoteMedia ? '正在下载作品媒体…' : null,
    )
      ..archiveTotal = hasRemoteMedia ? 0 : archivedWorks
      ..archiveProcessed = archivedWorks;
    void publishProgress(String tag, String message,
        {CreatorSyncLogState state = CreatorSyncLogState.active}) {
      if (!mounted || cancel.isCancelled) return;
      setState(() => _appendCreatorSyncLog(id, tag, message,
          state: state, allowDuringSync: true));
    }

    void reportArchive(String message) {
      if (!mounted || cancel.isCancelled) return;
      setState(() => activity.archive = message);
      sync?.refreshMediaProgress();
      onProgress?.call(message);
    }
    if (sync != null) sync.mediaActivity = activity;
    final archiver = ref.read(creatorRemoteMediaProvider)();
    final transcriber = CreatorMediaTranscriber();
    unawaited(cancel.whenCancel.then((_) => transcriber.dispose()));
    var transcribeChain = Future<void>.value();
    try {
      final (:activeRoot, :fallbackRoots) = await _mediaStorageDirectories();
      String? downloadFailure;
      final transcription = CreatorTranscriptionProgress();
      String? transcribeFailureReason;
      final scopedIds = workIds ??
          (transcribeAllArchived ? null : works.map((work) => work['id']).toSet());
      final videos = (await store.creatorWorks(id)).where((work) {
        if (scopedIds != null && !scopedIds.contains(work['source_work_id'])) {
          return false;
        }
        final metadata = _creatorWorkMetadata(work);
        return (metadata['images'] as List? ?? const []).isEmpty &&
            (metadata['article_body'] as String? ?? '').trim().isEmpty;
      }).toList();
      var savedTranscripts = videos.where((work) =>
          (work['transcript'] as String? ?? '').trim().isNotEmpty).length;
      final queuedTranscribeIds = <String>{};
      if (resuming) {
        if (videos.isNotEmpty) {
          final message = '逐字稿提取 $savedTranscripts / ${videos.length} 条，剩余 ${videos.length - savedTranscripts} 条。';
          activity.restored = message;
          publishProgress('恢复', message, state: CreatorSyncLogState.done);
        }
        if (!hasRemoteMedia) {
          publishProgress('恢复', '下载归档 $archivedWorks / $archivedWorks 条，剩余 0 条。',
              state: CreatorSyncLogState.done);
        }
      }

      if (activity.archive case final message?) reportArchive(message);

      void reportTranscription(String message) {
        if (message == activity.transcription || !mounted || cancel.isCancelled) {
          return;
        }
        setState(() => activity.transcription = message);
        sync?.refreshMediaProgress();
        onTranscribing?.call(message);
      }

      void reportTranscriptionCount() {
        if (videos.isEmpty) return;
        activity.transcriptionCount = '逐字稿提取 $savedTranscripts / ${videos.length} 条';
        activity.transcriptionProgress = savedTranscripts / videos.length;
        final failed = transcription.failed;
        final warning = failed == 0 ? '' : '，$failed 条失败';
        reportTranscription('${activity.transcriptionCount}$warning');
      }
      reportTranscriptionCount();

      void onTranscriptionStarted(String sourceId) {
        transcription.start(sourceId);
        reportTranscriptionCount();
      }

      void onTranscriptionFinished(String sourceId, bool saved) {
        final previous = transcription.saved;
        transcription.finish(sourceId, saved);
        savedTranscripts += transcription.saved - previous;
        if (saved) _refreshTranscribedWorks(store, id);
        reportTranscriptionCount();
      }

      void reportRuntimeProgress(String message) {
        if (!message.startsWith('正在转写第 ') && videos.isNotEmpty) {
          reportTranscription('逐字稿提取 $savedTranscripts / ${videos.length} 条 · $message');
        }
      }

      void enqueueTranscribe(String sourceWorkId) {
        if (cancel.isCancelled || !queuedTranscribeIds.add(sourceWorkId)) {
          return;
        }
        transcribeChain = transcribeChain.catchError((_) {}).then((_) async {
          if (!mounted || cancel.isCancelled) return;
          final part = await transcriber.transcribeArchivedWorks(
            store: store,
            creatorId: id,
            workIds: {sourceWorkId},
            root: activeRoot,
            fallbackRoots: fallbackRoots,
            progress: reportRuntimeProgress,
            onWorkStarted: onTranscriptionStarted,
            onWorkFinished: onTranscriptionFinished,
          );
          transcribeFailureReason ??= part.failureReason;
        });
      }

      final report = hasRemoteMedia
          ? await archiver.archive(
              store: store,
              creatorId: id,
              works: works,
              root: activeRoot,
              fallbackRoots: fallbackRoots,
              onVideoFailure: (reason) => downloadFailure ??= reason,
              onWork: (current, total) {
                if (resuming && current == 1) {
                  publishProgress(
                    '恢复',
                    '下载归档 $archivedWorks / ${archivedWorks + total} 条，剩余 $total 条。',
                    state: CreatorSyncLogState.done,
                  );
                }
                activity.archiveTotal = archivedWorks + total;
                reportArchive(activity.archiveCount);
              },
              onWorkProcessed: (processed) {
                activity.archiveProcessed = archivedWorks + processed;
                reportArchive(activity.archiveCount);
              },
              resolveWork: resolveWork == null ? null : (workId) async {
                final label = activity.archive!;
                void reportRead(String message) {
                  final text = '$label · $message';
                  if (activity.archive != text) reportArchive(text);
                }
                final result = await resolveWork(workId, reportRead);
                reportArchive(label);
                return result;
              },
              onVideoReady: enqueueTranscribe,
              onTranscriptSaved: () {
                savedTranscripts++;
                _refreshTranscribedWorks(store, id);
                reportTranscriptionCount();
              },
              interWorkDelay: ref.read(creatorDouyinMediaPauseProvider),
              cancel: cancel,
            )
          : (
              archived: 0,
              failed: 0,
              transcripts: 0,
              failedSubtitles: 0,
              images: 0,
              failedImages: 0,
            );
      if (mounted && !cancel.isCancelled) {
        setState(activity.finishArchiving);
        sync?.refreshMediaProgress();
      }
      try {
        if (mounted && !cancel.isCancelled) {
          if (report.failed == 0 && report.failedImages == 0) {
            await onDownloadsComplete?.call();
          }
          reportTranscriptionCount();
        }
      } finally {
        await transcribeChain;
      }
      if (!mounted || cancel.isCancelled) return null;
      if (requireMedia && (report.failed > 0 || report.failedImages > 0)) {
        throw CreatorWorkflowException(
            downloadFailure ?? '部分作品媒体未下载成功，继续时会重试。');
      }
      if (transcribeAllArchived || !hasRemoteMedia) {
        final remaining = await transcriber.transcribeArchivedWorks(
          store: store,
          creatorId: id,
          workIds: transcribeAllArchived
              ? workIds
              : {
                  for (final work in works)
                    if (work['media_url'] is String) work['id'] as String,
                },
          root: activeRoot,
          fallbackRoots: fallbackRoots,
          progress: reportRuntimeProgress,
          onWorkStarted: onTranscriptionStarted,
          onWorkFinished: onTranscriptionFinished,
        );
        transcribeFailureReason ??= remaining.failureReason;
      }
      if (!mounted || cancel.isCancelled) return null;
      final messages = [
        if (report.archived > 0) '已下载 ${report.archived} 个视频。',
        if (report.failed > 0) '${report.failed} 个视频未下载成功，可再次同步。',
        if (downloadFailure != null) downloadFailure!,
        if (report.transcripts > 0) '已保存 ${report.transcripts} 份平台字幕。',
        if (report.failedSubtitles > 0)
          '${report.failedSubtitles} 份平台字幕未归档，可再次同步。',
        if (transcription.saved > 0) '已补充 ${transcription.saved} 份本机逐字稿。',
        if (transcription.failed > 0)
          '${transcription.failed} 条作品模型无法提取视频中的声音生成逐字稿，请手动补充逐字稿并蒸馏。',
        if (transcription.failed > 0 && transcribeFailureReason != null)
          transcribeFailureReason,
        if (report.images > 0) '已归档 ${report.images} 张图片。',
        if (report.failedImages > 0) '${report.failedImages} 张图片未归档，可再次同步。',
      ];
      setState(() {
        if (messages.isEmpty) {
          _mediaMessages.remove(id);
          _appendCreatorSyncLog(
            id,
            '完成',
            '媒体与逐字稿核对完成。',
            state: CreatorSyncLogState.done,
            allowDuringSync: true,
          );
        } else {
          final joined = messages.join(' ');
          _mediaMessages[id] = joined;
          _appendCreatorSyncLog(
            id,
            '完成',
            joined,
            state: CreatorSyncLogState.done,
            allowDuringSync: true,
          );
        }
        _revision++;
      });
      return _mediaMessages[id];
    } catch (_) {
      if (!mounted || cancel.isCancelled) return null;
      if (requireMedia) rethrow;
      const message = '媒体下载未完成，可再次同步。';
      setState(() {
        _mediaMessages[id] = message;
        _appendCreatorSyncLog(
          id,
          '错误',
          message,
          state: CreatorSyncLogState.error,
          allowDuringSync: true,
        );
      });
      return message;
    } finally {
      transcriber.dispose();
      archiver.close();
      await transcribeChain.catchError((_) {});
      if (cancel.isCancelled) onPaused?.call(activity.pauseSummary);
      if (identical(sync?.mediaActivity, activity)) sync?.mediaActivity = null;
      if (identical(_mediaJobs[id], cancel)) {
        _mediaJobs.remove(id);
        _mediaActivity.remove(id);
        if (mounted) setState(() {});
      }
    }
  }

  static const _archivableMedia =
      XTypeGroup(label: '可播放音视频', extensions: ['mp4', 'mov', 'm4a']);

  Future<({Directory activeRoot, List<Directory> fallbackRoots})>
      _mediaStorageDirectories() async {
    final assetRoot = await ref.read(creatorAssetDirectoryProvider)();
    RoundtableMediaStorage? storage;
    try {
      storage = await ref.read(roundtableMediaStorageProvider.future);
    } catch (_) {
      storage = null;
    }
    if (storage != null && storage.isCustom) {
      final active = Directory(storage.effectivePath);
      final fallbacks = <Directory>[
        for (final path in storage.searchPaths)
          if (path != active.path) Directory(path),
        if (!storage.searchPaths.contains(assetRoot.path)) assetRoot,
      ];
      return (activeRoot: active, fallbackRoots: fallbacks);
    }
    return (
      activeRoot: assetRoot,
      fallbackRoots: [
        if (storage != null)
          for (final path in storage.previousPaths)
            if (path != assetRoot.path) Directory(path),
      ],
    );
  }

  Future<File> _mediaFile(String name, {bool forWrite = false}) async {
    final (:activeRoot, :fallbackRoots) = await _mediaStorageDirectories();
    final primary = File('${activeRoot.path}/media/$name');
    if (forWrite || await primary.exists()) return primary;
    for (final fallback in fallbackRoots) {
      final candidate = File('${fallback.path}/media/$name');
      if (await candidate.exists()) return candidate;
    }
    return primary;
  }

  Future<void> _archiveWorkMedia(
      LocalWorkspaceStore store, LocalRow work) async {
    setState(() => _importingSubtitles = true);
    File? output;
    var saved = false;
    try {
      final input = await openFile(acceptedTypeGroups: [_archivableMedia]);
      if (!mounted || input == null) return;
      final extension = input.name.split('.').last.toLowerCase();
      if (!_archivableMedia.extensions!.contains(extension)) {
        throw const FormatException('请选择 MP4、MOV 或 M4A 文件。');
      }
      final length = await input.length();
      if (length <= 0) {
        throw const FormatException('归档文件须大于 0 字节。');
      }
      final name = '${LocalWorkspaceStore.uuid.v4()}.$extension';
      output = await _mediaFile(name, forWrite: true);
      await output.parent.create(recursive: true);
      final writer = output.openWrite();
      var written = 0;
      try {
        await writer.addStream(input.openRead().map((chunk) {
          written += chunk.length;
          return chunk;
        }));
      } finally {
        await writer.close();
      }
      if (written != length) throw const FormatException('媒体在归档期间发生变化，请重新选择。');
      if (!mounted) return;
      final digest = await sha256.bind(output.openRead()).first;
      saved = await store.saveCreatorMedia(
        workId: work['id'] as String,
        sourceVersion: work['source_version'] as int,
        fileName: name,
        digest: digest.toString(),
      );
      if (saved) _refreshAfterWorkEdit(work);
    } catch (error) {
      if (mounted) {
        final message = switch (error) {
          FormatException() => error.message,
          StateError() => error.message.toString(),
          _ => '媒体归档失败，请检查文件和本机存储。',
        };
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (!saved && output != null) {
        try {
          if (await output.exists()) await output.delete();
        } on FileSystemException {
          // A failed import has no reference from a work.
        }
      }
      if (mounted) setState(() => _importingSubtitles = false);
    }
  }

  Future<void> _previewWorkMedia(String name, String title) async {
    final file = await _mediaFile(name);
    if (!mounted) return;
    final extension = name.split('.').last.toLowerCase();
    final mime = switch (extension) {
      'm4a' => 'audio/mp4',
      'mov' => 'video/quicktime',
      _ => 'video/mp4',
    };
    await _showFilePreview(AttachmentPreviewTarget(
      url: file.uri.toString(),
      name: '$title.$extension',
      mime: mime,
    ));
  }

  Future<bool> _recognizeWorkImage(
      LocalWorkspaceStore store, LocalRow work, int index, String image) async {
    if (_importingSubtitles) return false;
    final readImage = ref.read(creatorImageReaderProvider);
    setState(() => _importingSubtitles = true);
    try {
      final metadata = jsonDecode(work['metadata'] as String? ?? '{}') as Map;
      final local = await _workImageFile(metadata, index, image);
      final bytes =
          local == null ? await readImage(image) : await local.readAsBytes();
      final text = await recognizeCreatorImage(bytes);
      if (!mounted) return false;
      await store.saveCreatorImageText(
        workId: work['id'] as String,
        sourceVersion: work['source_version'] as int,
        index: index,
        image: image,
        text: text,
      );
      _refreshAfterWorkEdit(work);
      return true;
    } catch (error) {
      if (mounted) {
        final message = switch (error) {
          FormatException() => error.message,
          StateError() => error.message.toString(),
          PlatformException() => error.message ?? '本机文字识别失败。',
          _ => '无法读取或识别图片，请稍后重试。',
        };
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
      return false;
    } finally {
      if (mounted) setState(() => _importingSubtitles = false);
    }
  }

  Future<File?> _workImageFile(Map metadata, int index, String source) async {
    final name = creatorArchivedImageName(metadata, index, source);
    if (name == null) return null;
    final (:activeRoot, :fallbackRoots) = await _mediaStorageDirectories();
    for (final root in [activeRoot, ...fallbackRoots]) {
      final file = File('${root.path}/images/$name');
      try {
        final size = await file.length();
        if (size > 0 && size <= maxCreatorImageBytes) return file;
      } on FileSystemException {
        continue;
      }
    }
    return null;
  }

  Widget _workThumbnail(LocalRow work) {
    const size = 48.0;
    final metadata = jsonDecode(work['metadata'] as String? ?? '{}') as Map;
    final firstImage = (metadata['images'] as List? ?? const [])
        .whereType<String>()
        .firstOrNull;
    final source = (firstImage ?? work['cover_url'] as String? ?? '').trim();
    final fallback = Center(child: _creatorDouyinMark(17));
    return SizedBox.square(
      dimension: size,
      child: source.isEmpty
          ? fallback
          : _workImage(metadata, 0, source,
              width: size,
              height: size,
              fit: BoxFit.cover,
              borderRadius: 6,
              fallback: fallback),
    );
  }

  Widget _workImage(Map metadata, int index, String source,
      {required double width,
      required double height,
      required BoxFit fit,
      double borderRadius = 0,
      Widget? fallback}) {
    final remote = UiNetworkImage(
        imageUrl: source,
        width: width,
        height: height,
        fit: fit,
        borderRadius: borderRadius,
        httpHeaders: const {},
        placeholderBuilder: fallback == null ? null : (_, __) => fallback,
        errorBuilder: fallback == null ? null : (_, __, ___) => fallback);
    if (creatorArchivedImageName(metadata, index, source) == null) {
      return remote;
    }
    return FutureBuilder<File?>(
      future: _workImageFile(metadata, index, source),
      builder: (context, snapshot) {
        final file = snapshot.data;
        if (file == null) {
          return snapshot.connectionState == ConnectionState.done
              ? remote
              : fallback ?? SizedBox(width: width, height: height);
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
          child: Image.file(file,
              width: width,
              height: height,
              fit: fit,
              errorBuilder: (_, __, ___) => remote),
        );
      },
    );
  }

  Future<void> _importSubtitles(LocalWorkspaceStore store, LocalRow work,
      {bool media = false, String? archivedMedia}) async {
    setState(() => _importingSubtitles = true);
    CreatorMediaTranscriber? transcriber;
    try {
      final file = archivedMedia != null
          ? XFile((await _mediaFile(archivedMedia)).path)
          : await openFile(acceptedTypeGroups: [
              if (media)
                const XTypeGroup(label: '本地音视频', extensions: [
                  'mp4',
                  'mov',
                  'm4a',
                  'mkv',
                  'webm',
                  'mp3',
                  'wav',
                  'flac',
                  'aac',
                  'ogg'
                ])
              else
                const XTypeGroup(label: '字幕', extensions: ['srt', 'vtt']),
            ]);
      if (!mounted || file == null) return;
      final List<CreatorSubtitle> cues;
      var source = 'local_subtitle';
      if (media) {
        transcriber = CreatorMediaTranscriber();
        _transcriber = transcriber;
        final result = await transcriber.transcribe(
          media: file.path,
          progress: (message) {
            if (mounted) setState(() => _transcriptionProgress = message);
          },
        );
        cues = result.cues;
        source = result.source;
      } else {
        if (await file.length() > maxCreatorSubtitleBytes) {
          throw const FormatException('字幕文件不能超过 2 MB。');
        }
        cues = parseCreatorSubtitles(await file.readAsString());
      }
      if (!mounted) return;
      await store.saveCreatorTranscript(
        workId: work['id'] as String,
        sourceVersion: work['source_version'] as int,
        source: source,
        archivedMedia: archivedMedia,
        transcript: cues
            .map((cue) =>
                '${creatorShortTimecode(cue.startMs)} → ${creatorShortTimecode(cue.endMs)}\n${cue.text}')
            .join('\n\n'),
        cues: [
          for (final cue in cues)
            {'start_ms': cue.startMs, 'end_ms': cue.endMs, 'text': cue.text},
        ],
      );
      _refreshAfterWorkEdit(work);
    } catch (error) {
      if (mounted) {
        final message = switch (error) {
          FormatException() => error.message,
          StateError() => error.message.toString(),
          CreatorWorkflowException() => error.message,
          _ => '字幕读取失败，请确认文件可访问且为 UTF-8 编码。',
        };
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      transcriber?.dispose();
      _transcriber = null;
      if (mounted) {
        setState(() {
          _importingSubtitles = false;
          _transcriptionProgress = null;
        });
      }
    }
  }

  void _refreshAfterWorkEdit(LocalRow work) {
    if (!mounted) return;
    setState(() {
      if (!_expertCancels.containsKey(work['creator_id'])) {
        _expertMessages.remove(work['creator_id']);
      }
      _revision++;
    });
  }

  Widget _creatorDouyinMark(double size) => Image.asset(
        ClientAssets.path('assets/images/creator_roundtable_douyin.png'),
        width: size,
        height: size,
        semanticLabel: '抖音',
      );

  String _workType(LocalRow work) {
    final metadata = jsonDecode(work['metadata'] as String? ?? '{}') as Map;
    if ((metadata['images'] as List?)?.isNotEmpty == true ||
        creatorArticleParagraphs(metadata).isNotEmpty ||
        Uri.tryParse('${work['source_url']}')?.path.startsWith('/note/') ==
            true) {
      return '图文';
    }
    final media = creatorArchivedMediaName(metadata)?.toLowerCase();
    return media?.endsWith('.m4a') == true ? '音频' : '视频';
  }

  String _shortWorkTime(int milliseconds) => creatorShortTimecode(milliseconds);

  String _workSubtitle(LocalRow work) {
    final kind = _workType(work);
    final metadata = jsonDecode(work['metadata'] as String? ?? '{}') as Map;
    final duration = metadata['duration_ms'];
    return duration is int && duration > 0 && kind != '图文'
        ? '$kind · ${_shortWorkTime(duration)}'
        : kind;
  }

  Widget _workDetail(LocalRow work, LocalWorkspaceStore store,
      {bool readOnly = false, int? highlightedParagraph}) {
    final theme = Theme.of(context);
    final transcript = work['transcript'] as String? ?? '';
    final metadata = jsonDecode(work['metadata'] as String? ?? '{}') as Map;
    final archivedMedia = creatorArchivedMediaName(metadata);
    final images =
        (metadata['images'] as List? ?? const []).whereType<String>().toList();
    final cover = work['cover_url'] as String? ?? '';
    final paragraphs = creatorArticleParagraphs(metadata);
    final title = work['title'] as String? ?? '';
    final cues = [
      for (final cue in (metadata['transcript_cues'] as List? ?? const [])
          .whereType<Map>())
        if (cue['start_ms'] is int && cue['text'] is String) cue,
    ];
    final kind = _workType(work);
    final playing =
        !readOnly && archivedMedia != null && _playingWork == work['id'];
    void showTranscript() => setState(() => _playingWork = null);
    return Container(
      decoration: roundtableCardDecoration(),
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          _creatorDouyinMark(17),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              kind == '图文' ? '抖音图文' : kind,
              style: const TextStyle(
                fontSize: 13,
                color: RoundtablePalette.secondary,
              ),
            ),
          ),
          OutlinedButton.icon(
            style: roundtableSecondaryButtonStyle(minHeight: 32),
            icon: const Icon(CupertinoIcons.arrow_up_right, size: 12),
            onPressed: () => launchUrl(Uri.parse('${work['source_url']}'),
                mode: LaunchMode.externalApplication),
            label: const Text('打开原地址'),
          ),
        ]),
        if (paragraphs.isEmpty) ...[
          const SizedBox(height: 10),
          _CreatorWorkTitle(key: ValueKey((work['id'], title)), title: title),
          const SizedBox(height: 12),
        ],
        if (!readOnly && kind != '图文' && archivedMedia == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: transcript.isEmpty
                        ? const Color(0xFF9FB0C0)
                        : const Color(0xFF1C9C5E),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '原片尚未下载到本机 · ${transcript.isEmpty ? '暂无逐字稿' : '已保存逐字稿'}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: RoundtablePalette.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (archivedMedia != null)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              if (readOnly)
                OutlinedButton.icon(
                  style: roundtableSecondaryButtonStyle(minHeight: 32),
                  onPressed: () => _previewWorkMedia(archivedMedia, title),
                  icon: const Icon(CupertinoIcons.play_fill, size: 12),
                  label: Text(kind == '音频' ? '播放音频' : '播放视频'),
                )
              else
                RoundtableSegmentedControl<bool>(
                  key: const ValueKey('roundtable-work-view'),
                  value: playing,
                  options: [
                    RoundtableSegmentOption(
                      value: true,
                      label: kind == '音频' ? '音频' : '视频',
                    ),
                    const RoundtableSegmentOption(
                      value: false,
                      label: '逐字稿',
                    ),
                  ],
                  onChanged: (showMedia) => setState(() =>
                      _playingWork = showMedia ? work['id'] as String : null),
                ),
              if (!readOnly && kind != '图文')
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: transcript.isEmpty
                            ? const Color(0xFF0099B3)
                            : const Color(0xFF1C9C5E),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '原片已归档 · ${transcript.isEmpty ? '暂无逐字稿' : '已保存逐字稿'}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: RoundtablePalette.muted,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        if (playing) ...[
          const SizedBox(height: 10),
          _CreatorInlineMedia(
            key: ValueKey(archivedMedia),
            title: title,
            name: archivedMedia,
            audio: kind == '音频',
            read: _mediaFile,
            showHeader: false,
            showFooterActions: true,
            footerLeading: ['likes', 'comments', 'collects']
                    .any((key) => (work[key] as num? ?? 0) > 0)
                ? Wrap(
                    spacing: 14,
                    runSpacing: 6,
                    children: [
                      for (final (icon, value, label) in [
                        (CupertinoIcons.heart, work['likes'] ?? 0, '赞'),
                        (
                          CupertinoIcons.chat_bubble,
                          work['comments'] ?? 0,
                          '评论'
                        ),
                        (CupertinoIcons.star, work['collects'] ?? 0, '收藏'),
                      ])
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(icon,
                                size: 13, color: RoundtablePalette.muted),
                            const SizedBox(width: 4),
                            Text(
                              '$value $label',
                              style: const TextStyle(
                                fontSize: 12,
                                color: RoundtablePalette.secondary,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                    ],
                  )
                : null,
            onClose: showTranscript,
          ),
        ],
        if (!playing &&
            (images.isNotEmpty ||
                (readOnly && transcript.isEmpty && cover.isNotEmpty))) ...[
          const SizedBox(height: 8),
          SizedBox(
              height: 124,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: images.isEmpty ? 1 : images.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final url = images.isEmpty ? cover : images[index];
                  return InkWell(
                    key: ValueKey('creator-work-image-$index'),
                    onTap: () => showRoundtableDialog<void>(
                        context: context,
                        builder: (dialogContext) => UiContentDialog(
                              size: UiDialogSize.standard,
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    UiSheetHeader(
                                      showCloseTooltip: false,
                                      title: images.isEmpty
                                          ? '作品封面'
                                          : '图文 · 第 ${index + 1} 张',
                                      onClose: () =>
                                          Navigator.of(dialogContext).pop(),
                                    ),
                                    const Divider(height: 20),
                                    Center(
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: _workImage(metadata, index, url,
                                            width: 500,
                                            height: 400,
                                            fit: BoxFit.contain),
                                      ),
                                    ),
                                    const Divider(height: 20),
                                    Wrap(
                                      alignment: WrapAlignment.end,
                                      spacing: 8,
                                      children: [
                                        TextButton(
                                          style: roundtableTextControlStyle,
                                          onPressed: () =>
                                              Navigator.of(dialogContext).pop(),
                                          child: const Text('关闭'),
                                        ),
                                        if (Platform.isMacOS &&
                                            images.isNotEmpty &&
                                            !readOnly)
                                          FilledButton(
                                            style: roundtableTextControlStyle,
                                            onPressed: () async {
                                              final done =
                                                  await _recognizeWorkImage(
                                                      store, work, index, url);
                                              if (done &&
                                                  dialogContext.mounted) {
                                                Navigator.of(dialogContext)
                                                    .pop();
                                              }
                                            },
                                            child: const Text('识别图片文字'),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            )),
                    child: _workImage(metadata, index, url,
                        width: 150,
                        height: 124,
                        borderRadius: 6,
                        fit: BoxFit.cover),
                  );
                },
              )),
        ],
        if (paragraphs.isNotEmpty) ...[
          const SizedBox(height: 12),
          _articleBody(context, work, paragraphs, highlightedParagraph),
        ],
        for (final (:index, :text) in creatorImageTexts(metadata))
          Card(
            margin: const EdgeInsets.only(top: 8),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('第 ${index + 1} 张图片 · 识别文字'),
                  SelectableText(text)
                ],
              ),
            ),
          ),
        if (!playing) ...[
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFFF8FBFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE7EFF4)),
            ),
            padding: const EdgeInsets.all(16),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (archivedMedia == null) ...[
                    Text('逐字稿',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: RoundtablePalette.ink,
                        )),
                    const SizedBox(height: 6),
                  ],
                  if (_transcriptionProgress case final String progress) ...[
                    const LinearProgressIndicator(),
                      Text(progress),
                    ],
                    if (!readOnly &&
                        kind != '图文' &&
                        archivedMedia != null &&
                        transcript.isEmpty &&
                        cues.isEmpty &&
                        _transcriptionProgress == null) ...[
                      const Text('可在上方补齐逐字稿并蒸馏，也可展开「补充资料」手动转写。'),
                      const SizedBox(height: 6),
                    ],
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: (MediaQuery.sizeOf(context).height * .42)
                            .clamp(160.0, 360.0),
                      ),
                      child: SingleChildScrollView(
                        key: ValueKey('roundtable-transcript-${work['id']}'),
                        primary: false,
                        padding: const EdgeInsets.only(right: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (readOnly || cues.isEmpty)
                              SelectableText(
                                  transcript.isEmpty ? '暂无逐字稿' : transcript)
                            else
                              for (final cue in cues)
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 4),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      SizedBox(
                                        width: 54,
                                        height: 22.4,
                                        child: Center(
                                          child: Container(
                                            width: 54,
                                            alignment: Alignment.center,
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 5, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFEAF3F6),
                                              borderRadius:
                                                  BorderRadius.circular(5),
                                            ),
                                            child: Text(
                                              _shortWorkTime(
                                                  cue['start_ms'] as int),
                                              style: const TextStyle(
                                                fontFamily: 'monospace',
                                                fontSize: 11.5,
                                                height: 1.0,
                                                leadingDistribution:
                                                    TextLeadingDistribution
                                                        .even,
                                                fontFeatures: [
                                                  FontFeature.tabularFigures(),
                                                ],
                                                color: Color(0xFF5B7688),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: SelectableText(
                                          cue['text'] as String,
                                          style: const TextStyle(
                                            fontSize: 14,
                                            height: 1.6,
                                            leadingDistribution:
                                                TextLeadingDistribution.even,
                                            color: Color(0xFF223244),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                          ],
                        ),
                      ),
                    ),
                  ]),
          ),
        ],
        if (!readOnly && !playing) ...[
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: RoundtablePalette.inputFill,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: RoundtablePalette.line),
            ),
            clipBehavior: Clip.antiAlias,
            child: UiCollapsible(
              key: ValueKey('creator-work-tools-${work['id']}'),
              leading: const Icon(
                CupertinoIcons.tray_arrow_down,
                size: 14,
                color: RoundtablePalette.accent,
              ),
              title: const Text(
                '补充资料',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: RoundtablePalette.ink,
                ),
              ),
              headerPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              contentPadding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
              borderRadius: BorderRadius.zero,
              chevronColor: RoundtablePalette.muted,
              chevronSize: 13,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  if (!readOnly)
                    OutlinedButton.icon(
                      style: roundtableSecondaryButtonStyle(
                        minHeight: 32,
                        radius: 8,
                        padding: const EdgeInsets.symmetric(horizontal: 11),
                      ),
                      onPressed: (_importingSubtitles ||
                              _mediaJobs.containsKey(work['creator_id']))
                          ? null
                          : () => _archiveWorkMedia(store, work),
                      icon: const Icon(CupertinoIcons.film, size: 13),
                      label: Text(
                          archivedMedia == null ? '归档本地音视频' : '更换归档媒体'),
                    ),
                  if (!readOnly && archivedMedia != null)
                    OutlinedButton.icon(
                      style: roundtableSecondaryButtonStyle(
                        minHeight: 32,
                        radius: 8,
                        padding: const EdgeInsets.symmetric(horizontal: 11),
                      ),
                      onPressed: (_importingSubtitles ||
                              _mediaJobs.containsKey(work['creator_id']))
                          ? null
                          : () => _importSubtitles(store, work,
                              media: true, archivedMedia: archivedMedia),
                      icon: const Icon(CupertinoIcons.waveform, size: 13),
                      label: const Text('转写归档媒体'),
                    ),
                  OutlinedButton.icon(
                    style: roundtableSecondaryButtonStyle(
                      minHeight: 32,
                      radius: 8,
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                    ),
                    onPressed: (_importingSubtitles ||
                                _mediaJobs.containsKey(work['creator_id'])) ||
                            work['source_version'] == null
                        ? null
                        : () => _importSubtitles(store, work),
                    icon: const Icon(CupertinoIcons.captions_bubble, size: 13),
                    label: const Text('导入字幕'),
                  ),
                  OutlinedButton.icon(
                    style: roundtableSecondaryButtonStyle(
                      minHeight: 32,
                      radius: 8,
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                    ),
                    onPressed: (_importingSubtitles ||
                                _mediaJobs.containsKey(work['creator_id'])) ||
                            work['source_version'] == null
                        ? null
                        : () => _importSubtitles(store, work, media: true),
                    icon: const Icon(CupertinoIcons.mic, size: 13),
                    label: const Text('转写本地音视频'),
                  ),
                ]),
              ),
            ),
          ),
        ],
        if (!playing &&
            ['likes', 'comments', 'collects']
                .any((key) => (work[key] as num? ?? 0) > 0))
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                for (final (icon, value, label) in [
                  (CupertinoIcons.heart, work['likes'] ?? 0, '赞'),
                  (CupertinoIcons.chat_bubble, work['comments'] ?? 0, '评论'),
                  (CupertinoIcons.star, work['collects'] ?? 0, '收藏'),
                ])
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 13, color: RoundtablePalette.muted),
                      const SizedBox(width: 4),
                      Text(
                        '$value $label',
                        style: const TextStyle(
                          fontSize: 12,
                          color: RoundtablePalette.secondary,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
      ]),
    );
  }

  Widget _articleBody(BuildContext context, LocalRow work,
      List<String> paragraphs, int? highlightedParagraph) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final title = work['title'] as String? ?? '';
    final headlineIsFirstParagraph =
        creatorArticleParagraphs({'article_body': title}).join('\n') ==
                paragraphs.join('\n') ||
            title.trim() == paragraphs.first;
    final headline = title.trim().isEmpty || headlineIsFirstParagraph
        ? paragraphs.first
        : title;
    final publishedAt = work['published_at'] as int? ?? 0;
    final signals = creatorArticleSignals(paragraphs)
        .where((signal) => !headlineIsFirstParagraph || signal.index > 0)
        .toList();
    final cards = {for (final signal in signals) signal.index: signal};
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (publishedAt > 0)
                Text(
                    DateTime.fromMillisecondsSinceEpoch(publishedAt)
                        .toIso8601String()
                        .split('T')
                        .first,
                    style: theme.textTheme.labelSmall),
              if (headlineIsFirstParagraph && highlightedParagraph == 1)
                const Text('正文第 1 段'),
              SelectableText(headline,
                  style: theme.textTheme.titleLarge
                      ?.copyWith(color: colors.onPrimaryContainer)),
            ]),
          ),
          LayoutBuilder(builder: (context, constraints) {
            final columns = constraints.maxWidth >= 600 ? 3 : 1;
            final cardWidth =
                (constraints.maxWidth - 8 * (columns - 1)) / columns;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (index, paragraph) in paragraphs.indexed)
                  if (!headlineIsFirstParagraph || index > 0)
                    if (cards[index] case final card?)
                      Container(
                        width: cardWidth,
                        margin: const EdgeInsets.only(top: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: highlightedParagraph == index + 1
                              ? colors.primaryContainer
                              : colors.surface,
                          border: Border.all(color: colors.outlineVariant),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                  creatorEvidenceLocation(
                                      {'paragraph_number': index + 1}),
                                  style: theme.textTheme.labelSmall
                                      ?.copyWith(color: colors.primary)),
                              Text(card.label,
                                  style: theme.textTheme.titleSmall),
                              SelectableText(card.text),
                            ]),
                      )
                    else
                      Container(
                        width: constraints.maxWidth,
                        margin: const EdgeInsets.only(top: 8),
                        padding: highlightedParagraph == index + 1
                            ? const EdgeInsets.all(8)
                            : EdgeInsets.zero,
                        decoration: highlightedParagraph == index + 1
                            ? BoxDecoration(
                                color: colors.primaryContainer,
                                borderRadius: BorderRadius.circular(8))
                            : null,
                        child: SelectableText(paragraph),
                      ),
              ],
            );
          }),
        ]),
      ),
    );
  }

  Future<void> _showArchivedWork(
      LocalWorkspaceStore store, Map<String, dynamic> evidence,
      {String? creatorId}) async {
    final LocalRow? work;
    try {
      final id = evidence['work_id'];
      work = creatorId == null
          ? id is String
              ? await store.creatorWork(id)
              : null
          : (await store.creatorWorks(creatorId))
              .where((row) => row['id'] == id)
              .firstOrNull;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法打开该作品。')));
      }
      return;
    }
    if (!mounted) return;
    final metadata = work == null
        ? const <String, dynamic>{}
        : jsonDecode(work['metadata'] as String? ?? '{}') as Map;
    final archivedMedia = creatorArchivedMediaName(metadata);
    final kind = work == null ? '' : _workType(work);
    final workTitle =
        work == null ? '' : normalizeCreatorWorkTitle(work['title']);
    final fallbackTitle = normalizeCreatorWorkTitle(evidence['title']);
    final dialogTitle = workTitle.isNotEmpty
        ? workTitle
        : fallbackTitle.isNotEmpty
            ? fallbackTitle
            : '关联作品';
    final sourceUrl = '${work?['source_url'] ?? evidence['url'] ?? ''}'.trim();
    final sourceUri = Uri.tryParse(sourceUrl);
    final images =
        (metadata['images'] as List? ?? const []).whereType<String>().toList();
    final cover = work?['cover_url'] as String? ?? '';
    await showRoundtableDialog<void>(
      context: context,
      builder: (context) => UiContentDialog(
        size: UiDialogSize.wide,
        maxHeight: 690,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              UiSheetHeader(
                showCloseTooltip: false,
                title: dialogTitle,
                onClose: () => Navigator.of(context).pop(),
              ),
              const SizedBox(height: 16),
              if (work == null)
                const Text('本机归档中找不到该作品。')
              else if (archivedMedia != null)
                _CreatorInlineMedia(
                  key: ValueKey(archivedMedia),
                  title: dialogTitle,
                  name: archivedMedia,
                  audio: kind == '音频',
                  read: _mediaFile,
                  showHeader: false,
                  onClose: () => Navigator.of(context).pop(),
                )
              else if (images.isNotEmpty || cover.isNotEmpty)
                SizedBox(
                  height: 340,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: images.isEmpty ? 1 : images.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (context, index) {
                      final url = images.isEmpty ? cover : images[index];
                      return ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: _workImage(
                          metadata,
                          index,
                          url,
                          width: 460,
                          height: 340,
                          fit: BoxFit.contain,
                        ),
                      );
                    },
                  ),
                )
              else
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('原片尚未下载到本机，可打开原地址查看。'),
                ),
              if (sourceUri != null &&
                  (sourceUri.scheme == 'http' || sourceUri.scheme == 'https')) ...[
                const SizedBox(height: 14),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton.icon(
                    style: roundtableSecondaryButtonStyle(minHeight: 32),
                    icon: const Icon(CupertinoIcons.arrow_up_right, size: 12),
                    onPressed: () => launchUrl(sourceUri,
                        mode: LaunchMode.externalApplication),
                    label: const Text('打开原地址'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<List<LocalRow>> _roundtableExpertsFor(
      LocalWorkspaceStore store, List<LocalRow> creators) {
    final cached = _roundtableExpertRead;
    if (cached != null &&
        identical(cached.store, store) &&
        identical(cached.creators, creators)) {
      return cached.rows;
    }
    final rows = _readCreatorExperts(store, creators, forQuestions: true);
    _roundtableExpertRead = (store: store, creators: creators, rows: rows);
    return rows;
  }

  Future<List<LocalRow>> _readCreatorExperts(
      LocalWorkspaceStore store, List<LocalRow> creators,
      {bool forQuestions = false}) async {
    final result = <LocalRow>[];
    for (final creator in creators) {
      final creatorId = creator['id'] as String;
      final expert = forQuestions
          ? await creatorExpertForQuestions(store, creatorId)
          : await store.latestCreatorExpert(creatorId);
      if (expert == null) continue;
      final rawEvidence = expert['evidence'] as String? ?? '[]';
      final evidence = evidenceNeedsTitleHydration(rawEvidence)
          ? hydrateEvidenceTitles(
              rawEvidence,
              creatorWorkTitleMap(await store.creatorWorks(creatorId)),
            )
          : rawEvidence;
      result.add({
        ...expert,
        'evidence': evidence,
        'name': creator['name'],
        'avatar_url': creator['avatar_url'],
      });
    }
    return result;
  }

  Future<List<LocalRow>> _knowledgeExpertsFor(
    LocalWorkspaceStore store,
    List<LocalRow> creators,
    String? scopedId,
  ) {
    final scopeKey = scopedId ?? creators.map((c) => c['id']).join(',');
    final cached = _knowledgeExpertRead;
    if (cached != null &&
        identical(cached.store, store) &&
        cached.revision == _revision &&
        cached.scopeKey == scopeKey) {
      return cached.rows;
    }
    final rows = _readCreatorExperts(store, creators);
    _knowledgeExpertRead = (
      store: store,
      revision: _revision,
      scopeKey: scopeKey,
      rows: rows,
    );
    return rows;
  }

  Future<List<LocalRow>> _creatorAssetsFor(LocalWorkspaceStore store) {
    final cached = _assetListRead;
    if (cached != null &&
        identical(cached.store, store) &&
        cached.revision == _assetRevision) {
      return cached.rows;
    }
    final rows = store.creatorAssets();
    _assetListRead = (store: store, revision: _assetRevision, rows: rows);
    return rows;
  }

  Widget _knowledge(LocalWorkspaceStore store, List<LocalRow> creators,
      String? selectedModel,
      {LocalRow? scopedCreator, String? distillModel}) {
    final effectiveDistillModel = distillModel ?? selectedModel;
    final theme = Theme.of(context);
    final frame = roundtableCardDecoration();
    final scopedId = scopedCreator?['id'] as String?;
    final published = _knowledgeExpertsFor(store, creators, scopedId);
    final assetList = _creatorAssetsFor(store);
    final graphHeight =
        (MediaQuery.sizeOf(context).height * 0.56).clamp(480.0, 620.0);
    return ListView(padding: const EdgeInsets.fromLTRB(0, 0, 0, 20), children: [
      Container(
          decoration: frame,
          clipBehavior: Clip.antiAlias,
          child: FutureBuilder<List<LocalRow>>(
            future: published,
            builder: (context, state) {
              Widget emptyTitle() => Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    child: Text(
                      '知识图谱',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: RoundtablePalette.ink,
                      ),
                    ),
                  );
              if (state.hasError) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    emptyTitle(),
                    const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('无法读取知识图谱数据。')),
                  ],
                );
              }
              final experts = state.data;
              if (experts == null) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    emptyTitle(),
                    const Center(child: LinearProgressIndicator()),
                  ],
                );
              }
              if (experts.isNotEmpty) {
                return SizedBox(
                    height: graphHeight,
                    child: CreatorRoundtableGraph(
                      key: ValueKey('graph-${scopedId ?? 'all'}'),
                      title: '知识图谱',
                      experts: experts,
                      onOpenWork: (creatorId, evidence) => _showArchivedWork(
                          store, evidence,
                          creatorId: creatorId),
                    ));
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  emptyTitle(),
                  SizedBox(
                      height: 210,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Text('暂无知识图谱',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          Text(scopedCreator != null
                              ? '当前博主的作品完成蒸馏后，这里会展示主题和关联作品。'
                              : '蒸馏博主后，这里会展示提炼出的主题和关联作品。'),
                          const SizedBox(height: 10),
                          if (scopedCreator != null)
                            OutlinedButton(
                              style: roundtableSecondaryButtonStyle(),
                              onPressed: () =>
                                  setState(() => _creatorDetailTab = 0),
                              child: const Text('查看作品'),
                            )
                          else
                            FilledButton(
                              style: roundtablePrimaryButtonStyle(),
                              onPressed: () =>
                                  _addCreator(store, effectiveDistillModel),
                              child: const Text('前往添加博主'),
                            ),
                        ],
                      )),
                ],
              );
            },
          )),
      const SizedBox(height: 18),
      Text(
        '资产工作台',
        style: theme.textTheme.titleMedium?.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: RoundtablePalette.ink,
        ),
      ),
      const SizedBox(height: 10),
      LayoutBuilder(builder: (context, size) {
        final columns = size.maxWidth >= 660 ? 3 : 1;
        Widget buildCard(CreatorAssetKind kind) => Container(
              decoration: frame,
              clipBehavior: Clip.antiAlias,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CreatorAssetCover(kind: kind),
                    Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        child: Row(children: [
                          Expanded(
                              child: Text(
                                  scopedCreator != null
                                      ? '博主${kind.label}'
                                      : kind.label,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: RoundtablePalette.ink,
                                  ))),
                          FutureBuilder<List<LocalRow>>(
                              future: published,
                              builder: (context, snapshot) {
                                return FilledButton.icon(
                                  style: roundtablePrimaryButtonStyle(
                                      minHeight: 32),
                                  key: ValueKey('creator-generate-${kind.name}'),
                                  onPressed: () async {
                                    final experts = snapshot.hasData
                                        ? snapshot.data!
                                        : await published;
                                    final canGenerate = selectedModel != null &&
                                        experts.isNotEmpty;
                                    if (!context.mounted) return;
                                    final created =
                                        await showRoundtableDialog<LocalRow>(
                                      context: context,
                                      barrierDismissible: false,
                                      builder: (_) => CreatorAssetDialog(
                                        kind: kind,
                                        experts: experts,
                                        store: store,
                                        canGenerate: canGenerate,
                                        scopedCreator: scopedCreator,
                                        resolveOriginalModel: (model, token) =>
                                            _resolveRoundtableModel(
                                          jsonEncode([
                                            model['provider_id'],
                                            model['model_id'],
                                          ]),
                                          token,
                                        ),
                                        resolveModel: (token) =>
                                            _resolveRoundtableModel(
                                          selectedModel,
                                          token,
                                        ),
                                      ),
                                    );
                                    if (mounted && created != null) {
                                      setState(() => _assetRevision++);
                                      await _openAsset(
                                        created,
                                        kind,
                                        export: false,
                                      );
                                    }
                                  },
                                  icon: const Icon(
                                    Icons.auto_awesome_rounded,
                                    size: 14,
                                  ),
                                  label: const Text('开始生成'),
                                );
                              }),
                        ])),
                    const Divider(height: 1, color: Color(0xFFF0F5F6)),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '最近生成',
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontSize: 11.5,
                                color: RoundtablePalette.muted,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 6),
                            FutureBuilder<List<LocalRow>>(
                                future: assetList,
                                builder: (context, snapshot) {
                                  final rows = snapshot.data?.where((asset) {
                                    if (asset['kind'] != kind.name) {
                                      return false;
                                    }
                                    if (scopedId == null) return true;
                                    return creatorAssetSnapshotMatchesCreator(
                                      asset['source_snapshot'] as String?,
                                      scopedId,
                                    );
                                  }).toList();
                                  if (snapshot.hasError) {
                                    return const Padding(
                                      padding:
                                          EdgeInsets.symmetric(vertical: 8),
                                      child: Text(
                                        '无法读取生成记录',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          color: RoundtablePalette.muted,
                                        ),
                                      ),
                                    );
                                  }
                                  if (rows == null) {
                                    return const Padding(
                                      padding:
                                          EdgeInsets.symmetric(vertical: 10),
                                      child: LinearProgressIndicator(
                                          minHeight: 3),
                                    );
                                  }
                                  if (rows.isEmpty) {
                                    return Padding(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 10),
                                      child: Text(
                                        '暂无已生成${kind.label}',
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          color: RoundtablePalette.muted,
                                        ),
                                      ),
                                    );
                                  }
                                  final recent = rows.take(2).toList();
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      for (final (i, row)
                                          in recent.indexed) ...[
                                        if (i > 0)
                                          const Divider(
                                              height: 1,
                                              color: Color(0xFFF0F5F6)),
                                        _assetRow(row, kind),
                                      ],
                                      const SizedBox(height: 6),
                                      const Divider(
                                          height: 1, color: Color(0xFFF0F5F6)),
                                      const SizedBox(height: 6),
                                      Row(children: [
                                        Expanded(
                                          child: Text(
                                            '共 ${rows.length} 项',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: RoundtablePalette.muted,
                                              fontFeatures: [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ),
                                        TextButton(
                                          style: ButtonStyle(
                                            minimumSize:
                                                const WidgetStatePropertyAll(
                                                    Size(0, 28)),
                                            padding:
                                                const WidgetStatePropertyAll(
                                              EdgeInsets.symmetric(
                                                  horizontal: 8),
                                            ),
                                            tapTargetSize: MaterialTapTargetSize
                                                .shrinkWrap,
                                            visualDensity:
                                                VisualDensity.standard,
                                            foregroundColor:
                                                const WidgetStatePropertyAll(
                                                    RoundtablePalette.accent),
                                            backgroundColor:
                                                WidgetStateProperty.resolveWith(
                                              (states) => states.contains(
                                                      WidgetState.hovered)
                                                  ? RoundtablePalette.soft
                                                  : Colors.transparent,
                                            ),
                                            overlayColor:
                                                const WidgetStatePropertyAll(
                                                    Colors.transparent),
                                            shape: WidgetStatePropertyAll(
                                              RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(7),
                                              ),
                                            ),
                                            textStyle:
                                                const WidgetStatePropertyAll(
                                              TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          key: ValueKey(
                                              'creator-more-${kind.name}'),
                                          onPressed: () =>
                                              _showAssetList(kind, rows),
                                          child: const Text('查看更多'),
                                        ),
                                      ]),
                                    ],
                                  );
                                }),
                          ],
                        ),
                      ),
                  ]),
            );
        if (columns == 3) {
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, kind) in CreatorAssetKind.values.indexed) ...[
                  if (index > 0) const SizedBox(width: 14),
                  Expanded(child: buildCard(kind)),
                ],
              ],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, kind) in CreatorAssetKind.values.indexed) ...[
              if (index > 0) const SizedBox(height: 14),
              buildCard(kind),
            ],
          ],
        );
      }),
    ]);
  }

  Future<void> _showAssetList(CreatorAssetKind kind, List<LocalRow> rows) =>
      showRoundtableDialog<void>(
        context: context,
        builder: (context) {
          return UiContentDialog(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    UiSheetHeader(
                        showCloseTooltip: false,
                        title: '${kind.label}资产',
                        onClose: () => Navigator.of(context).pop()),
                    const Divider(height: 20),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: RoundtablePalette.soft,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: RoundtablePalette.softLine),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        child: Text(
                          '${rows.length} 项${kind.label}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: RoundtablePalette.selectedInk,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: rows.length,
                        separatorBuilder: (_, __) => const Divider(
                            height: 1, color: RoundtablePalette.line),
                        itemBuilder: (_, index) => _assetRow(rows[index], kind),
                      ),
                    ),
                    const Divider(height: 16),
                    Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                            style: roundtableTextControlStyle,
                            onPressed: () => Navigator.of(context).pop(),
                            child: const Text('完成'))),
                  ]),
            ),
          );
        },
      );

  Widget _assetRow(LocalRow row, CreatorAssetKind kind) {
    final type = kind.extension.toUpperCase();
    final created = row['created'] as int? ?? 0;
    final date = DateTime.fromMillisecondsSinceEpoch(created);
    final actionStyle = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size.square(30)),
      fixedSize: const WidgetStatePropertyAll(Size.square(30)),
      padding: const WidgetStatePropertyAll(EdgeInsets.zero),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      foregroundColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.hovered)
              ? RoundtablePalette.accent
              : RoundtablePalette.secondary),
      backgroundColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.hovered)
              ? RoundtablePalette.soft
              : Colors.transparent),
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${row['title']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: RoundtablePalette.ink,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  created > 0 ? '$type · ${date.month} 月 ${date.day} 日' : type,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: RoundtablePalette.muted,
                    fontFeatures: [FontFeature.tabularFigures()],
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            style: actionStyle,
            tooltip: '打开',
            icon: const Icon(CupertinoIcons.eye, size: 15),
            onPressed: () => _openAsset(row, kind, export: false),
          ),
          const SizedBox(width: 2),
          IconButton(
            style: actionStyle,
            tooltip: '下载',
            icon: const Icon(CupertinoIcons.arrow_down_to_line, size: 15),
            onPressed: () => _openAsset(row, kind, export: true),
          ),
        ],
      ),
    );
  }

  Future<void> _openAsset(LocalRow row, CreatorAssetKind kind,
      {required bool export}) async {
    try {
      final filename = row['file_path'] as String;
      if (!RegExp(r'^[0-9a-f-]{36}\.(pdf|html|zip)$').hasMatch(filename)) {
        throw const FormatException('invalid asset name');
      }
      final directory = await ref.read(creatorAssetDirectoryProvider)();
      final file = File('${directory.path}/$filename');
      if (!await file.exists()) {
        throw const FileSystemException('asset missing');
      }
      final name = '${row['title']}'
          .replaceAll(RegExp(r'[^\p{L}\p{N} _-]', unicode: true), '_');
      if (!export) {
        if (kind == CreatorAssetKind.skill) {
          if (await file.length() > 2 * 1024 * 1024) {
            throw const FormatException('skill bundle too large');
          }
          final bytes = await file.readAsBytes();
          verifyRenderedCreatorAsset(kind, bytes);
          final archiveFiles = ZipDecoder()
              .decodeBytes(bytes)
              .files
              .where((entry) => entry.isFile)
              .toList()
            ..sort((a, b) {
              if (a.name == 'SKILL.md') return -1;
              if (b.name == 'SKILL.md') return 1;
              return a.name.compareTo(b.name);
            });
          final skillFiles = <String, String>{
            for (final entry in archiveFiles)
              entry.name: utf8.decode(entry.content),
          };
          final content = skillFiles['SKILL.md'] ?? skillFiles.values.first;
          if (!mounted) return;
          await showRoundtableDialog<void>(
            context: context,
            builder: (_) => CreatorSkillPreview(
              title: '${row['title']}',
              content: content,
              files: skillFiles,
              onDownload: () => _openAsset(row, kind, export: true),
            ),
          );
          return;
        }
        if (!mounted) return;
        await _showFilePreview(
          AttachmentPreviewTarget(
            url: file.uri.toString(),
            name: '$name.${kind.extension}',
          ),
          onOpenExternal: kind == CreatorAssetKind.web
              ? () => _openAssetInBrowser(file)
              : null,
        );
        return;
      }
      final target =
          await getSaveLocation(suggestedName: '$name.${kind.extension}');
      if (target != null) await XFile(file.path).saveTo(target.path);
    } on FileSystemException catch (error) {
      debugPrint('[creator-roundtable] asset file error: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('找不到对应的本地资产文件，请重新生成。')),
        );
      }
    } on FormatException catch (error) {
      debugPrint('[creator-roundtable] asset format error: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('资产文件格式异常，无法打开。')),
        );
      }
    } catch (error) {
      debugPrint('[creator-roundtable] open asset failed: $error');
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法打开或保存该文件。')));
      }
    }
  }

  Future<void> _openAssetInBrowser(File file) async {
    try {
      final opened = Platform.isMacOS
          ? (await Process.run('/usr/bin/open', [file.path])).exitCode == 0
          : await launchUrl(file.uri, mode: LaunchMode.externalApplication);
      if (opened) return;
    } catch (_) {
      // Fall through to the error feedback for either platform.
    }
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('无法在浏览器打开该网页。')));
    }
  }

  Future<void> _showFilePreview(AttachmentPreviewTarget target,
          {VoidCallback? onOpenExternal}) =>
      showRoundtableDialog<void>(
        context: context,
        builder: (context) => Dialog(
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          child: SizedBox(
            width: 960,
            height: 690,
            child: AttachmentPreviewPanel(
              target: target,
              useStandardCloseButton: true,
              trailingInset: 0,
              onOpenExternal: onOpenExternal,
              onClose: () => Navigator.of(context).pop(),
            ),
          ),
        ),
      );

  Widget _empty(
          {required IconData icon,
          required String title,
          required String body,
          Widget? action}) =>
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon,
                size: 52,
                color: Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(height: 18),
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(body,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
            if (action != null) ...[const SizedBox(height: 20), action],
          ]),
        ),
      );
}

class _CreatorWorkTitle extends StatefulWidget {
  const _CreatorWorkTitle({super.key, required this.title});

  final String title;

  @override
  State<_CreatorWorkTitle> createState() => _CreatorWorkTitleState();
}

class _CreatorWorkTitleState extends State<_CreatorWorkTitle> {
  static const _collapsedLines = 2;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final style = DefaultTextStyle.of(context).style.merge(
          theme.textTheme.titleMedium?.copyWith(
            fontSize: 16,
            height: 1.48,
            fontWeight: FontWeight.w700,
            color: dark ? theme.colorScheme.onSurface : RoundtablePalette.ink,
          ),
        );
    return LayoutBuilder(builder: (context, constraints) {
      final painter = TextPainter(
        text: TextSpan(text: widget.title, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
        maxLines: _collapsedLines,
        ellipsis: '…',
      )..layout(maxWidth: constraints.maxWidth);
      final canExpand = painter.didExceedMaxLines;
      painter.dispose();
      final expanded = canExpand && _expanded;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AnimatedSize(
            duration: uiCollapsibleDuration,
            curve: uiCollapsibleCurve,
            alignment: Alignment.topLeft,
            child: Text(
              widget.title,
              style: style,
              maxLines: expanded ? null : _collapsedLines,
              overflow: expanded ? TextOverflow.visible : TextOverflow.ellipsis,
              softWrap: true,
            ),
          ),
          if (canExpand) ...[
            const SizedBox(height: 6),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: RoundtablePalette.accent,
                backgroundColor: Colors.transparent,
                shadowColor: Colors.transparent,
                elevation: 0,
                side: BorderSide.none,
                minimumSize: const Size(0, 24),
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
                textStyle: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ).copyWith(
                overlayColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.hovered) ||
                      states.contains(WidgetState.pressed) ||
                      states.contains(WidgetState.focused)) {
                    return RoundtablePalette.accent.withValues(alpha: .08);
                  }
                  return Colors.transparent;
                }),
              ),
              onPressed: () => setState(() => _expanded = !expanded),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(expanded ? '收起' : '展开全文'),
                  const SizedBox(width: 3),
                  UiCollapsibleChevron(
                    expanded: expanded,
                    size: 11,
                    color: RoundtablePalette.accent,
                  ),
                ],
              ),
            ),
          ],
        ],
      );
    });
  }
}

class _CreatorInlineMedia extends StatefulWidget {
  const _CreatorInlineMedia({
    super.key,
    required this.title,
    required this.name,
    required this.audio,
    required this.read,
    required this.onClose,
    this.showHeader = true,
    this.showFooterActions = false,
    this.footerLeading,
  });

  final String title;
  final String name;
  final bool audio;
  final Future<File> Function(String) read;
  final VoidCallback onClose;
  final bool showHeader;
  final bool showFooterActions;
  final Widget? footerLeading;

  @override
  State<_CreatorInlineMedia> createState() => _CreatorInlineMediaState();
}

class _CreatorInlineMediaState extends State<_CreatorInlineMedia> {
  late final _target = _load();

  Future<AttachmentPreviewTarget> _load() async {
    final file = await widget.read(widget.name);
    if (!await file.exists()) throw StateError('作品媒体文件缺失');
    final extension = widget.name.split('.').last.toLowerCase();
    final mime = switch (extension) {
      'm4a' => 'audio/mp4',
      'mov' => 'video/quicktime',
      _ => 'video/mp4',
    };
    return AttachmentPreviewTarget(
      url: file.uri.toString(),
      name: '${widget.title}.$extension',
      mime: mime,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, layout) => SizedBox(
          height: widget.audio
              ? (widget.showFooterActions ? 176 : 180)
              : (layout.maxWidth * 9 / 16 +
                      (widget.showHeader || widget.showFooterActions ? 38 : 0))
                  .clamp(220.0, 500.0),
          child: FutureBuilder(
            future: _target,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: Text(
                    (widget.showHeader || widget.showFooterActions)
                        ? '本机媒体不可播放，可打开原作品或查看逐字稿。'
                        : '本机${widget.audio ? '音频' : '视频'}暂不可播放，可点击「打开原地址」查看。',
                  ),
                );
              }
              final target = snapshot.data;
              if (target == null) {
                return const Center(child: CupertinoActivityIndicator());
              }
              if (widget.showFooterActions) {
                return NativeMediaPlayerPanel(
                  target: target,
                  audio: widget.audio,
                  showHeader: false,
                  showFooterActions: true,
                  footerLeading: widget.footerLeading,
                  mediaBorderRadius: BorderRadius.circular(8),
                  useStandardCloseButton: true,
                  onClose: widget.onClose,
                );
              }
              return ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: NativeMediaPlayerPanel(
                  target: target,
                  audio: widget.audio,
                  showHeader: widget.showHeader,
                  showIdentity: false,
                  useStandardCloseButton: true,
                  onClose: widget.onClose,
                ),
              );
            },
          ),
        ),
      );
}

typedef _CreatorSyncRequest = ({int? latest, String cookie});

int? _syncLatest(LocalRow pending) =>
    (jsonDecode(pending['request_payload'] as String) as Map)['latest'] as int?;

Map<String, dynamic>? _syncCheckpoint(LocalRow pending) {
  final value =
      jsonDecode(pending['result_payload'] as String) as Map<String, dynamic>;
  return value.isEmpty ? null : value;
}

String _clockNow() {
  final now = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
}

typedef _CreatorRailJobs = ({
  LocalRow? expert,
  LocalRow? task,
  LocalRow? pendingSync,
  LocalRow? pendingImport
});

String _importStatusLabel(LocalRow job) => switch (job['status']) {
      'paused' => '已暂停',
      'interrupted' => '已中断',
      _ => '处理未完成',
    };

bool _isDistillModelSetupError(String message) =>
    message.contains('所选模型已停用') ||
    message.contains('启用可用模型') ||
    message.contains('填写模型 API Key');

CreatorImportStage _importStage(Object? stage) => switch (stage) {
      'downloading' => CreatorImportStage.downloading,
      'transcribing' => CreatorImportStage.transcribing,
      'analyzing' => CreatorImportStage.analyzing,
      _ => CreatorImportStage.saving,
    };

class _CreatorImportRun {
  final status = ValueNotifier<CreatorImportStatus>((
    stage: CreatorImportStage.saving,
    activeStage: CreatorImportStage.saving,
    started: const {CreatorImportStage.saving},
    message: '',
    creatorId: null,
    workCount: null,
    mediaSummary: null,
    portrait: null,
    canResume: false,
    needsModel: false,
  ));
  CancelToken cancel = CancelToken();
  Future<void> processing = Future<void>.value();
  bool pauseRequested = false;
  bool dialogOpen = false;

  void reset(CreatorImportStage stage, String? id, bool resume) {
    cancel = CancelToken();
    pauseRequested = false;
    status.value = (
      stage: stage,
      activeStage: stage,
      started: {
        for (final step in CreatorImportStage.values)
          if (step.index <= stage.index) step
      },
      message: resume ? '正在读取已保存的进度…' : '正在保存选定范围内的作品…',
      creatorId: id,
      workCount: resume ? status.value.workCount : null,
      mediaSummary: resume ? status.value.mediaSummary : null,
      portrait: resume ? status.value.portrait : null,
      canResume: false,
      needsModel: false,
    );
  }

  void pause() {
    if (!status.value.stage.inProgress || pauseRequested) return;
    pauseRequested = true;
    update(CreatorImportStage.pausing, message: '正在暂停…');
    cancel.cancel();
  }

  void update(CreatorImportStage stage,
      {String? message,
      String? creatorId,
      int? workCount,
      String? mediaSummary,
      CreatorImportPortraitStatus? portrait,
      bool? canResume,
      bool? needsModel}) {
    final previous = status.value;
    final activeStage = stage.isStep ? stage : previous.activeStage;
    status.value = (
      stage: stage,
      activeStage: activeStage,
      started: {...previous.started, activeStage},
      message: message ?? previous.message,
      creatorId: creatorId ?? previous.creatorId,
      workCount: workCount ?? previous.workCount,
      mediaSummary: mediaSummary ?? previous.mediaSummary,
      portrait: portrait ?? previous.portrait,
      canResume: canResume ?? previous.canResume,
      needsModel: needsModel ?? previous.needsModel,
    );
  }

  void updatePortrait(CreatorTaskState state, String message) =>
      update(status.value.stage, portrait: (state: state, message: message));
}

class _CreatorMediaActivity {
  _CreatorMediaActivity({this.archive});

  String? archive;
  String? transcription;
  String? transcriptionCount;
  String? restored;
  int archiveTotal = 0;
  int archiveProcessed = 0;
  bool archiveDone = false;
  double? transcriptionProgress;

  String get archiveCount => '下载归档 $archiveProcessed / $archiveTotal 条';
  String? get pauseSummary {
    final counts = [
      if (!archiveDone && archiveTotal > 0) archiveCount,
      if (transcriptionCount case final count?) count,
    ];
    return counts.isEmpty ? null : counts.join(' · ');
  }
  double get progress => archiveDone
      ? transcriptionProgress ?? 0.0
      : archiveTotal == 0 ? 0.0 : archiveProcessed / archiveTotal;

  void finishArchiving() {
    if (archive != null && archiveTotal > 0) archive = archiveCount;
    archiveDone = true;
  }
}

class _CreatorSyncRun extends ChangeNotifier {
  _CreatorSyncRun(this.adapter, {required this.latest}) {
    logs.add(CreatorSyncLogEntry(
      time: _clockNow(),
      tag: '连接',
      text: status,
      state: CreatorSyncLogState.active,
    ));
  }

  static const cancelledMessage = '同步已取消，可重新打开后继续。';
  static const _maxLogEntries = 200;
  final DouyinCreatorService adapter;
  final int? latest;
  final _cancelledSignal = Completer<void>();
  Future<void> get cancelledFuture => _cancelledSignal.future;
  String status = '正在检查所选同步范围…';
  bool cancelled = false;
  bool saving = false;
  bool finished = false;
  bool failed = false;
  int pages = 0;
  int works = 0;
  String? savedSummary, mediaSummary;
  _CreatorMediaActivity? mediaActivity;
  final List<CreatorSyncLogEntry> logs = [];

  void _appendLog(String tag, String text, CreatorSyncLogState state) {
    appendCreatorSyncLogEntry(
      logs,
      time: _clockNow(),
      tag: tag,
      text: text,
      state: state,
      maxEntries: _maxLogEntries,
    );
  }

  void recordExternalLog(String tag, String text, CreatorSyncLogState state) {
    appendCreatorSyncLogEntry(
      logs,
      time: _clockNow(),
      tag: tag,
      text: text,
      state: state,
      maxEntries: _maxLogEntries,
    );
    notifyListeners();
  }

  void refreshMediaProgress() => notifyListeners();

  void recordCheckpoint(Map<String, Object?>? checkpoint) {
    pages = (checkpoint?['cursors'] as List?)?.length ?? 0;
    works = (checkpoint?['works'] as Map?)?.length ?? 0;
    if (works > 0) {
      _appendLog(
        '扫描',
        '已读取 $pages 页，累计发现 $works 条作品',
        CreatorSyncLogState.active,
      );
    }
    notifyListeners();
  }

  void update(String message) {
    status = message;
    final tag = message.contains('休眠') || message.contains('防风控')
        ? '限速'
        : message.contains('保存') || message.contains('落库')
            ? '保存'
            : message.contains('转写') || message.contains('归档')
                ? '转写'
                : message.contains('知识') || message.contains('蒸馏')
                    ? '蒸馏'
                    : message.contains('取消')
                        ? '取消'
                        : '同步';
    _appendLog(
      tag,
      message,
      finished
          ? (failed ? CreatorSyncLogState.error : CreatorSyncLogState.done)
          : CreatorSyncLogState.active,
    );
    notifyListeners();
  }

  void finish(String message, {bool failed = false}) {
    finished = true;
    this.failed = failed;
    status = message;
    _appendLog(
      failed ? '错误' : '完成',
      message,
      failed ? CreatorSyncLogState.error : CreatorSyncLogState.done,
    );
    notifyListeners();
  }

  void cancel() {
    if (saving || cancelled || finished) return;
    cancelled = true;
    if (!_cancelledSignal.isCompleted) _cancelledSignal.complete();
    update('正在取消同步…');
    adapter.close();
  }

  void checkActive() {
    if (cancelled) throw const DouyinCreatorException(cancelledMessage);
  }
}

typedef _CreatorSyncFailure = ({
  String message,
  bool requiresLogin,
  int? latest
});

class _SyncCreatorDialog extends ConsumerStatefulWidget {
  const _SyncCreatorDialog({
    required this.title,
    required this.pending,
    required this.initialRun,
    required this.initialFailure,
    required this.onStart,
    required this.onCancel,
    required this.onFailure,
  });
  final String title;
  final _CreatorSyncFailure? initialFailure;
  final ValueChanged<_CreatorSyncFailure> onFailure;
  final LocalRow? pending;
  final _CreatorSyncRun? initialRun;
  final _CreatorSyncRun Function(_CreatorSyncRequest) onStart;
  final ValueChanged<_CreatorSyncRun> onCancel;

  @override
  ConsumerState<_SyncCreatorDialog> createState() => _SyncCreatorDialogState();
}

class _SyncCreatorDialogState extends ConsumerState<_SyncCreatorDialog> {
  late final TextEditingController _limit;
  late bool _all;
  bool _checking = false;
  _CreatorSyncRun? _run;
  bool _requiresLogin = false;
  String? _error;

  bool _sameScope(int? latest) {
    final pending = widget.pending;
    return pending != null && latest == _syncLatest(pending);
  }

  @override
  void initState() {
    super.initState();
    _run = widget.initialRun;
    final failure = widget.initialFailure;
    final pending = widget.pending;
    final latest = failure != null
        ? failure.latest
        : (pending == null ? null : _syncLatest(pending));
    _all = latest == null;
    _limit = TextEditingController(text: '${latest ?? 20}');
    _error = failure?.message ?? pending?['error'] as String?;
    _requiresLogin = failure?.requiresLogin ?? false;
  }

  Future<void> _confirm() async {
    if (_checking) return;
    final latest = _all ? null : int.tryParse(_limit.text.trim());
    if (!_all && (latest == null || latest < 1)) {
      setState(() => _error = '请输入大于 0 的作品数量。');
      return;
    }
    setState(() => _checking = true);
    try {
      final cookie = await ref.read(creatorDouyinSessionProvider)();
      if (!mounted) return;
      if (cookie.isEmpty) {
        const message = '请先重新连接抖音账号。';
        setState(() {
          _error = message;
          _requiresLogin = true;
        });
        widget
            .onFailure((message: message, requiresLogin: true, latest: latest));
        return;
      }
      final run = widget.onStart((latest: latest, cookie: cookie));
      setState(() => _run = run);
    } catch (_) {
      if (mounted) setState(() => _error = '无法读取抖音登录状态，请重试。');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  void dispose() {
    _limit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_run case final run?) return _progressDialog(context, run);
    final scheme = Theme.of(context).colorScheme;
    void close() => Navigator.pop(context);
    final latest = _all ? null : int.tryParse(_limit.text.trim());
    final pending = widget.pending;
    final checkpoint = pending == null ? null : _syncCheckpoint(pending);
    final canContinue =
        (_all || latest != null) && _sameScope(latest) && checkpoint != null;
    return PopScope(
      canPop: !_checking,
      child: UiContentDialog(
        size: UiDialogSize.compact,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              UiSheetHeader(
                showCloseTooltip: false,
                title: widget.title,
                onClose: close,
                closeEnabled: !_checking,
              ),
              const Divider(height: 20),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: RoundtablePalette.inputFill,
                  border: Border.all(color: RoundtablePalette.line),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: RadioGroup<bool>(
                    groupValue: _all,
                    onChanged: (value) {
                      if (_checking || value == null) return;
                      setState(() {
                        _all = value;
                        if (!_requiresLogin) _error = null;
                      });
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 5, 0, 1),
                          child: Row(
                            children: [
                              const Text(
                                '同步范围',
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(width: 6),
                              Tooltip(
                                message: '按发布时间从新到旧选取作品，跳过已导入的作品。'
                                    '更新专家时，所选模型会收到作品内容及已有图谱的规则摘要。',
                                child: Icon(
                                  CupertinoIcons.info_circle,
                                  size: 14,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        RadioListTile<bool>(
                          value: true,
                          enabled: !_checking,
                          dense: true,
                          title: const Text('全部作品'),
                        ),
                        RadioListTile<bool>(
                          value: false,
                          enabled: !_checking,
                          dense: true,
                          title: const Text('最新作品'),
                        ),
                        if (!_all)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
                            child: TextField(
                              key: const ValueKey('roundtable-sync-quantity'),
                              controller: _limit,
                              enabled: !_checking,
                              onChanged: (_) => setState(() {}),
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly
                              ],
                              keyboardType: TextInputType.number,
                              decoration:
                                  const InputDecoration(labelText: '同步作品数量'),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (canContinue)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                      '已读取 ${(checkpoint['cursors'] as List).length} 页，继续时会保留原同步范围。'),
                ),
              if (_checking)
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: Text('正在检查抖音登录状态…'),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(_error!, style: TextStyle(color: scheme.error)),
                ),
              const Divider(height: 20),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.end,
                children: [
                  if (_requiresLogin)
                    TextButton(
                      style: roundtableTextControlStyle,
                      onPressed: _checking
                          ? null
                          : () => showRoundtableDialog<void>(
                                context: context,
                                builder: (_) => const _AddDouyinCreatorDialog(
                                    channelOnly: true, resumeSync: true),
                              ),
                      child: const Text('重新连接抖音'),
                    ),
                  TextButton(
                      style: roundtableTextControlStyle,
                      onPressed: _checking ? null : close,
                      child: const Text('取消')),
                  FilledButton(
                      style: roundtableTextControlStyle,
                      onPressed: _checking ? null : _confirm,
                      child: Text(canContinue ? '继续上次同步' : '开始同步')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _progressDialog(BuildContext context, _CreatorSyncRun run) {
    void close() => Navigator.pop(context);
    return ListenableBuilder(
      listenable: run,
      builder: (context, _) {
        final isError = run.failed && !run.cancelled;
        final isDone = run.finished && !run.failed;
        final dotColor = isError
            ? Theme.of(context).colorScheme.error
            : isDone
                ? const Color(0xFF0E9F6E)
                : RoundtablePalette.accent;
        final activity = run.mediaActivity;
        final progress = activity != null
            ? activity.progress
            : run.finished ? 1.0 : (0.18 + run.pages * 0.14).clamp(0.18, 0.86);
        return UiContentDialog(
          key: const ValueKey('roundtable-sync-progress'),
          size: UiDialogSize.compact,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                UiSheetHeader(
                    showCloseTooltip: false, title: '同步进度', onClose: close),
                const Divider(height: 20),
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        (activity?.archiveDone == true ? activity?.transcription : null) ??
                            activity?.archive ?? activity?.transcription ?? run.status,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: isError
                              ? Theme.of(context).colorScheme.error
                              : RoundtablePalette.ink,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 5,
                    backgroundColor: RoundtablePalette.selected,
                    valueColor: AlwaysStoppedAnimation<Color>(dotColor),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: RoundtablePalette.inputFill,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: RoundtablePalette.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (run.latest case final count?) ...[
                        Text(
                          '本次最多同步 $count 条作品',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: RoundtablePalette.secondary,
                          ),
                        ),
                        const SizedBox(height: 4),
                      ],
                      Text(
                        '已核对 ${run.pages} 页 · 已读取 ${run.works} 条作品',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: RoundtablePalette.ink,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (activity?.transcription case final message?
                          when activity?.archive != null) ...[
                        const SizedBox(height: 4),
                        Text(message),
                      ],
                      if (run.savedSummary case final summary?) ...[
                        const SizedBox(height: 4),
                        Text(
                          summary,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: RoundtablePalette.secondary,
                          ),
                        ),
                      ],
                      if (_visibleMediaSummary(run.mediaSummary)
                          case final summary?) ...[
                        const SizedBox(height: 4),
                        Text(
                          summary,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: RoundtablePalette.secondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const Divider(height: 22),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (!run.finished && run.savedSummary == null)
                      TextButton(
                        style: roundtableTextControlStyle,
                        onPressed: run.saving || run.cancelled
                            ? null
                            : () => widget.onCancel(run),
                        child: const Text('取消同步'),
                      ),
                    FilledButton(
                      style: roundtableTextControlStyle,
                      onPressed: close,
                      child: Text(
                          run.finished ? (run.failed ? '关闭' : '完成') : '后台继续'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _AddDouyinCreatorDialog extends ConsumerStatefulWidget {
  const _AddDouyinCreatorDialog(
      {this.channelOnly = false,
      this.resumeSync = false,
      this.distill = false,
      this.store});
  final bool channelOnly;
  final bool resumeSync;
  final bool distill;
  final LocalWorkspaceStore? store;

  @override
  ConsumerState<_AddDouyinCreatorDialog> createState() =>
      _AddDouyinCreatorDialogState();
}

enum _DouyinAuthorizationStep {
  introduction('抖音授权说明'),
  scan('连接抖音账号'),
  scope('确认授权范围'),
  done('抖音授权成功');

  const _DouyinAuthorizationStep(this.label);
  final String label;
}

class _DouyinAuthorizationDialog extends StatefulWidget {
  const _DouyinAuthorizationDialog({required this.priorSession});
  final String priorSession;

  @override
  State<_DouyinAuthorizationDialog> createState() =>
      _DouyinAuthorizationDialogState();
}

class _DouyinAuthorizationDialogState
    extends State<_DouyinAuthorizationDialog> {
  static final _home = WebUri('https://www.douyin.com/');
  static final _identifier = RegExp(r'(?:^|;\s*)sessionid(?:_ss)?=([^;]+)');

  late final Set<String> _previous = _identifiers(widget.priorSession);
  var _step = _DouyinAuthorizationStep.introduction;
  Timer? _poll;
  bool _checking = false;
  String? _error;

  Set<String> _identifiers(String cookie) =>
      _identifier.allMatches(cookie).map((match) => match.group(1)!).toSet();

  bool _hasNewLogin(String cookie) =>
      _identifiers(cookie).difference(_previous).isNotEmpty;

  void _showStep(_DouyinAuthorizationStep step) {
    _poll?.cancel();
    setState(() {
      _step = step;
      _error = null;
    });
    if (step == _DouyinAuthorizationStep.scan) {
      _poll = Timer.periodic(
          const Duration(seconds: 2), (_) => unawaited(_checkScan()));
    }
  }

  Future<void> _checkScan() async {
    if (_checking || _step != _DouyinAuthorizationStep.scan) return;
    _checking = true;
    try {
      final cookie = await _douyinLoginCookie();
      if (mounted &&
          _step == _DouyinAuthorizationStep.scan &&
          _hasNewLogin(cookie)) {
        _showStep(_DouyinAuthorizationStep.scope);
      }
    } on PlatformException {
      if (mounted) setState(() => _error = '无法读取抖音登录状态，请稍后重试。');
    } on MissingPluginException {
      _poll?.cancel();
      if (mounted) setState(() => _error = '当前环境无法读取抖音登录状态。');
    } finally {
      _checking = false;
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final scan = _step == _DouyinAuthorizationStep.scan;
    return UiContentDialog(
      size: scan ? UiDialogSize.wide : UiDialogSize.compact,
      maxHeight: 820,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            UiSheetHeader(
                showCloseTooltip: false,
                title: _step.label,
                onClose: () => Navigator.of(context).pop(false)),
            const Divider(height: 19),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (index, label) in const [
                  '授权说明',
                  '连接账号',
                  '确认范围',
                  '授权完成',
                ].indexed)
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: 20,
                      height: 20,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: index == _step.index
                            ? RoundtablePalette.accent
                            : index < _step.index
                                ? RoundtablePalette.soft
                                : RoundtablePalette.inputFill,
                        border: index == _step.index
                            ? null
                            : Border.all(
                                color: index < _step.index
                                    ? RoundtablePalette.softLine
                                    : RoundtablePalette.line,
                              ),
                      ),
                      child: index < _step.index
                          ? const Icon(
                              CupertinoIcons.check_mark,
                              size: 11,
                              color: RoundtablePalette.accent,
                            )
                          : Text(
                              '${index + 1}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: index == _step.index
                                    ? Colors.white
                                    : RoundtablePalette.muted,
                              ),
                            ),
                    ),
                    const SizedBox(width: 5),
                    Text(label,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: index == _step.index
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: index == _step.index
                              ? RoundtablePalette.accent
                              : index < _step.index
                                  ? RoundtablePalette.ink
                                  : RoundtablePalette.muted,
                        )),
                  ]),
              ],
            ),
            const SizedBox(height: 18),
            switch (_step) {
              _DouyinAuthorizationStep.introduction => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('连接你的抖音账号', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 8),
                    const Text('连接后，博主圆桌可读取公开博主资料及你在抖音有权查看的作品，用于导入和同步。'),
                    const SizedBox(height: 10),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: RoundtablePalette.soft,
                        border: Border.all(color: RoundtablePalette.softLine),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Padding(
                        padding:
                            EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        child: Text(
                          '请在抖音 App 扫码确认。登录状态仅保存在本机。',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: RoundtablePalette.selectedInk,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              _DouyinAuthorizationStep.scan => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('在手机抖音中确认登录', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 6),
                    Text(_previous.isEmpty
                        ? '在抖音网页选择登录，用手机抖音扫码并确认。'
                        : '如网页仍显示已登录，请先在抖音网页退出，再用手机扫码登录。'),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: (MediaQuery.sizeOf(context).height * .58)
                          .clamp(230.0, 540.0),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: InAppWebView(
                          initialUrlRequest: URLRequest(url: _home),
                          initialSettings: InAppWebViewSettings(
                              userAgent: DouyinCreatorService.userAgent,
                              useShouldOverrideUrlLoading: true,
                              mediaPlaybackRequiresUserGesture: true),
                          shouldOverrideUrlLoading: (_, action) async {
                            final uri = action.request.url;
                            final host = uri?.host ?? '';
                            return uri?.scheme == 'https' &&
                                    (host == 'douyin.com' ||
                                        host.endsWith('.douyin.com') ||
                                        host.endsWith('.iesdouyin.com'))
                                ? NavigationActionPolicy.ALLOW
                                : NavigationActionPolicy.CANCEL;
                          },
                          onLoadStop: (controller, _) {
                            assert(() {
                              CreatorRoundtablePage.debugOnLoginPageLoaded
                                  ?.call(controller);
                              return true;
                            }());
                            unawaited(_checkScan());
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              _DouyinAuthorizationStep.scope => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('确认账号与授权范围', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 8),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: Color.alphaBlend(
                            scheme.primary.withValues(alpha: .065),
                            scheme.surface),
                        border: Border.all(
                            color: scheme.primary.withValues(alpha: .1)),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Row(children: [
                          Image.asset(
                            ClientAssets.path(
                                'assets/images/creator_roundtable_douyin.png'),
                            width: 32,
                            height: 32,
                            excludeFromSemantics: true,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                              child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('抖音账号', style: theme.textTheme.titleSmall),
                              Text('已检测到网页登录',
                                  style: theme.textTheme.labelMedium),
                            ],
                          )),
                        ]),
                      ),
                    ),
                    const SizedBox(height: 9),
                    const Text('• 读取公开博主资料'),
                    const Text('• 读取当前账号可查看的作品及列表'),
                    const SizedBox(height: 8),
                    Text('可在渠道设置中断开。', style: theme.textTheme.bodySmall),
                  ],
                ),
              _DouyinAuthorizationStep.done => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Column(
                    children: [
                      CircleAvatar(
                        backgroundColor: const Color(0xFFE2F6EC),
                        foregroundColor: const Color(0xFF188750),
                        child: const Icon(Icons.check),
                      ),
                      const SizedBox(height: 10),
                      Text('抖音已连接', style: theme.textTheme.titleSmall),
                      const SizedBox(height: 6),
                      const Text('可继续添加博主，或回到作品同步。'),
                    ],
                  ),
                ),
            },
            if (_error case final message?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(message, style: TextStyle(color: scheme.error)),
              ),
            const Divider(height: 22),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(spacing: 8, children: [
                if (_step == _DouyinAuthorizationStep.introduction)
                  TextButton(
                      style: roundtableCreatorActionStyle,
                      onPressed: () => Navigator.of(context).pop(false),
                      child: const Text('取消')),
                if (scan || _step == _DouyinAuthorizationStep.scope)
                  TextButton(
                      style: roundtableCreatorActionStyle,
                      onPressed: () => _showStep(
                          _DouyinAuthorizationStep.values[_step.index - 1]),
                      child: const Text('上一步')),
                if (_step == _DouyinAuthorizationStep.introduction)
                  FilledButton(
                      style: roundtableCreatorActionStyle,
                      onPressed: () => _showStep(_DouyinAuthorizationStep.scan),
                      child: const Text('前往授权')),
                if (_step == _DouyinAuthorizationStep.scope)
                  FilledButton(
                      style: roundtableCreatorActionStyle,
                      onPressed: () => _showStep(_DouyinAuthorizationStep.done),
                      child: const Text('确认范围')),
                if (_step == _DouyinAuthorizationStep.done)
                  FilledButton(
                      style: roundtableCreatorActionStyle,
                      key: const ValueKey(
                          'roundtable-douyin-authorization-done'),
                      onPressed: () => Navigator.of(context).pop(true),
                      child: const Text('完成')),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddDouyinCreatorDialogState
    extends ConsumerState<_AddDouyinCreatorDialog> {
  final _link = TextEditingController();
  late final DouyinCreatorService _service;
  final _home = WebUri('https://www.douyin.com/');
  bool _busy = false;
  bool _checkingCookie = true;
  bool _showAllPreviewWorks = false;
  String _cookie = '';
  DouyinReadStep? _readStep;
  DouyinReadStep? _setupStep;
  bool? _showSetupDetails;
  String? _readMessage;
  String? _error;
  Map<String, dynamic>? _result;
  LocalRow? _existingCreator;
  ({int pages, int works})? _resumableSync;

  @override
  void initState() {
    super.initState();
    _service = ref.read(creatorDouyinAdapterProvider)();
    unawaited(_readCookies());
  }

  Future<void> _readCookies() async {
    try {
      final cookie = await ref.read(creatorDouyinSessionProvider)();
      if (mounted) {
        setState(() => _cookie = cookie);
      }
    } on MissingPluginException {
      if (mounted) setState(() => _error = '当前环境无法读取抖音登录状态。');
    } on PlatformException {
      if (mounted) setState(() => _error = '无法读取应用内抖音登录状态。');
    } finally {
      if (mounted && _checkingCookie) {
        setState(() => _checkingCookie = false);
      }
    }
  }

  Future<void> _disconnectChannel() async {
    final manager = CookieManager.instance();
    try {
      final cookies = await manager.getCookies(url: _home);
      for (final cookie in cookies) {
        final domain = (cookie.domain ?? '').replaceFirst(RegExp(r'^\.'), '');
        if (domain == 'douyin.com' || domain.endsWith('.douyin.com')) {
          await manager.deleteCookie(
              url: _home,
              name: cookie.name,
              domain: cookie.domain,
              path: cookie.path ?? '/');
        }
      }
      await _readCookies();
      if (mounted && _cookie.isNotEmpty) {
        setState(() => _error = '仍可读取抖音登录状态，请关闭授权页后重试。');
      }
    } catch (_) {
      if (mounted) setState(() => _error = '无法断开抖音，请稍后重试。');
    }
  }

  Future<bool> _authorize({required bool renew}) async {
    final prior = renew ? _cookie : '';
    final connected = await showRoundtableDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DouyinAuthorizationDialog(priorSession: prior),
    );
    if (!mounted) return false;
    await _readCookies();
    if (!mounted || connected != true || _cookie.isEmpty) return false;
    if (widget.resumeSync) {
      Navigator.of(context).pop();
    }
    return true;
  }

  Future<void> _read() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _readStep = DouyinReadStep.checking;
      _setupStep = null;
      _showSetupDetails = null;
      _readMessage = null;
    });
    try {
      final link = DouyinCreatorService.normalizeLink(_link.text);
      await _readCookies();
      if (!mounted) return;
      if (_cookie.isEmpty) {
        await _authorizeForRead(renew: false);
        return;
      }
      final result = await _service.read(
        cookie: _cookie,
        link: link,
        onStatus: (step, message) {
          if (!mounted) return;
          setState(() {
            _readStep = step;
            _readMessage = message;
            if (step.index > DouyinReadStep.preparing.index &&
                step.index < DouyinReadStep.reading.index) {
              _setupStep = step;
            }
          });
        },
      );
      LocalRow? existingCreator;
      ({int pages, int works})? resumableSync;
      final store = widget.store;
      final authorId = '${result['author']?['id'] ?? ''}'.trim();
      if (store != null && authorId.isNotEmpty) {
        try {
          final profiles = await store.creatorProfiles();
          existingCreator = profiles
              .where((row) => '${row['source_account_id'] ?? ''}' == authorId)
              .firstOrNull;
          if (existingCreator != null && result['work'] == null) {
            final id = existingCreator['id'] as String;
            final pendingImport = await store.lastResumableCreatorImport(id);
            final pending = await store.lastResumableCreatorSyncJob(id);
            final checkpoint = pendingImport != null
                ? _syncCheckpoint(pendingImport)
                : pending != null && _syncLatest(pending) == null
                    ? _syncCheckpoint(pending)
                    : null;
            if (checkpoint != null &&
                checkpoint['author_id'] == authorId &&
                checkpoint['next_cursor'] is int) {
              resumableSync = (
                pages: (checkpoint['cursors'] as List?)?.length ?? 0,
                works: (checkpoint['works'] as Map?)?.length ?? 0,
              );
            }
          }
        } catch (_) {
          // Non-fatal: preview still works without existing-creator hint.
        }
      }
      if (mounted) {
        setState(() {
          _readStep = DouyinReadStep.reading;
          _result = result;
          _existingCreator = existingCreator;
          _resumableSync = resumableSync;
          _showAllPreviewWorks = false;
        });
      }
    } on DouyinCreatorException catch (error) {
      if (!mounted) return;
      if (error.requiresLogin) {
        await _authorizeForRead(renew: true);
      } else {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = '读取失败，请检查本机组件和网络。');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _authorizeForRead({required bool renew}) async {
    setState(() {
      _readStep = DouyinReadStep.checking;
      _readMessage = '请完成抖音授权。';
    });
    final authorized = await _authorize(renew: renew);
    if (!mounted) return;
    setState(() {
      if (authorized) {
        _error = null;
        _readMessage = '已授权，点击「读取作品」继续。';
      } else {
        _error = '请在应用窗口中登录抖音后再读取。';
      }
    });
  }

  Widget _readTimeline() {
    final current = _readStep!;
    final setup = _setupStep;
    final finished = !_busy &&
        _error == null &&
        current == DouyinReadStep.reading &&
        _result != null;
    final setupState = _readState(DouyinReadStep.preparing,
        until: DouyinReadStep.dependencies);
    final hasDetails = setup != null;
    final expanded = _showSetupDetails ??
        (setupState == CreatorTaskState.running ||
            setupState == CreatorTaskState.failed);
    final showDetails = expanded && hasDetails;
    return CreatorTaskTimeline(
      steps: [
        CreatorTaskStep(
          '检查链接和抖音登录状态',
          _readState(DouyinReadStep.checking),
          message: _timelineMessage(DouyinReadStep.checking),
        ),
        CreatorTaskStep(
          setupState == CreatorTaskState.done ? '抖音组件已就绪' : '准备抖音解析组件',
          setupState,
          message: current == DouyinReadStep.preparing ||
                  (setupState == CreatorTaskState.failed && !showDetails)
              ? _error ?? _readMessage
              : null,
          toggleDetails: hasDetails
              ? () => setState(() => _showSetupDetails = !expanded)
              : null,
          detailsExpanded: showDetails,
          details: hasDetails
              ? CreatorTaskTimeline(steps: [
                  for (final (step, label) in const [
                    (DouyinReadStep.installationTool, '安装工具'),
                    (DouyinReadStep.localEnvironment, '本机环境'),
                    (DouyinReadStep.dependencies, '抖音解析依赖'),
                  ])
                    CreatorTaskStep(
                      label,
                      _readState(step),
                      message: _timelineMessage(step),
                    ),
                ])
              : null,
        ),
        CreatorTaskStep(
          finished ? '已读取博主和作品' : '读取博主和作品',
          finished ? CreatorTaskState.done : _readState(DouyinReadStep.reading),
          message: finished ? null : _timelineMessage(DouyinReadStep.reading),
        ),
      ],
    );
  }

  CreatorTaskState _readState(DouyinReadStep step, {DouyinReadStep? until}) {
    final current = _readStep!.index;
    if (current < step.index) return CreatorTaskState.waiting;
    if (current > (until ?? step).index) return CreatorTaskState.done;
    if (_error != null) return CreatorTaskState.failed;
    return _busy ? CreatorTaskState.running : CreatorTaskState.paused;
  }

  String? _timelineMessage(DouyinReadStep step) =>
      _readStep == step ? _error ?? _readMessage : null;

  @override
  void dispose() {
    _service.close();
    _cookie = '';
    _link.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.channelOnly) return _channels();
    final result = _result;
    if (result == null) {
      return AlertDialog(
        alignment: const Alignment(0, -.37),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: UiSheetHeader(
          showCloseTooltip: false,
          title: '添加博主',
          onClose: () => Navigator.pop(context),
        ),
        scrollable: true,
        content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Flexible(child: Text('粘贴链接或分享文案 *')),
                    const SizedBox(width: 6),
                    Tooltip(
                      message: '粘贴单条视频时，仅导入该视频。',
                      child: Icon(
                        CupertinoIcons.info_circle,
                        size: 14,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                UiInputField(
                    key: const ValueKey('roundtable-add-link'),
                    controller: _link,
                    enabled: !_busy,
                    hintText: '粘贴抖音作品、博主主页链接或分享文本',
                    onSubmitted: (_) => _read()),
                if (_readStep != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: _readTimeline(),
                  ),
              ],
            )),
        actions: [
          TextButton(
              style: _creatorManagementActionStyle,
              onPressed: () => Navigator.pop(context),
              child: const Text('取消')),
          FilledButton(
              style: _creatorManagementActionStyle,
              onPressed: _busy ? null : _read,
              child: Text(_error != null && _readStep != DouyinReadStep.checking
                  ? '重试'
                  : '读取作品')),
        ],
      );
    }
    return UiContentDialog(
      size: UiDialogSize.standard,
      maxHeight: 680,
      child: Padding(
        key: const ValueKey('roundtable-import-preview-dialog'),
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            UiSheetHeader(
                showCloseTooltip: false,
                title: '添加博主',
                onClose: () => Navigator.of(context).pop()),
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Expanded(
                          child: Text(_cookie.isEmpty ? '尚未登录抖音' : '已登录抖音')),
                      TextButton(
                          style: _creatorManagementActionStyle,
                          onPressed: _busy
                              ? null
                              : () => _authorize(renew: _cookie.isNotEmpty),
                          child: Text(_cookie.isEmpty ? '去授权' : '重新授权')),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                          child: UiInputField(
                        key: const ValueKey('roundtable-add-link'),
                        controller: _link,
                        enabled: !_busy,
                        hintText: '粘贴抖音作品、博主主页链接或分享文本',
                        onSubmitted: (_) => _read(),
                        suffixIcon: IconButton(
                            style: roundtableIconControlStyle.copyWith(
                              shape: roundtableCreatorActionShape,
                            ),
                            tooltip: '粘贴',
                            onPressed: _busy
                                ? null
                                : () async {
                                    final data = await Clipboard.getData(
                                        Clipboard.kTextPlain);
                                    if (mounted && data?.text != null) {
                                      _link.text = data!.text!;
                                    }
                                  },
                            icon: const Icon(CupertinoIcons.doc_on_clipboard,
                                size: 18)),
                      )),
                      const SizedBox(width: 12),
                      FilledButton(
                          style: _creatorManagementActionStyle,
                          onPressed: _busy ? null : _read,
                          child: const Text('读取作品')),
                    ]),
                    if (_readStep != null)
                      if (_busy ||
                          _error != null ||
                          _readStep != DouyinReadStep.reading)
                        _readTimeline()
                      else
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: UiCollapsible(
                            headerPadding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 6),
                            contentPadding:
                                const EdgeInsets.fromLTRB(4, 2, 4, 2),
                            borderRadius: BorderRadius.circular(8),
                            chevronSize: 13,
                            chevronColor: RoundtablePalette.muted,
                            title: Text(
                              '查看读取进度',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: RoundtablePalette.secondary,
                                  ),
                            ),
                            child: _readTimeline(),
                          ),
                        ),
                    const SizedBox(height: 14),
                    _preview(result),
                  ],
                ),
              ),
            ),
            const Divider(height: 16),
            if (widget.distill)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  '开始后自动归档作品并生成专家。所选模型会收到作品内容和图谱规则摘要。',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                ),
              ),
            if (_existingCreator == null &&
                (result['author']?['avatar'] as String? ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '启用图片编辑模型后，公开头像可用于生成席位形象。',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                style: _creatorManagementActionStyle,
                onPressed:
                    _busy ? null : () => Navigator.of(context).pop(result),
                child: Text(widget.distill ? '开始蒸馏' : '添加到圆桌'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _channels() {
    final theme = Theme.of(context);
    final connected = _cookie.isNotEmpty;
    const channels = [
      ('抖音', 'douyin.png'),
      ('小红书', 'red.svg'),
      ('公众号', 'official.png'),
      ('视频号', 'channels.png'),
      ('哔哩哔哩', 'bilibili.svg'),
      ('微博', 'weibo.png'),
    ];
    return UiContentDialog(
      size: UiDialogSize.compact,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            UiSheetHeader(
                showCloseTooltip: false,
                title: '配置渠道',
                onClose: () => Navigator.pop(context)),
            const Divider(height: 16),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: channels.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final (name, file) = channels[index];
                  final asset = ClientAssets.path(
                      'assets/images/creator_roundtable_$file');
                  final available = index == 0;
                  final badge = available
                      ? (_checkingCookie
                          ? '检查中…'
                          : (connected ? '已授权' : '未授权'))
                      : '暂未开放';
                  const iconSize = 29.0;
                  final fallback = SizedBox.square(
                    dimension: iconSize,
                    child: Icon(
                      CupertinoIcons.link,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  );
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    minLeadingWidth: 24,
                    visualDensity: VisualDensity.compact,
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: file.endsWith('.svg')
                          ? SvgPicture.asset(
                              asset,
                              width: iconSize,
                              height: iconSize,
                              errorBuilder: (_, __, ___) => fallback,
                            )
                          : Image.asset(
                              asset,
                              width: iconSize,
                              height: iconSize,
                              errorBuilder: (_, __, ___) => fallback,
                            ),
                    ),
                    title: Text(name, style: theme.textTheme.titleSmall),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: available && connected
                                ? const Color(0xFFE5F5EB)
                                : RoundtablePalette.inputFill,
                            border: Border.all(
                              color: available && connected
                                  ? const Color(0xFFBCE6CC)
                                  : RoundtablePalette.line,
                            ),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 3),
                            child: Text(
                              badge,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: available && connected
                                    ? const Color(0xFF0E7A50)
                                    : RoundtablePalette.secondary,
                              ),
                            ),
                          ),
                        ),
                        if (available) ...[
                          const SizedBox(width: 8),
                          TextButton(
                            style: _creatorManagementActionStyle,
                            onPressed: _busy || _checkingCookie
                                ? null
                                : () => _authorize(renew: connected),
                            child: Text(connected ? '重新授权' : '去授权'),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
            if (_error != null)
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            const Divider(height: 16),
            Row(children: [
              if (connected)
                TextButton(
                    style: _creatorManagementActionStyle,
                    onPressed: _disconnectChannel,
                    child: const Text('断开抖音')),
              const Spacer(),
              FilledButton(
                  style: _creatorManagementActionStyle,
                  onPressed: () => Navigator.pop(context),
                  child: const Text('完成')),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _preview(Map<String, dynamic> result) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final author = result['author'] as Map;
    final name = '${author['name'] ?? ''}'.trim();
    final bio = '${author['bio'] ?? ''}'.trim();
    final work = result['work'] as Map?;
    final hasMoreProfileWorks = work == null && result['next_cursor'] is int;
    final totalAuthorWorks = (author['works'] as num?)?.toInt() ?? 0;
    final works = work == null
        ? (result['posts'] as List? ?? const []).whereType<Map>().toList()
        : [work];
    const previewLimit = 3;
    final initialWorks = works.take(previewLimit).toList();
    final extraWorks = works.length > previewLimit
        ? works.sublist(previewLimit)
        : const <Map>[];
    final formatNumber = MaterialLocalizations.of(context).formatDecimal;
    final stats = [
      if (author['followers'] case final num count)
        '${formatNumber(count.toInt())} 粉丝',
      if (author['works'] case final num count)
        '${formatNumber(count.toInt())} 个作品',
    ].join(' · ');
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            roundtableCreatorAvatar(
                {'name': name, 'avatar_url': author['avatar']}, 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          name.isEmpty ? '抖音博主' : name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (_existingCreator != null) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: RoundtablePalette.soft,
                            borderRadius: BorderRadius.circular(999),
                            border:
                                Border.all(color: RoundtablePalette.softLine),
                          ),
                          child: const Text(
                            '已在圆桌中',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: RoundtablePalette.accent,
                            ),
                          ),
                        ),
                      ],
                      if (bio.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Tooltip(
                          message: bio,
                          child: Icon(
                            CupertinoIcons.info_circle,
                            color: scheme.onSurfaceVariant,
                            size: 14,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (stats.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(stats, style: secondary),
                  ],
                ],
              ),
            ),
          ],
        ),
        if (_existingCreator != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: RoundtablePalette.soft,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: RoundtablePalette.softLine),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(
                    CupertinoIcons.info_circle,
                    size: 14,
                    color: RoundtablePalette.accent,
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    _resumableSync != null
                        ? '该博主已在圆桌中，检测到上次同步断点（已读 ${_resumableSync!.pages} 页 · ${_resumableSync!.works} 条），将自动从断点续拉剩余作品并增量蒸馏。'
                        : work == null
                            ? '该博主已在圆桌中，不会重复创建席位；将增量补充新作品并更新专家知识。'
                            : '该博主已在圆桌中，不会重复创建席位；将向该博主补充这条作品并增量更新知识。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: RoundtablePalette.selectedInk,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: RoundtablePalette.line),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              12,
              10,
              12,
              works.length > previewLimit ? 4 : 10,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '本次导入',
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      hasMoreProfileWorks
                          ? '全部公开作品（已预读 ${formatNumber(works.length)}${totalAuthorWorks > works.length ? ' / 共 ${formatNumber(totalAuthorWorks)}' : ''} 条）'
                          : '${formatNumber(works.length)} 条作品',
                      style: secondary,
                    ),
                  ],
                ),
                if (hasMoreProfileWorks)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(
                      '开始后将自动分页拉取全部作品并蒸馏，内置防风控随机休眠与断点续蒸，随时可后台继续。',
                      style: secondary?.copyWith(height: 1.4),
                    ),
                  ),
                if (initialWorks.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.only(top: 8, bottom: 1),
                    child: Divider(
                      height: 1,
                      thickness: 1,
                      color: RoundtablePalette.line,
                    ),
                  ),
                  for (final item in initialWorks)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: _previewWork(item),
                    ),
                  if (extraWorks.isNotEmpty)
                    UiAnimatedCollapse(
                      expanded: _showAllPreviewWorks,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final item in extraWorks)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: _previewWork(item),
                            ),
                        ],
                      ),
                    ),
                ],
                if (works.length > previewLimit) ...[
                  const SizedBox(height: 8),
                  const Divider(
                    height: 1,
                    thickness: 1,
                    color: RoundtablePalette.line,
                  ),
                  const SizedBox(height: 2),
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: RoundtablePalette.accent,
                      minimumSize: const Size(double.infinity, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    onPressed: () => setState(
                      () => _showAllPreviewWorks = !_showAllPreviewWorks,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _showAllPreviewWorks
                              ? '收起'
                              : '查看全部 ${works.length} 条',
                        ),
                        const SizedBox(width: 4),
                        UiCollapsibleChevron(
                          expanded: _showAllPreviewWorks,
                          size: 12.5,
                          color: RoundtablePalette.accent,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _previewWork(Map work) {
    final scheme = Theme.of(context).colorScheme;
    final title = '${work['title'] ?? ''}'.trim();
    final label = title.isEmpty ? '未命名作品' : title;
    final images = (work['images'] as List? ?? const []).whereType<String>();
    final cover = '${work['cover'] ?? ''}'.trim();
    final source = cover.isNotEmpty
        ? cover
        : images.firstWhere((url) => url.trim().isNotEmpty, orElse: () => '');
    const size = 40.0;
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Center(
        child: Icon(
          images.isNotEmpty
              ? CupertinoIcons.photo
              : CupertinoIcons.play_rectangle,
          color: scheme.onSurfaceVariant,
          size: 18,
        ),
      ),
    );
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(7),
          child: SizedBox.square(
            dimension: size,
            child: source.isEmpty
                ? placeholder
                : UiNetworkImage(
                    imageUrl: source,
                    width: size,
                    height: size,
                    httpHeaders: const {},
                    placeholderBuilder: (_, __) => placeholder,
                    errorBuilder: (_, __, ___) => placeholder,
                  ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13.5,
              height: 1.4,
              color: RoundtablePalette.ink,
            ),
          ),
        ),
      ],
    );
  }
}

class _StickyCreatorWorksLayout extends StatefulWidget {
  const _StickyCreatorWorksLayout({
    super.key,
    required this.syncCard,
    required this.listCard,
    required this.detailCard,
    this.detailKey,
  });

  final Widget syncCard;
  final Widget? listCard;
  final Widget detailCard;
  final Key? detailKey;

  @override
  State<_StickyCreatorWorksLayout> createState() =>
      _StickyCreatorWorksLayoutState();
}

class _StickyCreatorWorksLayoutState extends State<_StickyCreatorWorksLayout> {
  final _scrollController = ScrollController();
  final _syncKey = GlobalKey();
  final _listKey = GlobalKey();
  final _detailBoxKey = GlobalKey();
  final _stickyTop = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_updateSticky);
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateSticky());
  }

  @override
  void didUpdateWidget(covariant _StickyCreatorWorksLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateSticky());
  }

  @override
  void dispose() {
    _scrollController.removeListener(_updateSticky);
    _scrollController.dispose();
    _stickyTop.dispose();
    super.dispose();
  }

  void _updateSticky() {
    if (!mounted || !_scrollController.hasClients) return;
    final syncBox = _syncKey.currentContext?.findRenderObject() as RenderBox?;
    final listBox = _listKey.currentContext?.findRenderObject() as RenderBox?;
    final detailBox =
        _detailBoxKey.currentContext?.findRenderObject() as RenderBox?;
    if (syncBox == null ||
        listBox == null ||
        detailBox == null ||
        !syncBox.hasSize ||
        !listBox.hasSize ||
        !detailBox.hasSize) {
      if (_stickyTop.value != 0) _stickyTop.value = 0;
      return;
    }
    final splitTop = syncBox.size.height + 14.0;
    final maxSticky =
        math.max(0.0, listBox.size.height - detailBox.size.height);
    final next = (_scrollController.offset - splitTop).clamp(0.0, maxSticky);
    if ((next - _stickyTop.value).abs() > 0.5) {
      _stickyTop.value = next;
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, viewport) {
        final wide = widget.listCard != null && viewport.maxWidth >= 680;
        final detailMaxHeight = viewport.maxHeight.isFinite
            ? math.max(360.0, viewport.maxHeight - 16.0)
            : double.infinity;
        return SingleChildScrollView(
          key: const ValueKey('roundtable-works-scroll'),
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(0, 4, 0, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              KeyedSubtree(key: _syncKey, child: widget.syncCard),
              const SizedBox(height: 14),
              if (widget.listCard == null)
                widget.detailCard
              else if (!wide) ...[
                widget.listCard!,
                const SizedBox(height: 14),
                widget.detailCard,
              ] else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 300,
                      child: KeyedSubtree(
                        key: _listKey,
                        child: widget.listCard!,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: ValueListenableBuilder<double>(
                        valueListenable: _stickyTop,
                        child: ConstrainedBox(
                          key: _detailBoxKey,
                          constraints: BoxConstraints(
                            maxHeight: detailMaxHeight,
                          ),
                          child: SingleChildScrollView(
                            key: widget.detailKey,
                            child: widget.detailCard,
                          ),
                        ),
                        builder: (_, top, child) => Padding(
                          padding: EdgeInsets.only(top: top),
                          child: child,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}
