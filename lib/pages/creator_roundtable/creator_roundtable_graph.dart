import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:zhiban_ui/zhiban_ui.dart';

import '../local_workspace/services/local_workspace_store.dart';
import 'services/creator_subtitles.dart';
import 'services/creator_graph_topics.dart';
import 'services/creator_graph_precedence.dart';
import 'creator_roundtable_controls.dart';
import 'creator_roundtable_style.dart';

enum _GraphKind { author, creator, topic, method, condition }

typedef _GraphNode = ({String id, String label, _GraphKind kind});
typedef _GraphEdge = ({String from, String to});
const _graphRoot = 'graph-root';
const _constellationNodeThreshold = 12;
String _edgeId(_GraphEdge edge) => 'edge:${edge.from}:${edge.to}';

bool _isGenericConditionText(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return true;
  return trimmed == '按原文所述场景适用' ||
      trimmed == '原文未说明额外边界' ||
      trimmed.startsWith('原文未说明') ||
      trimmed.startsWith('原文未提供') ||
      trimmed.startsWith('资料未说明') ||
      trimmed.startsWith('资料未提供');
}

typedef _GraphOptions = ({bool scatter, bool collapsed, String? creatorId});

class _GraphModel {
  const _GraphModel({
    required this.primaryCreatorId,
    required this.aggregate,
    required this.hasMethods,
    required this.nodes,
    required this.edges,
    required this.precedingEdges,
    required this.methodRefs,
  });

  final String primaryCreatorId;
  final bool aggregate;
  final bool hasMethods;
  final List<_GraphNode> nodes;
  final Set<_GraphEdge> edges;
  final Set<_GraphEdge> precedingEdges;
  final Map<String, List<Map<String, dynamic>>> methodRefs;
}

class CreatorRoundtableGraph extends StatefulWidget {
  const CreatorRoundtableGraph({
    super.key,
    required this.experts,
    this.title,
    this.onOpenWork,
  })  : full = false,
        selection = null,
        transform = null,
        _viewOptions = null;

  const CreatorRoundtableGraph._fullscreen({
    required this.experts,
    this.onOpenWork,
    this.selection,
    this.transform,
    ValueNotifier<_GraphOptions>? options,
  })  : title = null,
        full = true,
        _viewOptions = options;
  final List<LocalRow> experts;
  final String? title;
  final void Function(String creatorId, Map<String, dynamic> evidence)?
      onOpenWork;
  final bool full;
  final ValueNotifier<String?>? selection;
  final TransformationController? transform;
  final ValueNotifier<_GraphOptions>? _viewOptions;

  @override
  State<CreatorRoundtableGraph> createState() => _CreatorRoundtableGraphState();
}

class _CreatorRoundtableGraphState extends State<CreatorRoundtableGraph>
    with SingleTickerProviderStateMixin {
  late final _transform = widget.transform ?? TransformationController();
  late final _selection = widget.selection ?? ValueNotifier<String?>(null);
  late final _options = widget._viewOptions ??
      ValueNotifier<_GraphOptions>(
          (scatter: false, collapsed: false, creatorId: null));
  late final TabController _viewTabs;
  final ValueNotifier<String?> _hoveredNode = ValueNotifier<String?>(null);
  final ValueNotifier<Offset?> _hoverViewportPos = ValueNotifier<Offset?>(null);
  List<LocalRow>? _cachedExperts;
  _GraphModel? _cachedModel;
  _GraphModel? _cachedConstellationModel;
  bool? _cachedConstellationScatter;
  _ConstellationLayout? _cachedConstellation;
  String? _autoFitDataKey;
  String? _autoFitViewportKey;
  bool _userAdjustedTransform = false;

  @override
  void initState() {
    super.initState();
    _viewTabs = TabController(
        length: 2, initialIndex: _options.value.scatter ? 1 : 0, vsync: this);
    _selection.addListener(_onSelectionChanged);
    _options.addListener(_onOptionsChanged);
  }

  bool _sameGraphInputs(List<LocalRow>? a, List<LocalRow> b) {
    if (a == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final left = a[i];
      final right = b[i];
      if (identical(left, right)) continue;
      if (left['id'] != right['id'] ||
          left['name'] != right['name'] ||
          left['content'] != right['content'] ||
          left['evidence'] != right['evidence']) {
        return false;
      }
    }
    return true;
  }

  _GraphModel _graphModel(List<LocalRow> experts) {
    if (_cachedModel != null && _sameGraphInputs(_cachedExperts, experts)) {
      return _cachedModel!;
    }
    final model = _parseGraphModel(experts);
    _cachedExperts = List<LocalRow>.of(experts);
    _cachedModel = model;
    _cachedConstellationModel = null;
    _cachedConstellation = null;
    return model;
  }

  _ConstellationLayout _constellationFor(_GraphModel model, bool scatter) {
    if (_cachedConstellation != null &&
        identical(_cachedConstellationModel, model) &&
        _cachedConstellationScatter == scatter) {
      return _cachedConstellation!;
    }
    final layout = _buildConstellationLayout(
      model.nodes,
      model.edges,
      model.precedingEdges,
      scatter: scatter,
    );
    _cachedConstellationModel = model;
    _cachedConstellationScatter = scatter;
    _cachedConstellation = layout;
    return layout;
  }

  _GraphModel _parseGraphModel(List<LocalRow> experts) {
    final expert = experts.first;
    final aggregate = experts.length > 1;
    final content = jsonDecode(expert['content'] as String) as Map;
    var allMethods =
        (content['methods'] as List).whereType<Map<String, dynamic>>().toList();
    final evidence = (jsonDecode(expert['evidence'] as String) as List)
        .whereType<Map<String, dynamic>>()
        .toList();
    final byId = {for (final source in evidence) source['id']: source};
    final precedingSources = <_GraphEdge, Map<String, dynamic>>{};
    final members = <String, Map<String, Map<String, dynamic>>>{};
    var allSources = {
      for (final method in allMethods)
        method['id']: (method['steps'] as List)
            .whereType<Map>()
            .expand((step) => step['evidence_ids'] as List)
            .toSet()
            .map((id) => byId[id])
            .whereType<Map<String, dynamic>>()
            .toList(),
    };
    if (aggregate) {
      final themes = <String, Map<String, dynamic>>{};
      final sources = <Object?, List<Map<String, dynamic>>>{};
      for (final row in experts) {
        final entries = (jsonDecode(row['evidence'] as String) as List)
            .whereType<Map<String, dynamic>>();
        final available = {for (final source in entries) source['id']: source};
        final rowContent = jsonDecode(row['content'] as String) as Map;
        final methods =
            (rowContent['methods'] as List).whereType<Map<String, dynamic>>();
        final byMethod = {for (final method in methods) method['id']: method};
        for (final edge in creatorGraphPrecedence(rowContent)) {
          if (available[edge.sourceId] case final source?) {
            precedingSources[(
              from: "${row['id']}:${edge.before}",
              to: "${row['id']}:${edge.after}"
            )] = {
              ...source,
              'graph_creator_id': row['id'],
              'graph_creator_name': row['name'],
              'graph_method': byMethod[edge.before]?['problem'] ?? '',
            };
          }
        }
        final coveredMethods = <Object?>{};
        for (final topic in creatorGraphTopics(row)) {
          final method = byMethod[topic.methodId];
          if (method == null) continue;
          final memberId = "${row['id']}:${topic.methodId}";
          for (final id in topic.evidenceIds) {
            final source = available[id];
            if (source == null) continue;
            coveredMethods.add(topic.methodId);
            themes.putIfAbsent(
                topic.id,
                () => {
                      'id': topic.id,
                      'problem': topic.title,
                      'applies_when': topic.meaning,
                    });
            sources.putIfAbsent(topic.id, () => []).add({
              ...source,
              'graph_creator_id': row['id'],
              'graph_creator_name': row['name'],
              'graph_method': method['problem'],
              'graph_method_id': memberId,
            });
            members.putIfAbsent(topic.id, () => {})[memberId] = method;
          }
        }
        final fallbackTopicId = 'creator-topic:${row['id']}';
        for (final method in methods) {
          final methodKey = method['id'];
          if (coveredMethods.contains(methodKey)) continue;
          final evidenceIds = (method['steps'] as List? ?? const [])
              .whereType<Map>()
              .expand((step) => step['evidence_ids'] as List? ?? const [])
              .toSet();
          final memberId = "${row['id']}:$methodKey";
          for (final id in evidenceIds) {
            final source = available[id];
            if (source == null) continue;
            themes.putIfAbsent(
                fallbackTopicId,
                () => {
                      'id': fallbackTopicId,
                      'problem': '${row['name']}',
                      'applies_when': '',
                    });
            sources.putIfAbsent(fallbackTopicId, () => []).add({
              ...source,
              'graph_creator_id': row['id'],
              'graph_creator_name': row['name'],
              'graph_method': method['problem'],
              'graph_method_id': memberId,
            });
            members.putIfAbsent(fallbackTopicId, () => {})[memberId] = method;
          }
        }
      }
      allMethods = themes.values.toList();
      allSources = sources;
    } else {
      for (final edge in creatorGraphPrecedence(content)) {
        if (byId[edge.sourceId] case final source?) {
          precedingSources[(from: edge.before, to: edge.after)] = source;
        }
      }
    }
    final methods = allMethods
        .where((method) => (allSources[method['id']] ?? const []).isNotEmpty)
        .toList();
    final edges = <_GraphEdge>{};
    final additionalNodes = <_GraphNode>[];
    final methodRefs = <String, List<Map<String, dynamic>>>{};
    void link(String from, String to, List<Map<String, dynamic>> sources) {
      final edge = (from: from, to: to);
      if (sources.isEmpty || !edges.add(edge)) return;
      methodRefs[_edgeId(edge)] = sources;
    }

    void conditions(String parent, Map<String, dynamic> method,
        List<Map<String, dynamic>> sources) {
      for (final (key, label) in [('applies_when', '适用条件'), ('limits', '边界')]) {
        final text = method[key] as String? ?? '';
        if (_isGenericConditionText(text) || sources.isEmpty) continue;
        final conditionId = 'condition:$parent:$key';
        additionalNodes.add((
          id: conditionId,
          label: '$label · $text',
          kind: _GraphKind.condition,
        ));
        methodRefs[conditionId] = sources;
        link(parent, conditionId, sources);
      }
    }

    final topLevelNodes = <_GraphNode>[];
    if (aggregate && methods.length > 16) {
      // Fragmented multi-creator graph: keep cross-creator shared topics directly
      // under root, and group single-creator topics under Creator Hubs (collapsing
      // 1-to-1 singleton topic wrappers) so root never turns into a 150-ray starburst.
      final creatorNames = <String, String>{
        for (final row in experts) '${row['id']}': '${row['name']}',
      };
      final creatorHubSources = <String, List<Map<String, dynamic>>>{};
      final creatorHubAdded = <String>{};

      void ensureCreatorHub(String creatorId) {
        final hubId = 'creator-hub:$creatorId';
        if (!creatorHubAdded.add(hubId)) return;
        topLevelNodes.add((
          id: hubId,
          label: creatorNames[creatorId] ?? creatorId,
          kind: _GraphKind.creator,
        ));
      }

      for (final method in methods) {
        final topicId = method['id'] as String;
        final sources = allSources[topicId]!;
        final topicMembers = members[topicId]!;
        final topicCreators = <String>{
          for (final source in sources)
            if (source['graph_creator_id'] is String)
              source['graph_creator_id'] as String,
        };

        if (topicCreators.length >= 2) {
          // Cross-creator shared topic stays directly under root.
          topLevelNodes.add((
            id: topicId,
            label: '${method['problem']}',
            kind: _GraphKind.topic,
          ));
          methodRefs[topicId] = sources;
          link(_graphRoot, topicId, sources);
          for (final entry in topicMembers.entries) {
            final memberSources = sources
                .where((source) => source['graph_method_id'] == entry.key)
                .toList();
            if (memberSources.isEmpty) continue;
            additionalNodes.add((
              id: entry.key,
              label: entry.value['problem'] as String,
              kind: _GraphKind.method,
            ));
            methodRefs[entry.key] = memberSources;
            link(topicId, entry.key, memberSources);
            conditions(entry.key, entry.value, memberSources);
          }
        } else {
          final creatorId = topicCreators.isNotEmpty
              ? topicCreators.first
              : '${expert['id'] ?? ''}';
          final hubId = 'creator-hub:$creatorId';
          ensureCreatorHub(creatorId);
          creatorHubSources.putIfAbsent(hubId, () => []).addAll(sources);

          final validMembers = [
            for (final entry in topicMembers.entries)
              (
                entry: entry,
                sources: sources
                    .where((s) => s['graph_method_id'] == entry.key)
                    .toList(),
              ),
          ].where((item) => item.sources.isNotEmpty).toList();

          if (validMembers.length >= 2) {
            // Genuine multi-method topic under this creator.
            additionalNodes.add((
              id: topicId,
              label: '${method['problem']}',
              kind: _GraphKind.topic,
            ));
            methodRefs[topicId] = sources;
            link(hubId, topicId, sources);
            for (final item in validMembers) {
              additionalNodes.add((
                id: item.entry.key,
                label: item.entry.value['problem'] as String,
                kind: _GraphKind.method,
              ));
              methodRefs[item.entry.key] = item.sources;
              link(topicId, item.entry.key, item.sources);
              conditions(item.entry.key, item.entry.value, item.sources);
            }
          } else {
            // Singleton topic wrapper: connect the method directly to its creator hub.
            for (final item in validMembers) {
              additionalNodes.add((
                id: item.entry.key,
                label: item.entry.value['problem'] as String,
                kind: _GraphKind.method,
              ));
              methodRefs[item.entry.key] = item.sources;
              link(hubId, item.entry.key, item.sources);
              conditions(item.entry.key, item.entry.value, item.sources);
            }
          }
        }
      }

      for (final entry in creatorHubSources.entries) {
        methodRefs[entry.key] = entry.value;
        link(_graphRoot, entry.key, entry.value);
      }
    } else if (!aggregate && methods.length > 12) {
      // Single-creator dense graph: surface genuine multi-method topics as sub-hubs
      // and attach singleton methods directly under root.
      final methodById = {
        for (final m in methods) m['id'] as String: m,
      };
      final topicGroups = <String, ({String title, List<String> methodIds})>{};
      for (final topic in creatorGraphTopics(expert)) {
        if (!methodById.containsKey(topic.methodId)) continue;
        final group = topicGroups.putIfAbsent(
          topic.id,
          () => (title: topic.title, methodIds: <String>[]),
        );
        if (!group.methodIds.contains(topic.methodId)) {
          group.methodIds.add(topic.methodId);
        }
      }
      final groupedMethods = <String>{};
      for (final entry in topicGroups.entries) {
        if (entry.value.methodIds.length < 2) continue;
        final topicSources = <Map<String, dynamic>>[];
        for (final mid in entry.value.methodIds) {
          topicSources.addAll(allSources[mid] ?? const []);
        }
        if (topicSources.isEmpty) continue;
        topLevelNodes.add((
          id: entry.key,
          label: entry.value.title,
          kind: _GraphKind.topic,
        ));
        methodRefs[entry.key] = topicSources;
        link(_graphRoot, entry.key, topicSources);
        for (final mid in entry.value.methodIds) {
          final m = methodById[mid]!;
          final mSources = allSources[mid]!;
          groupedMethods.add(mid);
          additionalNodes.add((
            id: mid,
            label: '${m['problem']}',
            kind: _GraphKind.method,
          ));
          methodRefs[mid] = mSources;
          link(entry.key, mid, mSources);
          conditions(mid, m, mSources);
        }
      }
      for (final method in methods) {
        final methodId = method['id'] as String;
        if (groupedMethods.contains(methodId)) continue;
        final sources = allSources[methodId]!;
        topLevelNodes.add((
          id: methodId,
          label: '${method['problem']}',
          kind: _GraphKind.method,
        ));
        methodRefs[methodId] = sources;
        link(_graphRoot, methodId, sources);
        conditions(methodId, method, sources);
      }
    } else {
      for (final method in methods) {
        final methodId = method['id'] as String;
        final sources = allSources[methodId]!;
        topLevelNodes.add((
          id: methodId,
          label: '${method['problem']}',
          kind: aggregate ? _GraphKind.topic : _GraphKind.method,
        ));
        methodRefs[methodId] = sources;
        link(_graphRoot, methodId, sources);
        if (aggregate) {
          for (final entry in members[methodId]!.entries) {
            final memberSources = sources
                .where((source) => source['graph_method_id'] == entry.key)
                .toList();
            if (memberSources.isEmpty) continue;
            additionalNodes.add((
              id: entry.key,
              label: entry.value['problem'] as String,
              kind: _GraphKind.method,
            ));
            methodRefs[entry.key] = memberSources;
            link(methodId, entry.key, memberSources);
            conditions(entry.key, entry.value, memberSources);
          }
        } else {
          conditions(methodId, method, sources);
        }
      }
    }
    final precedingEdges = <_GraphEdge>{};
    for (final entry in precedingSources.entries) {
      final edge = entry.key;
      final source = entry.value;
      if (!methodRefs.containsKey(edge.from) ||
          !methodRefs.containsKey(edge.to)) {
        continue;
      }
      link(edge.from, edge.to, [source]);
      precedingEdges.add(edge);
    }
    final nodes = <_GraphNode>[
      (
        id: _graphRoot,
        label: aggregate ? '全部博主' : '${expert['name']}',
        kind: _GraphKind.author,
      ),
      ...topLevelNodes,
      ...additionalNodes,
    ];
    return _GraphModel(
      primaryCreatorId: '${expert['id'] ?? ''}',
      aggregate: aggregate,
      hasMethods: methods.isNotEmpty,
      nodes: nodes,
      edges: edges,
      precedingEdges: precedingEdges,
      methodRefs: methodRefs,
    );
  }

  void _onSelectionChanged() => setState(() {});

  void _onOptionsChanged() {
    final index = _options.value.scatter ? 1 : 0;
    if (_viewTabs.index != index) _viewTabs.index = index;
    setState(() {});
  }

  @override
  void dispose() {
    _selection.removeListener(_onSelectionChanged);
    _options.removeListener(_onOptionsChanged);
    _viewTabs.dispose();
    _hoveredNode.dispose();
    _hoverViewportPos.dispose();
    if (widget._viewOptions == null) _options.dispose();
    if (widget.selection == null) _selection.dispose();
    if (widget.transform == null) _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) =>
            _buildGraph(context, floatingWorks: constraints.maxWidth >= 820),
      );

  Widget _buildGraph(BuildContext context, {required bool floatingWorks}) {
    if (widget.experts.isEmpty) {
      return const Center(child: Text('暂无可展示的知识节点'));
    }
    final selectedNode = _selection.value;
    final options = _options.value;
    final scopedExperts = options.creatorId == null
        ? widget.experts
        : widget.experts
            .where((row) => '${row['id']}' == options.creatorId)
            .toList();
    final effectiveExperts =
        scopedExperts.isEmpty ? widget.experts : scopedExperts;
    final selectedCreatorName = options.creatorId == null
        ? '全部博主'
        : '${effectiveExperts.first['name'] ?? '全部博主'}';
    final model = _graphModel(effectiveExperts);
    final aggregate = model.aggregate;
    final nodes = model.nodes;
    final edges = model.edges;
    final precedingEdges = model.precedingEdges;
    final methodRefs = model.methodRefs;
    final scheme = Theme.of(context).colorScheme;
    final refs = methodRefs[selectedNode] ?? const [];
    final visibleWorkCount =
        refs.map((source) => source['work_id']).toSet().length;
    final typography = Theme.of(context).textTheme;

    Widget relatedWorks(double maxBodyHeight) => DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            boxShadow: const [
              BoxShadow(
                color: Color(0x14182332),
                blurRadius: 18,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Material(
            key: const ValueKey('roundtable-related-works'),
            color: RoundtablePalette.surface,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: RoundtablePalette.line),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  expanded: !options.collapsed,
                  child: Material(
                    color: const Color(0xFFFAFDFE),
                    child: InkWell(
                      hoverColor: RoundtablePalette.inputFill,
                      splashFactory: NoSplash.splashFactory,
                      splashColor: Colors.transparent,
                      highlightColor: Colors.transparent,
                      onTap: () => _options.value = (
                        scatter: options.scatter,
                        collapsed: !options.collapsed,
                        creatorId: options.creatorId,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.menu_book_outlined,
                              size: 15,
                              color: RoundtablePalette.accent,
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                '关联作品 · $visibleWorkCount',
                                style: typography.titleSmall?.copyWith(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: RoundtablePalette.ink,
                                ),
                              ),
                            ),
                            UiCollapsibleChevron(
                              expanded: !options.collapsed,
                              size: 13,
                              color: RoundtablePalette.muted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                UiAnimatedCollapse(
                  expanded: !options.collapsed,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Divider(height: 1, color: RoundtablePalette.line),
                  if (precedingEdges
                      .any((edge) => _edgeId(edge) == selectedNode))
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 9, 14, 2),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: scheme.tertiary.withValues(alpha: .10),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '前置关系 · 原文顺序',
                              style: typography.labelSmall?.copyWith(
                                color: scheme.tertiary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: maxBodyHeight),
                    child: ScrollbarTheme(
                      data: ScrollbarThemeData(
                        thickness: const WidgetStatePropertyAll(4),
                        radius: const Radius.circular(999),
                        thumbColor: WidgetStatePropertyAll(
                          RoundtablePalette.muted.withValues(alpha: .28),
                        ),
                      ),
                      child: ListView.separated(
                        key: ValueKey(selectedNode),
                        primary: false,
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(14, 6, 12, 8),
                        itemCount: refs.length,
                        separatorBuilder: (_, index) {
                          final prev = refs[index];
                          final next = refs[index + 1];
                          final sameGroup = aggregate &&
                              prev['graph_creator_name'] ==
                                  next['graph_creator_name'] &&
                              prev['graph_method'] == next['graph_method'];
                          return Divider(
                            height: 1,
                            color: sameGroup
                                ? RoundtablePalette.line.withValues(alpha: .65)
                                : RoundtablePalette.line,
                          );
                        },
                        itemBuilder: (context, index) {
                          final source = refs[index];
                          final prev = index > 0 ? refs[index - 1] : null;
                          final showGroupHeader = aggregate &&
                              (prev == null ||
                                  prev['graph_creator_name'] !=
                                      source['graph_creator_name'] ||
                                  prev['graph_method'] !=
                                      source['graph_method']);
                          final creatorName =
                              '${source['graph_creator_name'] ?? ''}'.trim();
                          final methodTitle =
                              '${source['graph_method'] ?? ''}'.trim();
                          return Padding(
                            padding: EdgeInsets.only(
                              top: showGroupHeader && index > 0 ? 10 : 8,
                              bottom: 9,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (showGroupHeader) ...[
                                  Container(
                                    width: double.infinity,
                                    margin: const EdgeInsets.only(bottom: 7),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: RoundtablePalette.inputFill,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: RoundtablePalette.line
                                            .withValues(alpha: .8),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        if (creatorName.isNotEmpty)
                                          Text(
                                            creatorName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: RoundtablePalette.accent,
                                              height: 1.25,
                                            ),
                                          ),
                                        if (methodTitle.isNotEmpty) ...[
                                          if (creatorName.isNotEmpty)
                                            const SizedBox(height: 2),
                                          Text(
                                            methodTitle,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              color:
                                                  RoundtablePalette.secondary,
                                              height: 1.35,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: RoundtablePalette.inputFill,
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    creatorCompactEvidenceLocation(source),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                      color: RoundtablePalette.muted,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                      height: 1.2,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 5),
                                RoundtableCitationExcerpt(
                                  excerpt: Text(
                                    "${source['text']}",
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      color: RoundtablePalette.ink,
                                      height: 1.45,
                                    ),
                                  ),
                                  archived: widget.onOpenWork != null,
                                  onOpen: () {
                                    if (widget.onOpenWork
                                        case final openWork?) {
                                      openWork(
                                        source['graph_creator_id'] as String? ??
                                            model.primaryCreatorId,
                                        source,
                                      );
                                      return;
                                    }
                                    final url =
                                        Uri.tryParse('${source['url']}');
                                    if (url?.scheme == 'https' &&
                                        url?.host == 'www.douyin.com') {
                                      launchUrl(url!,
                                          mode: LaunchMode.externalApplication);
                                    }
                                  },
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
              ],
            ),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 14, 10),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: RoundtablePalette.line)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 10,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (widget.title case final title?)
                    Text(
                      title,
                      style: typography.titleMedium?.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: RoundtablePalette.ink,
                      ),
                    ),
                  Text(
                    '${nodes.length} 个节点 · ${edges.length} 条关系',
                    style: typography.bodySmall?.copyWith(
                      color: RoundtablePalette.muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (widget.experts.length > 1) ...[
              PopupMenuButton<String?>(
                key: const ValueKey('roundtable-graph-creator-filter'),
                tooltip: '筛选博主',
                initialValue: options.creatorId,
                offset: const Offset(0, 36),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: const BorderSide(color: RoundtablePalette.line),
                ),
                onSelected: (value) {
                  final nextCreatorId = value == _graphRoot ? null : value;
                  if (nextCreatorId == options.creatorId) return;
                  _hoveredNode.value = null;
                  _hoverViewportPos.value = null;
                  _selection.value = null;
                  _userAdjustedTransform = false;
                  _options.value = (
                    scatter: options.scatter,
                    collapsed: options.collapsed,
                    creatorId: nextCreatorId,
                  );
                },
                itemBuilder: (context) => [
                  PopupMenuItem<String?>(
                    value: _graphRoot,
                    height: 36,
                    child: Row(
                      children: [
                        Icon(
                          options.creatorId == null
                              ? Icons.check
                              : Icons.group_outlined,
                          size: 15,
                          color: options.creatorId == null
                              ? scheme.primary
                              : RoundtablePalette.muted,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '全部博主 (${widget.experts.length})',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: options.creatorId == null
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const PopupMenuDivider(height: 1),
                  for (final row in widget.experts)
                    PopupMenuItem<String?>(
                      value: '${row['id']}',
                      height: 36,
                      child: Row(
                        children: [
                          Icon(
                            options.creatorId == '${row['id']}'
                                ? Icons.check
                                : Icons.person_outline,
                            size: 15,
                            color: options.creatorId == '${row['id']}'
                                ? scheme.primary
                                : RoundtablePalette.muted,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${row['name'] ?? ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: options.creatorId == '${row['id']}'
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                child: Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: RoundtablePalette.line),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.filter_list_rounded,
                        size: 14,
                        color: RoundtablePalette.muted,
                      ),
                      const SizedBox(width: 5),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 110),
                        child: Text(
                          selectedCreatorName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: typography.labelMedium?.copyWith(
                            color: RoundtablePalette.ink,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 15,
                        color: RoundtablePalette.muted,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Container(
              width: 104,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: RoundtablePalette.inputFill,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: RoundtablePalette.line),
              ),
              child: TabBar(
                controller: _viewTabs,
                dividerHeight: 0,
                // The indicator fills the segment, so it needs no underline space.
                indicatorWeight: 0,
                indicatorSize: TabBarIndicatorSize.tab,
                labelPadding: EdgeInsets.zero,
                labelColor: RoundtablePalette.ink,
                unselectedLabelColor: RoundtablePalette.muted,
                labelStyle: typography.labelMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
                unselectedLabelStyle: typography.labelMedium,
                mouseCursor: SystemMouseCursors.click,
                overlayColor:
                    const WidgetStatePropertyAll(Colors.transparent),
                splashBorderRadius: BorderRadius.circular(6),
                indicator: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: BorderRadius.circular(6),
                  boxShadow: [
                    BoxShadow(
                      color: scheme.shadow.withValues(alpha: .08),
                      offset: const Offset(0, 1),
                      blurRadius: 3,
                    ),
                  ],
                ),
                tabs: const [
                  Tab(height: 28, text: '网络'),
                  Tab(height: 28, text: '散点'),
                ],
                onTap: (index) => _options.value = (
                  scatter: index == 1,
                  collapsed: options.collapsed,
                  creatorId: options.creatorId,
                ),
              ),
            ),
          ],
        ),
      ),
      Expanded(child: LayoutBuilder(builder: (context, viewport) {
        final useConstellation = nodes.length > _constellationNodeThreshold;
        final minScale = useConstellation ? 0.15 : 0.25;
        final maxScale = useConstellation ? 4.0 : 3.0;
        final graphWidth =
            math.max(360.0, viewport.maxWidth - (floatingWorks ? 290 : 0));
        final graphHeight = math.max(200.0, viewport.maxHeight - 48);
        TextStyle labelStyle(_GraphNode node) =>
            typography.labelMedium!.copyWith(
              fontSize: switch (node.kind) {
                _GraphKind.author => 13.0,
                _GraphKind.creator => 12.5,
                _GraphKind.condition => 11.5,
                _ => null,
              },
              height: 1.25,
              fontWeight: switch (node.kind) {
                _GraphKind.author => FontWeight.w700,
                _GraphKind.creator => FontWeight.w700,
                _GraphKind.topic => FontWeight.w600,
                _GraphKind.method => FontWeight.w500,
                _GraphKind.condition => FontWeight.w400,
              },
            );
        final constellation =
            useConstellation ? _constellationFor(model, options.scatter) : null;
        final layout = useConstellation
            ? null
            : _graphLayout(
                nodes,
                edges,
                precedingEdges,
                Size(graphWidth, graphHeight),
                Directionality.of(context),
                MediaQuery.textScalerOf(context),
                labelStyle,
                scatter: options.scatter,
              );
        final boxes = layout?.boxes;
        final contentSize = useConstellation
            ? constellation!.size
            : Size(
                math.max(graphWidth, layout!.size.width),
                math.max(graphHeight + 48, layout.size.height),
              );
        final fitTransform = useConstellation
            ? _fitConstellationTransform(
                contentSize: contentSize,
                availableSize: Size(
                  math.max(360.0, viewport.maxWidth),
                  math.max(200.0, viewport.maxHeight),
                ),
              )
            : _fitTransform(
                contentSize: contentSize,
                availableSize:
                    Size(graphWidth, math.max(200.0, viewport.maxHeight)),
              );
        final dataKey =
            '${effectiveExperts.map((e) => '${e['id']}:${e['version']}').join(',')}|${options.scatter}|${options.creatorId}|$useConstellation';
        final viewportKey =
            '$dataKey|${viewport.maxWidth.round()}x${viewport.maxHeight.round()}';
        if (_autoFitDataKey != dataKey) {
          _autoFitDataKey = dataKey;
          _userAdjustedTransform = false;
        }
        if (widget.transform == null &&
            !_userAdjustedTransform &&
            _autoFitViewportKey != viewportKey) {
          _autoFitViewportKey = viewportKey;
          final target = fitTransform.clone();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted &&
                !_userAdjustedTransform &&
                _autoFitViewportKey == viewportKey) {
              _transform.value = target;
            }
          });
        }
        void select(String? id) =>
            _selection.value = (id == null || id == _graphRoot) ? null : id;
        final lines = useConstellation
            ? null
            : _GraphLinks(
                boxes: boxes!,
                edges: edges,
                preceding: precedingEdges,
                selected: selectedNode,
                color: scheme.outlineVariant.withValues(alpha: .72),
                activeColor: scheme.primary,
                precedingColor: scheme.tertiary,
              );
        final canvas = Color.alphaBlend(
            scheme.primary.withValues(alpha: .018), scheme.surface);
        Color nodeColor(_GraphKind kind) => switch (kind) {
              _GraphKind.author => RoundtablePalette.ink,
              _GraphKind.creator => const Color(0xFF0F766E),
              _GraphKind.topic => scheme.primary,
              _GraphKind.method => const Color(0xFF2D6E9E),
              _GraphKind.condition => scheme.tertiary,
            };
        final nodeById = useConstellation
            ? {for (final node in nodes) node.id: node}
            : null;
        final nebulaPainter = useConstellation
            ? _NebulaGraphPainter(
                nodes: nodes,
                nodeById: nodeById!,
                edges: edges,
                preceding: precedingEdges,
                layout: constellation!,
                transform: _transform,
                hoveredNode: _hoveredNode,
                selected: selectedNode,
                scatter: options.scatter,
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
                creatorColor: const Color(0xFF0F766E),
                primaryColor: scheme.primary,
                methodColor: const Color(0xFF2D6E9E),
                conditionColor: scheme.tertiary,
                edgeColor: scheme.outlineVariant,
                surfaceColor: RoundtablePalette.surface,
              )
            : null;
        return ClipRect(
          child: ColoredBox(
          color: canvas,
          child: Stack(children: [
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter:
                      _GraphGrid(scheme.outlineVariant.withValues(alpha: .55)),
                ),
              ),
            ),
            if (useConstellation)
              Positioned.fill(
                child: ValueListenableBuilder<String?>(
                  valueListenable: _hoveredNode,
                  builder: (context, hovered, child) => MouseRegion(
                    cursor: hovered != null
                        ? SystemMouseCursors.click
                        : SystemMouseCursors.grab,
                    onHover: (event) {
                      final hit = _hitTestConstellationNode(
                        event.localPosition,
                        constellation!,
                        _transform.value,
                        nodes,
                        focusNodeId: _hoveredNode.value ?? selectedNode,
                      );
                      if (_hoveredNode.value != hit) {
                        _hoveredNode.value = hit;
                      }
                      _hoverViewportPos.value =
                          hit == null ? null : event.localPosition;
                    },
                    onExit: (_) {
                      if (_hoveredNode.value != null) {
                        _hoveredNode.value = null;
                      }
                      if (_hoverViewportPos.value != null) {
                        _hoverViewportPos.value = null;
                      }
                    },
                    child: child,
                  ),
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTapUp: (details) {
                      final hitNode = _hitTestConstellationNode(
                        details.localPosition,
                        constellation!,
                        _transform.value,
                        nodes,
                        focusNodeId: _hoveredNode.value ?? selectedNode,
                      );
                      if (hitNode != null) {
                        select(hitNode);
                        return;
                      }
                      if (!options.scatter) {
                        final hitEdge = _hitTestConstellationEdge(
                          details.localPosition,
                          constellation,
                          _transform.value,
                          edges,
                          precedingEdges,
                        );
                        if (hitEdge != null) {
                          select(_edgeId(hitEdge));
                          return;
                        }
                      }
                      select(null);
                    },
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: InteractiveViewer(
                            constrained: false,
                            transformationController: _transform,
                            minScale: minScale,
                            maxScale: maxScale,
                            boundaryMargin:
                                const EdgeInsets.all(double.infinity),
                            onInteractionStart: (_) {
                              if (_hoveredNode.value != null) {
                                _hoveredNode.value = null;
                              }
                              if (_hoverViewportPos.value != null) {
                                _hoverViewportPos.value = null;
                              }
                            },
                            onInteractionEnd: (_) =>
                                _userAdjustedTransform = true,
                            child: SizedBox(
                              width: contentSize.width,
                              height: contentSize.height,
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: IgnorePointer(
                            child: RepaintBoundary(
                              child: CustomPaint(
                                key: const ValueKey('roundtable-graph-nebula'),
                                painter: nebulaPainter,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              Positioned.fill(
                  child: InteractiveViewer(
                constrained: false,
                transformationController: _transform,
                minScale: minScale,
                maxScale: maxScale,
                boundaryMargin: const EdgeInsets.all(double.infinity),
                onInteractionEnd: (_) => _userAdjustedTransform = true,
                child: SizedBox(
                  width: contentSize.width,
                  height: contentSize.height,
                  child: Stack(children: [
                    if (!options.scatter)
                      Positioned.fill(
                          child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (event) {
                          if (lines!.at(event.localPosition) case final edge?) {
                            select(_edgeId(edge));
                          }
                        },
                        child: CustomPaint(painter: lines),
                      )),
                    for (final node in nodes)
                      Positioned.fromRect(
                          rect: boxes![node.id]!,
                          child: Tooltip(
                              message: node.label,
                              child: FilterChip(
                                key: ValueKey('roundtable-graph-${node.id}'),
                                showCheckmark: false,
                                color:
                                    WidgetStateProperty.resolveWith((states) {
                                  if (states.contains(WidgetState.selected)) {
                                    return Color.alphaBlend(
                                        scheme.primary.withValues(alpha: .09),
                                        canvas);
                                  }
                                  if (states.contains(WidgetState.hovered) ||
                                      states.contains(WidgetState.focused)) {
                                    return scheme.primary
                                        .withValues(alpha: .05);
                                  }
                                  return Colors.transparent;
                                }),
                                side: selectedNode == node.id
                                    ? BorderSide(
                                        color: scheme.primary
                                            .withValues(alpha: .35))
                                    : BorderSide.none,
                                padding: selectedNode == node.id
                                    ? const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 2)
                                    : const EdgeInsets.symmetric(
                                        horizontal: 7, vertical: 3),
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                labelPadding:
                                    const EdgeInsetsDirectional.only(start: 5),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(6)),
                                visualDensity: VisualDensity.standard,
                                avatarBoxConstraints:
                                    const BoxConstraints.tightFor(
                                        width: 10, height: 10),
                                avatar: Icon(Icons.circle,
                                    size: switch (node.kind) {
                                      _GraphKind.author => 10,
                                      _GraphKind.creator => 9,
                                      _GraphKind.topic => 8,
                                      _GraphKind.method => 7,
                                      _GraphKind.condition => 5.5,
                                    },
                                    color: nodeColor(node.kind)),
                                selected: selectedNode == node.id,
                                label: Text(node.label,
                                    style: labelStyle(node).copyWith(
                                        color: selectedNode == node.id
                                            ? scheme.primary
                                            : node.kind == _GraphKind.condition
                                                ? RoundtablePalette.muted
                                                : scheme.onSurfaceVariant),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis),
                                onSelected: (_) => select(node.id),
                              ))),
                  ]),
                ),
              )),
            if (useConstellation)
              Positioned(
                top: 12,
                left: 12,
                child: IgnorePointer(
                  child: _ConstellationLegend(
                    hasCreators:
                        nodes.any((node) => node.kind == _GraphKind.creator),
                    hasTopics:
                        nodes.any((node) => node.kind == _GraphKind.topic),
                    creatorColor: const Color(0xFF0F766E),
                    primaryColor: scheme.primary,
                    methodColor: const Color(0xFF2D6E9E),
                    conditionColor: scheme.tertiary,
                  ),
                ),
              ),
            if (useConstellation)
              Positioned.fill(
                child: IgnorePointer(
                  child: ValueListenableBuilder<String?>(
                    valueListenable: _hoveredNode,
                    builder: (context, hoveredId, _) {
                      if (hoveredId == null) return const SizedBox.shrink();
                      final node = nodeById![hoveredId];
                      if (node == null) return const SizedBox.shrink();
                      return ValueListenableBuilder<Offset?>(
                        valueListenable: _hoverViewportPos,
                        builder: (context, pointerPos, _) {
                          if (pointerPos == null) {
                            return const SizedBox.shrink();
                          }
                          final nodeRefs = methodRefs[hoveredId] ?? const [];
                          final workCount = nodeRefs
                              .map((s) => s['work_id'])
                              .toSet()
                              .length;
                          final drawerReserved =
                              floatingWorks && refs.isNotEmpty ? 292.0 : 12.0;
                          return _ConstellationTooltipOverlay(
                            node: node,
                            workCount: workCount,
                            selected: selectedNode == hoveredId,
                            pointerPos: pointerPos,
                            viewportSize: viewport.biggest,
                            rightSafeInset: drawerReserved,
                            dotColor: nodeColor(node.kind),
                          );
                        },
                      );
                    },
                  ),
                ),
              ),
            if (!model.hasMethods)
              const Positioned(top: 88, left: 18, child: Text('暂无可展示的知识节点')),
            if (floatingWorks && refs.isNotEmpty)
              Positioned(
                top: 12,
                right: 12,
                width: 276,
                child:
                    relatedWorks((viewport.maxHeight - 88).clamp(0.0, 340.0)),
              ),
            Positioned(
              left: 10,
              bottom: 8,
              child: Material(
                color: scheme.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(color: scheme.outlineVariant),
                ),
                child: ValueListenableBuilder<Matrix4>(
                  valueListenable: _transform,
                  builder: (context, transform, _) {
                    final scale = transform.getMaxScaleOnAxis();
                    final center = viewport.biggest.center(Offset.zero);
                    return Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                          style: roundtableIconControlStyle,
                          tooltip: '缩小图谱',
                          icon: const Icon(Icons.remove),
                          onPressed: scale <= minScale + 0.01
                              ? null
                              : () => _setZoom(
                                  scale - .25, center, minScale, maxScale)),
                      Text('${(scale * 100).round()}%'),
                      IconButton(
                          style: roundtableIconControlStyle,
                          tooltip: '放大图谱',
                          icon: const Icon(Icons.add),
                          onPressed: scale >= maxScale - 0.001
                              ? null
                              : () => _setZoom(
                                  scale + .25, center, minScale, maxScale)),
                      IconButton(
                          style: roundtableIconControlStyle,
                          tooltip: '复位图谱',
                          icon: const Icon(Icons.center_focus_strong),
                          onPressed: () {
                            _userAdjustedTransform = false;
                            _transform.value = fitTransform.clone();
                          }),
                      if (!widget.full)
                        IconButton(
                          style: roundtableIconControlStyle,
                          tooltip: '全屏知识图谱',
                          icon: const Icon(Icons.fullscreen),
                          onPressed: () => showRoundtableDialog<void>(
                              context: context,
                              builder: (context) => Dialog.fullscreen(
                                      child: Scaffold(
                                    appBar: AppBar(
                                        title: const Text('知识图谱'),
                                        leading: BackButton(
                                            onPressed: () =>
                                                Navigator.pop(context))),
                                    body: CreatorRoundtableGraph._fullscreen(
                                        experts: widget.experts,
                                        onOpenWork: widget.onOpenWork,
                                        selection: _selection,
                                        transform: _transform,
                                        options: _options),
                                  ))),
                        ),
                    ]);
                  },
                ),
              ),
            ),
          ]),
        ),
        );
      })),
      if (!floatingWorks && refs.isNotEmpty)
        Padding(
          padding: const EdgeInsets.all(10),
          child: relatedWorks(152),
        ),
    ]);
  }

  Matrix4 _fitTransform({
    required Size contentSize,
    required Size availableSize,
  }) {
    if (contentSize.width <= availableSize.width + 1 &&
        contentSize.height <= availableSize.height + 1) {
      return Matrix4.identity();
    }
    final padX = math.max(0.0, availableSize.width - 24);
    final padY = math.max(0.0, availableSize.height - 24);
    final scale = math
        .min(padX / contentSize.width, padY / contentSize.height)
        .clamp(.30, 1.0)
        .toDouble();
    final tx = (availableSize.width - contentSize.width * scale) / 2;
    final ty = (availableSize.height - contentSize.height * scale) / 2;
    return Matrix4.identity()
      ..setEntry(0, 0, scale)
      ..setEntry(1, 1, scale)
      ..setEntry(2, 2, scale)
      ..setEntry(0, 3, tx)
      ..setEntry(1, 3, ty);
  }

  Matrix4 _fitConstellationTransform({
    required Size contentSize,
    required Size availableSize,
  }) {
    final padX = math.max(120.0, availableSize.width - 40);
    final padY = math.max(120.0, availableSize.height - 40);
    final scale = math
        .min(
          padX / math.max(1.0, contentSize.width),
          padY / math.max(1.0, contentSize.height),
        )
        .clamp(.15, 1.0)
        .toDouble();
    final tx = (availableSize.width - contentSize.width * scale) / 2;
    final ty = (availableSize.height - contentSize.height * scale) / 2;
    return Matrix4.identity()
      ..setEntry(0, 0, scale)
      ..setEntry(1, 1, scale)
      ..setEntry(2, 2, scale)
      ..setEntry(0, 3, tx)
      ..setEntry(1, 3, ty);
  }

  void _setZoom(double value, Offset center, double minScale, double maxScale) {
    _userAdjustedTransform = true;
    final scale = value.clamp(minScale, maxScale).toDouble();
    final anchor = _transform.toScene(center);
    _transform.value = Matrix4.identity()
      ..setEntry(0, 0, scale)
      ..setEntry(1, 1, scale)
      ..setEntry(2, 2, scale)
      ..setEntry(0, 3, center.dx - anchor.dx * scale)
      ..setEntry(1, 3, center.dy - anchor.dy * scale);
  }
}

typedef _GraphLayoutResult = ({Map<String, Rect> boxes, Size size});

_GraphLayoutResult _graphLayout(
  List<_GraphNode> nodes,
  Set<_GraphEdge> edges,
  Set<_GraphEdge> preceding,
  Size area,
  TextDirection direction,
  TextScaler textScaler,
  TextStyle Function(_GraphNode) labelStyle, {
  required bool scatter,
}) {
  final children = <String, List<String>>{};
  for (final edge in edges) {
    if (preceding.contains(edge)) continue;
    children.putIfAbsent(edge.from, () => []).add(edge.to);
  }

  final leafCounts = <String, int>{};
  final visiting = <String>{};
  int countLeaves(String id) {
    if (leafCounts.containsKey(id)) return leafCounts[id]!;
    if (!visiting.add(id)) return 1;
    final total = children[id]?.fold<int>(
          0,
          (sum, child) => sum + countLeaves(child),
        ) ??
        1;
    visiting.remove(id);
    return leafCounts[id] = math.max(1, total);
  }

  countLeaves(_graphRoot);
  final nodeById = {for (final node in nodes) node.id: node};
  final sizes = <String, Size>{};
  for (final node in nodes) {
    final maxWidth = node.kind == _GraphKind.condition
        ? (area.width * .22).clamp(112.0, 168.0)
        : (area.width * .25).clamp(112.0, 180.0);
    final painter = TextPainter(
      text: TextSpan(text: node.label, style: labelStyle(node)),
      textDirection: direction,
      textScaler: textScaler,
      maxLines: 2,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth);
    // Chip padding (14), border (2), dot (10), label gap (5), plus slack so
    // toggling selection never causes text wrapping or vertical clipping.
    sizes[node.id] = Size(painter.width.ceilToDouble() + 38,
        math.max(34.0, painter.height.ceilToDouble() + 14));
    painter.dispose();
  }

  // Build spanning tree by BFS depth so every node has a clear primary parent.
  final depthNodes = <int, List<String>>{0: [_graphRoot]};
  final depthOf = <String, int>{_graphRoot: 0};
  final treeChildren = <String, List<String>>{};
  final visited = <String>{_graphRoot};
  var frontier = <String>[_graphRoot];
  for (var depth = 1; frontier.isNotEmpty; depth++) {
    final next = <String>[];
    for (final parent in frontier) {
      for (final child in children[parent] ?? const <String>[]) {
        if (visited.add(child)) {
          depthOf[child] = depth;
          treeChildren.putIfAbsent(parent, () => []).add(child);
          next.add(child);
        }
      }
    }
    if (next.isNotEmpty) depthNodes[depth] = next;
    frontier = next;
  }

  final bounds = (Offset.zero & area).deflate(14);
  final origin = bounds.center;
  final rootSize = sizes[_graphRoot] ?? const Size(88, 34);
  final dense = nodes.length > 8;
  final boxes = <String, Rect>{};
  const clearance = 10.0;

  if (!dense) {
    // Small graphs: keep clean viewport-fitted radial placement centered on root.
    final aspect =
        (bounds.width / math.max(1.0, bounds.height)).clamp(1.15, 1.55);
    final ringRx = <int, double>{0: 0};
    final ringRy = <int, double>{0: 0};
    for (var depth = 1; depthNodes.containsKey(depth); depth++) {
      final ids = depthNodes[depth]!;
      final prevIds = depthNodes[depth - 1]!;
      final maxW = ids.fold<double>(
          0, (m, id) => math.max(m, sizes[id]?.width ?? 120));
      final maxH = ids.fold<double>(
          0, (m, id) => math.max(m, sizes[id]?.height ?? 36));
      final prevMaxW = prevIds.fold<double>(
          0, (m, id) => math.max(m, sizes[id]?.width ?? 100));
      final prevMaxH = prevIds.fold<double>(
          0, (m, id) => math.max(m, sizes[id]?.height ?? 36));
      final fraction = switch (depth) { 1 => .46, 2 => .78, _ => .96 };
      var rx = (bounds.width / 2) * fraction;
      var ry = (bounds.height / 2) * fraction;
      final minStepX = depth == 1
          ? rootSize.width / 2 + maxW / 2 + 44
          : prevMaxW / 2 + maxW / 2 + 34;
      final minStepY = depth == 1
          ? rootSize.height / 2 + maxH / 2 + 40
          : prevMaxH / 2 + maxH / 2 + 34;
      rx = math.max(rx, ringRx[depth - 1]! + minStepX * .65);
      ry = math.max(ry, ringRy[depth - 1]! + minStepY * .75);
      final neededPerimeter = ids.fold<double>(0, (sum, id) {
        final size = sizes[id]!;
        return sum + (size.width + size.height) * .60 + 24;
      });
      final currentPerimeter =
          2 * math.pi * math.sqrt((rx * rx + ry * ry) / 2);
      if (currentPerimeter < neededPerimeter) {
        final factor = neededPerimeter / math.max(1.0, currentPerimeter);
        rx *= factor;
        ry *= factor;
      }
      if (rx < ry * aspect) rx = ry * aspect;
      ringRx[depth] = rx;
      ringRy[depth] = ry;
    }

    bool overlapsExisting(Rect candidate) =>
        boxes.values.any(candidate.inflate(clearance).overlaps);

    void placeSmall(String id, Offset preferred, double rayAngle) {
      final size = sizes[id]!;
      final initialCenter = Offset(
        preferred.dx.clamp(
            bounds.left + size.width / 2, bounds.right - size.width / 2),
        preferred.dy.clamp(
            bounds.top + size.height / 2,
            math.max(bounds.top + size.height / 2,
                bounds.bottom - size.height / 2)),
      );
      final box = Rect.fromCenter(
          center: initialCenter, width: size.width, height: size.height);
      if (!overlapsExisting(box)) {
        boxes[id] = box;
        return;
      }
      final radial = Offset(math.cos(rayAngle), math.sin(rayAngle));
      final tangent = Offset(-radial.dy, radial.dx);
      for (var step = 1; step <= 28; step++) {
        final d = step.toDouble();
        for (final delta in <Offset>[
          tangent * (d * 20),
          -tangent * (d * 20),
          radial * (d * 24),
          radial * (d * 20) + tangent * (d * 18),
          radial * (d * 20) - tangent * (d * 18),
          Offset(0, d * 22),
          Offset(0, -d * 22),
        ]) {
          final candidate = box.shift(delta);
          if (candidate.left < bounds.left ||
              candidate.right > bounds.right ||
              candidate.top < bounds.top ||
              candidate.bottom > bounds.bottom) {
            continue;
          }
          if (!overlapsExisting(candidate)) {
            boxes[id] = candidate;
            return;
          }
        }
      }
      boxes[id] = box;
    }

    placeSmall(_graphRoot, origin, -math.pi / 2);
    var level = [(id: _graphRoot, angle: -math.pi * .5, span: math.pi * 2)];
    for (var depth = 1; level.isNotEmpty; depth++) {
      final next = <({String id, double angle, double span})>[];
      final rx = ringRx[depth] ?? (bounds.width / 2);
      final ry = ringRy[depth] ?? (bounds.height / 2);
      final spreadRadius = scatter ? 1.09 : 1.0;
      final spreadAngle = scatter ? .12 : 0.0;
      for (final branch in level) {
        final siblings = treeChildren[branch.id];
        if (siblings == null || siblings.isEmpty) continue;
        final span = branch.id == _graphRoot && siblings.length < 3
            ? math.pi * 1.45
            : branch.span;
        double weight(String id) => math.sqrt(leafCounts[id]!);
        final total = siblings.fold<double>(0, (sum, id) => sum + weight(id));
        var angle = siblings.length == 1 && branch.id == _graphRoot
            ? -span / 2
            : branch.angle;
        for (final id in siblings) {
          final slice = span * weight(id) / total;
          final dir = angle + slice / 2 + spreadAngle;
          final preferred = origin +
              Offset(
                math.cos(dir) * rx * spreadRadius,
                math.sin(dir) * ry * spreadRadius,
              );
          placeSmall(id, preferred, dir);
          next.add((
            id: id,
            angle: angle + slice * .12,
            span: slice * .76,
          ));
          angle += slice;
        }
      }
      level = next;
    }
    for (final id in nodeById.keys) {
      if (!boxes.containsKey(id)) {
        placeSmall(id, origin, math.pi / 4);
      }
    }
  } else {
    // Dense graphs: local hub-cluster placement relative to each parent +
    // deterministic spring compaction & box-overlap separation so parent-child
    // edges stay short even with 50-200+ nodes.
    double halfExtentAlong(Size size, double angle) {
      final ca = math.cos(angle).abs();
      final sa = math.sin(angle).abs();
      if (ca < 1e-4) return size.height / 2;
      if (sa < 1e-4) return size.width / 2;
      return math.min(size.width / (2 * ca), size.height / (2 * sa));
    }

    double selfRadius(String id) {
      final s = sizes[id]!;
      return math.sqrt(s.width * s.width + s.height * s.height) * .42;
    }

    // Bottom-up cluster radius estimate for each subtree.
    final clusterR = <String, double>{};
    double computeClusterRadius(String id) {
      if (clusterR.containsKey(id)) return clusterR[id]!;
      final kids = treeChildren[id] ?? const <String>[];
      final own = selfRadius(id);
      if (kids.isEmpty) return clusterR[id] = own + 10;
      var areaSum = own * own;
      var maxChildR = 0.0;
      for (final child in kids) {
        final cr = computeClusterRadius(child);
        areaSum += cr * cr;
        if (cr > maxChildR) maxChildR = cr;
      }
      // Packing area grows as O(sqrt(N)) rather than O(N) perimeter!
      final packed = math.sqrt(areaSum) * 1.18 + 26;
      return clusterR[id] = math.max(own + maxChildR + 28, packed);
    }

    computeClusterRadius(_graphRoot);

    final centers = <String, Offset>{_graphRoot: origin};
    final spreadRadius = scatter ? 1.12 : 1.0;
    final spreadAngle = scatter ? .12 : 0.0;

    // Place each parent's children locally around the parent itself.
    void layoutSubtree(String parentId, double parentAngle, double sectorSpan) {
      final kids = treeChildren[parentId];
      if (kids == null || kids.isEmpty) return;
      final parentCenter = centers[parentId]!;
      final parentSize = sizes[parentId]!;
      final depth = (depthOf[parentId] ?? 0) + 1;

      if (parentId == _graphRoot) {
        // Arrange top-level branches around root; stagger onto 2 compact bands
        // when there are many branches so root edges remain short.
        final weights = [
          for (final id in kids) math.pow(clusterR[id]!, .78).toDouble(),
        ];
        final totalWeight = weights.fold<double>(0, (s, w) => s + w);
        final avgCluster = kids.fold<double>(0, (s, id) => s + clusterR[id]!) /
            math.max(1, kids.length);
        final stagger = kids.length >= 7;
        final effectivePerBand =
            stagger ? (kids.length / 2.0).ceil() : kids.length;
        final neededPerimeter = effectivePerBand * (avgCluster * 1.55);
        final baseR = math.max(
          math.min(neededPerimeter / (2 * math.pi), 420.0),
          155.0,
        );
        var cursor = -math.pi * .5;
        for (var i = 0; i < kids.length; i++) {
          final id = kids[i];
          final slice = (math.pi * 2) * weights[i] / math.max(1e-6, totalWeight);
          final dir = cursor + slice / 2 + spreadAngle;
          final bandOffset = stagger && i.isOdd ? avgCluster * .52 : 0.0;
          final minClear =
              halfExtentAlong(parentSize, dir) +
                  halfExtentAlong(sizes[id]!, dir) +
                  56;
          final dist =
              math.max(minClear, baseR + bandOffset) * spreadRadius;
          centers[id] = parentCenter +
              Offset(math.cos(dir) * dist * 1.12, math.sin(dir) * dist * .92);
          layoutSubtree(id, dir, math.max(slice, math.pi * .65));
          cursor += slice;
        }
        return;
      }

      // Non-root internal hub (e.g., topic -> methods, method -> conditions):
      // keep every child tightly orbiting its own parent in 1+ compact arcs.
      final count = kids.length;
      final maxPerArc = depth == 2 ? 5 : 4;
      final arcCount = (count / maxPerArc).ceil();
      final totalArcSpan = count == 1
          ? 0.0
          : count <= 3
              ? math.min(math.pi * 1.05, math.max(sectorSpan * 1.15, math.pi * .62))
              : math.min(math.pi * 1.55, math.max(sectorSpan * 1.35, math.pi * 1.1));
      final baseGap = depth == 2 ? 64.0 : 44.0;
      for (var i = 0; i < count; i++) {
        final id = kids[i];
        final arc = i ~/ maxPerArc;
        final indexInArc = i % maxPerArc;
        final itemsInArc = math.min(maxPerArc, count - arc * maxPerArc);
        final t = itemsInArc == 1 ? 0.0 : (indexInArc / (itemsInArc - 1)) - 0.5;
        final arcPhase = arcCount > 1 && arc.isOdd ? 0.14 : 0.0;
        final dir = parentAngle + t * totalArcSpan + arcPhase + spreadAngle;
        final minClear =
            halfExtentAlong(parentSize, dir) +
                halfExtentAlong(sizes[id]!, dir) +
                baseGap;
        final arcStep = depth == 2 ? 96.0 : 68.0;
        final dist = (minClear + arc * arcStep) * spreadRadius;
        centers[id] =
            parentCenter + Offset(math.cos(dir) * dist, math.sin(dir) * dist);
        layoutSubtree(
          id,
          dir,
          math.max(0.55, totalArcSpan / math.max(1, itemsInArc)),
        );
      }
    }

    layoutSubtree(_graphRoot, -math.pi * .5, math.pi * 2);

    for (final id in nodeById.keys) {
      centers.putIfAbsent(id, () => origin + const Offset(120, 80));
    }

    // Collect hierarchy edges (non-preceding) for spring compaction.
    final hierarchyEdges = <_GraphEdge>[
      for (final edge in edges)
        if (!preceding.contains(edge) &&
            centers.containsKey(edge.from) &&
            centers.containsKey(edge.to))
          edge,
    ];
    final orderedIds = [
      for (final node in nodes)
        if (centers.containsKey(node.id)) node.id,
    ];

    // Deterministic spring compaction + pairwise box MTV separation.
    const relaxSteps = 36;
    const minSep = clearance + 2.0;
    for (var iter = 0; iter < relaxSteps; iter++) {
      // 1. Gently pull children toward parents whenever edges stretch too long.
      final pullStrength = iter < 24 ? 0.24 : 0.12;
      for (final edge in hierarchyEdges) {
        final pCenter = centers[edge.from]!;
        final cCenter = centers[edge.to]!;
        final delta = cCenter - pCenter;
        final dist = delta.distance;
        if (dist < 1e-3) continue;
        final angle = math.atan2(delta.dy, delta.dx);
        final childDepth = depthOf[edge.to] ?? 2;
        final targetGap = switch (childDepth) {
          1 => scatter ? 105.0 : 84.0,
          2 => scatter ? 82.0 : 62.0,
          _ => scatter ? 58.0 : 42.0,
        };
        final idealDist = halfExtentAlong(sizes[edge.from]!, angle) +
            halfExtentAlong(sizes[edge.to]!, angle) +
            targetGap;
        if (dist > idealDist) {
          final excess = dist - idealDist;
          final unit = delta / dist;
          centers[edge.to] = cCenter - unit * (excess * pullStrength);
          if (edge.from != _graphRoot) {
            centers[edge.from] = pCenter + unit * (excess * pullStrength * .18);
          }
        }
      }

      // 2. Separate overlapping node bounding boxes via minimum translation.
      for (var i = 0; i < orderedIds.length; i++) {
        final aId = orderedIds[i];
        final aSize = sizes[aId]!;
        for (var j = i + 1; j < orderedIds.length; j++) {
          final bId = orderedIds[j];
          final bSize = sizes[bId]!;
          final ac = centers[aId]!;
          final bc = centers[bId]!;
          final dx = bc.dx - ac.dx;
          final dy = bc.dy - ac.dy;
          final reqX = (aSize.width + bSize.width) / 2 + minSep;
          final reqY = (aSize.height + bSize.height) / 2 + minSep;
          final ox = reqX - dx.abs();
          final oy = reqY - dy.abs();
          if (ox <= 0 || oy <= 0) continue;

          Offset push;
          if (ox < oy) {
            final sign = dx == 0 ? (i.isEven ? 1.0 : -1.0) : dx.sign;
            push = Offset(sign * ox, 0);
          } else {
            final sign = dy == 0 ? (j.isEven ? 1.0 : -1.0) : dy.sign;
            push = Offset(0, sign * oy);
          }

          final aFixed = aId == _graphRoot;
          final bFixed = bId == _graphRoot;
          if (aFixed && !bFixed) {
            centers[bId] = bc + push;
          } else if (bFixed && !aFixed) {
            centers[aId] = ac - push;
          } else if (!aFixed && !bFixed) {
            centers[aId] = ac - push * .5;
            centers[bId] = bc + push * .5;
          }
        }
      }
    }

    // Final polish pass: strictly guarantee zero overlapping rectangles.
    for (var polish = 0; polish < 24; polish++) {
      var anyOverlap = false;
      for (var i = 0; i < orderedIds.length; i++) {
        final aId = orderedIds[i];
        final aSize = sizes[aId]!;
        for (var j = i + 1; j < orderedIds.length; j++) {
          final bId = orderedIds[j];
          final bSize = sizes[bId]!;
          final ac = centers[aId]!;
          final bc = centers[bId]!;
          final dx = bc.dx - ac.dx;
          final dy = bc.dy - ac.dy;
          final reqX = (aSize.width + bSize.width) / 2 + clearance;
          final reqY = (aSize.height + bSize.height) / 2 + clearance;
          final ox = reqX - dx.abs();
          final oy = reqY - dy.abs();
          if (ox <= 0 || oy <= 0) continue;
          anyOverlap = true;
          final push = ox < oy
              ? Offset((dx == 0 ? 1.0 : dx.sign) * (ox + 1.0), 0)
              : Offset(0, (dy == 0 ? 1.0 : dy.sign) * (oy + 1.0));
          if (aId == _graphRoot) {
            centers[bId] = bc + push;
          } else if (bId == _graphRoot) {
            centers[aId] = ac - push;
          } else {
            centers[aId] = ac - push * .5;
            centers[bId] = bc + push * .5;
          }
        }
      }
      if (!anyOverlap) break;
    }

    for (final id in orderedIds) {
      final size = sizes[id]!;
      boxes[id] = Rect.fromCenter(
        center: centers[id]!,
        width: size.width,
        height: size.height,
      );
    }
  }

  if (boxes.isEmpty) {
    return (boxes: boxes, size: area);
  }
  var minLeft = double.infinity;
  var minTop = double.infinity;
  var maxRight = double.negativeInfinity;
  var maxBottom = double.negativeInfinity;
  for (final rect in boxes.values) {
    minLeft = math.min(minLeft, rect.left);
    minTop = math.min(minTop, rect.top);
    maxRight = math.max(maxRight, rect.right);
    maxBottom = math.max(maxBottom, rect.bottom);
  }

  const padding = 28.0;
  final shiftX = minLeft < padding ? padding - minLeft : 0.0;
  final shiftY = minTop < padding ? padding - minTop : 0.0;
  if (shiftX != 0 || shiftY != 0) {
    final shift = Offset(shiftX, shiftY);
    for (final id in boxes.keys.toList()) {
      boxes[id] = boxes[id]!.shift(shift);
    }
  }
  final totalWidth = math.max(area.width, maxRight + shiftX + padding);
  final totalHeight = math.max(area.height + 48, maxBottom + shiftY + padding);
  return (boxes: boxes, size: Size(totalWidth, totalHeight));
}

class _GraphLinks extends CustomPainter {
  const _GraphLinks(
      {required this.boxes,
      required this.edges,
      required this.preceding,
      required this.selected,
      required this.color,
      required this.activeColor,
      required this.precedingColor});
  final Map<String, Rect> boxes;
  final Set<_GraphEdge> edges;
  final Set<_GraphEdge> preceding;
  final String? selected;
  final Color color;
  final Color activeColor;
  final Color precedingColor;

  bool _isActive(_GraphEdge edge) =>
      selected == edge.from || selected == edge.to || selected == _edgeId(edge);

  (Offset, Offset) _line(_GraphEdge edge) {
    final from = boxes[edge.from]!;
    final to = boxes[edge.to]!;
    final delta = to.center - from.center;
    Offset boundary(Rect box, Offset direction) {
      final fraction = math.min(box.width / 2 / direction.dx.abs(),
          box.height / 2 / direction.dy.abs());
      return box.center + direction * fraction;
    }

    return (boundary(from, delta), boundary(to, -delta));
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Hide portions of links that pass behind other labels in dense graphs.
    final visibleArea = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);
    for (final box in boxes.values) {
      visibleArea.addRect(box);
    }
    canvas.save();
    canvas.clipPath(visibleArea);
    final paint = Paint()..strokeCap = StrokeCap.round;
    final hasSelection = selected != null;
    for (final edge in [
      ...edges.where((edge) => !_isActive(edge)),
      ...edges.where(_isActive),
    ]) {
      final active = _isActive(edge);
      final baseColor =
          preceding.contains(edge) ? precedingColor : color;
      paint
        ..color = active
            ? activeColor
            : hasSelection
                ? baseColor.withValues(alpha: .28)
                : baseColor
        ..strokeWidth = active ? 2 : 1.25;
      final (start, end) = _line(edge);
      canvas.drawLine(start, end, paint);
      final vector = end - start;
      if (preceding.contains(edge) && vector.distance > 12) {
        final tangent = vector / vector.distance;
        final normal = Offset(-tangent.dy, tangent.dx);
        final arrow = end - tangent * 3;
        canvas.drawLine(arrow, arrow - tangent * 8 + normal * 4, paint);
        canvas.drawLine(arrow, arrow - tangent * 8 - normal * 4, paint);
      }
    }
    canvas.restore();
  }

  _GraphEdge? at(Offset position) {
    if (boxes.values.any((box) => box.contains(position))) return null;
    var minDistance = 7.0;
    _GraphEdge? hit;
    for (final edge in edges) {
      final (start, end) = _line(edge);
      final vector = end - start;
      final delta = position - start;
      if (vector.distanceSquared == 0) continue;
      final projection = (delta.dx * vector.dx + delta.dy * vector.dy) /
          vector.distanceSquared;
      final distance = (delta - vector * projection.clamp(0.0, 1.0)).distance;
      if (distance < minDistance) {
        minDistance = distance;
        hit = edge;
      }
    }
    return hit;
  }

  @override
  bool shouldRepaint(_GraphLinks oldDelegate) =>
      oldDelegate.boxes != boxes ||
      oldDelegate.edges != edges ||
      oldDelegate.preceding != preceding ||
      oldDelegate.selected != selected ||
      oldDelegate.color != color ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.precedingColor != precedingColor;
}

class _GraphGrid extends CustomPainter {
  const _GraphGrid(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (var x = 8.0; x < size.width; x += 16) {
      for (var y = 8.0; y < size.height; y += 16) {
        canvas.drawCircle(Offset(x, y), .75, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_GraphGrid oldDelegate) => oldDelegate.color != color;
}

class _ConstellationLayout {
  const _ConstellationLayout({
    required this.centers,
    required this.size,
    required this.neighbors,
    required this.parentOf,
    required this.clusterAuraRadii,
    required this.hasCreators,
    required this.hasTopics,
  });

  final Map<String, Offset> centers;
  final Size size;
  final Map<String, Set<String>> neighbors;
  final Map<String, String> parentOf;
  final Map<String, double> clusterAuraRadii;
  final bool hasCreators;
  final bool hasTopics;
}

bool _isConstellationConditionVisible(
  String condId,
  double scale,
  String? focusNodeId,
  _ConstellationLayout layout,
) {
  if (scale >= 1.75) return true;
  if (focusNodeId == null) return false;
  return focusNodeId == condId || layout.parentOf[condId] == focusNodeId;
}

_ConstellationLayout _buildConstellationLayout(
  List<_GraphNode> nodes,
  Set<_GraphEdge> edges,
  Set<_GraphEdge> preceding, {
  required bool scatter,
}) {
  final nodeById = {for (final node in nodes) node.id: node};
  final rawChildren = <String, List<String>>{};
  final neighbors = <String, Set<String>>{};
  for (final edge in edges) {
    neighbors.putIfAbsent(edge.from, () => <String>{}).add(edge.to);
    neighbors.putIfAbsent(edge.to, () => <String>{}).add(edge.from);
    if (!preceding.contains(edge)) {
      rawChildren.putIfAbsent(edge.from, () => []).add(edge.to);
    }
  }

  // Spanning tree by BFS from root.
  final treeChildren = <String, List<String>>{};
  final parentOf = <String, String>{};
  final visited = <String>{_graphRoot};
  var frontier = <String>[_graphRoot];
  while (frontier.isNotEmpty) {
    final next = <String>[];
    for (final parent in frontier) {
      for (final child in rawChildren[parent] ?? const <String>[]) {
        if (visited.add(child)) {
          parentOf[child] = parent;
          treeChildren.putIfAbsent(parent, () => []).add(child);
          next.add(child);
        }
      }
    }
    frontier = next;
  }

  final goldenAngle = math.pi * (3 - math.sqrt(5));
  final spread = scatter ? 1.15 : 1.0;
  final scatterPhase = scatter ? 0.14 : 0.0;
  final centers = <String, Offset>{_graphRoot: Offset.zero};
  final clusterAuraRadii = <String, double>{};
  final hasCreators = nodes.any((n) => n.kind == _GraphKind.creator);
  final hasTopics = nodes.any((n) => n.kind == _GraphKind.topic);

  void placeConditionsAround(String methodId, Offset methodPos, double angle) {
    final conds = treeChildren[methodId] ?? const <String>[];
    if (conds.isEmpty) return;
    final condDist = 13.0 * spread;
    for (var ci = 0; ci < conds.length; ci++) {
      final offsetAngle = conds.length == 1
          ? 0.0
          : conds.length == 2
              ? (ci == 0 ? 0.48 : -0.48)
              : ((ci / conds.length) - 0.5) * math.pi * 1.4;
      final ca = angle + offsetAngle;
      centers[conds[ci]] =
          methodPos + Offset(math.cos(ca) * condDist, math.sin(ca) * condDist);
    }
  }

  // Compute compact O(sqrt(N)) cluster radius bottom-up for every hub so
  // huge hubs never stretch parent rings out to thousands of pixels.
  final clusterRadius = <String, double>{};
  double radiusOf(String id) {
    if (clusterRadius.containsKey(id)) return clusterRadius[id]!;
    final kind = nodeById[id]?.kind;
    final kids = treeChildren[id] ?? const <String>[];
    if (kind == _GraphKind.condition) return clusterRadius[id] = 8.0 * spread;
    if (kind == _GraphKind.method) return clusterRadius[id] = 16.0 * spread;
    if (kids.isEmpty) return clusterRadius[id] = 28.0 * spread;
    if (kind == _GraphKind.topic) {
      final r = (24.0 + math.sqrt(kids.length) * 16.0 + 18.0) * spread;
      return clusterRadius[id] = r;
    }
    // Creator hub (may contain sub-topics + direct singleton methods).
    var area = 0.0;
    var maxChildR = 24.0 * spread;
    for (final child in kids) {
      final cr = radiusOf(child);
      area += cr * cr;
      if (cr > maxChildR) maxChildR = cr;
    }
    final packed = math.sqrt(area) * 1.18 + 26.0 * spread;
    return clusterRadius[id] = math.max(maxChildR + 30.0 * spread, packed);
  }

  void placeTopicMethods(String topicId, Offset topicPos, double baseAngle) {
    final methods = treeChildren[topicId] ?? const <String>[];
    for (var mi = 0; mi < methods.length; mi++) {
      final methodId = methods[mi];
      final mr = (24.0 + math.sqrt(mi + 1) * 16.0) * spread;
      final ma = baseAngle + mi * goldenAngle + scatterPhase * 0.6;
      final methodPos =
          topicPos + Offset(math.cos(ma) * mr, math.sin(ma) * mr);
      centers[methodId] = methodPos;
      placeConditionsAround(methodId, methodPos, ma);
    }
  }

  void placeCreatorGalaxy(
    String creatorId,
    Offset creatorPos,
    double baseAngle,
  ) {
    final kids = treeChildren[creatorId] ?? const <String>[];
    final subTopics = [
      for (final id in kids)
        if (nodeById[id]?.kind == _GraphKind.topic) id,
    ];
    final directMethods = [
      for (final id in kids)
        if (nodeById[id]?.kind != _GraphKind.topic) id,
    ];

    // Inner core: direct singleton methods packed tightly in a Fibonacci spiral.
    var innerMaxR = 24.0 * spread;
    for (var mi = 0; mi < directMethods.length; mi++) {
      final methodId = directMethods[mi];
      final mr = (24.0 + math.sqrt(mi + 1) * 16.5) * spread;
      if (mr > innerMaxR) innerMaxR = mr;
      final ma = baseAngle + mi * goldenAngle + scatterPhase * 0.5;
      final methodPos =
          creatorPos + Offset(math.cos(ma) * mr, math.sin(ma) * mr);
      centers[methodId] = methodPos;
      placeConditionsAround(methodId, methodPos, ma);
    }

    // Outer ring/spiral of creator galaxy: genuine multi-method sub-topics.
    if (subTopics.isEmpty) return;
    final subRadii = [for (final tid in subTopics) radiusOf(tid)];
    final avgSubR =
        subRadii.reduce((a, b) => a + b) / math.max(1, subRadii.length);
    if (subTopics.length <= 12) {
      final totalNeed =
          subRadii.fold<double>(0, (s, r) => s + r * 2 + 16.0 * spread);
      final ringR = math.max(
        innerMaxR + avgSubR * 0.72 + 18.0 * spread,
        totalNeed / (2 * math.pi),
      );
      final weights = [for (final r in subRadii) r + 12.0];
      final totalW = weights.fold<double>(0, (s, w) => s + w);
      var cursor = baseAngle - math.pi + scatterPhase;
      for (var si = 0; si < subTopics.length; si++) {
        final tid = subTopics[si];
        final slice = (math.pi * 2) * weights[si] / math.max(1e-6, totalW);
        final a = cursor + slice * 0.5;
        final pos = creatorPos + Offset(math.cos(a) * ringR, math.sin(a) * ringR);
        centers[tid] = pos;
        placeTopicMethods(tid, pos, a);
        cursor += slice;
      }
    } else {
      // Many sub-topics: Fibonacci spiral around inner core so radius stays O(sqrt(N)).
      for (var si = 0; si < subTopics.length; si++) {
        final tid = subTopics[si];
        final sr =
            innerMaxR + 28.0 * spread + math.sqrt(si + 1) * (avgSubR * 0.92);
        final a = baseAngle + si * goldenAngle + scatterPhase;
        final pos = creatorPos + Offset(math.cos(a) * sr, math.sin(a) * sr);
        centers[tid] = pos;
        placeTopicMethods(tid, pos, a);
      }
    }
  }

  final rootKids = treeChildren[_graphRoot] ?? const <String>[];
  final rootHasHubs = rootKids.any((id) {
    final kind = nodeById[id]?.kind;
    return kind == _GraphKind.creator || kind == _GraphKind.topic;
  });

  if (rootHasHubs) {
    // Separate large hubs (creators / topics) from any direct singleton methods.
    final hubs = [
      for (final id in rootKids)
        if (nodeById[id]?.kind == _GraphKind.creator ||
            nodeById[id]?.kind == _GraphKind.topic)
          id,
    ];
    final directMethods = [
      for (final id in rootKids)
        if (nodeById[id]?.kind != _GraphKind.creator &&
            nodeById[id]?.kind != _GraphKind.topic)
          id,
    ];

    final hubRadii = [for (final id in hubs) radiusOf(id)];
    final maxHubR = hubRadii.isEmpty
        ? 48.0 * spread
        : hubRadii.reduce((a, b) => math.max(a, b));
    final avgHubR = hubRadii.isEmpty
        ? 48.0 * spread
        : hubRadii.reduce((a, b) => a + b) / hubRadii.length;

    // Place direct singleton methods (e.g. single-creator dense graph) in an inner spiral.
    var innerRadius = 0.0;
    for (var mi = 0; mi < directMethods.length; mi++) {
      final mid = directMethods[mi];
      final mr = (38.0 + math.sqrt(mi + 1) * 20.0) * spread;
      if (mr > innerRadius) innerRadius = mr;
      final ma = -math.pi * 0.5 + mi * goldenAngle + scatterPhase;
      final pos = Offset(math.cos(ma) * mr * 1.12, math.sin(ma) * mr);
      centers[mid] = pos;
      placeConditionsAround(mid, pos, ma);
    }

    if (hubs.length <= 14) {
      final perimeterNeed =
          hubRadii.fold<double>(0, (s, r) => s + r * 2 + 26.0 * spread);
      final minRing = math.max(
        innerRadius + maxHubR * 0.85 + 32.0 * spread,
        math.max(150.0 * spread, maxHubR + 54.0 * spread),
      );
      final stagger = hubs.length > 9;
      final effectivePerimeter = stagger ? perimeterNeed * 0.58 : perimeterNeed;
      final baseRingR = math.max(minRing, effectivePerimeter / (2 * math.pi));
      final weights = [for (final r in hubRadii) r + 18.0];
      final totalWeight = weights.fold<double>(0, (s, w) => s + w);

      var cursor = -math.pi * 0.5 + scatterPhase;
      for (var hi = 0; hi < hubs.length; hi++) {
        final hubId = hubs[hi];
        final slice =
            (math.pi * 2) * weights[hi] / math.max(1e-6, totalWeight);
        final angle = cursor + slice * 0.5;
        final ringOffset = stagger && hi.isOdd ? avgHubR * 0.88 : 0.0;
        final dist = baseRingR + ringOffset;
        final hubPos = Offset(
          math.cos(angle) * dist * 1.15,
          math.sin(angle) * dist * 0.94,
        );
        centers[hubId] = hubPos;
        clusterAuraRadii[hubId] = math.max(36.0, hubRadii[hi] - 6.0);
        if (nodeById[hubId]?.kind == _GraphKind.creator) {
          placeCreatorGalaxy(hubId, hubPos, angle);
        } else {
          placeTopicMethods(hubId, hubPos, angle);
        }
        cursor += slice;
      }
    } else {
      // High-fanout safeguard (> 14 hubs): Fibonacci spiral packing keeps
      // total diameter O(sqrt(N)) instead of exploding into a hollow 5000px ring!
      final stepScale = math.max(46.0 * spread, avgHubR * 0.95);
      for (var hi = 0; hi < hubs.length; hi++) {
        final hubId = hubs[hi];
        final dist =
            innerRadius + 64.0 * spread + math.sqrt(hi + 1) * stepScale;
        final angle = -math.pi * 0.5 + hi * goldenAngle + scatterPhase;
        final hubPos = Offset(
          math.cos(angle) * dist * 1.16,
          math.sin(angle) * dist * 0.92,
        );
        centers[hubId] = hubPos;
        clusterAuraRadii[hubId] = math.max(34.0, hubRadii[hi] - 6.0);
        if (nodeById[hubId]?.kind == _GraphKind.creator) {
          placeCreatorGalaxy(hubId, hubPos, angle);
        } else {
          placeTopicMethods(hubId, hubPos, angle);
        }
      }
    }
  } else {
    // Pure single-creator constellation: Root -> Methods (golden-angle Fibonacci
    // spiral) -> Conditions (tight satellites).
    for (var mi = 0; mi < rootKids.length; mi++) {
      final methodId = rootKids[mi];
      final mr = (46.0 + math.sqrt(mi + 1) * 24.0) * spread;
      final ma = -math.pi * 0.5 + mi * goldenAngle + scatterPhase;
      final methodPos = Offset(math.cos(ma) * mr * 1.12, math.sin(ma) * mr);
      centers[methodId] = methodPos;
      placeConditionsAround(methodId, methodPos, ma);
    }
  }

  // Defensive placement for any orphan node not reached from root.
  var orphanIndex = 0;
  for (final node in nodes) {
    if (centers.containsKey(node.id)) continue;
    final a = orphanIndex * goldenAngle;
    final r = (120.0 + math.sqrt(orphanIndex + 1) * 28.0) * spread;
    centers[node.id] = Offset(math.cos(a) * r, math.sin(a) * r);
    orphanIndex++;
  }

  // Compute bounding box over visible overview nodes (exclude hidden conditions
  // from inflating padding, while still adding generous 96px margin).
  var minX = double.infinity;
  var minY = double.infinity;
  var maxX = double.negativeInfinity;
  var maxY = double.negativeInfinity;
  for (final pos in centers.values) {
    if (pos.dx < minX) minX = pos.dx;
    if (pos.dy < minY) minY = pos.dy;
    if (pos.dx > maxX) maxX = pos.dx;
    if (pos.dy > maxY) maxY = pos.dy;
  }
  const padding = 96.0;
  final shift = Offset(padding - minX, padding - minY);
  final normalized = <String, Offset>{
    for (final entry in centers.entries) entry.key: entry.value + shift,
  };
  final size = Size(
    math.max(360.0, (maxX - minX) + padding * 2),
    math.max(260.0, (maxY - minY) + padding * 2),
  );
  return _ConstellationLayout(
    centers: normalized,
    size: size,
    neighbors: neighbors,
    parentOf: parentOf,
    clusterAuraRadii: clusterAuraRadii,
    hasCreators: hasCreators,
    hasTopics: hasTopics,
  );
}

String? _hitTestConstellationNode(
  Offset viewportPoint,
  _ConstellationLayout layout,
  Matrix4 transform,
  List<_GraphNode> nodes, {
  String? focusNodeId,
}) {
  final scale = transform.getMaxScaleOnAxis();
  String? bestId;
  var bestScore = double.infinity;
  for (final node in nodes) {
    if (node.kind == _GraphKind.condition &&
        !_isConstellationConditionVisible(
            node.id, scale, focusNodeId, layout)) {
      continue;
    }
    final scenePos = layout.centers[node.id];
    if (scenePos == null) continue;
    final screenPos = MatrixUtils.transformPoint(transform, scenePos);
    final dist = (screenPos - viewportPoint).distance;
    final hitRadius = switch (node.kind) {
      _GraphKind.author => 15.0,
      _GraphKind.creator => 15.0,
      _GraphKind.topic => 14.0,
      _GraphKind.method => 11.0,
      _GraphKind.condition => 9.0,
    };
    if (dist <= hitRadius) {
      final priorityBias = switch (node.kind) {
        _GraphKind.author => 0.0,
        _GraphKind.creator => 0.3,
        _GraphKind.topic => 0.6,
        _GraphKind.method => 1.5,
        _GraphKind.condition => 2.5,
      };
      final score = dist + priorityBias;
      if (score < bestScore) {
        bestScore = score;
        bestId = node.id;
      }
    }
  }
  return bestId;
}

_GraphEdge? _hitTestConstellationEdge(
  Offset viewportPoint,
  _ConstellationLayout layout,
  Matrix4 transform,
  Set<_GraphEdge> edges,
  Set<_GraphEdge> preceding,
) {
  _GraphEdge? best;
  var bestDist = 7.5;
  for (final edge in [...preceding, ...edges]) {
    final fromScene = layout.centers[edge.from];
    final toScene = layout.centers[edge.to];
    if (fromScene == null || toScene == null) continue;
    final start = MatrixUtils.transformPoint(transform, fromScene);
    final end = MatrixUtils.transformPoint(transform, toScene);
    final vector = end - start;
    final lenSq = vector.distanceSquared;
    if (lenSq < 1e-4) continue;
    final delta = viewportPoint - start;
    final t = ((delta.dx * vector.dx + delta.dy * vector.dy) / lenSq)
        .clamp(0.0, 1.0);
    final dist = (delta - vector * t).distance;
    final effective = preceding.contains(edge) ? dist - 1.5 : dist;
    if (effective < bestDist) {
      bestDist = effective;
      best = edge;
    }
  }
  return best;
}

String _truncateLabel(String text, int maxChars) {
  final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  final runes = clean.runes;
  if (runes.length <= maxChars) return clean;
  return '${String.fromCharCodes(runes.take(maxChars))}…';
}

class _NebulaGraphPainter extends CustomPainter {
  _NebulaGraphPainter({
    required this.nodes,
    required this.nodeById,
    required this.edges,
    required this.preceding,
    required this.layout,
    required this.transform,
    required this.hoveredNode,
    required this.selected,
    required this.scatter,
    required this.textDirection,
    required this.textScaler,
    required this.creatorColor,
    required this.primaryColor,
    required this.methodColor,
    required this.conditionColor,
    required this.edgeColor,
    required this.surfaceColor,
  }) : super(repaint: Listenable.merge([transform, hoveredNode]));

  final List<_GraphNode> nodes;
  final Map<String, _GraphNode> nodeById;
  final Set<_GraphEdge> edges;
  final Set<_GraphEdge> preceding;
  final _ConstellationLayout layout;
  final TransformationController transform;
  final ValueNotifier<String?> hoveredNode;
  final String? selected;
  final bool scatter;
  final TextDirection textDirection;
  final TextScaler textScaler;
  final Color creatorColor;
  final Color primaryColor;
  final Color methodColor;
  final Color conditionColor;
  final Color edgeColor;
  final Color surfaceColor;

  Map<String, Offset> debugViewportNodePositions() {
    final matrix = transform.value;
    return {
      for (final entry in layout.centers.entries)
        entry.key: MatrixUtils.transformPoint(matrix, entry.value),
    };
  }

  Color _dotColor(_GraphKind kind) => switch (kind) {
        _GraphKind.author => RoundtablePalette.ink,
        _GraphKind.creator => creatorColor,
        _GraphKind.topic => primaryColor,
        _GraphKind.method => methodColor,
        _GraphKind.condition => conditionColor,
      };

  double _dotRadius(_GraphKind kind, double zoomFactor) =>
      switch (kind) {
        _GraphKind.author => 8.5,
        _GraphKind.creator => 7.4,
        _GraphKind.topic => 5.8,
        _GraphKind.method => 3.7,
        _GraphKind.condition => 2.3,
      } *
      zoomFactor;

  @override
  void paint(Canvas canvas, Size size) {
    // Strictly clip to the graph viewport so edges/auras never bleed over headers.
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    try {
      _paintClipped(canvas, size);
    } finally {
      canvas.restore();
    }
  }

  void _paintClipped(Canvas canvas, Size size) {
    final matrix = transform.value;
    final scale = matrix.getMaxScaleOnAxis().clamp(0.15, 4.0);
    final zoomFactor = math.pow(scale.clamp(0.35, 3.0), 0.24).toDouble();
    final viewportRect = (Offset.zero & size).inflate(48);

    final screenPos = <String, Offset>{};
    for (final node in nodes) {
      final scene = layout.centers[node.id];
      if (scene != null) {
        screenPos[node.id] = MatrixUtils.transformPoint(matrix, scene);
      }
    }

    final hovered = hoveredNode.value;
    final focusNodeId = hovered ??
        (selected != null && nodeById.containsKey(selected) ? selected : null);
    final selectedEdgeId =
        selected != null && selected!.startsWith('edge:') ? selected : null;
    final hasNodeFocus = focusNodeId != null;
    final hasAnyFocus = hasNodeFocus || selectedEdgeId != null;
    final activeNeighbors = hasNodeFocus
        ? (layout.neighbors[focusNodeId] ?? const <String>{})
        : const <String>{};
    final activeEdgeNodes = <String>{};
    if (selectedEdgeId != null) {
      for (final edge in edges) {
        if (_edgeId(edge) == selectedEdgeId) {
          activeEdgeNodes
            ..add(edge.from)
            ..add(edge.to);
          break;
        }
      }
    }

    bool isHighlightedNode(String id) =>
        id == focusNodeId ||
        activeNeighbors.contains(id) ||
        activeEdgeNodes.contains(id);

    bool isNodeVisible(_GraphNode node) {
      if (node.kind != _GraphKind.condition) return true;
      return _isConstellationConditionVisible(
          node.id, scale, focusNodeId, layout);
    }

    // 1. Soft galaxy/topic constellation auras at overview zoom.
    if (layout.clusterAuraRadii.isNotEmpty && scale < 1.85) {
      final auraPaint = Paint()..style = PaintingStyle.fill;
      for (final entry in layout.clusterAuraRadii.entries) {
        final center = screenPos[entry.key];
        if (center == null) continue;
        final r = entry.value * scale;
        if (!viewportRect.inflate(r).contains(center)) continue;
        final active = !hasAnyFocus || isHighlightedNode(entry.key);
        final isCreator = nodeById[entry.key]?.kind == _GraphKind.creator;
        final baseColor = isCreator ? creatorColor : primaryColor;
        auraPaint.color = baseColor.withValues(alpha: active ? 0.036 : 0.01);
        canvas.drawCircle(center, r, auraPaint);
      }
    }

    // 2. Edges (hidden in scatter mode; condition edges shown on demand).
    if (!scatter) {
      final edgePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;

      void drawEdge(_GraphEdge edge, bool active) {
        final fromNode = nodeById[edge.from];
        final toNode = nodeById[edge.to];
        if (fromNode != null && !isNodeVisible(fromNode)) return;
        if (toNode != null && !isNodeVisible(toNode)) return;
        final from = screenPos[edge.from];
        final to = screenPos[edge.to];
        if (from == null || to == null) return;
        if (!viewportRect.contains(from) && !viewportRect.contains(to)) {
          final minX = math.min(from.dx, to.dx);
          final maxX = math.max(from.dx, to.dx);
          final minY = math.min(from.dy, to.dy);
          final maxY = math.max(from.dy, to.dy);
          if (maxX < viewportRect.left ||
              minX > viewportRect.right ||
              maxY < viewportRect.top ||
              minY > viewportRect.bottom) {
            return;
          }
        }
        final isPreceding = preceding.contains(edge);
        final fromKind = fromNode?.kind;
        final toKind = toNode?.kind;
        if (active) {
          edgePaint
            ..color = (isPreceding ? conditionColor : primaryColor)
                .withValues(alpha: 0.85)
            ..strokeWidth = 1.6;
        } else if (hasAnyFocus) {
          edgePaint
            ..color = edgeColor.withValues(alpha: 0.14)
            ..strokeWidth = 0.7;
        } else if (isPreceding) {
          edgePaint
            ..color = conditionColor.withValues(alpha: 0.65)
            ..strokeWidth = 1.25;
        } else if (fromKind == _GraphKind.author) {
          edgePaint
            ..color = edgeColor.withValues(alpha: 0.56)
            ..strokeWidth = 1.15;
        } else if (toKind == _GraphKind.condition) {
          edgePaint
            ..color = conditionColor.withValues(alpha: 0.34)
            ..strokeWidth = 0.8;
        } else {
          edgePaint
            ..color = edgeColor.withValues(alpha: 0.34)
            ..strokeWidth = 0.85;
        }
        canvas.drawLine(from, to, edgePaint);

        if (isPreceding) {
          final vector = to - from;
          final dist = vector.distance;
          if (dist > 18) {
            final dir = vector / dist;
            final normal = Offset(-dir.dy, dir.dx);
            final tip = to - dir * 7;
            canvas.drawLine(tip, tip - dir * 6 + normal * 3, edgePaint);
            canvas.drawLine(tip, tip - dir * 6 - normal * 3, edgePaint);
          }
        }
      }

      final activeEdges = <_GraphEdge>[];
      for (final edge in edges) {
        final active = (hasNodeFocus &&
                (edge.from == focusNodeId || edge.to == focusNodeId)) ||
            (selectedEdgeId != null && _edgeId(edge) == selectedEdgeId);
        if (active) {
          activeEdges.add(edge);
        } else {
          drawEdge(edge, false);
        }
      }
      for (final edge in activeEdges) {
        drawEdge(edge, true);
      }
    }

    // 3. Nodes (drawn back-to-front: conditions -> methods -> topics -> creators -> author).
    final orderedNodes = [
      ...nodes.where((n) => n.kind == _GraphKind.condition),
      ...nodes.where((n) => n.kind == _GraphKind.method),
      ...nodes.where((n) => n.kind == _GraphKind.topic),
      ...nodes.where((n) => n.kind == _GraphKind.creator),
      ...nodes.where((n) => n.kind == _GraphKind.author),
    ];
    final fillPaint = Paint()..style = PaintingStyle.fill;
    final ringPaint = Paint()..style = PaintingStyle.stroke;

    for (final node in orderedNodes) {
      if (!isNodeVisible(node)) continue;
      final pos = screenPos[node.id];
      if (pos == null || !viewportRect.contains(pos)) continue;
      final isHovered = node.id == hovered;
      final isSelected = node.id == selected;
      final highlighted = !hasAnyFocus || isHighlightedNode(node.id);
      var r = _dotRadius(node.kind, zoomFactor);
      if (isHovered) r += 1.5;
      if (isSelected) r += 1.0;

      final baseColor = _dotColor(node.kind);
      final alpha = highlighted ? 1.0 : 0.18;

      if (isSelected) {
        fillPaint.color = primaryColor.withValues(alpha: 0.14);
        canvas.drawCircle(pos, r + 7.5, fillPaint);
        ringPaint
          ..color = primaryColor.withValues(alpha: 0.9)
          ..strokeWidth = 1.8;
        canvas.drawCircle(pos, r + 3.8, ringPaint);
      } else if (isHovered) {
        fillPaint.color = baseColor.withValues(alpha: 0.22);
        canvas.drawCircle(pos, r + 5.5, fillPaint);
      }

      fillPaint.color = baseColor.withValues(alpha: alpha);
      canvas.drawCircle(pos, r, fillPaint);

      if ((node.kind == _GraphKind.author ||
              node.kind == _GraphKind.creator ||
              node.kind == _GraphKind.topic) &&
          highlighted) {
        ringPaint
          ..color = surfaceColor.withValues(alpha: 0.92)
          ..strokeWidth = 1.3;
        canvas.drawCircle(pos, r + 0.6, ringPaint);
      }
    }

    // 4. Semantic LOD labels with strict screen-space collision culling.
    final placedRects = <Rect>[];
    final labeledIds = <String>{};
    final pillFill = Paint()..style = PaintingStyle.fill;
    final pillStroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85;

    void tryDrawLabel(
      _GraphNode node, {
      required double fontSize,
      required FontWeight fontWeight,
      required Color textColor,
      required int maxChars,
      double opacity = 1.0,
      bool emphasized = false,
      bool force = false,
    }) {
      if (!labeledIds.add(node.id)) return;
      final pos = screenPos[node.id];
      if (pos == null) return;
      if (pos.dx < -40 ||
          pos.dx > size.width + 40 ||
          pos.dy < -24 ||
          pos.dy > size.height + 24) {
        return;
      }
      final label = _truncateLabel(node.label, maxChars);
      final painter = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: fontWeight,
            color: textColor.withValues(alpha: opacity),
            height: 1.2,
          ),
        ),
        textDirection: textDirection,
        textScaler: textScaler,
        maxLines: 1,
      )..layout();

      final dotR = _dotRadius(node.kind, zoomFactor);
      const padX = 6.5;
      const padY = 2.5;
      final pillW = painter.width + padX * 2;
      final pillH = painter.height + padY * 2;
      final placeAbove = pos.dy + dotR + 6 + pillH > size.height - 46;
      final pillTop =
          placeAbove ? pos.dy - dotR - 5 - pillH : pos.dy + dotR + 5;
      final pillLeft = (pos.dx - pillW / 2)
          .clamp(6.0, math.max(6.0, size.width - pillW - 6.0))
          .toDouble();
      final pillRect = Rect.fromLTWH(pillLeft, pillTop, pillW, pillH);

      if (!force && placedRects.any((r) => r.inflate(3.5).overlaps(pillRect))) {
        painter.dispose();
        return;
      }
      placedRects.add(pillRect);

      final rrect = RRect.fromRectAndRadius(pillRect, const Radius.circular(6));
      pillFill.color = surfaceColor.withValues(
        alpha: emphasized ? 0.96 : (0.88 * opacity).clamp(0.2, 0.92),
      );
      canvas.drawRRect(rrect, pillFill);

      pillStroke.color = emphasized
          ? primaryColor.withValues(alpha: 0.48)
          : RoundtablePalette.line.withValues(alpha: 0.85 * opacity);
      canvas.drawRRect(rrect, pillStroke);

      painter.paint(canvas, Offset(pillLeft + padX, pillTop + padY));
      painter.dispose();
    }

    // Priority 1: Focused (hovered or selected) node label.
    if (focusNodeId != null && nodeById[focusNodeId] != null) {
      final focusNode = nodeById[focusNodeId]!;
      tryDrawLabel(
        focusNode,
        fontSize: 12.0,
        fontWeight: FontWeight.w700,
        textColor: primaryColor,
        maxChars: 22,
        emphasized: true,
        force: true,
      );
      // Priority 2: Direct visible neighbors of focused node.
      final neighborNodes = [
        for (final nid in activeNeighbors)
          if (nodeById[nid] != null && isNodeVisible(nodeById[nid]!))
            nodeById[nid]!,
      ]..sort((a, b) => a.kind.index.compareTo(b.kind.index));
      var shownNeighbors = 0;
      for (final neighbor in neighborNodes) {
        if (shownNeighbors >= 12) break;
        tryDrawLabel(
          neighbor,
          fontSize: neighbor.kind == _GraphKind.condition ? 10.5 : 11.5,
          fontWeight: neighbor.kind == _GraphKind.creator ||
                  neighbor.kind == _GraphKind.topic
              ? FontWeight.w600
              : FontWeight.w500,
          textColor: neighbor.kind == _GraphKind.condition
              ? RoundtablePalette.secondary
              : RoundtablePalette.ink,
          maxChars: 16,
        );
        shownNeighbors++;
      }
    }

    // Priority 3: Root node label.
    if (nodeById[_graphRoot] case final rootNode?) {
      final active = !hasAnyFocus || isHighlightedNode(_graphRoot);
      tryDrawLabel(
        rootNode,
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        textColor: RoundtablePalette.ink,
        maxChars: 16,
        opacity: active ? 1.0 : 0.30,
        emphasized: !hasAnyFocus,
      );
    }

    // Priority 4: Creator hub pill labels (always shown at overview).
    if (layout.hasCreators) {
      for (final node in nodes) {
        if (node.kind != _GraphKind.creator) continue;
        final active = !hasAnyFocus || isHighlightedNode(node.id);
        tryDrawLabel(
          node,
          fontSize: 12.0,
          fontWeight: FontWeight.w700,
          textColor: active ? creatorColor : RoundtablePalette.muted,
          maxChars: 14,
          opacity: active ? 1.0 : 0.30,
          emphasized: active && !hasAnyFocus,
        );
      }
    }

    // Priority 5: Topic pill labels (shown at overview & zoom, collision-culled).
    if (layout.hasTopics) {
      for (final node in nodes) {
        if (node.kind != _GraphKind.topic) continue;
        final active = !hasAnyFocus || isHighlightedNode(node.id);
        tryDrawLabel(
          node,
          fontSize: 11.2,
          fontWeight: FontWeight.w600,
          textColor: active ? RoundtablePalette.ink : RoundtablePalette.muted,
          maxChars: 14,
          opacity: active ? 1.0 : 0.30,
        );
      }
    }

    // Priority 6: Method labels (single-creator overview + semantic LOD zoom).
    final showMethodLabels =
        (!layout.hasCreators && !layout.hasTopics) || scale >= 1.3;
    if (showMethodLabels) {
      final methodMaxChars = scale >= 2.0 ? 22 : 14;
      for (final node in nodes) {
        if (node.kind != _GraphKind.method) continue;
        if (hasAnyFocus && !isHighlightedNode(node.id)) continue;
        tryDrawLabel(
          node,
          fontSize: 11.0,
          fontWeight: FontWeight.w500,
          textColor: RoundtablePalette.ink,
          maxChars: methodMaxChars,
        );
      }
    }

    // Priority 7: Condition / boundary labels on deep zoom.
    if (scale >= 2.15) {
      for (final node in nodes) {
        if (node.kind != _GraphKind.condition || !isNodeVisible(node)) continue;
        if (hasAnyFocus && !isHighlightedNode(node.id)) continue;
        tryDrawLabel(
          node,
          fontSize: 10.5,
          fontWeight: FontWeight.w400,
          textColor: RoundtablePalette.muted,
          maxChars: 18,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_NebulaGraphPainter oldDelegate) =>
      oldDelegate.layout != layout ||
      oldDelegate.selected != selected ||
      oldDelegate.scatter != scatter ||
      oldDelegate.creatorColor != creatorColor ||
      oldDelegate.primaryColor != primaryColor ||
      oldDelegate.methodColor != methodColor ||
      oldDelegate.conditionColor != conditionColor ||
      oldDelegate.edgeColor != edgeColor ||
      oldDelegate.surfaceColor != surfaceColor;
}

class _ConstellationLegend extends StatelessWidget {
  const _ConstellationLegend({
    required this.hasCreators,
    required this.hasTopics,
    required this.creatorColor,
    required this.primaryColor,
    required this.methodColor,
    required this.conditionColor,
  });

  final bool hasCreators;
  final bool hasTopics;
  final Color creatorColor;
  final Color primaryColor;
  final Color methodColor;
  final Color conditionColor;

  @override
  Widget build(BuildContext context) {
    Widget dot(Color color, String label) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: RoundtablePalette.secondary,
                height: 1.2,
              ),
            ),
          ],
        );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: RoundtablePalette.surface.withValues(alpha: 0.90),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: RoundtablePalette.line),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D182332),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasCreators) ...[
            dot(creatorColor, '博主'),
            const SizedBox(width: 9),
          ],
          if (hasTopics) ...[
            dot(primaryColor, '主题'),
            const SizedBox(width: 9),
          ],
          dot(methodColor, '方法'),
          const SizedBox(width: 9),
          dot(conditionColor, '条件/边界'),
          Container(
            width: 1,
            height: 10,
            margin: const EdgeInsets.symmetric(horizontal: 9),
            color: RoundtablePalette.line,
          ),
          const Text(
            '悬停亮邻居 · 滚轮放大显文字',
            style: TextStyle(
              fontSize: 11,
              color: RoundtablePalette.muted,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}

class _ConstellationTooltipOverlay extends StatelessWidget {
  const _ConstellationTooltipOverlay({
    required this.node,
    required this.workCount,
    required this.selected,
    required this.pointerPos,
    required this.viewportSize,
    required this.rightSafeInset,
    required this.dotColor,
  });

  final _GraphNode node;
  final int workCount;
  final bool selected;
  final Offset pointerPos;
  final Size viewportSize;
  final double rightSafeInset;
  final Color dotColor;

  String get _kindLabel => switch (node.kind) {
        _GraphKind.author => '知识根节点',
        _GraphKind.creator => '博主星团',
        _GraphKind.topic => '主题簇',
        _GraphKind.method => '方法节点',
        _GraphKind.condition =>
          node.label.startsWith('边界') ? '边界限制' : '适用条件',
      };

  @override
  Widget build(BuildContext context) {
    const maxWidth = 276.0;
    const estimatedHeight = 96.0;
    final maxLeft =
        math.max(12.0, viewportSize.width - rightSafeInset - maxWidth - 8.0);
    final placeLeft = pointerPos.dx + 16 + maxWidth >
        viewportSize.width - rightSafeInset;
    final left = (placeLeft ? pointerPos.dx - maxWidth - 14 : pointerPos.dx + 14)
        .clamp(12.0, maxLeft)
        .toDouble();
    final placeAbove = pointerPos.dy + 16 + estimatedHeight >
        viewportSize.height - 52;
    final top =
        (placeAbove ? pointerPos.dy - estimatedHeight - 10 : pointerPos.dy + 14)
            .clamp(12.0,
                math.max(12.0, viewportSize.height - estimatedHeight - 12))
            .toDouble();

    return Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: maxWidth),
            child: Material(
              key: const ValueKey('roundtable-graph-hover-card'),
              color: RoundtablePalette.ink.withValues(alpha: 0.94),
              elevation: 8,
              shadowColor: const Color(0x2E0F172A),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: dotColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _kindLabel,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Colors.white.withValues(alpha: 0.72),
                            height: 1.2,
                          ),
                        ),
                        if (workCount > 0) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              '$workCount 篇作品',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: Colors.white.withValues(alpha: 0.84),
                                height: 1.2,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      node.label,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: Colors.white,
                        height: 1.4,
                      ),
                    ),
                    if (workCount > 0 && !selected) ...[
                      const SizedBox(height: 4),
                      Text(
                        '点击锁定并查看关联作品',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: Colors.white.withValues(alpha: 0.56),
                          height: 1.2,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

@visibleForTesting
Map<String, Offset> debugRoundtableConstellationPositions(
  CustomPaint paintWidget,
) {
  final painter = paintWidget.painter;
  if (painter is! _NebulaGraphPainter) return const {};
  return painter.debugViewportNodePositions();
}
