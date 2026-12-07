import 'package:flutter_riverpod/flutter_riverpod.dart';

class ManagedModelService {
  const ManagedModelService({
    required this.status,
    required this.keyReady,
    required this.models,
    required this.message,
  });

  final String status;
  final bool keyReady;
  final List<String> models;
  final String message;
}

final managedModelServiceProvider =
    FutureProvider<ManagedModelService>((ref) async {
  return const ManagedModelService(
    status: 'unavailable',
    keyReady: false,
    models: [],
    message: '',
  );
});

final managedModelKeyProvider = FutureProvider.autoDispose<String>((ref) async {
  return '';
});

final managedModelAutoSetupProvider = FutureProvider<void>((ref) async {});
