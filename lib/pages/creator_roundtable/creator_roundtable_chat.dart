import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:zhiban_ui/widgets/ui_collapsible.dart';
import 'package:zhiban_ui/widgets/ui_icon_button.dart';
import 'package:zhiban_ui/widgets/ui_input.dart';
import 'package:zhiban_ui/widgets/ui_select.dart';
import 'package:zhiban_ui/widgets/ui_sheet_header.dart';

import '../local_workspace/services/local_workspace_store.dart';
import 'creator_roundtable_controls.dart';
import 'creator_roundtable_style.dart';
import 'services/creator_expert_workflow.dart';
import 'services/creator_subtitles.dart';

typedef RoundtableModel = ({
  Map<String, Object> snapshot,
  CreatorCompletion complete
});

class RoundtableChatSession {
  String? active;
  final drafts = <String?, String>{};
  final expertsChanged = ValueNotifier(0);
  // A null selection follows the default for available experts.
  Set<String>? selected;

  bool includesExpert(String id) => selected?.contains(id) ?? true;
}

class CreatorRoundtableChat extends StatefulWidget {
  static Duration transitionDuration(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 260);

  const CreatorRoundtableChat(
      {super.key,
      required this.store,
      required this.creators,
      required this.resolveModel,
      this.resolveModelStream,
      this.initiallyExpanded = false,
      this.expertsOnly = false,
      this.avatarBuilder,
      this.session,
      this.stageFrame,
      this.composerFrame,
      this.onExpandedChanged,
      this.onOpenEvidence});

  final LocalWorkspaceStore store;
  final List<LocalRow> creators;
  final Future<RoundtableModel> Function(CancelToken) resolveModel;
  final Future<CreatorStreamCompletion?> Function(CancelToken)?
      resolveModelStream;
  final bool initiallyExpanded, expertsOnly;
  final Widget Function(LocalRow, double)? avatarBuilder;
  final RoundtableChatSession? session;
  final Rect? Function()? stageFrame;
  final Rect? Function()? composerFrame;
  final ValueChanged<bool>? onExpandedChanged;
  final ValueChanged<Map<String, dynamic>>? onOpenEvidence;

  @override
  State<CreatorRoundtableChat> createState() => _CreatorRoundtableChatState();
}

class _CreatorRoundtableChatState extends State<CreatorRoundtableChat> {
  final _question = TextEditingController();
  final _questionFocus = FocusNode();
  final _historyFilter = TextEditingController();
  final _messages = ScrollController(keepScrollOffset: false);
  final _experts = <LocalRow>[];
  final _selected = <String>{};
  final _workTitles = <String, String>{};
  final _loadedTitleCreators = <String>{};
  late final _session = widget.session ?? RoundtableChatSession();
  Map<String?, String> get _drafts => _session.drafts;
  List<LocalRow> _chats = const [], _turns = const [];
  List<LocalRow> _streamingTurns = const [];
  String? _chatId, _error, _pendingQuestion;
  Future<List<LocalRow>>? _historyMatches;
  bool _loading = true;
  late bool _expanded = widget.initiallyExpanded;
  bool _showHistory = true;
  bool _selecting = false;
  bool _expertsLoaded = false;
  int _expertRead = 0;
  int _suggestionPage = 0;
  CancelToken? _running;

  @override
  void initState() {
    super.initState();
    _session.expertsChanged.addListener(_refreshExperts);
    _load();
  }

  @override
  void didUpdateWidget(covariant CreatorRoundtableChat oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.creators != oldWidget.creators) {
      _loadedTitleCreators.clear();
    }
  }

  Future<void> _ensureCreatorTitles(String creatorId) async {
    if (!_loadedTitleCreators.add(creatorId)) return;
    _workTitles
        .addAll(creatorWorkTitleMap(await widget.store.creatorWorks(creatorId)));
  }

  Future<List<LocalRow>> _hydrateTurns(List<LocalRow> turns) async {
    if (!turns.any((turn) =>
        evidenceNeedsTitleHydration(turn['evidence'] as String? ?? ''))) {
      return turns;
    }
    for (final creator in widget.creators) {
      await _ensureCreatorTitles(creator['id'] as String);
    }
    if (_workTitles.isEmpty) return turns;
    return [
      for (final turn in turns)
        turn['evidence'] is String &&
                evidenceNeedsTitleHydration(turn['evidence'] as String)
            ? {
                ...turn,
                'evidence': hydrateEvidenceTitles(
                  turn['evidence'] as String,
                  _workTitles,
                ),
              }
            : turn,
    ];
  }

  Future<List<LocalRow>> _readExperts() async {
    final ready = <LocalRow>[];
    for (final creator in widget.creators) {
      final creatorId = creator['id'] as String;
      final expert = await creatorExpertForQuestions(widget.store, creatorId);
      if (expert == null) continue;
      final rawEvidence = expert['evidence'] as String? ?? '[]';
      if (evidenceNeedsTitleHydration(rawEvidence)) {
        await _ensureCreatorTitles(creatorId);
      }
      ready.add({
        ...expert,
        'evidence': hydrateEvidenceTitles(rawEvidence, _workTitles),
        'name': creator['name'],
        'avatar_url': creator['avatar_url'],
      });
    }
    return ready;
  }

  void _replaceExperts(List<LocalRow> ready) {
    _experts
      ..clear()
      ..addAll(ready);
    _selected
      ..clear()
      ..addAll(ready.map((expert) => expert['id'] as String)
          .where(_session.includesExpert));
  }

  Future<void> _refreshExperts() async {
    if (!_expertsLoaded) return;
    final read = ++_expertRead;
    try {
      final ready = await _readExperts();
      if (!mounted || read != _expertRead) return;
      setState(() => _replaceExperts(ready));
    } catch (_) {
      if (mounted && read == _expertRead) {
        setState(() => _error = '无法刷新专家列表，请重新打开会话。');
      }
    }
  }

  Future<void> _load() async {
    final expertRevision = _session.expertsChanged.value;
    try {
      final chats = await widget.store.roundtableChats();
      final ready = await _readExperts();
      final active = _session.active;
      final id = chats.any((row) => row['id'] == active) ? active : null;
      final turns = id == null
          ? <LocalRow>[]
          : await _hydrateTurns(await widget.store.roundtableTurns(id));
      if (!mounted) return;
      _question.text = _drafts[id] ?? '';
      setState(() {
        _chats = chats;
        _chatId = id;
        _turns = turns;
        _replaceExperts(ready);
      });
    } catch (_) {
      if (mounted) setState(() => _error = '无法读取本地专家和对话。');
    } finally {
      if (mounted) {
        _expertsLoaded = true;
        if (expertRevision != _session.expertsChanged.value) {
          unawaited(_refreshExperts());
        }
        setState(() => _loading = false);
        _showLatestMessages();
        _focusQuestionAfterLayout();
      }
    }
  }

  void _focusQuestionAfterLayout() {
    if (widget.expertsOnly || _experts.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          !_loading &&
          _running == null &&
          ModalRoute.of(context)?.isCurrent == true) {
        _questionFocus.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _session.expertsChanged.removeListener(_refreshExperts);
    if (widget.session == null) _session.expertsChanged.dispose();
    _running?.cancel();
    if (!_loading) {
      _session.active = _chatId;
      if (_running == null) _drafts[_chatId] = _question.text;
    }
    _question.dispose();
    _questionFocus.dispose();
    _historyFilter.dispose();
    _messages.dispose();
    super.dispose();
  }

  void _selectAll() {
    _selected.addAll(_experts.map((expert) => expert['id'] as String));
    _session.selected = _selected.toSet();
  }

  Future<void> _startNew() async {
    await _open(null);
    if (!mounted || _chatId != null) return;
    setState(() {
      _selectAll();
      _suggestionPage = 0;
    });
  }

  Future<void> _open(String? id) async {
    if (_chatId == id || _running != null) return;
    _drafts[_chatId] = _question.text;
    setState(() {
      _selecting = false;
      _loading = true;
    });
    try {
      final turns = id == null
          ? <LocalRow>[]
          : await _hydrateTurns(await widget.store.roundtableTurns(id));
      if (!mounted) return;
      _question.text = _drafts[id] ?? '';
      setState(() {
        _chatId = id;
        _turns = turns;
        _error = null;
      });
      _showLatestMessages();
    } catch (_) {
      if (mounted) setState(() => _error = '无法打开该会话。');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _delete([String? itemId]) async {
    final id = itemId ?? _chatId;
    if (id == null) return;
    final confirmed = await showRoundtableDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
          title: const Text('删除对话'),
          content: const Text('删除此会话及其中的消息？'),
          actions: [
            TextButton(
                style: roundtableTextControlStyle,
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('取消')),
            FilledButton(
                style: roundtableTextControlStyle,
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('删除')),
          ]),
    );
    if (!mounted || confirmed != true || _loading || _running != null) return;
    final index = _chats.indexWhere((row) => row['id'] == id);
    if (index < 0) return;
    final deletingActive = id == _chatId;
    setState(() => _loading = true);
    try {
      await widget.store.deleteRoundtableChat(id);
      if (!mounted) return;
      final remaining = _chats.where((row) => row['id'] != id).toList();
      _drafts.remove(id);
      setState(() {
        _chats = remaining;
        _historyMatches = _searchHistory();
        if (deletingActive) {
          _chatId = null;
          _turns = [];
          _question.text = _drafts[null] ?? '';
        }
      });
      if (deletingActive && remaining.isNotEmpty) {
        final neighbor = remaining[index.clamp(0, remaining.length - 1)];
        await _open(neighbor['id'] as String);
      }
    } catch (_) {
      if (mounted) setState(() => _error = '删除对话失败，请重试。');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<List<LocalRow>>? _searchHistory() {
    final query = _historyFilter.text.trim();
    return query.isEmpty ? null : widget.store.searchRoundtableChats(query);
  }

  Future<void> _send() async {
    final draft = _question.text;
    final question = draft.trim();
    if (question.isEmpty || _loading || _running != null || _selected.isEmpty) {
      return;
    }
    final token = CancelToken();
    final chatId = _chatId;
    String? savedChatId;
    _drafts[chatId] = draft;
    setState(() {
      _running = token;
      _question.clear();
      _pendingQuestion = question;
      _streamingTurns = const [];
      _selecting = false;
      _error = null;
    });
    _showLatestMessages();
    try {
      final experts =
          _experts.where((expert) => _selected.contains(expert['id'])).toList();
      final introduction = roundtableIntroduction(question, experts);
      final List<Map<String, Object>> replies;
      final Map<String, Object> modelSnapshot;
      if (introduction != null) {
        replies = introduction;
        modelSnapshot = const {'source': 'local'};
      } else {
        final model = await widget.resolveModel(token);
        final streamComplete = await widget.resolveModelStream?.call(token);
        modelSnapshot = model.snapshot;
        String streamKeyOf(Map<String, Object?> expert) =>
            '${expert['id'] ?? expert['name'] ?? 'summary'}';
        replies = await answerCreatorRoundtable(
          question: question,
          complete: model.complete,
          completeStream: streamComplete,
          experts: experts,
          onReplyStart: (expert) {
            if (!mounted || token.isCancelled) return;
            final key = streamKeyOf(expert);
            final followReply =
                !_messages.hasClients || _messages.position.extentAfter < 64;
            setState(() {
              final next = List<LocalRow>.from(_streamingTurns);
              if (next.every((row) => row['stream_key'] != key)) {
                next.add({
                  'stream_key': key,
                  'role': 'assistant',
                  'content': '',
                  'expert_snapshot': jsonEncode({'expert': expert}),
                  'evidence': '[]',
                  'streaming': true,
                });
              }
              _streamingTurns = next;
            });
            if (followReply) _showLatestMessages();
          },
          onReplyDelta: (expert, preview) {
            if (!mounted || token.isCancelled) return;
            final key = streamKeyOf(expert);
            final index = _streamingTurns
                .indexWhere((row) => row['stream_key'] == key);
            if (index < 0) return;
            final followReply =
                !_messages.hasClients || _messages.position.extentAfter < 64;
            setState(() {
              final next = List<LocalRow>.from(_streamingTurns);
              final target = Map<String, Object?>.from(next[index]);
              target['content'] = preview;
              next[index] = target;
              _streamingTurns = next;
            });
            if (followReply) _showLatestMessages();
          },
          onReplyDone: (reply) {
            if (!mounted || token.isCancelled) return;
            final expert = reply['expert'] as Map<String, Object?>;
            final key = streamKeyOf(expert);
            final followReply =
                !_messages.hasClients || _messages.position.extentAfter < 64;
            final finalized = <String, Object?>{
              'stream_key': key,
              'role': 'assistant',
              'content': reply['text'],
              'expert_snapshot': jsonEncode({'expert': expert}),
              'evidence': jsonEncode(reply['evidence']),
              'streaming': false,
            };
            setState(() {
              final next = List<LocalRow>.from(_streamingTurns);
              final index =
                  next.indexWhere((row) => row['stream_key'] == key);
              if (index >= 0) {
                next[index] = finalized;
              } else {
                next.add(finalized);
              }
              _streamingTurns = next;
            });
            if (followReply) _showLatestMessages();
          },
          context: _turns.reversed.take(6).toList().reversed.map((turn) {
            final content = turn['content'] as String;
            return '${turn['role']}: ${String.fromCharCodes(content.runes.take(1200))}';
          }).toList(),
        );
      }
      if (!mounted || token.isCancelled) return;
      final id = await widget.store.saveRoundtableExchange(
          chatId: chatId,
          question: question,
          replies: replies,
          model: modelSnapshot);
      savedChatId = id;
      if (_drafts[chatId] == draft) _drafts.remove(chatId);
      final chats = await widget.store.roundtableChats();
      final turns =
          await _hydrateTurns(await widget.store.roundtableTurns(id));
      if (!mounted) return;
      final followReply =
          !_messages.hasClients || _messages.position.extentAfter < 48;
      setState(() {
        _chatId = id;
        _pendingQuestion = null;
        _streamingTurns = const [];
        _chats = chats;
        _historyMatches = _searchHistory();
        _turns = turns;
      });
      if (followReply) _showLatestMessages();
    } catch (error) {
      if (mounted) {
        setState(() {
          if (savedChatId != null) {
            _chatId = savedChatId;
            _error = '本轮已保存，重新打开对话可查看回复。';
          } else {
            _question.value = TextEditingValue(
              text: draft,
              selection: TextSelection.collapsed(offset: draft.length),
            );
            _error = error is CreatorWorkflowException
                ? error.message
                : '回答生成失败，请检查所选模型后重试。';
          }
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _running = null;
          _pendingQuestion = null;
          _streamingTurns = const [];
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) =>
            _buildPanel(context, constraints.biggest),
      );

  Widget _buildPanel(BuildContext context, Size viewport) {
    final enabled = !_loading && _running == null;
    final window = Offset.zero & viewport;
    final visibleStage = widget.stageFrame?.call()?.intersect(window);
    final frame =
        visibleStage == null || visibleStage.isEmpty ? window : visibleStage;
    final wide = frame.width >= 690;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final historyVisible = _expanded && _showHistory && wide;
    const toolbarVerticalPadding = 8.0;
    final duration = CreatorRoundtableChat.transitionDuration(context);
    if (widget.expertsOnly) {
      final pickerBottom =
          (widget.composerFrame?.call()?.top ?? frame.bottom) - 8;
      return Dialog(
        alignment: Alignment.bottomCenter,
        insetPadding: EdgeInsets.fromLTRB(
          frame.left + 12,
          frame.top + 12,
          viewport.width - frame.right + 12,
          viewport.height - pickerBottom.clamp(frame.top, frame.bottom),
        ),
        insetAnimationDuration: duration,
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: SizedBox(
          width: 326,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 270),
            child: _expertPicker(enabled),
          ),
        ),
      );
    }
    final panelBounds = frame.deflate(12);
    const panelRadius = 14.0;
    const panelBorderWidth = 1.0;

    Widget buildComposerBar() {
      final sendDiameter = _expanded ? 34.0 : 32.0;
      const inputHeight = roundtableControlHeight;
      final row = Row(
        children: [
          RoundtableExpertControl(
            key: const ValueKey('roundtable-chat-experts'),
            experts: _experts
                .where((expert) => _selected.contains(expert['id']))
                .toList(),
            avatarBuilder: widget.avatarBuilder,
            onPressed: enabled && _experts.isNotEmpty
                ? () => setState(() {
                      _selecting = !_selecting;
                    })
                : null,
          ),
          const SizedBox(width: roundtableComposerGap),
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: RoundtablePalette.inputFill,
                borderRadius:
                    BorderRadius.circular(RoundtablePalette.controlRadius),
                border: Border.all(color: RoundtablePalette.inputBorder),
              ),
              child: UiInputField(
                key: const ValueKey('roundtable-chat-question'),
                height: inputHeight,
                borderRadius: roundtableControlRadius,
                controller: _question,
                focusNode: _questionFocus,
                enabled: enabled && _experts.isNotEmpty,
                maxLength: 2000,
                hintText: roundtableQuestionHint,
                onSubmitted: (_) => _send(),
              ),
            ),
          ),
          const SizedBox(width: roundtableComposerGap),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _question,
            builder: (context, value, child) {
              final canSend = enabled &&
                  _selected.isNotEmpty &&
                  value.text.trim().isNotEmpty;
              return IconButton(
                style: roundtableIconControlStyle.copyWith(
                  minimumSize: WidgetStatePropertyAll(
                    Size.square(sendDiameter),
                  ),
                  fixedSize: WidgetStatePropertyAll(
                    Size.square(sendDiameter),
                  ),
                ),
                tooltip: '发送',
                onPressed: canSend ? _send : null,
                icon: Ink(
                  width: sendDiameter,
                  height: sendDiameter,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: canSend
                        ? RoundtablePalette.ink
                        : const Color(0xFFCBD5E1),
                  ),
                  child: Icon(
                    Icons.send_rounded,
                    size: 14,
                    color: canSend
                        ? Colors.white
                        : Colors.white.withValues(alpha: .8),
                  ),
                ),
              );
            },
          ),
        ],
      );
      if (_expanded) {
        return LayoutBuilder(builder: (context, constraints) {
          final side = ((constraints.maxWidth - 800) / 2)
              .clamp(24.0, double.infinity);
          return Padding(
            padding: EdgeInsets.fromLTRB(side, 10, side, 18),
            child: row,
          );
        });
      }
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: row,
      );
    }

    final conversationPane = Stack(
      fit: StackFit.expand,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                _expanded ? 20 : 12 - panelBorderWidth,
                toolbarVerticalPadding - panelBorderWidth,
                _expanded ? 16 : 12 - panelBorderWidth,
                toolbarVerticalPadding,
              ),
              child: Row(
                children: [
                  if (_expanded && wide)
                    UiIconButton(
                      tooltip: historyVisible ? '收起对话列表' : '展开对话列表',
                      onTap: () =>
                          setState(() => _showHistory = !_showHistory),
                      icon: CupertinoIcons.sidebar_left,
                    ),
                  Expanded(
                    child: historyVisible
                        ? Text(
                            _chatTitle,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: RoundtablePalette.ink,
                            ),
                            overflow: TextOverflow.ellipsis,
                          )
                        : Row(
                            children: [
                              Flexible(
                                child: ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 176),
                                  child: UiSelect<String>(
                                    key: const ValueKey(
                                        'roundtable-chat-history-select'),
                                    height: roundtableControlHeight,
                                    menuMaxHeight: 216,
                                    placeholder: '新对话',
                                    value: _chatId,
                                    enabled: enabled && _chats.isNotEmpty,
                                    options: [
                                      for (final chat in _chats)
                                        UiSelectOption(
                                          value: chat['id'] as String,
                                          label: '${chat['title']}',
                                          description: _lastQuestion(chat),
                                        ),
                                    ],
                                    onChanged: _open,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              UiIconButton(
                                tooltip: '开启新对话',
                                onTap: enabled ? _startNew : null,
                                icon: CupertinoIcons.pencil,
                              ),
                            ],
                          ),
                  ),
                  if (_chatId != null)
                    UiIconButton(
                      tooltip: '删除对话',
                      onTap: enabled ? _delete : null,
                      icon: CupertinoIcons.trash,
                    ),
                  if (!_expanded)
                    UiIconButton(
                      tooltip: '放大对话',
                      onTap: () => _setExpanded(true),
                      icon: CupertinoIcons.fullscreen,
                    ),
                  if (_expanded)
                    UiIconButton(
                      tooltip: '收起对话',
                      onTap: () => Navigator.pop(context),
                      icon: CupertinoIcons.chevron_down,
                    ),
                  UiIconButton(
                    tooltip: _expanded ? '退出全屏对话' : '关闭',
                    showTooltip: _expanded,
                    onTap: _expanded
                        ? () {
                            _setExpanded(false);
                          }
                        : () => Navigator.pop(context),
                    icon: _expanded
                        ? CupertinoIcons.fullscreen_exit
                        : CupertinoIcons.chevron_down,
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFEDF2F6)),
            Expanded(
              child: _messageHistory(),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(_error!, style: TextStyle(color: scheme.error)),
              ),
            if (!_expanded) const Divider(height: 1, color: Color(0xFFEDF2F6)),
            buildComposerBar(),
          ],
        ),
        if (_selecting)
          LayoutBuilder(builder: (context, constraints) {
            final left = _expanded
                ? ((constraints.maxWidth - 800) / 2)
                    .clamp(24.0, double.infinity)
                : 10.0;
            return Stack(children: [
              Positioned(
                bottom: _expanded ? 68 : 60,
                left: left,
                width: constraints.maxWidth < 346
                    ? constraints.maxWidth - 20
                    : 300,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 240),
                  child: _expertPicker(enabled),
                ),
              ),
            ]);
          }),
      ],
    );

    return Dialog(
      insetAnimationDuration: duration,
      alignment: _expanded ? Alignment.center : Alignment.bottomCenter,
      insetPadding: EdgeInsets.fromLTRB(
        panelBounds.left.clamp(0.0, viewport.width),
        panelBounds.top.clamp(0.0, viewport.height),
        (viewport.width - panelBounds.right).clamp(0.0, viewport.width),
        (viewport.height - panelBounds.bottom).clamp(0.0, viewport.height),
      ),
      backgroundColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(),
      clipBehavior: Clip.none,
      child: AnimatedContainer(
        duration: duration,
        curve: Curves.easeOutCubic,
        key: const ValueKey('roundtable-chat-panel'),
        width:
            _expanded ? frame.width : (frame.width * .84).clamp(600.0, 1060.0),
        height:
            _expanded ? frame.height : (frame.height * .72).clamp(350.0, 540.0),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: RoundtablePalette.surface,
          borderRadius: const BorderRadius.all(Radius.circular(panelRadius)),
          border: Border.all(
            color: RoundtablePalette.line,
            width: panelBorderWidth,
          ),
          boxShadow: [
            BoxShadow(
              color: _expanded
                  ? const Color(0x14182332)
                  : const Color(0x2E0F202C),
              offset: const Offset(0, 8),
              blurRadius: 28,
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (historyVisible) ...[
                SizedBox(width: 248, child: _historyRail(enabled)),
                const VerticalDivider(
                    width: 1, thickness: 1, color: Color(0xFFE7EFF4)),
              ],
              Expanded(child: conversationPane),
            ],
          ),
        ),
      ),
    );
  }

  void _setExpanded(bool expanded) {
    setState(() => _expanded = expanded);
    widget.onExpandedChanged?.call(expanded);
    _focusQuestionAfterLayout();
  }

  String get _chatTitle =>
      '${_chats.where((chat) => chat['id'] == _chatId).firstOrNull?['title'] ?? '新对话'}';

  String _lastQuestion(LocalRow chat) {
    final question = (chat['last_question'] as String?)?.trim();
    return question == null || question.isEmpty
        ? '尚未发送消息'
        : question.replaceAll(RegExp(r'\s+'), ' ');
  }

  Widget _historyRail(bool enabled) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: RoundtablePalette.historyBg,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(
                child: Text(
                  '对话列表',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: RoundtablePalette.ink,
                  ),
                ),
              ),
              UiIconButton(
                tooltip: '开启新对话',
                onTap: enabled ? _startNew : null,
                icon: CupertinoIcons.pencil,
              ),
            ]),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('roundtable-history-search'),
              controller: _historyFilter,
              style: const TextStyle(fontSize: 13),
              decoration: InputDecoration(
                hintText: '搜索对话标题或内容',
                hintStyle: const TextStyle(
                    fontSize: 13, color: RoundtablePalette.muted),
                isDense: true,
                filled: true,
                fillColor: Colors.white,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: RoundtablePalette.line),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide:
                      const BorderSide(color: RoundtablePalette.inputFocus),
                ),
              ),
              onChanged: (_) {
                final matches = _searchHistory();
                setState(() {
                  _historyMatches = matches;
                });
              },
            ),
            const SizedBox(height: 10),
            Expanded(
              child: FutureBuilder<List<LocalRow>>(
                future: _historyMatches,
                builder: (context, state) {
                  if (state.hasError) {
                    return const Center(child: Text('无法搜索对话'));
                  }
                  if (_historyMatches != null &&
                      state.connectionState == ConnectionState.waiting) {
                    return const Center(child: Text('正在搜索…'));
                  }
                  final visible =
                      _historyMatches == null ? _chats : state.data ?? [];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('最近对话 · ${visible.length}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: RoundtablePalette.muted,
                          )),
                      const SizedBox(height: 6),
                      Expanded(
                        child: ListView.builder(
                          itemCount: visible.length,
                          itemBuilder: (context, index) {
                            final chat = visible[index];
                            final id = chat['id'] as String;
                            final isCurrent = id == _chatId;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Material(
                                color: isCurrent
                                    ? RoundtablePalette.selected
                                    : Colors.transparent,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(9),
                                  side: isCurrent
                                      ? const BorderSide(
                                          color: RoundtablePalette.softLine)
                                      : BorderSide.none,
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: ListTile(
                                  visualDensity: VisualDensity.compact,
                                  contentPadding: const EdgeInsets.only(
                                      left: 10, right: 4),
                                  horizontalTitleGap: 6,
                                  minVerticalPadding: 8,
                                  hoverColor: const Color(0xFFEEF6F9),
                                  titleAlignment: ListTileTitleAlignment.center,
                                  selected: isCurrent,
                                  title: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${chat['title']}',
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: RoundtablePalette.ink,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        _lastQuestion(chat),
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF677B8F),
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                  onTap: enabled ? () => _open(id) : null,
                                  trailing: UiIconButton(
                                    tooltip: '删除「${chat['title']}」',
                                    color: const Color(0xFF9AAAB9),
                                    hoverColor: const Color(0xFFFDECEF),
                                    onTap: enabled ? () => _delete(id) : null,
                                    icon: CupertinoIcons.trash,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _expertPicker(bool enabled) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hover = WidgetStateProperty.resolveWith<Color?>((states) {
      if (states.contains(WidgetState.pressed)) {
        return scheme.onSurface.withValues(alpha: .12);
      }
      if (states.contains(WidgetState.hovered) ||
          states.contains(WidgetState.focused)) {
        return scheme.onSurface.withValues(alpha: .07);
      }
      return null;
    });
    final foreground = WidgetStateProperty.resolveWith<Color?>((states) =>
        states.contains(WidgetState.disabled)
            ? scheme.onSurface.withValues(alpha: .38)
            : scheme.onSurfaceVariant);
    final textAction = roundtableTextControlStyle.copyWith(
      minimumSize: const WidgetStatePropertyAll(Size(0, 28)),
      fixedSize: const WidgetStatePropertyAll(Size.fromHeight(28)),
      padding:
          const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8)),
      foregroundColor: foreground,
      overlayColor: hover,
    );
    return Material(
      elevation: 4,
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(9),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            UiSheetHeader(
              showCloseTooltip: false,
              title: '选择专家',
              onClose: widget.expertsOnly ? () => Navigator.pop(context) : null,
              trailing: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('${_selected.length} 位',
                      style: theme.textTheme.labelSmall
                          ?.copyWith(color: scheme.onSurfaceVariant)),
                  const SizedBox(width: 6),
                  TextButton(
                    style: textAction,
                    onPressed: enabled && _selected.length < _experts.length
                        ? () => setState(_selectAll)
                        : null,
                    child: const Text('全选'),
                  ),
                  const SizedBox(width: 4),
                  TextButton(
                    style: textAction,
                    onPressed: enabled && _selected.isNotEmpty
                        ? () => setState(() {
                              _selected.clear();
                              _session.selected = <String>{};
                            })
                        : null,
                    child: const Text('清空'),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 6),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_experts.isEmpty)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(_error ?? '暂无可对话的博主，请先完成博主蒸馏。'),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final expert in _experts)
                      _expertPickerRow(expert, enabled),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            Text('修改只影响下一条消息。',
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }

  Widget _expertPickerRow(LocalRow expert, bool enabled) {
    final id = expert['id'] as String;
    final selected = _selected.contains(id);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Semantics(
        checked: selected,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          minTileHeight: 40,
          horizontalTitleGap: 8,
          minLeadingWidth: 26,
          leading: widget.avatarBuilder?.call(expert, 26),
          title: Text('${expert['name']}',
              maxLines: 1, overflow: TextOverflow.ellipsis),
          titleTextStyle: Theme.of(context).textTheme.bodyMedium,
          selected: selected,
          selectedColor: scheme.onSurface,
          selectedTileColor: Color.alphaBlend(
              scheme.primary.withValues(alpha: .09), scheme.surface),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(7),
            side: selected
                ? BorderSide(color: scheme.primary.withValues(alpha: .22))
                : BorderSide.none,
          ),
          trailing: SizedBox.square(
            dimension: 18,
            child: selected
                ? Icon(Icons.check_rounded, color: scheme.primary, size: 16)
                : null,
          ),
          onTap: enabled
              ? () => setState(() {
                    if (selected) {
                      _selected.remove(id);
                    } else {
                      _selected.add(id);
                    }
                    _session.selected = _selected.toSet();
                  })
              : null,
        ),
      ),
    );
  }

  void _showLatestMessages() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_messages.hasClients) return;
      final position = _messages.position;
      if (position.hasContentDimensions && position.extentAfter > 0) {
        _messages.jumpTo(position.maxScrollExtent);
      }
    });
  }

  List<({String id, String name, String topic})> _allSuggestedQuestions() {
    final topicsByExpert = <({String id, String name, List<String> topics})>[];
    for (final expert in _experts) {
      final id = expert['id'] as String;
      if (!_selected.contains(id) || expert['content'] is! String) continue;
      final Object? content;
      try {
        content = jsonDecode(expert['content'] as String);
      } on FormatException {
        continue;
      }
      if (content is! Map || content['methods'] is! List) continue;
      final topics = (content['methods'] as List)
          .whereType<Map>()
          .map((method) => method['problem'])
          .whereType<String>()
          .map((problem) => problem.trim())
          .where((problem) => problem.isNotEmpty && problem.length <= 120)
          .toSet()
          .take(4)
          .toList();
      if (topics.isNotEmpty) {
        topicsByExpert.add((id: id, name: '${expert['name']}', topics: topics));
      }
    }
    return [
      for (var index = 0; index < 4; index++)
        for (final expert in topicsByExpert)
          if (index < expert.topics.length)
            (id: expert.id, name: expert.name, topic: expert.topics[index]),
    ];
  }

  Widget _suggestionAvatar(String expertId, String expertName) {
    final creator =
        widget.creators.where((row) => row['id'] == expertId).firstOrNull;
    if (creator != null && widget.avatarBuilder != null) {
      return widget.avatarBuilder!(creator, 20);
    }
    final initial = expertName.trim().characters.firstOrNull ?? '专';
    return CircleAvatar(
      radius: 10,
      backgroundColor: RoundtablePalette.soft,
      child: Text(
        initial,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: RoundtablePalette.accent,
        ),
      ),
    );
  }

  Widget? _questionSuggestions({bool centered = false}) {
    final allSuggestions = _allSuggestedQuestions();
    if (allSuggestions.isEmpty) return null;
    final pageCount = (allSuggestions.length + 3) ~/ 4;
    final currentPage = pageCount > 0 ? _suggestionPage % pageCount : 0;
    final start = currentPage * 4;
    final suggestions = allSuggestions.skip(start).take(4).toList();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final textScaler = MediaQuery.textScalerOf(context);
    final topicHeight = textScaler.scale(13) * 2.9;
    final cardHeight = 20 + 8 + topicHeight + 28;
    const gap = 10.0;
    final maxWidth = centered
        ? (suggestions.length == 1 ? 360.0 : 740.0)
        : (suggestions.length == 1 ? 300.0 : 540.0);
    return Align(
      alignment: centered ? Alignment.center : Alignment.centerLeft,
      widthFactor: centered ? null : 1,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final twoColumns =
                suggestions.length > 1 && constraints.maxWidth >= 420;
            final cardWidth = twoColumns
                ? (constraints.maxWidth - gap) / 2
                : constraints.maxWidth;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      CupertinoIcons.sparkles,
                      size: 14,
                      color: RoundtablePalette.accent,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '建议提问',
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const Spacer(),
                    if (pageCount > 1)
                      TextButton.icon(
                        key: const ValueKey('roundtable-suggestions-refresh'),
                        onPressed: _running != null || _loading
                            ? null
                            : () => setState(() {
                                  _suggestionPage =
                                      (_suggestionPage + 1) % pageCount;
                                }),
                        style: roundtableTextControlStyle.copyWith(
                          minimumSize: const WidgetStatePropertyAll(Size(0, 26)),
                          padding: const WidgetStatePropertyAll(
                            EdgeInsets.symmetric(horizontal: 8),
                          ),
                          foregroundColor: WidgetStatePropertyAll(
                            scheme.onSurfaceVariant,
                          ),
                        ),
                        icon: const Icon(CupertinoIcons.refresh, size: 12),
                        label: const Text('换一批', style: TextStyle(fontSize: 12)),
                      ),
                  ],
                ),
                const SizedBox(height: gap),
                Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final suggestion in suggestions)
                      SizedBox(
                        width: cardWidth,
                        height: cardHeight,
                        child: _SuggestedPromptCard(
                          key: ValueKey(
                            'roundtable-suggestion-${suggestion.id}-${suggestion.topic}',
                          ),
                          avatar: _suggestionAvatar(
                            suggestion.id,
                            suggestion.name,
                          ),
                          expertName: suggestion.name,
                          topic: suggestion.topic,
                          topicHeight: topicHeight,
                          enabled: _running == null && !_loading,
                          onTap: () => _sendSuggestedQuestion(
                            suggestion.id,
                            suggestion.topic,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _sendSuggestedQuestion(String expertId, String topic) {
    if (_loading || _running != null) return;
    final question = '请结合你的作品讲讲：$topic';
    setState(() {
      _selected
        ..clear()
        ..add(expertId);
      _session.selected = _selected.toSet();
      _selecting = false;
      _question.value = TextEditingValue(
        text: question,
        selection: TextSelection.collapsed(offset: question.length),
      );
    });
    unawaited(_send());
  }

  Widget _messageHistory() {
    if (_loading) return const Center(child: CupertinoActivityIndicator());
    final pending = _pendingQuestion;
    return LayoutBuilder(builder: (context, constraints) {
      final side = _expanded
          ? ((constraints.maxWidth - 800) / 2).clamp(24.0, double.infinity)
          : 24.0;
      if (_turns.isEmpty && pending == null) {
        final suggestions = _questionSuggestions(centered: true);
        final titleText = _experts.isEmpty
            ? '请先完成博主蒸馏后再开始对话。'
            : _selected.isEmpty
                ? '请先在左下角选择专家开始对话'
                : '圆桌专家已就座，今天想聊点什么？';
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(side, 24, side, 20),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (constraints.maxHeight - 44).clamp(0.0, double.infinity),
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 740),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      titleText,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).brightness ==
                                    Brightness.dark
                                ? Theme.of(context).colorScheme.onSurface
                                : RoundtablePalette.ink,
                          ),
                    ),
                    if (_experts.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        '所有回答均基于已蒸馏的博主作品与方法论，并附带原作品出处引用',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          height: 1.45,
                        ),
                      ),
                    ],
                    if (suggestions != null) ...[
                      const SizedBox(height: 24),
                      suggestions,
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      }
      final latestReplies =
          _turns.reversed.takeWhile((turn) => turn['role'] == 'assistant');
      final followUp = pending == null &&
              latestReplies.isNotEmpty &&
              latestReplies.every((turn) => turn['evidence'] == '[]')
          ? _questionSuggestions()
          : null;

      return SingleChildScrollView(
        key: const ValueKey('roundtable-chat-messages'),
        controller: _messages,
        padding: EdgeInsets.fromLTRB(side, 20, side, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final turn in _turns) _message(turn),
            if (followUp != null)
              Padding(
                padding: const EdgeInsets.only(left: 36, bottom: 6),
                child: followUp,
              ),
            if (pending != null) ...[
              _message({'role': 'user', 'content': pending}),
              for (final streamingTurn in _streamingTurns)
                _message(streamingTurn),
              if (_streamingTurns.isEmpty)
                Semantics(
                  liveRegion: true,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        CupertinoActivityIndicator(),
                        SizedBox(width: 8),
                        Text('专家正在回答…'),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
      );
    });
  }

  Widget _message(LocalRow turn) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final messageStyle = theme.textTheme.bodyMedium?.copyWith(height: 1.55);
    if (turn['role'] == 'user') {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 540),
          margin: const EdgeInsets.only(bottom: 14, left: 36),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: dark
                ? scheme.primaryContainer
                : RoundtablePalette.userBubble,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(14),
              topRight: Radius.circular(14),
              bottomLeft: Radius.circular(14),
              bottomRight: Radius.circular(4),
            ),
          ),
          child: SelectableText(
            turn['content'] as String,
            style: messageStyle?.copyWith(
              color: dark
                  ? scheme.onPrimaryContainer
                  : RoundtablePalette.userBubbleInk,
            ),
          ),
        ),
      );
    }
    final snapshot = jsonDecode(turn['expert_snapshot'] as String);
    final expert = snapshot is Map ? snapshot['expert'] as Map? : null;
    final sources = (jsonDecode(turn['evidence'] as String) as List)
        .whereType<Map>()
        .toList();
    final creator = widget.creators
        .where((creator) => creator['id'] == expert?['id'])
        .firstOrNull;
    final name = expert == null
        ? '圆桌总结'
        : '${expert['name']}${expert['version'] == null ? '' : ' · v${expert['version']}'}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (creator != null && widget.avatarBuilder != null)
                widget.avatarBuilder!(creator, 26)
              else
                CircleAvatar(
                  radius: 13,
                  backgroundColor: dark
                      ? scheme.surfaceContainerHigh
                      : RoundtablePalette.inputFill,
                  child: Icon(
                    expert == null
                        ? Icons.summarize_outlined
                        : Icons.person_outline,
                    size: 15,
                    color: dark
                        ? scheme.onSurfaceVariant
                        : RoundtablePalette.secondary,
                  ),
                ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: dark ? scheme.onSurface : RoundtablePalette.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: 34),
            child: Container(
              key: const ValueKey('roundtable-expert-bubble'),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: dark
                    ? scheme.surfaceContainerHigh
                    : RoundtablePalette.aiCardFill,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(4),
                  topRight: Radius.circular(14),
                  bottomLeft: Radius.circular(14),
                  bottomRight: Radius.circular(14),
                ),
                border: Border.all(
                  color: dark
                      ? scheme.outlineVariant
                      : RoundtablePalette.aiCardBorder,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (turn['streaming'] == true &&
                      (turn['content'] as String).isEmpty)
                    _StreamingShimmerText(
                      text: '正在思考…',
                      style: messageStyle?.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: dark
                            ? scheme.onSurfaceVariant
                            : const Color(0xFF9CA3AF),
                      ),
                    )
                  else
                    SelectableText(
                      turn['content'] as String,
                      style: messageStyle?.copyWith(
                        color: dark ? scheme.onSurface : const Color(0xFF243446),
                      ),
                    ),
                  if (sources.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _RoundtableCitations(
                      key: ValueKey(turn['id'] ?? turn),
                      sources: sources,
                      onOpenEvidence: widget.onOpenEvidence,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SuggestedPromptCard extends StatefulWidget {
  const _SuggestedPromptCard({
    super.key,
    required this.avatar,
    required this.expertName,
    required this.topic,
    required this.topicHeight,
    required this.enabled,
    required this.onTap,
  });

  final Widget avatar;
  final String expertName;
  final String topic;
  final double topicHeight;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_SuggestedPromptCard> createState() => _SuggestedPromptCardState();
}

class _SuggestedPromptCardState extends State<_SuggestedPromptCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final activeHover = _hovered && widget.enabled;
    final baseBg =
        dark ? scheme.surfaceContainerHigh : RoundtablePalette.aiCardFill;
    final hoverBg = Color.alphaBlend(
      RoundtablePalette.accent.withValues(alpha: dark ? 0.14 : 0.05),
      dark ? scheme.surfaceContainerHigh : RoundtablePalette.surface,
    );
    final borderColor = activeHover
        ? RoundtablePalette.accent.withValues(alpha: 0.42)
        : (dark ? scheme.outlineVariant : RoundtablePalette.line);

    return MouseRegion(
      cursor: widget.enabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled ? widget.onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: activeHover ? hoverBg : baseBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor),
            boxShadow: activeHover
                ? [
                    BoxShadow(
                      color: RoundtablePalette.accent.withValues(alpha: 0.14),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : const <BoxShadow>[],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  widget.avatar,
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.expertName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: dark ? scheme.onSurface : RoundtablePalette.ink,
                      ),
                    ),
                  ),
                  AnimatedOpacity(
                    opacity: activeHover ? 1 : 0,
                    duration: const Duration(milliseconds: 150),
                    child: const Icon(
                      CupertinoIcons.arrow_up_right,
                      size: 14,
                      color: RoundtablePalette.accent,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: widget.topicHeight,
                child: Text(
                  widget.topic,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    color: widget.enabled
                        ? (dark ? scheme.onSurface : RoundtablePalette.ink)
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoundtableCitations extends StatefulWidget {
  const _RoundtableCitations({
    super.key,
    required this.sources,
    required this.onOpenEvidence,
  });

  final List<Map> sources;
  final ValueChanged<Map<String, dynamic>>? onOpenEvidence;

  @override
  State<_RoundtableCitations> createState() => _RoundtableCitationsState();
}

class _RoundtableCitationsState extends State<_RoundtableCitations> {
  static const _collapsedLimit = 3;
  bool _showAll = false;

  List<Map> _dedupeSources(List<Map> sources) {
    final result = <Map>[];
    final seen = <String>{};
    for (final source in sources) {
      final workId = (source['work_id'] as String?)?.trim() ?? '';
      final url = (source['url'] as String?)?.trim() ?? '';
      final rawTitle = normalizeCreatorWorkTitle(source['title']);
      final key = workId.isNotEmpty
          ? 'work:$workId'
          : url.isNotEmpty
              ? 'url:$url'
              : rawTitle.isNotEmpty
                  ? 'title:$rawTitle'
                  : '';
      if (key.isEmpty || seen.add(key)) {
        result.add(source);
      }
    }
    return result;
  }

  String _pillLabel(int index, Map source) {
    final rawTitle = normalizeCreatorWorkTitle(source['title']);
    if (rawTitle.isNotEmpty) {
      return '《$rawTitle》';
    }
    final excerpt = ((source['text'] as String?) ?? '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (excerpt.isEmpty) return '[${index + 1}]';
    return excerpt;
  }

  @override
  Widget build(BuildContext context) {
    final deduped = _dedupeSources(widget.sources);
    final total = deduped.length;
    final visible = _showAll || total <= _collapsedLimit
        ? deduped
        : deduped.take(_collapsedLimit).toList();
    final hiddenCount = total - visible.length;

    return Wrap(
      key: const ValueKey('roundtable-citation-details'),
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final (index, source) in visible.indexed)
          _RoundtableCitationPill(
            key: ValueKey('roundtable-citation-pill-$index'),
            label: _pillLabel(index, source),
            archived:
                widget.onOpenEvidence != null && source['work_id'] is String,
            onTap: () => _openSource(source),
          ),
        if (total > _collapsedLimit)
          _RoundtableCitationToggleChip(
            key: const ValueKey('roundtable-citations-toggle'),
            label: _showAll ? '收起引用' : '展开其余 $hiddenCount 条',
            expanded: _showAll,
            onTap: () => setState(() => _showAll = !_showAll),
          ),
      ],
    );
  }

  void _openSource(Map source) {
    if (widget.onOpenEvidence != null && source['work_id'] is String) {
      widget.onOpenEvidence!(Map<String, dynamic>.from(source));
      return;
    }
    final url = Uri.tryParse('${source['url']}');
    if (url?.scheme == 'https' && url?.host == 'www.douyin.com') {
      launchUrl(url!, mode: LaunchMode.externalApplication);
    }
  }
}

class _RoundtableCitationPill extends StatelessWidget {
  const _RoundtableCitationPill({
    super.key,
    required this.label,
    required this.archived,
    required this.onTap,
  });

  final String label;
  final bool archived;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final accent = archived ? RoundtablePalette.accent : scheme.primary;
    final bg = dark ? scheme.surface : RoundtablePalette.surface;
    final border = dark ? scheme.outlineVariant : RoundtablePalette.line;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(CupertinoIcons.doc_text, size: 13, color: accent),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.3,
                    color: accent,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Icon(CupertinoIcons.arrow_up_right, size: 12, color: accent),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoundtableCitationToggleChip extends StatelessWidget {
  const _RoundtableCitationToggleChip({
    super.key,
    required this.label,
    required this.expanded,
    required this.onTap,
  });

  final String label;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.55),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(width: 4),
            UiCollapsibleChevron(
              expanded: expanded,
              size: 11,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class _StreamingShimmerText extends StatefulWidget {
  const _StreamingShimmerText({required this.text, this.style});

  final String text;
  final TextStyle? style;

  @override
  State<_StreamingShimmerText> createState() => _StreamingShimmerTextState();
}

class _StreamingShimmerTextState extends State<_StreamingShimmerText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final baseColor = widget.style?.color ?? const Color(0xFF9CA3AF);
    final highlightColor = baseColor.withValues(alpha: 0.35);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final slide = _controller.value * 2 - 0.5;
        return ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment(slide - 0.4, 0),
            end: Alignment(slide + 0.4, 0),
            colors: [baseColor, highlightColor, baseColor],
            stops: const [0.0, 0.5, 1.0],
          ).createShader(bounds),
          child: child,
        );
      },
      child: Text(widget.text, style: widget.style),
    );
  }
}
