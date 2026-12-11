import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zhiban_ui/widgets/ui_collapsible.dart';
import 'package:zhiban_ui/widgets/ui_search_field.dart';

import '../models/ai_model_capability.dart';
import '../models/ai_model_config.dart';
import '../models/ai_provider_config.dart';
import '../models/roundtable_default_models.dart';
import '../providers/model_service_providers.dart';
import '../services/model_catalog_loader.dart';
import '../services/model_modality_classifier.dart';
import '../services/vendor_group_display.dart';
import 'add_provider_dialog.dart' show ProviderIcon;

enum _DefaultSlot { distill, portrait }

/// 博主圆桌「默认模型」面板：参考 Cherry Studio 默认模型卡片样式，
/// 可选配置「博主蒸馏模型」与「生成圆桌形象模型」。
class RoundtableDefaultModelsPanel extends ConsumerStatefulWidget {
  const RoundtableDefaultModelsPanel({
    super.key,
    required this.onJumpToProviderCatalog,
    this.allowedCatalogIds,
  });

  final ValueChanged<String> onJumpToProviderCatalog;
  final Set<String>? allowedCatalogIds;

  @override
  ConsumerState<RoundtableDefaultModelsPanel> createState() =>
      _RoundtableDefaultModelsPanelState();
}

class _RoundtableDefaultModelsPanelState
    extends ConsumerState<RoundtableDefaultModelsPanel> {
  _DefaultSlot? _openSlot;
  final _pickerSearchController = TextEditingController();
  String _pickerQuery = '';

  @override
  void dispose() {
    _pickerSearchController.dispose();
    super.dispose();
  }

  void _togglePicker(_DefaultSlot slot) {
    setState(() {
      if (_openSlot == slot) {
        _openSlot = null;
      } else {
        _openSlot = slot;
        _pickerQuery = '';
        _pickerSearchController.clear();
      }
    });
  }

  Future<void> _selectModel(_DefaultSlot slot, String? selectionKey) async {
    final notifier = ref.read(roundtableDefaultModelsProvider.notifier);
    if (slot == _DefaultSlot.distill) {
      await notifier.setDistillModel(selectionKey);
      BotToast.showText(
        text: selectionKey == null ? '已清空博主蒸馏模型' : '已设置博主蒸馏模型',
      );
    } else {
      await notifier.setPortraitModel(selectionKey);
      BotToast.showText(
        text: selectionKey == null ? '已清空生成圆桌形象模型' : '已设置生成圆桌形象模型',
      );
    }
    if (mounted) {
      setState(() {
        _openSlot = null;
        _pickerQuery = '';
        _pickerSearchController.clear();
      });
    }
  }

  String? _providerIcon(AiProviderConfig provider, ModelCatalog? catalog) {
    final cid = provider.catalogId;
    if (cid == null || catalog == null) return null;
    for (final entry in catalog.providers) {
      if (entry.id == cid) return entry.iconAssetPath;
    }
    return null;
  }

  String? _modelIcon(
    AiModelConfig model,
    AiProviderConfig provider,
    ModelCatalog? catalog,
  ) {
    if (catalog != null) {
      final icon = modelVendorIconAssetPath(
        modelId: model.modelId,
        group: model.groupName,
        providerCatalogId: provider.catalogId,
        providers: catalog.providers,
      );
      if (icon != null) return icon;
    }
    return _providerIcon(provider, catalog);
  }

  @override
  Widget build(BuildContext context) {
    final providers =
        ref.watch(modelProvidersProvider).value ?? const <AiProviderConfig>[];
    final catalog = ref.watch(modelCatalogProvider).value;
    final defaults = ref.watch(roundtableDefaultModelsProvider).value ??
        const RoundtableDefaultModels();

    final distillChoices = roundtableTextModelChoices(
      providers,
      allowedCatalogIds: widget.allowedCatalogIds,
    );
    final portraitChoices = roundtablePortraitModelChoices(
      providers,
      catalog: catalog,
      allowedCatalogIds: widget.allowedCatalogIds,
    );
    final resolvedDistill = effectiveRoundtableTextModel(
      defaults.distillModel,
      providers,
      allowedCatalogIds: widget.allowedCatalogIds,
    );
    final resolvedPortrait = effectiveRoundtablePortraitModel(
      defaults.portraitModel,
      providers,
      catalog: catalog,
      allowedCatalogIds: widget.allowedCatalogIds,
    );

    final scheme = Theme.of(context).colorScheme;
    final linkColor = Theme.of(context).primaryColor;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '默认模型',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 16),
              _buildDefaultCard(
                context: context,
                slot: _DefaultSlot.distill,
                keyPrefix: 'distill',
                icon: CupertinoIcons.lab_flask,
                title: '博主蒸馏模型',
                description: '用于分析作品、提炼图谱与生成专家。',
                emptyHint: '暂无可用文本模型，请先配置蜂桥、深度求索、火山引擎或阿里云百炼。',
                emptyJumpCatalogId: 'deepseek',
                assignedKey: defaults.distillModel,
                resolved: resolvedDistill,
                choices: distillChoices,
                catalog: catalog,
                linkColor: linkColor,
              ),
              const SizedBox(height: 14),
              _buildDefaultCard(
                context: context,
                slot: _DefaultSlot.portrait,
                keyPrefix: 'portrait',
                icon: CupertinoIcons.photo_on_rectangle,
                title: '生成圆桌形象模型',
                description: '用于根据头像生成圆桌虚拟形象。',
                emptyHint: '暂无可用生图模型，请先配置支持生图的服务商（如蜂桥、火山引擎或阿里云百炼）。',
                emptyJumpCatalogId: 'beebridge',
                assignedKey: defaults.portraitModel,
                resolved: resolvedPortrait,
                choices: portraitChoices,
                catalog: catalog,
                linkColor: linkColor,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDefaultCard({
    required BuildContext context,
    required _DefaultSlot slot,
    required String keyPrefix,
    required IconData icon,
    required String title,
    required String description,
    required String emptyHint,
    required String emptyJumpCatalogId,
    required String? assignedKey,
    required ResolvedRoundtableModel? resolved,
    required List<ResolvedRoundtableModel> choices,
    required ModelCatalog? catalog,
    required Color linkColor,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final borderColor = scheme.outlineVariant.withValues(alpha: 0.55);
    final stale = assignedKey != null && resolved == null;
    final isOpen = _openSlot == slot;

    return Container(
      key: ValueKey('roundtable-default-card-$keyPrefix'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: borderColor),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 17, color: linkColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest
                                .withValues(alpha: 0.6),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: borderColor),
                          ),
                          child: Text(
                            '可选',
                            style: TextStyle(
                              fontSize: 11,
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      description,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  key: ValueKey('roundtable-default-trigger-$keyPrefix'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _togglePicker(slot),
                  child: Container(
                    height: 42,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest
                          .withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isOpen
                            ? linkColor.withValues(alpha: 0.65)
                            : borderColor,
                      ),
                    ),
                    child: Row(
                      children: [
                        if (resolved != null) ...[
                          _CircleModelIcon(
                            iconAssetPath: _modelIcon(
                              resolved.model,
                              resolved.provider,
                              catalog,
                            ),
                            name: resolved.model.displayName,
                            size: 24,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    resolved.model.displayName.isEmpty
                                        ? resolved.model.modelId
                                        : resolved.model.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: scheme.onSurface,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.surfaceContainerHighest
                                        .withValues(alpha: 0.7),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    resolved.provider.name,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ] else
                          Expanded(
                            child: Text(
                              stale
                                  ? '原选模型已不可用（点击重新选择）'
                                  : '自动选择（可点击指定）',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        const SizedBox(width: 6),
                        UiCollapsibleChevron(
                          expanded: isOpen,
                          size: 13,
                          color: scheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (resolved != null || stale) ...[
                const SizedBox(width: 8),
                SizedBox(
                  height: 42,
                  child: OutlinedButton(
                    key: ValueKey('roundtable-default-clear-$keyPrefix'),
                    onPressed: () => _selectModel(slot, null),
                    style: OutlinedButton.styleFrom(
                      minimumSize: Size.zero,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text('清空', style: TextStyle(fontSize: 12.5)),
                  ),
                ),
              ],
            ],
          ),
          UiAnimatedCollapse(
            expanded: isOpen,
            child: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _buildInlinePickerMenu(
                scheme: scheme,
                slot: slot,
                keyPrefix: keyPrefix,
                assignedKey: assignedKey,
                resolved: resolved,
                choices: choices,
                emptyHint: emptyHint,
                catalog: catalog,
                linkColor: linkColor,
              ),
            ),
          ),
          if (choices.isEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      emptyHint,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.45,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    key: ValueKey('roundtable-default-jump-$keyPrefix'),
                    onPressed: () =>
                        widget.onJumpToProviderCatalog(emptyJumpCatalogId),
                    style: TextButton.styleFrom(
                      foregroundColor: linkColor,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 28),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      '去配置 →',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: linkColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInlinePickerMenu({
    required ColorScheme scheme,
    required _DefaultSlot slot,
    required String keyPrefix,
    required String? assignedKey,
    required ResolvedRoundtableModel? resolved,
    required List<ResolvedRoundtableModel> choices,
    required String emptyHint,
    required ModelCatalog? catalog,
    required Color linkColor,
  }) {
    final query = _pickerQuery.trim().toLowerCase();
    final filtered = [
      for (final item in choices)
        if (query.isEmpty ||
            item.model.displayName.toLowerCase().contains(query) ||
            item.model.modelId.toLowerCase().contains(query) ||
            item.provider.name.toLowerCase().contains(query))
          item,
    ];
    final grouped = <String, List<ResolvedRoundtableModel>>{};
    final providerById = <String, AiProviderConfig>{};
    for (final item in filtered) {
      providerById[item.provider.id] = item.provider;
      grouped
          .putIfAbsent(item.provider.id, () => <ResolvedRoundtableModel>[])
          .add(item);
    }

    return Container(
      key: ValueKey('roundtable-default-menu-$keyPrefix'),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.7)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: UiSearchField(
              controller: _pickerSearchController,
              height: 32,
              borderRadius: 8,
              hintText: '搜索可用模型...',
              onChanged: (value) => setState(() => _pickerQuery = value),
            ),
          ),
          Divider(
            height: 1,
            color: scheme.outlineVariant.withValues(alpha: 0.45),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 240),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(6),
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _selectModel(slot, null),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: resolved == null
                          ? scheme.surfaceContainerHighest
                              .withValues(alpha: 0.55)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '不指定（留空）',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: resolved == null
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: resolved == null
                                  ? scheme.onSurface
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        if (resolved == null)
                          Icon(
                            CupertinoIcons.checkmark,
                            size: 14,
                            color: linkColor,
                          ),
                      ],
                    ),
                  ),
                ),
                if (filtered.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 16,
                    ),
                    child: Text(
                      choices.isEmpty ? emptyHint : '没有匹配的模型',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  for (final entry in grouped.entries) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
                      child: Row(
                        children: [
                          ProviderIcon(
                            iconAssetPath: _providerIcon(
                              providerById[entry.key]!,
                              catalog,
                            ),
                            name: providerById[entry.key]!.name,
                            size: 14,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            providerById[entry.key]!.name,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    for (final item in entry.value)
                      _buildPickerOptionRow(
                        scheme: scheme,
                        slot: slot,
                        item: item,
                        selected: assignedKey == item.selectionKey,
                        catalog: catalog,
                        linkColor: linkColor,
                      ),
                  ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPickerOptionRow({
    required ColorScheme scheme,
    required _DefaultSlot slot,
    required ResolvedRoundtableModel item,
    required bool selected,
    required ModelCatalog? catalog,
    required Color linkColor,
  }) {
    final modality = classifyModelId(item.model.modelId);
    final caps = item.model.capabilities.take(2).toList();
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _selectModel(slot, item.selectionKey),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? scheme.surfaceContainerHighest.withValues(alpha: 0.6)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            _CircleModelIcon(
              iconAssetPath: _modelIcon(item.model, item.provider, catalog),
              name: item.model.displayName,
              size: 22,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.model.displayName.isEmpty
                        ? item.model.modelId
                        : item.model.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                  Text(
                    item.model.modelId,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (modality == ModelModality.image)
              _MiniBadge(
                icon: modality.icon,
                color: const Color(0xFF0891B2),
                tooltip: modality.label,
              )
            else
              for (final AiModelCapability cap in caps)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: _MiniBadge(
                    icon: cap.icon,
                    color: cap.badgeColor,
                    tooltip: cap.label,
                  ),
                ),
            if (selected) ...[
              const SizedBox(width: 6),
              Icon(CupertinoIcons.checkmark, size: 14, color: linkColor),
            ],
          ],
        ),
      ),
    );
  }
}

class _CircleModelIcon extends StatelessWidget {
  const _CircleModelIcon({
    required this.iconAssetPath,
    required this.name,
    required this.size,
  });

  final String? iconAssetPath;
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.35)),
      ),
      child: ClipOval(
        child: ProviderIcon(
          iconAssetPath: iconAssetPath,
          name: name,
          size: size * 0.72,
        ),
      ),
    );
  }
}

class _MiniBadge extends StatelessWidget {
  const _MiniBadge({
    required this.icon,
    required this.color,
    required this.tooltip,
  });

  final IconData icon;
  final Color color;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Container(
        width: 22,
        height: 22,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Icon(icon, size: 12, color: color),
      ),
    );
  }
}
