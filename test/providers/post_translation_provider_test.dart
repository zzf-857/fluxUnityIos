import 'dart:async';

import 'package:ai_model_manager/ai_model_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unity_discussions/providers/ai_translation_provider.dart';
import 'package:unity_discussions/providers/post_translation_provider.dart';
import 'package:unity_discussions/services/ai_translation_service.dart';

void main() {
  test('翻译进行中滑出视口仍完成并从会话缓存恢复', () async {
    final service = _DelayedTranslationService();
    final container = _container(service);
    addTearDown(container.dispose);
    final request = PostTranslationRequest(
      cacheKey: 'post:keep-alive:v1',
      htmlParts: const ['<p>Hello</p>'],
    );
    final provider = postTranslationProvider(request);
    final subscription = container.listen<PostTranslationState>(
      provider,
      (_, _) {},
    );

    final translation = container
        .read(provider.notifier)
        .translate(PostTranslationMode.ai);
    await service.started.future;
    subscription.close();

    service.complete(const ['你好']);
    await translation;
    await container.pump();

    final restoredSubscription = container.listen<PostTranslationState>(
      provider,
      (_, _) {},
    );
    addTearDown(restoredSubscription.close);
    final restored = container.read(provider);

    expect(service.calls, 1);
    expect(restored.activeMode, PostTranslationMode.ai);
    expect(restored.translatedParts, const ['<p>你好</p>']);
  });

  test('单个超长文本节点会分批且完整拼回原节点', () async {
    final service = _RecordingTranslationService();
    final container = _container(service);
    addTearDown(container.dispose);
    final text = 'a' * 12001;
    final request = PostTranslationRequest(
      cacheKey: 'post:oversized:v1',
      htmlParts: ['<p>$text</p>'],
    );
    final provider = postTranslationProvider(request);
    final subscription = container.listen<PostTranslationState>(
      provider,
      (_, _) {},
    );
    addTearDown(subscription.close);

    await container.read(provider.notifier).translate(PostTranslationMode.ai);

    expect(service.batches, hasLength(2));
    expect(
      service.batches
          .expand((batch) => batch)
          .every((segment) => segment.length <= 12000),
      isTrue,
    );
    expect(container.read(provider).translatedParts, ['<p>$text</p>']);
  });

  test('Base URL 和供应商修订都会改变 AI 译文配置键', () {
    const model = AiModel(id: 'translator');
    const first = AiProvider(
      id: 'provider',
      name: 'Provider',
      type: AiProviderType.openai,
      baseUrl: 'https://one.example/v1',
    );
    final key = buildPostTranslationConfigurationKey(
      provider: first,
      model: model,
      targetLanguageCode: 'zh-CN',
    );
    final changedEndpoint = buildPostTranslationConfigurationKey(
      provider: first.copyWith(baseUrl: 'https://two.example/v1'),
      model: model,
      targetLanguageCode: 'zh-CN',
    );
    // 设置页只改 API Key 时 provider 字段不变，但会发布一个新的实例。
    final changedCredentialRevision = buildPostTranslationConfigurationKey(
      provider: first.copyWith(),
      model: model,
      targetLanguageCode: 'zh-CN',
    );

    expect(changedEndpoint, isNot(key));
    expect(changedCredentialRevision, isNot(key));
  });
}

ProviderContainer _container(AiTranslationService service) {
  return ProviderContainer(
    overrides: [
      aiTranslationSelectedModelProvider.overrideWithValue((
        provider: _provider,
        model: _model,
      )),
      aiTranslationTargetLanguageProvider.overrideWithValue('zh-CN'),
      aiTranslationServiceProvider.overrideWithValue(service),
      aiTranslationApiKeyLoaderProvider.overrideWithValue(
        (_) async => 'secret',
      ),
    ],
  );
}

const _provider = AiProvider(
  id: 'custom',
  name: 'Custom',
  type: AiProviderType.openai,
  baseUrl: 'https://llm.example.com/v1',
);
const _model = AiModel(id: 'translator');

class _DelayedTranslationService extends AiTranslationService {
  _DelayedTranslationService() : super(chatService: AiChatService());

  final started = Completer<void>();
  final _result = Completer<List<String>>();
  int calls = 0;

  void complete(List<String> result) => _result.complete(result);

  @override
  Future<List<String>> translateTextSegments({
    required AiProvider provider,
    required AiModel model,
    required String apiKey,
    required List<String> texts,
    required String targetLanguage,
  }) {
    calls += 1;
    if (!started.isCompleted) started.complete();
    return _result.future;
  }
}

class _RecordingTranslationService extends AiTranslationService {
  _RecordingTranslationService() : super(chatService: AiChatService());

  final List<List<String>> batches = [];

  @override
  Future<List<String>> translateTextSegments({
    required AiProvider provider,
    required AiModel model,
    required String apiKey,
    required List<String> texts,
    required String targetLanguage,
  }) async {
    batches.add(List<String>.of(texts));
    return List<String>.of(texts);
  }
}
