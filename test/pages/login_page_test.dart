import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unity_discussions/l10n/slang/strings.g.dart';
import 'package:unity_discussions/pages/login_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Unity 登录页只展示三种受支持的登录方式', (tester) async {
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocaleUtils.supportedLocales,
          home: const LoginPage(),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));

    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('Unity Discussions'), findsOneWidget);
    expect(find.text('浏览器授权登录'), findsOneWidget);
    expect(find.text('其他方式登录 (OAuth / Passkey / 注册)'), findsOneWidget);
  });
}
