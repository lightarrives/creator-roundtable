import 'dart:convert';

import 'ai_endpoint_type.dart';
import 'ai_model_config.dart';
import 'ai_provider_config.dart';
import '../services/model_catalog_loader.dart';
import '../services/model_modality_classifier.dart';

/// 博主圆桌限定允许配置的模型服务商目录 ID（按展示顺序排列）。
const List<String> kRoundtableAllowedCatalogIds = <String>[
  'beebridge',
  'deepseek',
  'doubao',
  'dashscope',
];

bool isRoundtableAllowedCatalogId(String? catalogId) =>
    catalogId != null && kRoundtableAllowedCatalogIds.contains(catalogId);

/// 与 `localTextModelOptions` / `creator_roundtable.model.v1` 保持一致的稳定引用格式。
String encodeRoundtableModelRef(String providerId, String modelId) =>
    jsonEncode(<String>[providerId, modelId]);

({String providerId, String modelId})? decodeRoundtableModelRef(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is List &&
        decoded.length == 2 &&
        decoded[0] is String &&
        decoded[1] is String) {
      final providerId = (decoded[0] as String).trim();
      final modelId = (decoded[1] as String).trim();
      if (providerId.isNotEmpty && modelId.isNotEmpty) {
        return (providerId: providerId, modelId: modelId);
      }
    }
  } catch (_) {
    return null;
  }
  return null;
}

/// 博主圆桌「默认模型」配置：两项均为可选，未配置时为 null。
class RoundtableDefaultModels {
  const RoundtableDefaultModels({
    this.distillModel,
    this.portraitModel,
  });

  /// 博主蒸馏默认模型，格式为 `jsonEncode([providerId, modelId])`。
  final String? distillModel;

  /// 生成圆桌形象默认模型，格式为 `jsonEncode([providerId, modelId])`。
  final String? portraitModel;

  RoundtableDefaultModels copyWith({
    String? distillModel,
    String? portraitModel,
    bool clearDistillModel = false,
    bool clearPortraitModel = false,
  }) {
    return RoundtableDefaultModels(
      distillModel:
          clearDistillModel ? null : (distillModel ?? this.distillModel),
      portraitModel:
          clearPortraitModel ? null : (portraitModel ?? this.portraitModel),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        if (distillModel != null) 'distillModel': distillModel,
        if (portraitModel != null) 'portraitModel': portraitModel,
      };

  factory RoundtableDefaultModels.fromJson(Map<String, dynamic> json) {
    final distill = json['distillModel'];
    final portrait = json['portraitModel'];
    return RoundtableDefaultModels(
      distillModel: distill is String && distill.trim().isNotEmpty
          ? distill.trim()
          : null,
      portraitModel: portrait is String && portrait.trim().isNotEmpty
          ? portrait.trim()
          : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RoundtableDefaultModels &&
          distillModel == other.distillModel &&
          portraitModel == other.portraitModel;

  @override
  int get hashCode => Object.hash(distillModel, portraitModel);
}

class ResolvedRoundtableModel {
  const ResolvedRoundtableModel({
    required this.provider,
    required this.model,
    required this.selectionKey,
  });

  final AiProviderConfig provider;
  final AiModelConfig model;
  final String selectionKey;
}

bool _providerAllowed(
  AiProviderConfig provider,
  Set<String>? allowedCatalogIds,
) {
  if (!provider.enabled) return false;
  if (allowedCatalogIds == null) return true;
  return provider.catalogId != null &&
      allowedCatalogIds.contains(provider.catalogId);
}

bool _supportsPortraitEdit(
  AiProviderConfig provider,
  ModelCatalog? catalog,
) {
  if (provider.imageEditBaseUrl.trim().isNotEmpty) return true;
  if (catalog == null) return true;
  return catalog.endpointTypeFor(provider) == AiEndpointType.openaiCompatible;
}

List<ResolvedRoundtableModel> roundtableTextModelChoices(
  List<AiProviderConfig> providers, {
  Set<String>? allowedCatalogIds,
}) {
  return <ResolvedRoundtableModel>[
    for (final provider in providers)
      if (_providerAllowed(provider, allowedCatalogIds))
        for (final model in provider.models)
          if (model.enabled &&
              classifyModelId(model.modelId) == ModelModality.text)
            ResolvedRoundtableModel(
              provider: provider,
              model: model,
              selectionKey:
                  encodeRoundtableModelRef(provider.id, model.modelId),
            ),
  ];
}

List<ResolvedRoundtableModel> roundtablePortraitModelChoices(
  List<AiProviderConfig> providers, {
  ModelCatalog? catalog,
  Set<String>? allowedCatalogIds,
}) {
  return <ResolvedRoundtableModel>[
    for (final provider in providers)
      if (_providerAllowed(provider, allowedCatalogIds) &&
          _supportsPortraitEdit(provider, catalog))
        for (final model in provider.models)
          if (model.enabled &&
              classifyModelId(model.modelId) == ModelModality.image)
            ResolvedRoundtableModel(
              provider: provider,
              model: model,
              selectionKey:
                  encodeRoundtableModelRef(provider.id, model.modelId),
            ),
  ];
}

ResolvedRoundtableModel? resolveRoundtableTextModel(
  String? selectionKey,
  List<AiProviderConfig> providers, {
  Set<String>? allowedCatalogIds,
}) {
  if (selectionKey == null || selectionKey.isEmpty) return null;
  for (final choice in roundtableTextModelChoices(
    providers,
    allowedCatalogIds: allowedCatalogIds,
  )) {
    if (choice.selectionKey == selectionKey) return choice;
  }
  return null;
}

ResolvedRoundtableModel? resolveRoundtablePortraitModel(
  String? selectionKey,
  List<AiProviderConfig> providers, {
  ModelCatalog? catalog,
  Set<String>? allowedCatalogIds,
}) {
  if (selectionKey == null || selectionKey.isEmpty) return null;
  for (final choice in roundtablePortraitModelChoices(
    providers,
    catalog: catalog,
    allowedCatalogIds: allowedCatalogIds,
  )) {
    if (choice.selectionKey == selectionKey) return choice;
  }
  return null;
}

ResolvedRoundtableModel? defaultRoundtableTextChoice(
  List<AiProviderConfig> providers, {
  Set<String>? allowedCatalogIds,
}) {
  final choices = roundtableTextModelChoices(
    providers,
    allowedCatalogIds: allowedCatalogIds,
  );
  return choices.isEmpty ? null : choices.first;
}

ResolvedRoundtableModel? defaultRoundtablePortraitChoice(
  List<AiProviderConfig> providers, {
  ModelCatalog? catalog,
  Set<String>? allowedCatalogIds,
}) {
  final choices = roundtablePortraitModelChoices(
    providers,
    catalog: catalog,
    allowedCatalogIds: allowedCatalogIds,
  );
  if (choices.isEmpty) return null;
  for (final preferred in const [
    'gpt-image-2.6-flare',
    'gpt-image-2.5-flare',
    'gpt-image-2.5-sunburst',
    'gpt-image-2.6-sunburst',
    'gpt-image-2',
  ]) {
    for (final choice in choices) {
      if (choice.model.modelId.toLowerCase() == preferred) return choice;
    }
  }
  for (final choice in choices) {
    if (choice.model.modelId.toLowerCase().contains('gpt-image')) return choice;
  }
  return choices.first;
}

ResolvedRoundtableModel? effectiveRoundtableTextModel(
  String? selectionKey,
  List<AiProviderConfig> providers, {
  Set<String>? allowedCatalogIds,
}) =>
    resolveRoundtableTextModel(
      selectionKey,
      providers,
      allowedCatalogIds: allowedCatalogIds,
    ) ??
    defaultRoundtableTextChoice(
      providers,
      allowedCatalogIds: allowedCatalogIds,
    );

ResolvedRoundtableModel? effectiveRoundtablePortraitModel(
  String? selectionKey,
  List<AiProviderConfig> providers, {
  ModelCatalog? catalog,
  Set<String>? allowedCatalogIds,
}) =>
    resolveRoundtablePortraitModel(
      selectionKey,
      providers,
      catalog: catalog,
      allowedCatalogIds: allowedCatalogIds,
    ) ??
    defaultRoundtablePortraitChoice(
      providers,
      catalog: catalog,
      allowedCatalogIds: allowedCatalogIds,
    );
