import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:zhiban_ui/zhiban_ui.dart';

import '../local_workspace/services/local_workspace_store.dart';
import 'creator_roundtable_chat.dart';
import 'services/creator_asset_workflow.dart';
import 'services/creator_expert_workflow.dart';
import 'services/creator_subtitles.dart';
import 'creator_roundtable_controls.dart';
import 'creator_roundtable_style.dart';

bool creatorAssetSnapshotMatchesCreator(
  String? sourceSnapshot,
  String creatorId, {
  bool exactSingle = false,
}) {
  if (sourceSnapshot == null || sourceSnapshot.isEmpty) return false;
  try {
    final decoded = jsonDecode(sourceSnapshot);
    if (decoded is! List) return false;
    final expertIds = decoded
        .whereType<Map>()
        .map((item) => item['expert_id'])
        .whereType<String>()
        .toSet();
    if (exactSingle) {
      return expertIds.length == 1 && expertIds.contains(creatorId);
    }
    return expertIds.contains(creatorId);
  } on FormatException {
    return false;
  }
}

Future<Directory> creatorAssetDirectory() async => Directory(
    '${(await getApplicationSupportDirectory()).path}/creator-assets');
final creatorAssetDirectoryProvider = Provider<Future<Directory> Function()>(
  (ref) => creatorAssetDirectory,
);

class CreatorAssetDialog extends ConsumerStatefulWidget {
  const CreatorAssetDialog({
    super.key,
    required this.kind,
    required this.experts,
    required this.store,
    required this.canGenerate,
    required this.resolveModel,
    this.resolveOriginalModel,
    this.scopedCreator,
  });

  final CreatorAssetKind kind;
  final List<LocalRow> experts;
  final LocalWorkspaceStore store;
  final bool canGenerate;
  final Future<RoundtableModel> Function(CancelToken) resolveModel;
  final Future<RoundtableModel> Function(Map<String, Object>, CancelToken)?
      resolveOriginalModel;
  final LocalRow? scopedCreator;

  @override
  ConsumerState<CreatorAssetDialog> createState() => _CreatorAssetDialogState();
}

typedef _AssetLogEntry = ({
  String time,
  String message,
  bool isError,
  bool isSuccess,
});

class _CreatorAssetDialogState extends ConsumerState<CreatorAssetDialog> {
  final _title = TextEditingController();
  final _logScroll = ScrollController();
  final List<_AssetLogEntry> _logs = [];
  String _autoTitle = '';
  late final String _titleTimestamp = _formatTitleTimestamp(DateTime.now());
  bool _titleEdited = false;
  bool _syncingAutoTitle = false;
  bool _failed = false;
  bool _logsExpanded = false;
  String? _failedJobId;
  List<String> _failedSections = const [];
  String? _failureSuggestion;
  bool _isReviewRejection = false;
  late final _selected =
      widget.experts.map((expert) => expert['id'] as String).toSet();
  CancelToken? _busy;
  String? _error, _status;
  late Future<LocalRow?> _resumable;

  static String _formatTitleTimestamp(DateTime now) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${now.year}${two(now.month)}${two(now.day)}_'
        '${two(now.hour)}${two(now.minute)}';
  }

  String _clockNow() {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  void _appendLog(
    String message, {
    String? status,
    bool isError = false,
    bool isSuccess = false,
  }) {
    if (!mounted) return;
    setState(() {
      if (status != null) _status = status;
      _logs.add((
        time: _clockNow(),
        message: message,
        isError: isError,
        isSuccess: isSuccess,
      ));
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_logScroll.hasClients) {
        _logScroll.jumpTo(_logScroll.position.maxScrollExtent);
      }
    });
  }

  Future<LocalRow?> _loadResumable() async {
    final job = await widget.store.lastResumableCreatorAssetJob(widget.kind.name);
    final scopedId = widget.scopedCreator?['id'] as String?;
    if (job == null || scopedId == null) return job;
    return creatorAssetSnapshotMatchesCreator(
      job['source_snapshot'] as String?,
      scopedId,
      exactSingle: true,
    )
        ? job
        : null;
  }

  @override
  void initState() {
    super.initState();
    _title.addListener(_onTitleChanged);
    _syncDefaultTitle();
    _resumable = _loadResumable();
  }

  void _onTitleChanged() {
    if (_syncingAutoTitle) return;
    _titleEdited = _title.text != _autoTitle;
  }

  String _defaultTitle() {
    final scoped = widget.scopedCreator;
    final List<String> names;
    if (scoped != null) {
      final rawName =
          '${widget.experts.firstOrNull?['name'] ?? scoped['name'] ?? ''}'
              .trim();
      names = rawName.isEmpty ? const [] : [rawName];
    } else {
      names = [
        for (final expert in widget.experts)
          if (_selected.contains(expert['id']))
            '${expert['name'] ?? ''}'.trim(),
      ].where((name) => name.isNotEmpty).toList();
    }
    if (names.isEmpty) return '';
    final formatted = switch (names.length) {
      1 => names.first,
      <= 3 => names.join('、'),
      _ => '${names.take(2).join('、')}等${names.length}位博主',
    }
        .replaceAll(RegExp(r'\s+'), '');
    final maxPrefixRunes = 80 - _titleTimestamp.length - 1;
    final prefix = formatted.runes.length <= maxPrefixRunes
        ? formatted
        : String.fromCharCodes(formatted.runes.take(maxPrefixRunes));
    return '${prefix}_$_titleTimestamp';
  }

  void _syncDefaultTitle() {
    if (_titleEdited) return;
    final next = _defaultTitle();
    _autoTitle = next;
    _syncingAutoTitle = true;
    _title.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    _syncingAutoTitle = false;
  }

  @override
  void dispose() {
    _busy?.cancel();
    _logScroll.dispose();
    _title.removeListener(_onTitleChanged);
    _title.dispose();
    super.dispose();
  }

  Future<void> _generate({LocalRow? retry}) async {
    if (_busy != null) return;
    if (retry == null && widget.experts.isEmpty) {
      final message = widget.scopedCreator != null
          ? '当前博主尚未完成知识蒸馏，请先在「博主作品」完成蒸馏。'
          : '当前还没有完成蒸馏的博主，请先完成博主蒸馏后再生成。';
      setState(() {
        _error = message;
        _failed = true;
        _logsExpanded = true;
        _failedSections = const [];
        _failureSuggestion = null;
        _isReviewRejection = false;
        _failedJobId = null;
        _logs.clear();
      });
      _appendLog('生成中断：$message', isError: true);
      return;
    }
    final assetDirectory = ref.read(creatorAssetDirectoryProvider);
    final inputTitle = _title.text.trim();
    if (retry == null && (inputTitle.isEmpty || _selected.isEmpty)) {
      setState(() => _error = '请填写${widget.kind.label}名称并选择至少一位博主。');
      return;
    }
    final token = CancelToken();
    final experts = widget.experts
        .where((expert) => _selected.contains(expert['id']))
        .toList();
    setState(() {
      _busy = token;
      _status = retry?['stage'] == 'render'
          ? '正在继续生成文件…'
          : '正在准备生成${widget.kind.label}…';
      _error = null;
      _failed = false;
      _logsExpanded = false;
      _failedSections = const [];
      _failureSuggestion = null;
      _isReviewRejection = false;
      _logs.clear();
    });
    File? pending;
    File? output;
    String? jobId;
    try {
      final String title;
      final CreatorAssetDraft draft;
      final List<Map<String, Object?>> versions;
      final Map<String, Object> modelSnapshot;
      if (retry != null) {
        final original = jsonDecode(retry['request_payload'] as String) as Map;
        title = original['title'] as String;
        versions = (jsonDecode(retry['source_snapshot'] as String) as List)
            .cast<Map<String, Object?>>();
        modelSnapshot = Map<String, Object>.from(
            jsonDecode(retry['model_snapshot'] as String) as Map);
        final id = retry['id'] as String;
        _appendLog('继续生成${widget.kind.label}「$title」…');
        await widget.store.resumeCreatorAssetJob(id, widget.kind.name);
        jobId = id;
        if (retry['stage'] == 'render') {
          _appendLog('已恢复上次整理好的内容，准备导出文件…', status: '正在生成文件…');
          draft = restoreCreatorAssetDraft(
              widget.kind, retry['result_payload'] as String);
        } else {
          final resolver = widget.resolveOriginalModel;
          if (resolver == null) {
            throw const CreatorWorkflowException('上次使用的模型配置已失效，请重新生成。');
          }
          final candidate = retry['stage'] == 'review'
              ? restoreCreatorAssetDraft(
                  widget.kind, retry['result_payload'] as String)
              : null;
          final frozen = candidate == null
              ? await _loadFrozenExperts(versions)
              : <LocalRow>[];
          if (candidate == null) {
            _appendLog('已读取 ${frozen.length} 位博主的知识内容');
          }
          _appendLog('正在检查可用模型…');
          final model = await resolver(modelSnapshot, token);
          if (model.snapshot['provider_id'] != modelSnapshot['provider_id'] ||
              model.snapshot['model_id'] != modelSnapshot['model_id']) {
            throw const CreatorWorkflowException('上次使用的模型已变更，请重新生成。');
          }
          _appendLog('模型已就绪，开始整理内容…', status: '正在撰写${widget.kind.label}内容…');
          draft = await _produceDraft(id, title, frozen, model,
              candidate: candidate);
        }
      } else {
        title = inputTitle;
        final names = experts.map((e) => '${e['name']}').join('、');
        _appendLog('开始生成${widget.kind.label}「$title」');
        _appendLog('来源博主（${experts.length} 位）：$names');
        _appendLog('正在连接模型…', status: '正在准备生成${widget.kind.label}…');
        final model = await widget.resolveModel(token);
        modelSnapshot = model.snapshot;
        _appendLog('模型已就绪，开始整理内容…', status: '正在撰写${widget.kind.label}内容…');
        versions = [
          for (final expert in experts)
            {
              'expert_id': expert['id'],
              'version': expert['version'],
              'name': expert['name']
            },
        ];
        jobId = await widget.store.beginCreatorAssetJob(
            widget.kind.name, title, modelSnapshot, versions);
        draft = await _produceDraft(jobId, title, experts, model);
      }
      if (!mounted || token.isCancelled) {
        throw const CreatorWorkflowException('已取消生成。');
      }
      _appendLog(
        '正在生成 ${widget.kind.extension.toUpperCase()} 文件…',
        status: '正在生成文件…',
      );
      await _hydrateDraftSources(draft, versions);
      final bytes = await renderCreatorAsset(widget.kind, title, draft);
      if (!mounted || token.isCancelled) {
        throw const CreatorWorkflowException('已取消生成。');
      }
      verifyRenderedCreatorAsset(widget.kind, bytes);
      _appendLog(
        '${widget.kind.extension.toUpperCase()} 文件已生成（${_formatBytes(bytes.length)}），正在保存…',
      );
      final id = jobId;
      final name = '$id.${widget.kind.extension}';
      final directory = await assetDirectory();
      await directory.create(recursive: true);
      pending = File('${directory.path}/$name.part');
      await pending.writeAsBytes(bytes, flush: true);
      if (token.isCancelled) {
        throw const CreatorWorkflowException('已取消生成。');
      }
      output = await pending.rename('${directory.path}/$name');
      if (token.isCancelled) {
        throw const CreatorWorkflowException('已取消生成。');
      }
      await widget.store.saveCreatorAsset(
          id: id,
          kind: widget.kind.name,
          title: title,
          fileName: name,
          model: modelSnapshot,
          sources: [...versions, ...draft.sources.values],
          jobId: jobId);
      _appendLog('${widget.kind.label}生成完成。', isSuccess: true);
      if (mounted) {
        Navigator.pop<LocalRow>(context, {
          'id': id,
          'kind': widget.kind.name,
          'title': title,
          'file_path': name,
        });
      }
    } catch (error) {
      for (final file in [pending, output]) {
        try {
          if (file != null && await file.exists()) await file.delete();
        } on FileSystemException {
          // Unpublished files have no record or download entry.
        }
      }
      final message = switch (error) {
        CreatorWorkflowException(:final message) => message,
        StateError(:final message) => message.toString(),
        _ => '文件生成失败，请检查模型和本机存储。',
      };
      if (jobId != null) await widget.store.failCreatorJob(jobId, message);
      final rejected = error is CreatorAssetReviewRejected ? error : null;
      if (mounted) {
        final reviewRejection = rejected != null ||
            message.contains('内容不足') ||
            message.contains('证据不足') ||
            message.contains('结构不完整') ||
            message.contains('区块内容或引用');
        _appendLog('生成中断：$message', isError: true);
        setState(() {
          _error = message;
          _failed = true;
          _logsExpanded = !reviewRejection;
          _failedSections = rejected?.failedSections ?? const [];
          _failureSuggestion = rejected?.suggestion;
          _isReviewRejection = reviewRejection;
          _failedJobId = jobId ?? retry?['id'] as String?;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = null;
          _status = null;
          _resumable = _loadResumable();
        });
      }
    }
  }

  Future<void> _hydrateDraftSources(
    CreatorAssetDraft draft,
    List<Map<String, Object?>> versions,
  ) async {
    final needsTitle = draft.sources.values.any((source) =>
        normalizeCreatorWorkTitle(source['title']).isEmpty &&
        source['work_id'] is String);
    if (!needsTitle) return;
    final workTitles = <String, String>{};
    for (final version in versions) {
      if (version['expert_id'] case final String creatorId) {
        workTitles.addAll(
            creatorWorkTitleMap(await widget.store.creatorWorks(creatorId)));
      }
    }
    if (workTitles.isEmpty) return;
    for (final key in draft.sources.keys.toList()) {
      draft.sources[key] =
          hydrateEvidenceSourceTitle(draft.sources[key]!, workTitles);
    }
  }

  Future<List<LocalRow>> _loadFrozenExperts(List<LocalRow> versions) async {
    if (versions.isEmpty) {
      throw const CreatorWorkflowException('上次保存的博主内容已失效，请重新生成。');
    }
    final frozen = <LocalRow>[];
    for (final version in versions) {
      final creatorId = version['expert_id'] as String;
      final expert = await widget.store.publishedCreatorExpertVersion(
          creatorId, version['version'] as int);
      if (expert == null) {
        throw const CreatorWorkflowException('上次保存的博主内容已失效，请重新生成。');
      }
      final rawEvidence = expert['evidence'] as String? ?? '[]';
      final evidence = evidenceNeedsTitleHydration(rawEvidence)
          ? hydrateEvidenceTitles(
              rawEvidence,
              creatorWorkTitleMap(await widget.store.creatorWorks(creatorId)),
            )
          : rawEvidence;
      frozen.add({
        ...expert,
        'evidence': evidence,
        if (version['name'] case final String name) 'name': name
      });
    }
    return frozen;
  }

  Future<CreatorAssetDraft> _produceDraft(
      String jobId, String title, List<LocalRow> experts, RoundtableModel model,
      {CreatorAssetDraft? candidate}) async {
    if (candidate != null && mounted) {
      _appendLog('已加载上次保存的内容…', status: '正在准备生成文件…');
    }
    final CreatorAssetDraft draft;
    var candidateSaveCount = 0;
    try {
      draft = await generateCreatorAssetDraft(
        kind: widget.kind,
        title: title,
        experts: experts,
        complete: model.complete,
        candidate: candidate,
        onLog: (line) => _appendLog(
          line,
          status: line.contains('自动优化')
              ? '正在自动优化内容…'
              : line.contains('再次核对')
                  ? '正在再次核对内容…'
                  : null,
        ),
        onCandidate: (value) async {
          candidateSaveCount++;
          await widget.store.checkpointCreatorAssetCandidate(
              jobId, widget.kind.name, creatorAssetCheckpoint(value));
          if (mounted) {
            setState(() {
              _status = candidateSaveCount > 1 ? '正在再次核对内容…' : '正在核对内容…';
            });
          }
        },
      );
    } on CreatorAssetReviewRejected {
      await widget.store.rejectCreatorAssetCandidate(jobId, widget.kind.name);
      rethrow;
    }
    await widget.store.checkpointCreatorAssetJob(
        jobId, widget.kind.name, creatorAssetCheckpoint(draft));
    _appendLog('内容核对通过，准备导出文件…', isSuccess: true);
    return draft;
  }

  Widget _workLogPanel({required bool running, bool collapsible = false}) {
    final expanded = running || !collapsible || _logsExpanded;
    final header = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F6FA),
        border: expanded
            ? const Border(bottom: BorderSide(color: RoundtablePalette.line))
            : null,
      ),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: _failed
                  ? Theme.of(context).colorScheme.error
                  : running
                      ? RoundtablePalette.accent
                      : const Color(0xFF0E9F6E),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 7),
          Text(
            collapsible && !expanded ? '查看本次工作日志' : '工作日志',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: RoundtablePalette.ink,
            ),
          ),
          const Spacer(),
          Text(
            '${_logs.length} 条记录',
            style: const TextStyle(
              fontSize: 11.5,
              color: RoundtablePalette.muted,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          if (collapsible) ...[
            const SizedBox(width: 6),
            UiCollapsibleChevron(
              expanded: expanded,
              size: 13,
              color: RoundtablePalette.muted,
            ),
          ],
        ],
      ),
    );
    return Container(
      key: const ValueKey('roundtable-asset-work-logs'),
      decoration: BoxDecoration(
        color: RoundtablePalette.inputFill,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: RoundtablePalette.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (collapsible)
            Material(
              color: Colors.transparent,
              child: InkWell(
                splashFactory: NoSplash.splashFactory,
                splashColor: Colors.transparent,
                highlightColor: Colors.transparent,
                onTap: () => setState(() => _logsExpanded = !_logsExpanded),
                child: header,
              ),
            )
          else
            header,
          UiAnimatedCollapse(
            expanded: expanded,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: ListView.separated(
                controller: _logScroll,
                shrinkWrap: true,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                itemCount: _logs.length,
                separatorBuilder: (_, __) => const SizedBox(height: 6),
                itemBuilder: (context, index) {
                  final entry = _logs[index];
                  final isLatest = index == _logs.length - 1;
                  final dotColor = entry.isError
                      ? Theme.of(context).colorScheme.error
                      : entry.isSuccess
                          ? const Color(0xFF0E9F6E)
                          : isLatest && running
                              ? RoundtablePalette.accent
                              : RoundtablePalette.muted.withValues(alpha: .55);
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.time,
                        style: const TextStyle(
                          fontSize: 11,
                          color: RoundtablePalette.muted,
                          fontFeatures: [FontFeature.tabularFigures()],
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            color: dotColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: SelectableText(
                          entry.message,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.45,
                            fontWeight: isLatest || entry.isError
                                ? FontWeight.w500
                                : FontWeight.w400,
                            color: entry.isError
                                ? Theme.of(context).colorScheme.error
                                : isLatest
                                    ? RoundtablePalette.ink
                                    : RoundtablePalette.secondary,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _failureGuidancePanel(ThemeData theme, String message) {
    final errorColor = theme.colorScheme.error;
    final tips = <String>[
      if (_failureSuggestion case final suggestion?) suggestion,
      if (_isReviewRejection && _selected.length > 1)
        '当前勾选了 ${_selected.length} 位博主，如分属不同领域，建议点「修改参数」只保留同一主题的博主。',
      if (_isReviewRejection)
        '若该博主已同步作品偏少或偏短评，可先回「博主作品」同步更多含实操步骤/案例的作品并完成蒸馏。',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: errorColor.withValues(alpha: .06),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: errorColor.withValues(alpha: .22)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.error_outline_rounded,
                      size: 18,
                      color: errorColor,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      message,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: errorColor,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
              if (_failedSections.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text(
                      '待完善部分：',
                      style: TextStyle(
                        fontSize: 12,
                        color: RoundtablePalette.secondary,
                      ),
                    ),
                    for (final section in _failedSections)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: RoundtablePalette.surface,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                              color: errorColor.withValues(alpha: .3)),
                        ),
                        child: Text(
                          section,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: errorColor,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              if (_isReviewRejection) ...[
                const SizedBox(height: 8),
                const Text(
                  '为避免编造博主未说过的内容，成品中的核心步骤、数字与案例都必须能回溯到已同步的作品原文，内容核对未通过时不会保存。',
                  style: TextStyle(
                    fontSize: 12,
                    color: RoundtablePalette.secondary,
                    height: 1.5,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (tips.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: RoundtablePalette.soft,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: RoundtablePalette.softLine),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.lightbulb_outline_rounded,
                      size: 15,
                      color: RoundtablePalette.accent,
                    ),
                    SizedBox(width: 6),
                    Text(
                      '建议这样调整后重试',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: RoundtablePalette.selectedInk,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                for (final (index, tip) in tips.indexed) ...[
                  if (index > 0) const SizedBox(height: 5),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${index + 1}.',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: RoundtablePalette.accent,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          tip,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: RoundtablePalette.ink,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final running = _busy != null;
    final kindLabel = widget.scopedCreator != null
        ? '博主${widget.kind.label}'
        : widget.kind.label;
    final title = running
        ? '正在生成$kindLabel'
        : _failed
            ? '生成失败'
            : '生成$kindLabel';
    final theme = roundtableDialogTheme(context);
    void close() => Navigator.pop(context);
    return Theme(
      data: theme,
      child: PopScope(
        canPop: !running,
        child: UiContentDialog(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              UiSheetHeader(
                  showCloseTooltip: false,
                  title: title,
                  onClose: running ? null : close),
              const Divider(height: 20),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (running) ...[
                        Text(
                          _status ?? '正在整理所选博主的作品…',
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: RoundtablePalette.ink,
                          ),
                        ),
                        const SizedBox(height: 10),
                        const ClipRRect(
                          borderRadius: BorderRadius.all(Radius.circular(999)),
                          child: LinearProgressIndicator(minHeight: 5),
                        ),
                        if (_logs.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          _workLogPanel(running: true),
                        ],
                      ] else if (!_failed) ...[
                        _assetDetails(theme),
                        const SizedBox(height: 16),
                        _sources(theme),
                        if (_error case final message?)
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Text(message,
                                style:
                                    TextStyle(color: theme.colorScheme.error)),
                          ),
                      ] else ...[
                        if (_error case final message?)
                          _failureGuidancePanel(theme, message),
                        if (_logs.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          _workLogPanel(running: false, collapsible: true),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
              const Divider(height: 20),
              FutureBuilder<LocalRow?>(
                future: _resumable,
                builder: (context, snapshot) {
                  final checkpoint = snapshot.data;
                  final failedCheckpoint =
                      checkpoint?['id'] == _failedJobId ? checkpoint : null;
                  return Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (!running && _failed)
                        TextButton(
                          style: roundtableTextControlStyle,
                          onPressed: () => setState(() {
                            _failed = false;
                            _error = null;
                          }),
                          child: const Text('修改参数'),
                        ),
                      if (!running && !_failed && checkpoint != null)
                        TextButton(
                          style: roundtableTextControlStyle,
                          onPressed: () => _generate(retry: checkpoint),
                          child: const Text('继续上次生成'),
                        ),
                      if (_failed)
                        FilledButton(
                          style: roundtableTextControlStyle,
                          onPressed: () => _generate(retry: failedCheckpoint),
                          child: const Text('重试'),
                        ),
                      if (!running && !_failed)
                        FilledButton(
                          style: roundtableTextControlStyle,
                          onPressed: () => _generate(),
                          child: const Text('生成'),
                        ),
                      TextButton(
                        style: roundtableTextControlStyle,
                        onPressed: running ? null : close,
                        child: Text(running || _failed ? '完成' : '取消'),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _assetDetails(ThemeData theme) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: UiInputField(
            key: const ValueKey('roundtable-asset-title'),
            controller: _title,
            label: '${widget.kind.label}名称 *',
            hintText: '输入${widget.kind.label}名称',
            height: roundtableControlHeight,
            maxLength: 80,
          ),
        ),
        const SizedBox(width: 16),
        Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('成品格式', style: theme.textTheme.labelMedium),
              const SizedBox(height: 6),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: Text(widget.kind.extension.toUpperCase(),
                      style: theme.textTheme.labelMedium),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sources(ThemeData theme) {
    final scheme = theme.colorScheme;
    final scoped = widget.scopedCreator;
    if (scoped != null) {
      final expert = widget.experts.firstOrNull;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('来源博主', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: RoundtablePalette.inputFill,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: RoundtablePalette.line),
            ),
            child: Row(
              children: [
                ExcludeSemantics(
                  child: roundtableCreatorAvatar(expert ?? scoped, 30),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${expert?['name'] ?? scoped['name']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: RoundtablePalette.ink,
                        ),
                      ),
                      if (expert?['version'] != null)
                        const Text(
                          '仅使用该博主的知识图谱与作品内容',
                          style: TextStyle(
                            fontSize: 12,
                            color: RoundtablePalette.secondary,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          const Expanded(
            child:
                Text('来源博主 *', style: TextStyle(fontWeight: FontWeight.w600)),
          ),
          TextButton(
            style: roundtableTextControlStyle,
            onPressed: widget.experts.isEmpty
                ? null
                : () => setState(() {
                      _selected.addAll(widget.experts
                          .map((expert) => expert['id'] as String));
                      _syncDefaultTitle();
                    }),
            child: const Text('全选'),
          ),
        ]),
        const SizedBox(height: 8),
        if (widget.experts.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text('暂无可选博主',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant)),
          )
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 180),
            child: ListView.separated(
              primary: false,
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              itemCount: widget.experts.length,
              separatorBuilder: (_, __) => const SizedBox(height: 4),
              itemBuilder: (context, index) {
                final expert = widget.experts[index];
                final id = expert['id'] as String;
                final name = '${expert['name']}';
                final checked = _selected.contains(id);
                return CheckboxListTile(
                  value: checked,
                  tileColor: checked
                      ? scheme.primary.withValues(alpha: .07)
                      : scheme.surfaceContainerLowest,
                  dense: true,
                  contentPadding:
                      const EdgeInsetsDirectional.only(start: 12, end: 8),
                  controlAffinity: ListTileControlAffinity.trailing,
                  secondary: ExcludeSemantics(
                    child: roundtableCreatorAvatar(expert, 28),
                  ),
                  title:
                      Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: const Text('已完成蒸馏'),
                  onChanged: (value) => setState(() {
                    if (value == true) {
                      _selected.add(id);
                    } else {
                      _selected.remove(id);
                    }
                    _syncDefaultTitle();
                  }),
                );
              },
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('已选 ${_selected.length} / ${widget.experts.length} 位',
                style: theme.textTheme.labelMedium
                    ?.copyWith(color: scheme.onSurfaceVariant)),
            for (final expert in widget.experts)
              if (_selected.contains(expert['id']))
                InputChip(
                  label: Text('${expert['name']}',
                      style: theme.textTheme.labelMedium,
                      overflow: TextOverflow.ellipsis),
                  onDeleted: () => setState(() {
                    _selected.remove(expert['id']);
                    _syncDefaultTitle();
                  }),
                  deleteIcon: const Icon(Icons.close, size: 14),
                  backgroundColor: scheme.surfaceContainerLow,
                  side: BorderSide.none,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
          ],
        ),
      ],
    );
  }
}
