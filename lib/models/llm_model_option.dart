class LlmModelOption {
  const LlmModelOption({
    required this.id,
    required this.label,
    this.isDefault = false,
    this.modelId = '',
    this.providerId = '',
    this.providerName = '',
    this.providerIconAssetPath,
  });

  final String id;
  final String label;
  final bool isDefault;
  final String modelId;
  final String providerId;
  final String providerName;
  final String? providerIconAssetPath;

  factory LlmModelOption.fromJson(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString().trim();
    final label = (json['label'] ?? '').toString().trim();
    return LlmModelOption(
      id: id,
      label: label.isEmpty ? id : label,
      isDefault: json['default'] == true,
      modelId: (json['model_id'] ?? id).toString(),
      providerId: (json['provider_id'] ?? '').toString(),
      providerName: (json['provider_name'] ?? '').toString(),
      providerIconAssetPath: json['provider_id'] == 'beebridge'
          ? 'assets/icons/providers/beebridge.svg'
          : null,
    );
  }
}

class ConversationModelState {
  const ConversationModelState({
    this.selected = '',
    this.models = const [],
    this.error = '',
  });

  final String selected;
  final List<LlmModelOption> models;
  final String error;
}

List<LlmModelOption> orderConversationModels(List<LlmModelOption> models) =>
    List<LlmModelOption>.of(models);
