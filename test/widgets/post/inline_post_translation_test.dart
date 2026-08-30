import 'package:ai_model_manager/ai_model_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unity_discussions/l10n/slang/strings.g.dart';
import 'package:unity_discussions/providers/ai_translation_provider.dart';
import 'package:unity_discussions/providers/post_translation_provider.dart';
import 'package:unity_discussions/providers/theme_provider.dart';
import 'package:unity_discussions/services/ai_translation_service.dart';
import 'package:unity_discussions/services/native_translation_service.dart';
import 'package:unity_discussions/widgets/post/inline_post_translation.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('译文直接替换正文位置且代码从不进入 AI 请求', (tester) async {
    SharedPreferences.setMockInitialValues({
      'pref_ai_translation_enabled': true,
    });
    final preferences = await SharedPreferences.getInstance();
    final service = _FakeTranslationService();
    final request = PostTranslationRequest(
      cacheKey: 'post:42:v3',
      htmlParts: const ['<p>Hello <code>flutter run</code></p>'],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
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
        child: TranslationProvider(
          child: MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocaleUtils.supportedLocales,
            home: Scaffold(
              body: InlinePostTranslation(
                request: request,
                builder: (_, view) => Text(view.html),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('<p>Hello <code>flutter run</code></p>'), findsOneWidget);
    await tester.tap(find.text('翻译'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AI 翻译'));
    await tester.pumpAndSettle();

    expect(service.calls, 1);
    expect(service.receivedTexts, const ['Hello']);
    expect(service.receivedTexts.join(), isNot(contains('flutter run')));
    expect(find.text('<p>Hello <code>flutter run</code></p>'), findsNothing);
    expect(find.text('<p>你好 <code>flutter run</code></p>'), findsOneWidget);

    await tester.tap(find.text('显示原文'));
    await tester.pump();
    expect(find.text('<p>Hello <code>flutter run</code></p>'), findsOneWidget);
    expect(find.text('<p>你好 <code>flutter run</code></p>'), findsNothing);

    await tester.tap(find.text('翻译'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AI 翻译'));
    await tester.pumpAndSettle();
    expect(service.calls, 1);
    expect(find.text('<p>你好 <code>flutter run</code></p>'), findsOneWidget);
  });

  testWidgets('长帖多个 part 共享一次请求并同步原位切换', (tester) async {
    SharedPreferences.setMockInitialValues({
      'pref_ai_translation_enabled': true,
    });
    final preferences = await SharedPreferences.getInstance();
    final service = _FakeTranslationService(
      replacements: const {'First': '第一段', 'Second': '第二段'},
    );
    final request = PostTranslationRequest(
      cacheKey: 'post:77:v1',
      htmlParts: const [
        '<p>First</p>',
        '<p>Second <code>Player.Move()</code></p>',
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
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
        child: TranslationProvider(
          child: MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocaleUtils.supportedLocales,
            home: Scaffold(
              body: Column(
                children: [
                  InlinePostTranslation(
                    request: request,
                    builder: (_, view) => Text(view.html),
                  ),
                  InlinePostTranslation(
                    request: request,
                    partIndex: 1,
                    showAction: false,
                    builder: (_, view) => Text(view.html),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('翻译'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AI 翻译'));
    await tester.pumpAndSettle();

    expect(service.calls, 1);
    expect(service.receivedTexts, const ['First', 'Second']);
    expect(find.text('<p>第一段</p>'), findsOneWidget);
    expect(find.text('<p>第二段 <code>Player.Move()</code></p>'), findsOneWidget);
    expect(service.receivedTexts.join(), isNot(contains('Player.Move()')));

    await tester.tap(find.text('显示原文'));
    await tester.pump();
    expect(find.text('<p>First</p>'), findsOneWidget);
    expect(
      find.text('<p>Second <code>Player.Move()</code></p>'),
      findsOneWidget,
    );
  });

  testWidgets('本地机翻不读取 API Key 且可直接切回原文', (tester) async {
    SharedPreferences.setMockInitialValues({
      'pref_ai_translation_enabled': true,
    });
    final preferences = await SharedPreferences.getInstance();
    final aiService = _FakeTranslationService();
    final nativeService = _FakeNativeTranslationService();
    var apiKeyReads = 0;
    final request = PostTranslationRequest(
      cacheKey: 'post:local:1',
      htmlParts: const ['<p>Hello <code>Player.Move()</code></p>'],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          aiTranslationSelectedModelProvider.overrideWithValue(null),
          aiTranslationTargetLanguageProvider.overrideWithValue('zh-CN'),
          aiTranslationServiceProvider.overrideWithValue(aiService),
          nativeTranslationServiceProvider.overrideWithValue(nativeService),
          aiTranslationApiKeyLoaderProvider.overrideWithValue((_) async {
            apiKeyReads += 1;
            return 'must-not-be-read';
          }),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocaleUtils.supportedLocales,
            home: Scaffold(
              body: InlinePostTranslation(
                request: request,
                builder: (_, view) => Text(view.html),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('翻译'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('本地机翻'));
    await tester.pumpAndSettle();

    expect(apiKeyReads, 0);
    expect(aiService.calls, 0);
    expect(nativeService.receivedTexts, const ['Hello']);
    expect(nativeService.receivedTexts.join(), isNot(contains('Player.Move')));
    expect(find.text('<p>你好 <code>Player.Move()</code></p>'), findsOneWidget);
    expect(find.text('由 Apple 在设备上翻译'), findsOneWidget);

    await tester.tap(find.text('显示原文'));
    await tester.pump();
    expect(
      find.text('<p>Hello <code>Player.Move()</code></p>'),
      findsOneWidget,
    );

    await tester.tap(find.text('翻译'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('本地机翻'));
    await tester.pumpAndSettle();
    expect(nativeService.calls, 1);
  });
}

const _provider = AiProvider(
  id: 'custom',
  name: 'Custom',
  type: AiProviderType.openai,
  baseUrl: 'https://llm.example.com/v1',
);
const _model = AiModel(id: 'translator');

class _FakeTranslationService extends AiTranslationService {
  _FakeTranslationService({this.replacements = const {'Hello': '你好'}})
    : super(chatService: AiChatService());

  final Map<String, String> replacements;

  int calls = 0;
  List<String> receivedTexts = const [];

  @override
  Future<List<String>> translateTextSegments({
    required AiProvider provider,
    required AiModel model,
    required String apiKey,
    required List<String> texts,
    required String targetLanguage,
  }) async {
    calls += 1;
    receivedTexts = List<String>.of(texts);
    expect(provider.baseUrl, 'https://llm.example.com/v1');
    expect(model.id, 'translator');
    expect(apiKey, 'secret');
    expect(targetLanguage, '简体中文');
    return [for (final text in texts) replacements[text] ?? text];
  }
}

class _FakeNativeTranslationService extends NativeTranslationService {
  int calls = 0;
  List<String> receivedTexts = const [];

  @override
  bool get isSupportedPlatform => true;

  @override
  Future<NativeTranslationResult> translate({
    required String cacheKey,
    required String text,
    required String targetLanguage,
  }) async {
    calls += 1;
    receivedTexts = [...receivedTexts, text];
    expect(cacheKey, isNotEmpty);
    expect(targetLanguage, 'zh-CN');
    return NativeTranslationResult(
      text: text == 'Hello' ? '你好' : text,
      sourceLanguage: 'en',
    );
  }
}
