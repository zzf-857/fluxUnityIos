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
import 'package:unity_discussions/widgets/post/post_item/widgets/post_replies_list.dart';
import 'package:unity_discussions/widgets/post/post_item/widgets/post_reply_history.dart';
import 'package:fluxdo_render/fluxdo_render.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('回复列表在原 renderer 位置切换译文且保留代码', (tester) async {
    final service = _FakeTranslationService();
    final loading = ValueNotifier<bool>(false);
    final expanded = ValueNotifier<bool>(true);
    addTearDown(loading.dispose);
    addTearDown(expanded.dispose);
    var jumpedTo = 0;
    final reply = _reply(id: 201, postNumber: 2, version: 3);

    await tester.pumpWidget(
      await _host(
        service,
        PostRepliesList(
          replies: [reply],
          replyCount: 1,
          canLoadMore: false,
          isLoadingRepliesNotifier: loading,
          showRepliesNotifier: expanded,
          onLoadMore: () {},
          onJumpToPost: (postNumber) => jumpedTo = postNumber,
        ),
      ),
    );

    expect(_renderedHtml(tester), _sourceHtml);
    await tester.tap(find.text('翻译'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AI 翻译'));
    await tester.pumpAndSettle();

    expect(jumpedTo, 0);
    expect(service.calls, 1);
    expect(service.receivedTexts, const ['Hello']);
    expect(service.receivedTexts.join(), isNot(contains('Player.Move()')));
    expect(_renderedHtml(tester), _translatedHtml);

    await tester.tap(find.text('tester'));
    expect(jumpedTo, 2);
  });

  testWidgets('回复历史在渐隐预览原位置切换译文且保留代码', (tester) async {
    final service = _FakeTranslationService();
    final expanded = ValueNotifier<bool>(true);
    addTearDown(expanded.dispose);
    var jumpedTo = 0;
    final reply = _reply(id: 202, postNumber: 4, version: 5);

    await tester.pumpWidget(
      await _host(
        service,
        PostReplyHistory(
          replyHistory: [reply],
          showReplyHistoryNotifier: expanded,
          onJumpToPost: (postNumber) => jumpedTo = postNumber,
        ),
      ),
    );

    expect(_renderedHtml(tester), _sourceHtml);
    await tester.tap(find.text('翻译'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AI 翻译'));
    await tester.pumpAndSettle();

    expect(jumpedTo, 0);
    expect(service.calls, 1);
    expect(service.receivedTexts, const ['Hello']);
    expect(service.receivedTexts.join(), isNot(contains('Player.Move()')));
    expect(_renderedHtml(tester), _translatedHtml);

    await tester.tap(find.text('tester'));
    expect(jumpedTo, 4);
  });
}

const _sourceHtml = '<p>Hello <code>Player.Move()</code></p>';
const _translatedHtml = '<p>你好 <code>Player.Move()</code></p>';

Post _reply({required int id, required int postNumber, required int version}) {
  final now = DateTime(2026, 8, 21);
  return Post(
    id: id,
    username: 'tester',
    avatarTemplate: '',
    cooked: _sourceHtml,
    postNumber: postNumber,
    postType: 1,
    updatedAt: now,
    createdAt: now,
    likeCount: 0,
    replyCount: 0,
    version: version,
  );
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
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );
}

String _renderedHtml(WidgetTester tester) {
  return tester.widget<FluxdoRender>(find.byType(FluxdoRender)).cookedHtml;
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
    return [for (final text in texts) text == 'Hello' ? '你好' : text];
  }
}
