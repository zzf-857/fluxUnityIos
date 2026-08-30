import 'package:ai_model_manager/ai_model_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unity_discussions/l10n/slang/strings.g.dart';
import 'package:unity_discussions/models/topic.dart';
import 'package:unity_discussions/providers/ai_translation_provider.dart';
import 'package:unity_discussions/providers/theme_provider.dart';
import 'package:unity_discussions/services/ai_translation_service.dart';
import 'package:unity_discussions/widgets/post/post_item/widgets/post_voting_comments_view.dart';
import 'package:fluxdo_render/fluxdo_render.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('问答评论原文保真，译文保留 HTML 结构且代码不进入 AI', (tester) async {
    final service = _FakeTranslationService();

    await tester.pumpWidget(
      await _host(
        service,
        PostVotingCommentsView(
          postId: 42,
          postUsername: 'author',
          comments: [_comment],
          commentsCount: 1,
          topicClosed: true,
        ),
      ),
    );

    final originalSpan = _originalCommentSpan(tester);
    expect(
      originalSpan.toPlainText(),
      'Hello \uFFFC\nUse `Player.Move()`  –  tester',
    );
    expect(
      originalSpan.children!.whereType<WidgetSpan>(),
      hasLength(1),
      reason: '未翻译态必须继续用 HEAD 的 EmojiText shortcode 渲染路径',
    );
    expect(find.byType(FluxdoRender), findsNothing);
    expect(service.calls, 0);

    await tester.tap(find.text('翻译'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AI 翻译'));
    await tester.pumpAndSettle();

    expect(service.calls, 1);
    expect(service.receivedTexts, const ['Hello', 'Use']);
    expect(service.receivedTexts.join(), isNot(contains('Player.Move()')));
    final translated = tester.widget<FluxdoRender>(find.byType(FluxdoRender));
    expect(translated.cookedHtml, _translatedHtml);
    expect(translated.cookedHtml, contains('<img'));
    expect(translated.cookedHtml, contains('<br>'));
    expect(translated.cookedHtml, contains('<code>Player.Move()</code>'));

    await tester.tap(find.text('显示原文'));
    await tester.pump();

    expect(find.byType(FluxdoRender), findsNothing);
    expect(
      _originalCommentSpan(tester).toPlainText(),
      originalSpan.toPlainText(),
    );
    expect(service.calls, 1);
  });
}

const _sourceHtml =
    '<p>Hello <img src="" class="emoji" alt=":smile:"><br>'
    'Use <code>Player.Move()</code></p>';
const _translatedHtml =
    '<p>你好 <img src="" class="emoji" alt=":smile:"><br>'
    '使用 <code>Player.Move()</code></p>';

final _comment = PostVotingComment(
  id: 7,
  username: 'tester',
  raw: 'Hello :smile:\nUse `Player.Move()`',
  cooked: _sourceHtml,
);

TextSpan _originalCommentSpan(WidgetTester tester) {
  final host = find.byKey(const ValueKey('post_voting_translation_7'));
  final texts = tester.widgetList<Text>(
    find.descendant(of: host, matching: find.byType(Text)),
  );
  return texts
      .map((text) => text.textSpan)
      .whereType<TextSpan>()
      .firstWhere((span) => span.toPlainText().contains('Player.Move()'));
}

Future<Widget> _host(AiTranslationService service, Widget child) async {
  SharedPreferences.setMockInitialValues({'pref_ai_translation_enabled': true});
  final preferences = await SharedPreferences.getInstance();
  return ProviderScope(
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
        home: Scaffold(body: child),
      ),
    ),
  );
}

const _provider = AiProvider(
  id: 'custom',
  name: 'Custom',
  type: AiProviderType.openai,
  baseUrl: 'https://llm.example.com/v1',
);
const _model = AiModel(id: 'translator');

class _FakeTranslationService extends AiTranslationService {
  _FakeTranslationService() : super(chatService: AiChatService());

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
    return [
      for (final text in texts)
        switch (text) {
          'Hello' => '你好',
          'Use' => '使用',
          _ => text,
        },
    ];
  }
}
