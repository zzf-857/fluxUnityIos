import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unity_discussions/services/native_translation_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('test/apple_translation');

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    NativeTranslationService.clearMemoryCache();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    NativeTranslationService.clearMemoryCache();
    debugDefaultTargetPlatformOverride = null;
  });

  test('传递目标语言并解析单段翻译结果', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'translate');
          expect(call.arguments, <String, Object?>{
            'text': 'Hello world',
            'targetLanguage': 'zh-CN',
          });
          return <String, Object?>{
            'translatedText': '你好，世界',
            'sourceLanguage': 'en',
            'alreadyTargetLanguage': false,
          };
        });
    final service = NativeTranslationService(channel: channel);

    final result = await service.translate(
      cacheKey: 'post:1:segment:0',
      text: 'Hello world',
      targetLanguage: 'zh-CN',
    );

    expect(result.text, '你好，世界');
    expect(result.sourceLanguage, 'en');
    expect(result.alreadyTargetLanguage, isFalse);
  });

  test('相同语言和内容的请求命中会话缓存', () async {
    var calls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls += 1;
          return <String, Object?>{
            'translatedText': '译文',
            'sourceLanguage': 'en',
            'alreadyTargetLanguage': false,
          };
        });
    final service = NativeTranslationService(channel: channel);

    final first = await service.translate(
      cacheKey: 'post:1:segment:0',
      text: 'Text',
      targetLanguage: 'zh-CN',
    );
    final second = await service.translate(
      cacheKey: 'post:1:segment:0',
      text: 'Text',
      targetLanguage: 'zh-CN',
    );

    expect(second.text, first.text);
    expect(calls, 1);
  });

  test('相同请求的并发调用会合并', () async {
    var calls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls += 1;
          await Future<void>.delayed(const Duration(milliseconds: 10));
          return <String, Object?>{
            'translatedText': '译文',
            'sourceLanguage': 'en',
            'alreadyTargetLanguage': false,
          };
        });
    final service = NativeTranslationService(channel: channel);

    final results = await Future.wait(<Future<NativeTranslationResult>>[
      service.translate(
        cacheKey: 'same',
        text: 'Text',
        targetLanguage: 'zh-CN',
      ),
      service.translate(
        cacheKey: 'same',
        text: 'Text',
        targetLanguage: 'zh-CN',
      ),
    ]);

    expect(results.map((result) => result.text), everyElement('译文'));
    expect(calls, 1);
  });

  test('目标语言或文本变化时不会误命中缓存', () async {
    var calls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls += 1;
          final arguments = call.arguments as Map<Object?, Object?>;
          return <String, Object?>{
            'translatedText':
                '${arguments['targetLanguage']}:${arguments['text']}',
            'sourceLanguage': 'en',
            'alreadyTargetLanguage': false,
          };
        });
    final service = NativeTranslationService(channel: channel);

    final results = await Future.wait(<Future<NativeTranslationResult>>[
      service.translate(cacheKey: 'same', text: 'One', targetLanguage: 'zh-CN'),
      service.translate(cacheKey: 'same', text: 'One', targetLanguage: 'ja'),
      service.translate(cacheKey: 'same', text: 'Two', targetLanguage: 'zh-CN'),
    ]);

    expect(results.map((result) => result.text), <String>[
      'zh-CN:One',
      'ja:One',
      'zh-CN:Two',
    ]);
    expect(calls, 3);
  });

  test('原文已是目标语言时保留原生标记', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          return <String, Object?>{
            'translatedText': '已经是中文',
            'sourceLanguage': 'zh-Hans',
            'alreadyTargetLanguage': true,
          };
        });
    final service = NativeTranslationService(channel: channel);

    final result = await service.translate(
      cacheKey: 'chinese',
      text: '已经是中文',
      targetLanguage: 'zh-CN',
    );

    expect(result.alreadyTargetLanguage, isTrue);
  });

  test('非 iOS 平台返回明确 unavailable', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final service = NativeTranslationService(channel: channel);

    expect(service.isSupportedPlatform, isFalse);
    await expectLater(
      service.translate(
        cacheKey: 'android',
        text: 'Text',
        targetLanguage: 'zh-CN',
      ),
      throwsA(
        isA<PlatformException>().having(
          (error) => error.code,
          'code',
          'UNAVAILABLE',
        ),
      ),
    );
  });

  test('原生空结果转换为明确错误', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          return <String, Object?>{'translatedText': '   '};
        });
    final service = NativeTranslationService(channel: channel);

    await expectLater(
      service.translate(
        cacheKey: 'empty',
        text: 'Text',
        targetLanguage: 'zh-CN',
      ),
      throwsA(
        isA<PlatformException>().having(
          (error) => error.code,
          'code',
          'EMPTY_RESULT',
        ),
      ),
    );
  });
}
