import 'package:flutter_test/flutter_test.dart';
import 'package:unity_discussions/services/translation_html_document.dart';
import 'package:html/parser.dart' as html_parser;

void main() {
  group('TranslationHtmlDocument', () {
    test('只翻译普通文本并保持行内代码原样', () {
      const html = '<p>Hello <code>flutter run</code></p>';
      final document = TranslationHtmlDocument.parse(html);

      expect(document.nodeTexts, <String>['Hello']);
      expect(
        document.applyTranslations(<String>['你好']),
        '<p>你好 <code>flutter run</code></p>',
      );
    });

    test('pre code 整棵子树不进入翻译且逐字保留', () {
      const code = '''<pre class='language-dart'><code data-lang='dart'>
if (a &lt; b) {
  print(&quot;&amp;&quot;);
}
</code></pre>''';
      final html = '<p>Example</p>$code<p>Done</p>';
      final document = TranslationHtmlDocument.parse(html);

      expect(document.nodeTexts, <String>['Example', 'Done']);
      final translated = document.applyTranslations(<String>['示例', '完成']);
      expect(translated, '<p>示例</p>$code<p>完成</p>');
      expect(translated, contains(code));
    });

    test('kbd samp tt script style 及其后代完全跳过', () {
      const html = '''
<p>Press <kbd><span>Ctrl</span> + C</kbd> to copy.</p>
<samp><strong>Build succeeded</strong></samp>
<tt>legacy_command --verbose</tt>
<script>const message = "Do not translate";</script>
<style>.label::after { content: "Do not translate"; }</style>
''';
      final document = TranslationHtmlDocument.parse(html);

      expect(document.nodeTexts, <String>['Press', 'to copy.']);
      final translated = document.applyTranslations(<String>['按下', '即可复制。']);

      expect(translated, contains('<kbd><span>Ctrl</span> + C</kbd>'));
      expect(
        translated,
        contains('<samp><strong>Build succeeded</strong></samp>'),
      );
      expect(translated, contains('<tt>legacy_command --verbose</tt>'));
      expect(
        translated,
        contains('<script>const message = "Do not translate";</script>'),
      );
      expect(
        translated,
        contains(
          '<style>.label::after { content: "Do not translate"; }</style>',
        ),
      );
    });

    test('保留 strong em a 的位置以及原始属性写法', () {
      const html =
          "<p class='lead'>Hello <strong data-kind='name'>world</strong> "
          'and <em>friends</em>. <a href="/docs" title="Guide">Read docs</a></p>';
      final document = TranslationHtmlDocument.parse(html);

      expect(document.nodeTexts, <String>[
        'Hello',
        'world',
        'and',
        'friends',
        '.',
        'Read docs',
      ]);
      final translated = document.applyTranslations(<String>[
        '你好',
        '世界',
        '与',
        '朋友',
        '。',
        '阅读文档',
      ]);

      expect(
        translated,
        "<p class='lead'>你好 <strong data-kind='name'>世界</strong> "
        '与 <em>朋友</em>。 <a href="/docs" title="Guide">阅读文档</a></p>',
      );
      final parsed = html_parser.parseFragment(translated);
      expect(parsed.querySelector('strong')?.text, '世界');
      expect(parsed.querySelector('em')?.text, '朋友');
      expect(parsed.querySelector('a')?.attributes['href'], '/docs');
    });

    test('常见代码类名容器的整棵子树不进入翻译', () {
      const html = '''
<p>Before</p>
<div class="code-toolbar"><span>Copy</span><div>flutter build ios</div></div>
<div class="language-csharp"><span>public class Player {}</span></div>
<p>After</p>
''';
      final document = TranslationHtmlDocument.parse(html);

      expect(document.nodeTexts, <String>['Before', 'After']);
      final translated = document.applyTranslations(<String>['之前', '之后']);
      expect(
        translated,
        contains(
          '<div class="code-toolbar"><span>Copy</span>'
          '<div>flutter build ios</div></div>',
        ),
      );
      expect(
        translated,
        contains(
          '<div class="language-csharp">'
          '<span>public class Player {}</span></div>',
        ),
      );
    });

    test('数学公式和 SVG 文本完全跳过', () {
      const html = '''
<p>Formula</p>
<span class="katex"><math><mi>velocity</mi></math></span>
<svg><text>Player Speed</text></svg>
''';
      final document = TranslationHtmlDocument.parse(html);

      expect(document.nodeTexts, const <String>['Formula']);
      final translated = document.applyTranslations(const <String>['公式']);
      expect(
        translated,
        contains('<span class="katex"><math><mi>velocity</mi></math></span>'),
      );
      expect(translated, contains('<svg><text>Player Speed</text></svg>'));
    });

    test('保留文本节点首尾空白并转义译文中的 HTML 字符', () {
      const html = '<p>  Hello world\n</p>';
      final document = TranslationHtmlDocument.parse(html);

      expect(document.nodeTexts, <String>['Hello world']);
      expect(
        document.applyTranslations(<String>['A < B & C > D']),
        '<p>  A &lt; B &amp; C &gt; D\n</p>',
      );
    });

    test('没有普通文本时原样返回 HTML', () {
      const html = "<pre class='code'><code>flutter run</code></pre>";
      final document = TranslationHtmlDocument.parse(html);

      expect(document.hasTranslatableText, isFalse);
      expect(document.nodeTexts, isEmpty);
      expect(document.applyTranslations(const <String>[]), html);
    });

    test('译文数量不匹配时抛出带期望数量的错误', () {
      final document = TranslationHtmlDocument.parse('<p>Hello world</p>');

      expect(
        () => document.applyTranslations(const <String>[]),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message.toString(),
            'message',
            allOf(contains('期望 1 个'), contains('实际 0 个')),
          ),
        ),
      );
    });
  });
}
