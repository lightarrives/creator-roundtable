import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/ai_provider_config.dart';
import 'local_api_key_file_store.dart';

/// 模型元数据本地保存；API 密钥保存在应用私有本地存储。
class ModelServiceStore {
  const ModelServiceStore({
    FlutterSecureStorage? secureStorage,
    LocalApiKeyFileStore fileStore = const LocalApiKeyFileStore(),
  })  : _secureStorage = secureStorage,
        _fileStore = fileStore;

  static const _prefsKeyPrefix = 'model_service.providers.v1.';
  static const _orderPrefsKeyPrefix = 'model_service.provider_order.v1.';
  static const _apiKeyPrefix = 'model_service.api_key.';
  static const _localScope = 'roundtable-local';

  final FlutterSecureStorage? _secureStorage;
  final LocalApiKeyFileStore _fileStore;
  static final _apiKeys = <String, String?>{};
  static final _keyReads = <String, Future<String?>>{};

  @visibleForTesting
  static void clearApiKeyMemoryCache() {
    _apiKeys.clear();
    _keyReads.clear();
  }

  static void _invalidateKey(String key) {
    _apiKeys.remove(key);
    _keyReads.remove(key);
  }

  Future<String?> managedScope() async => _localScope;

  Future<bool> saveManagedSetup(
      List<AiProviderConfig> providers, String expectedScope) async {
    await saveProviders(providers);
    return true;
  }

  Future<List<AiProviderConfig>> loadManagedProviders(
          String expectedScope) async =>
      loadProviders();

  Future<String> configurationScope() async => _localScope;

  Future<List<AiProviderConfig>> loadProviders() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_prefsKeyPrefix$_localScope');
    if (raw == null || raw.isEmpty) return const <AiProviderConfig>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <AiProviderConfig>[];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(AiProviderConfig.fromJson)
          .toList();
    } catch (_) {
      return const <AiProviderConfig>[];
    }
  }

  Future<void> saveProviders(List<AiProviderConfig> providers) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = jsonEncode(providers.map((p) => p.toJson()).toList());
    await prefs.setString('$_prefsKeyPrefix$_localScope', raw);
  }

  Future<List<String>> loadProviderOrder() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList('$_orderPrefsKeyPrefix$_localScope') ??
        const <String>[];
  }

  Future<void> saveProviderOrder(List<String> order) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('$_orderPrefsKeyPrefix$_localScope', order);
  }

  Future<bool> hasApiKey(String providerId) async =>
      (await getApiKey(providerId))?.trim().isNotEmpty == true;

  Future<String?> getApiKey(String providerId) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _apiKeyFor(providerId);
    if (_apiKeys.containsKey(key)) return _apiKeys[key];
    final pending = _keyReads[key];
    if (pending != null) return pending;
    final read = _readSecureKey(key, prefs);
    _keyReads[key] = read;
    try {
      final value = await read;
      if (identical(_keyReads[key], read)) _apiKeys[key] = value;
      return value;
    } finally {
      if (identical(_keyReads[key], read)) _keyReads.remove(key);
    }
  }

  Future<String?> _readSecureKey(String key, SharedPreferences prefs) async {
    final value = _secureStorage != null
        ? await _secureStorage.read(key: key)
        : await _fileStore.read(key);
    if (value != null) return value;
    final legacy = prefs.getString(key);
    if (legacy != null) {
      await _writeKey(key, legacy);
      await prefs.remove(key);
    }
    return legacy;
  }

  Future<void> setApiKey(String providerId, String apiKey) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _apiKeyFor(providerId);
    _invalidateKey(key);
    try {
      await _writeKey(key, apiKey);
      await prefs.remove(key);
    } catch (_) {
      _invalidateKey(key);
      rethrow;
    }
    _invalidateKey(key);
    _apiKeys[key] = apiKey;
  }

  Future<void> deleteApiKey(String providerId) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _apiKeyFor(providerId);
    _invalidateKey(key);
    try {
      if (_secureStorage != null) {
        await _secureStorage.delete(key: key);
      } else {
        await _fileStore.delete(key);
      }
    } finally {
      _invalidateKey(key);
    }
    await prefs.remove(key);
  }

  String _apiKeyFor(String providerId) =>
      '$_apiKeyPrefix$_localScope.$providerId';

  Future<void> _writeKey(String key, String value) => _secureStorage != null
      ? _secureStorage.write(key: key, value: value)
      : _fileStore.write(key, value);
}
