import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:creator_roundtable/config/client_assets.dart';
import 'package:creator_roundtable/pages/model_service/model_service_page.dart';
import 'package:creator_roundtable/pages/model_service/models/ai_endpoint_type.dart';
import 'package:creator_roundtable/pages/model_service/models/ai_model_capability.dart';
import 'package:creator_roundtable/pages/model_service/models/ai_model_config.dart';
import 'package:creator_roundtable/pages/model_service/models/ai_provider_config.dart';
import 'package:creator_roundtable/pages/model_service/models/catalog_entry.dart';
import 'package:creator_roundtable/pages/model_service/models/roundtable_default_models.dart';
import 'package:creator_roundtable/pages/model_service/providers/model_service_providers.dart';
import 'package:creator_roundtable/pages/model_service/services/model_catalog_loader.dart';
import 'package:creator_roundtable/pages/model_service/services/model_service_store.dart';
import 'package:creator_roundtable/pages/model_service/services/provider_model_fetcher.dart';
import 'package:creator_roundtable/pages/model_service/services/roundtable_media_storage.dart';

class _FakeModelFetcher extends ProviderModelFetcher {
  _FakeModelFetcher(this._result);

  final ProviderModelFetchResult _result;
  int calls = 0;

  @override
  Future<ProviderModelFetchResult> fetch({
    required AiEndpointType endpointType,
    required String baseUrl,
    required String apiKey,
    Map<String, String> customHeaders = const <String, String>{},
    String? catalogId,
  }) async {
    calls++;
    return _result;
  }
}

class _MemoryModelServiceStore extends ModelServiceStore {
  List<AiProviderConfig> _providers = const <AiProviderConfig>[];
  final Map<String, String> _keys = <String, String>{};

  @override
  Future<List<AiProviderConfig>> loadProviders() async => _providers;

  @override
  Future<void> saveProviders(List<AiProviderConfig> providers) async {
    _providers = providers;
  }

  @override
  Future<String?> getApiKey(String providerId) async => _keys[providerId];

  @override
  Future<void> setApiKey(String providerId, String apiKey) async {
    _keys[providerId] = apiKey;
  }
}

class _TestProvidersNotifier extends ModelProvidersNotifier {
  _TestProvidersNotifier(this._initial);

  final List<AiProviderConfig> _initial;

  @override
  Future<List<AiProviderConfig>> build() async => _initial;
}

const _testCatalog = ModelCatalog(
  providers: <CatalogProviderEntry>[
    CatalogProviderEntry(
      id: 'beebridge',
      name: 'BeeBridge',
      endpointType: AiEndpointType.openaiCompatible,
      baseUrl: 'https://api.airick.cn/v1',
      defaultFirst: true,
      iconAssetPath: null,
      docsUrl: 'https://docs.beeaicloud.com/zh/docs/api',
      websiteUrl: 'https://beeaicloud.com/',
    ),
    CatalogProviderEntry(
      id: 'deepseek',
      name: '深度求索',
      endpointType: AiEndpointType.openaiCompatible,
      baseUrl: 'https://api.deepseek.com',
      iconAssetPath: null,
      docsUrl: 'https://platform.deepseek.com/api-docs/',
      websiteUrl: 'https://platform.deepseek.com/',
    ),
    CatalogProviderEntry(
      id: 'doubao',
      name: '火山引擎',
      endpointType: AiEndpointType.openaiCompatible,
      baseUrl: 'https://ark.cn-beijing.volces.com/api/v3/',
      iconAssetPath: null,
    ),
    CatalogProviderEntry(
      id: 'dashscope',
      name: '阿里云百炼',
      endpointType: AiEndpointType.openaiCompatible,
      baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1/',
      iconAssetPath: null,
    ),
    CatalogProviderEntry(
      id: 'openai',
      name: 'OpenAI',
      endpointType: AiEndpointType.openaiCompatible,
      baseUrl: 'https://api.openai.com',
      iconAssetPath: null,
    ),
  ],
  modelsByProviderId: <String, List<CatalogModelEntry>>{},
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    final previous = ClientAssets.packageName;
    ClientAssets.packageName = null;
    addTearDown(() => ClientAssets.packageName = previous);
  });

  testWidgets('博主圆桌模型服务仅显示蜂桥和深度求索，不显示其他厂商和添加服务商按钮',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final providers = <AiProviderConfig>[
      const AiProviderConfig(
        id: 'bb-1',
        name: 'BeeBridge',
        catalogId: 'beebridge',
        baseUrl: 'https://api.airick.cn/v1',
        enabled: true,
        models: [
          AiModelConfig(
            id: 'm1',
            modelId: 'gpt-image-1',
            displayName: 'GPT Image 1',
            groupName: 'openai',
          ),
          AiModelConfig(
            id: 'm2',
            modelId: 'gpt-4o',
            displayName: 'GPT-4o',
            groupName: 'openai',
            capabilities: {AiModelCapability.vision, AiModelCapability.toolUse},
          ),
        ],
      ),
      const AiProviderConfig(
        id: 'ds-1',
        name: '深度求索',
        catalogId: 'deepseek',
        baseUrl: 'https://api.deepseek.com',
        enabled: true,
        models: [
          AiModelConfig(
            id: 'm3',
            modelId: 'deepseek-reasoner',
            displayName: 'DeepSeek Reasoner',
            groupName: 'deepseek',
            capabilities: {
              AiModelCapability.reasoning,
              AiModelCapability.toolUse,
            },
          ),
        ],
      ),
      const AiProviderConfig(
        id: 'oa-1',
        name: 'OpenAI',
        catalogId: 'openai',
        baseUrl: 'https://api.openai.com',
        enabled: true,
        models: [
          AiModelConfig(
            id: 'm4',
            modelId: 'gpt-4.1',
            displayName: 'GPT-4.1',
          ),
        ],
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          modelCatalogProvider.overrideWith((_) async => _testCatalog),
          modelProvidersProvider
              .overrideWith(() => _TestProvidersNotifier(providers)),
        ],
        child: MaterialApp(
          builder: BotToastInit(),
          home: const ModelServicePage(roundtableOnly: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('博主圆桌'), findsOneWidget);
    expect(find.byKey(const ValueKey('roundtable-provider-tile-bb-1')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('roundtable-provider-tile-ds-1')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('roundtable-provider-tile-catalog:doubao')),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey('roundtable-provider-tile-catalog:dashscope')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('roundtable-provider-tile-oa-1')),
        findsNothing);
    expect(find.byKey(const ValueKey('roundtable-provider-tile-catalog:openai')),
        findsNothing);
    expect(find.text('GPT-4.1'), findsNothing);
    expect(find.text('添加服务商'), findsNothing);
    expect(find.text('默认模型'), findsOneWidget);
    expect(
      find.textContaining('预览：https://api.airick.cn/v1/chat/completions'),
      findsOneWidget,
    );
    expect(
      find.textContaining('图片编辑：https://api.airick.cn/v1/images/edits'),
      findsOneWidget,
    );
  });

  testWidgets('默认模型面板可选择和清空博主蒸馏模型与生成圆桌形象模型，并持久化',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final providers = <AiProviderConfig>[
      const AiProviderConfig(
        id: 'bb-1',
        name: 'BeeBridge',
        catalogId: 'beebridge',
        baseUrl: 'https://api.airick.cn/v1',
        enabled: true,
        models: [
          AiModelConfig(
            id: 'm1',
            modelId: 'gpt-image-1',
            displayName: 'GPT Image 1',
            groupName: 'openai',
          ),
          AiModelConfig(
            id: 'm2',
            modelId: 'gpt-4o',
            displayName: 'GPT-4o',
            groupName: 'openai',
          ),
        ],
      ),
      const AiProviderConfig(
        id: 'ds-1',
        name: '深度求索',
        catalogId: 'deepseek',
        baseUrl: 'https://api.deepseek.com',
        enabled: true,
        models: [
          AiModelConfig(
            id: 'm3',
            modelId: 'deepseek-reasoner',
            displayName: 'DeepSeek Reasoner',
            groupName: 'deepseek',
          ),
        ],
      ),
    ];

    final container = ProviderContainer(
      overrides: [
        modelCatalogProvider.overrideWith((_) async => _testCatalog),
        modelProvidersProvider
            .overrideWith(() => _TestProvidersNotifier(providers)),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: BotToastInit(),
          home: const ModelServicePage(roundtableOnly: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 切换到「默认模型」面板
    await tester.tap(find.byKey(const ValueKey('roundtable-defaults-nav-tile')));
    await tester.pumpAndSettle();

    expect(find.text('博主蒸馏模型'), findsOneWidget);
    expect(find.text('生成圆桌形象模型'), findsOneWidget);

    // 默认模型面板已自动填充当前生效的蒸馏与形象模型，让用户清楚正在使用哪个模型
    expect(find.text('GPT-4o'), findsOneWidget);
    expect(find.text('GPT Image 1'), findsOneWidget);

    // 选择蒸馏模型 -> DeepSeek Reasoner（图片模型 gpt-image-1 不应出现在文本下拉中，页面上仍只有下方形象卡的 1 处）
    await tester
        .tap(find.byKey(const ValueKey('roundtable-default-trigger-distill')));
    await tester.pumpAndSettle();
    expect(find.text('DeepSeek Reasoner'), findsOneWidget);
    expect(find.text('GPT Image 1'), findsOneWidget);
    await tester.tap(find.text('DeepSeek Reasoner'));
    await tester.pumpAndSettle();

    expect(
      container.read(roundtableDefaultModelsProvider).value?.distillModel,
      encodeRoundtableModelRef('ds-1', 'deepseek-reasoner'),
    );

    // 选择圆桌形象模型 -> GPT Image 1（文本模型不应出现在图片下拉中）
    await tester
        .tap(find.byKey(const ValueKey('roundtable-default-trigger-portrait')));
    await tester.pumpAndSettle();
    expect(find.text('GPT Image 1'), findsNWidgets(2));
    expect(find.text('GPT-4o'), findsNothing);
    await tester.tap(find.text('GPT Image 1').last);
    await tester.pumpAndSettle();

    expect(
      container.read(roundtableDefaultModelsProvider).value?.portraitModel,
      encodeRoundtableModelRef('bb-1', 'gpt-image-1'),
    );

    // 切回 BeeBridge 详情应展示「默认形象」徽标
    await tester.tap(find.byKey(const ValueKey('roundtable-provider-tile-bb-1')));
    await tester.pumpAndSettle();
    expect(find.text('默认形象'), findsOneWidget);

    // 切回默认模型并清空两个可选配置
    await tester.tap(find.text('默认形象'));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey('roundtable-default-clear-distill')));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey('roundtable-default-clear-portrait')));
    await tester.pumpAndSettle();

    final saved = container.read(roundtableDefaultModelsProvider).value;
    expect(saved?.distillModel, isNull);
    expect(saved?.portraitModel, isNull);
  });

  testWidgets('未配置图片模型时，默认形象卡片展示去蜂桥配置提示', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final providers = <AiProviderConfig>[
      const AiProviderConfig(
        id: 'ds-1',
        name: '深度求索',
        catalogId: 'deepseek',
        baseUrl: 'https://api.deepseek.com',
        enabled: true,
        models: [
          AiModelConfig(
            id: 'm3',
            modelId: 'deepseek-chat',
            displayName: 'DeepSeek Chat',
            groupName: 'deepseek',
          ),
        ],
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          modelCatalogProvider.overrideWith((_) async => _testCatalog),
          modelProvidersProvider
              .overrideWith(() => _TestProvidersNotifier(providers)),
        ],
        child: MaterialApp(
          builder: BotToastInit(),
          home: const ModelServicePage(roundtableOnly: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('roundtable-defaults-nav-tile')));
    await tester.pumpAndSettle();

    expect(find.textContaining('暂无可用生图模型'), findsOneWidget);
    await tester
        .tap(find.byKey(const ValueKey('roundtable-default-jump-portrait')));
    await tester.pumpAndSettle();

    // 跳转回 BeeBridge 详情
    expect(find.text('蜂桥 · 聚合网关'), findsOneWidget);
  });

  testWidgets('博主圆桌配置支持查看默认媒体存储位置、修改自定义目录与恢复默认',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final root = Directory.systemTemp.createTempSync('roundtable-media-cfg-');
    addTearDown(() => root.deleteSync(recursive: true));
    final defaultDir = Directory('${root.path}/default-assets')..createSync();
    final customDir = Directory('${root.path}/custom-media')..createSync();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          modelCatalogProvider.overrideWith((_) async => _testCatalog),
          modelProvidersProvider
              .overrideWith(() => _TestProvidersNotifier(const [])),
          roundtableDefaultMediaDirProvider
              .overrideWithValue(() async => defaultDir),
          roundtableDirectoryPickerProvider.overrideWithValue(
            ({String? initialDirectory}) async => customDir.path,
          ),
        ],
        child: MaterialApp(
          builder: BotToastInit(),
          home: const ModelServicePage(roundtableOnly: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('配置'), findsOneWidget);
    await tester
        .tap(find.byKey(const ValueKey('roundtable-media-storage-nav-tile')));
    await tester.pumpAndSettle();

    expect(find.text('媒体存储位置'), findsWidgets);
    expect(find.text('默认位置'), findsOneWidget);
    expect(find.text(defaultDir.path), findsOneWidget);
    expect(find.byKey(const ValueKey('roundtable-media-storage-reset')),
        findsNothing);

    await tester
        .tap(find.byKey(const ValueKey('roundtable-media-storage-pick')));
    await tester.pumpAndSettle();

    final expectedCustomPath = '${customDir.path}/creator-assets';
    expect(find.text('已自定义'), findsOneWidget);
    expect(find.text(expectedCustomPath), findsOneWidget);
    expect(find.byKey(const ValueKey('roundtable-media-storage-reset')),
        findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString('creator_roundtable.media_storage_dir.v1'),
      expectedCustomPath,
    );

    await tester
        .tap(find.byKey(const ValueKey('roundtable-media-storage-reset')));
    await tester.pumpAndSettle();

    expect(find.text('默认位置'), findsOneWidget);
    expect(find.text(defaultDir.path), findsOneWidget);
    expect(
      prefs.getString('creator_roundtable.media_storage_dir.v1'),
      isNull,
    );
    expect(
      prefs.getStringList('creator_roundtable.media_storage_history.v1'),
      contains(expectedCustomPath),
    );
  });

  testWidgets('修改媒体存储位置时旧目录有数据会提示迁移，支持全部迁移与仅切换位置',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final root = Directory.systemTemp.createTempSync('roundtable-media-mig-');
    addTearDown(() => root.deleteSync(recursive: true));
    final defaultDir = Directory('${root.path}/default-assets')..createSync();
    final customDir = Directory('${root.path}/custom-media')..createSync();

    // Seed old media & portrait files in defaultDir, plus an unrelated user folder.
    final oldVideo = File('${defaultDir.path}/media/demo.mp4')
      ..createSync(recursive: true)
      ..writeAsBytesSync(List<int>.filled(4096, 7));
    final oldPortrait = File('${defaultDir.path}/seat-portraits/p1.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(List<int>.filled(1024, 3));
    final unrelatedUserFile = File('${defaultDir.path}/MyProject/readme.md')
      ..createSync(recursive: true)
      ..writeAsStringSync('do not touch');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          modelCatalogProvider.overrideWith((_) async => _testCatalog),
          modelProvidersProvider
              .overrideWith(() => _TestProvidersNotifier(const [])),
          roundtableDefaultMediaDirProvider
              .overrideWithValue(() async => defaultDir),
          roundtableDirectoryPickerProvider.overrideWithValue(
            ({String? initialDirectory}) async => customDir.path,
          ),
        ],
        child: MaterialApp(
          builder: BotToastInit(),
          home: const ModelServicePage(roundtableOnly: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester
        .tap(find.byKey(const ValueKey('roundtable-media-storage-nav-tile')));
    await tester.pumpAndSettle();

    // Pick custom directory -> migration dialog appears.
    await tester
        .tap(find.byKey(const ValueKey('roundtable-media-storage-pick')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('roundtable-media-migration-dialog')),
        findsOneWidget);
    expect(find.textContaining('共有 2 个文件'), findsOneWidget);

    // Choose "全部迁移".
    await tester
        .tap(find.byKey(const ValueKey('roundtable-media-migration-confirm')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();

    final expectedCustomPath = '${customDir.path}/creator-assets';
    expect(find.text('已自定义'), findsOneWidget);
    expect(find.text(expectedCustomPath), findsOneWidget);
    expect(oldVideo.existsSync(), isFalse);
    expect(oldPortrait.existsSync(), isFalse);
    // Unrelated user files must never be scanned or moved.
    expect(unrelatedUserFile.existsSync(), isTrue);
    expect(File('$expectedCustomPath/media/demo.mp4').existsSync(), isTrue);
    expect(File('$expectedCustomPath/media/demo.mp4').lengthSync(), 4096);
    expect(File('$expectedCustomPath/seat-portraits/p1.png').existsSync(),
        isTrue);

    // Reset to default -> dialog appears again -> choose "仅切换位置".
    await tester
        .tap(find.byKey(const ValueKey('roundtable-media-storage-reset')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('roundtable-media-migration-dialog')),
        findsOneWidget);
    await tester.tap(
        find.byKey(const ValueKey('roundtable-media-migration-switch-only')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(find.text('默认位置'), findsOneWidget);
    // Files stay untouched in customDir/creator-assets.
    expect(File('$expectedCustomPath/media/demo.mp4').existsSync(), isTrue);
    expect(File('${defaultDir.path}/media/demo.mp4').existsSync(), isFalse);
  });

  test('保存 API Key 时自动拉取模型列表并启用全部文本与生图模型', () async {
    final store = _MemoryModelServiceStore();
    await store.saveProviders(const [
      AiProviderConfig(
        id: 'bb-1',
        name: 'BeeBridge',
        catalogId: 'beebridge',
        baseUrl: 'https://api.airick.cn/v1',
        enabled: false,
        models: [],
      ),
    ]);
    final fetcher = _FakeModelFetcher(
      const ProviderModelFetchResult.ok([
        FetchedModel(modelId: 'gpt-5.6-sol', displayName: 'gpt-5.6-sol'),
        FetchedModel(modelId: 'gpt-image-1.5', displayName: 'gpt-image-1.5'),
        FetchedModel(modelId: 'gpt-image-2', displayName: 'gpt-image-2'),
      ]),
    );
    final container = ProviderContainer(
      overrides: [
        modelCatalogProvider.overrideWith((_) async => _testCatalog),
        modelServiceStoreProvider.overrideWithValue(store),
        providerModelFetcherProvider.overrideWithValue(fetcher),
      ],
    );
    addTearDown(container.dispose);

    await container.read(modelProvidersProvider.future);
    await container
        .read(modelProvidersProvider.notifier)
        .setApiKey('bb-1', 'sk-test-key');

    expect(fetcher.calls, 1);
    final updated = (await container.read(modelProvidersProvider.future))
        .singleWhere((p) => p.id == 'bb-1');
    expect(updated.enabled, isTrue);
    expect(
      updated.models.map((m) => m.modelId).toList(),
      ['gpt-5.6-sol', 'gpt-image-1.5', 'gpt-image-2'],
    );
    expect(updated.models.every((m) => m.enabled), isTrue);
    final defaults = await container.read(roundtableDefaultModelsProvider.future);
    expect(
      defaults.distillModel,
      encodeRoundtableModelRef('bb-1', 'gpt-5.6-sol'),
    );
    expect(
      defaults.portraitModel,
      encodeRoundtableModelRef('bb-1', 'gpt-image-2'),
    );
  });
}
