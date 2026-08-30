import 'dart:convert';

import 'package:ai_model_manager/ai_model_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unity_discussions/services/ai_translation_service.dart';
import 'package:http/http.dart' as http;

void main() {
  test('从 cooked HTML 提取可翻译文本并保留图片 alt', () {
    final text = AiTranslationService.extractPlainText(
      '<p>Hello <strong>world</strong></p><p><img alt=":wave:"></p>',
    );

    expect(text, contains('Hello world'));
    expect(text, contains(':wave:'));
  });

  test('提取时保留段落、列表与代码块边界', () {
    final text = AiTranslationService.extractPlainText('''
      <p>First paragraph.</p>
      <p>Second <strong>paragraph</strong>.</p>
      <ul><li>Alpha</li><li>Beta</li></ul>
      <pre><code>final value = 1;\nprint(value);</code></pre>
    ''');

    expect(text, contains('First paragraph.\n\nSecond paragraph.'));
    expect(text, contains('• Alpha\n• Beta'));
    expect(text, contains('```\nfinal value = 1;\nprint(value);\n```'));
  });

  test('有序列表使用稳定序号', () {
    final text = AiTranslationService.extractPlainText(
      '<ol><li>Install</li><li>Restart</li></ol>',
    );

    expect(text, '1. Install\n2. Restart');
  });

  test('超长内容截断到段落边界并标记 truncated', () {
    final paragraph = '${'字' * 799}\n';
    final long = paragraph * 25; // 20000 字符,超过 16000 上限

    final clamped = AiTranslationService.clampForTranslation(long);

    expect(clamped.truncated, isTrue);
    expect(
      clamped.text.length,
      lessThanOrEqualTo(AiTranslationService.maxTranslateChars),
    );
    // 截在换行处,不劈开句子
    expect(clamped.text, endsWith('字'));
    expect(long.substring(clamped.text.length, clamped.text.length + 1), '\n');
  });

  test('未超限内容原样返回', () {
    final clamped = AiTranslationService.clampForTranslation('短内容');
    expect(clamped.truncated, isFalse);
    expect(clamped.text, '短内容');
  });

  test('系统提示包含目标语言和只输出译文约束', () {
    final prompt = AiTranslationService.buildSystemPrompt('日本語');

    expect(prompt, contains('日本語'));
    expect(prompt, contains('只输出译文本身'));
    expect(prompt, contains('camelCase'));
    expect(prompt, contains('GameObject'));
    expect(prompt, contains('emoji shortcode'));
    expect(prompt, contains('原样返回'));
  });

  group('批量节点翻译', () {
    const provider = AiProvider(
      id: 'custom-provider',
      name: 'Custom',
      type: AiProviderType.openai,
      baseUrl: 'https://llm.example.com/v1',
    );
    const model = AiModel(id: 'translation-model');

    test('一次请求返回与输入一一对应的完整结果', () async {
      String? capturedPrompt;
      String? capturedMessage;
      var calls = 0;
      final service = AiTranslationService(
        chatService: _FakeAiChatService(({
          required systemPrompt,
          required messages,
        }) {
          calls += 1;
          capturedPrompt = systemPrompt;
          capturedMessage = messages.single.content;
          return Stream<AiChatChunk>.fromIterable(const [
            TextDelta('{"translations":['),
            TextDelta('{"index":0,"text":"你好 GameObject"},'),
            TextDelta('{"index":1,"text":"调用 setState API"}]}'),
          ]);
        }),
      );

      final result = await service.translateTextSegments(
        provider: provider,
        model: model,
        apiKey: 'secret',
        texts: const ['Hello GameObject', 'Call setState API'],
        targetLanguage: '简体中文',
      );

      expect(calls, 1);
      expect(result, const ['你好 GameObject', '调用 setState API']);
      expect(capturedPrompt, contains('完全相同的数量、顺序和 index'));
      expect(capturedPrompt, contains('MonoBehaviour'));
      expect(capturedPrompt, contains('flags/options'));

      final request = jsonDecode(capturedMessage!) as Map<String, dynamic>;
      expect(request['segments'], [
        {'index': 0, 'text': 'Hello GameObject'},
        {'index': 1, 'text': 'Call setState API'},
      ]);
    });

    test('空列表直接返回且不发请求', () async {
      var calls = 0;
      final service = AiTranslationService(
        chatService: _FakeAiChatService(({
          required systemPrompt,
          required messages,
        }) {
          calls += 1;
          return const Stream<AiChatChunk>.empty();
        }),
      );

      final result = await service.translateTextSegments(
        provider: provider,
        model: model,
        apiKey: 'secret',
        texts: const [],
        targetLanguage: '简体中文',
      );

      expect(result, isEmpty);
      expect(calls, 0);
    });

    test('兼容仅包裹外层 JSON Markdown 围栏的响应', () {
      final result = AiTranslationService.parseBatchResponse(
        '```json\n{"translations":[{"index":0,"text":"译文"}]}\n```',
        expectedCount: 1,
      );

      expect(result, const ['译文']);
    });

    test('拒绝数量不一致、节点乱序和非 JSON 响应', () {
      expect(
        () => AiTranslationService.parseBatchResponse(
          '{"translations":[{"index":0,"text":"一"}]}',
          expectedCount: 2,
        ),
        throwsA(isA<AiTranslationException>()),
      );
      expect(
        () => AiTranslationService.parseBatchResponse(
          '{"translations":[{"index":1,"text":"一"}]}',
          expectedCount: 1,
        ),
        throwsA(isA<AiTranslationException>()),
      );
      expect(
        () => AiTranslationService.parseBatchResponse(
          'translation: 译文',
          expectedCount: 1,
        ),
        throwsA(isA<AiTranslationException>()),
      );
    });

    test('无文本输出能力的模型在请求前失败', () async {
      final service = AiTranslationService(
        chatService: _FakeAiChatService(
          ({required systemPrompt, required messages}) =>
              const Stream<AiChatChunk>.empty(),
        ),
      );

      await expectLater(
        service.translateTextSegments(
          provider: provider,
          model: const AiModel(id: 'image-only', output: [Modality.image]),
          apiKey: 'secret',
          texts: const ['Hello'],
          targetLanguage: '简体中文',
        ),
        throwsA(isA<AiTranslationException>()),
      );
    });
  });
}

typedef _FakeSend =
    Stream<AiChatChunk> Function({
      required String? systemPrompt,
      required List<AiChatMessage> messages,
    });

class _FakeAiChatService extends AiChatService {
  _FakeAiChatService(this._send);

  final _FakeSend _send;

  @override
  Stream<AiChatChunk> sendChatStream({
    required AiProvider provider,
    required String model,
    required String apiKey,
    required List<AiChatMessage> messages,
    String? systemPrompt,
    ThinkingConfig thinkingConfig = const ThinkingConfig(),
    String? imagePromptContext,
    String? imageAspect,
    http.Client? requestClient,
    ChatStreamStats? stats,
  }) {
    return _send(systemPrompt: systemPrompt, messages: messages);
  }
}
