import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// cooked HTML 中一个可翻译的普通文本节点。
class TranslationHtmlTextNode {
  const TranslationHtmlTextNode({required this.index, required this.text});

  /// 节点在文档中的稳定顺序，从 0 开始。
  final int index;

  /// 送给翻译服务的文本，不包含节点首尾空白。
  final String text;
}

/// 只替换普通文本节点、保留 HTML 结构的翻译文档。
///
/// [parse] 会跳过 `pre`、`code`、`kbd`、`samp`、`tt`、`script`、`style`
/// 及常见代码、公式容器的整棵子树。调用方只需要翻译 [nodeTexts]，再把同样
/// 数量且顺序一致的译文交给 [applyTranslations]。
///
/// 回写基于原始 HTML 的源码偏移，不会重新序列化整份 DOM。因此未翻译
/// 部分的标签、属性、链接、图片和代码内容都会按原字符串保留。
class TranslationHtmlDocument {
  TranslationHtmlDocument._({
    required this.originalHtml,
    required List<_TextReplacement> replacements,
  }) : _replacements = List<_TextReplacement>.unmodifiable(replacements),
       textNodes = List<TranslationHtmlTextNode>.unmodifiable(
         replacements.indexed.map(
           (entry) =>
               TranslationHtmlTextNode(index: entry.$1, text: entry.$2.text),
         ),
       );

  /// 解析一份 Discourse cooked HTML。
  factory TranslationHtmlDocument.parse(String html) {
    if (html.isEmpty) {
      return TranslationHtmlDocument._(
        originalHtml: html,
        replacements: const <_TextReplacement>[],
      );
    }

    final fragment = html_parser.parseFragment(html, generateSpans: true);
    final replacements = <_TextReplacement>[];

    void collect(dom.Node node) {
      if (node is dom.Element && _isProtectedElement(node)) return;

      if (node is dom.Text) {
        final replacement = _TextReplacement.fromNode(node, html.length);
        if (replacement != null) replacements.add(replacement);
        return;
      }

      for (final child in node.nodes) {
        collect(child);
      }
    }

    for (final node in fragment.nodes) {
      collect(node);
    }

    replacements.sort((a, b) => a.startOffset.compareTo(b.startOffset));
    return TranslationHtmlDocument._(
      originalHtml: html,
      replacements: replacements,
    );
  }

  static const Set<String> _protectedTags = <String>{
    'pre',
    'code',
    'kbd',
    'samp',
    'tt',
    'script',
    'style',
    'svg',
    'math',
  };

  static const Set<String> _protectedClasses = <String>{
    'code',
    'code-block',
    'code-container',
    'code-toolbar',
    'codeblock',
    'highlight',
    'highlighted-code',
    'hljs',
    'syntax-highlight',
    'syntax-highlighter',
    'syntaxhighlighter',
    'math',
    'mathjax',
    'katex',
  };

  static const HtmlEscape _textEscaper = HtmlEscape(HtmlEscapeMode.element);

  /// 未修改的原始 cooked HTML。
  final String originalHtml;

  /// 按文档顺序排列的可翻译普通文本节点。
  final List<TranslationHtmlTextNode> textNodes;

  final List<_TextReplacement> _replacements;

  /// 可直接交给 Apple Translation 或 AI fallback 的纯文本列表。
  List<String> get nodeTexts =>
      List<String>.unmodifiable(textNodes.map((node) => node.text));

  bool get hasTranslatableText => _replacements.isNotEmpty;

  /// 将 [translations] 按 [nodeTexts] 的顺序写回原文位置。
  ///
  /// 译文作为 HTML 文本而不是标签插入，所以其中的 `<`、`>`、`&` 会被
  /// 转义。每个原文本节点的首尾空白保持不变。
  String applyTranslations(List<String> translations) {
    if (translations.length != _replacements.length) {
      throw ArgumentError.value(
        translations.length,
        'translations',
        '译文数量必须与可翻译文本节点数量一致：'
            '期望 ${_replacements.length} 个，实际 ${translations.length} 个',
      );
    }
    if (_replacements.isEmpty) return originalHtml;

    var translatedHtml = originalHtml;
    for (var index = _replacements.length - 1; index >= 0; index--) {
      final replacement = _replacements[index];
      final translatedText = _textEscaper.convert(translations[index]);
      final value =
          '${replacement.leadingWhitespace}'
          '$translatedText'
          '${replacement.trailingWhitespace}';
      translatedHtml = translatedHtml.replaceRange(
        replacement.startOffset,
        replacement.endOffset,
        value,
      );
    }
    return translatedHtml;
  }

  static bool _isProtectedElement(dom.Element element) {
    final tag = element.localName?.toLowerCase();
    if (tag != null && _protectedTags.contains(tag)) return true;

    for (final className in element.classes) {
      final normalized = className.toLowerCase();
      if (_protectedClasses.contains(normalized) ||
          normalized.startsWith('language-') ||
          normalized.startsWith('lang-')) {
        return true;
      }
    }
    return false;
  }
}

class _TextReplacement {
  const _TextReplacement({
    required this.startOffset,
    required this.endOffset,
    required this.text,
    required this.leadingWhitespace,
    required this.trailingWhitespace,
  });

  static _TextReplacement? fromNode(dom.Text node, int htmlLength) {
    final sourceSpan = node.sourceSpan;
    if (sourceSpan == null) return null;

    final startOffset = sourceSpan.start.offset;
    final endOffset = sourceSpan.end.offset;
    if (startOffset < 0 || endOffset < startOffset || endOffset > htmlLength) {
      return null;
    }

    final sourceText = node.data;
    final leadingWhitespace =
        RegExp(r'^\s*', unicode: true).firstMatch(sourceText)?.group(0) ?? '';
    final trailingWhitespace =
        RegExp(r'\s*$', unicode: true).firstMatch(sourceText)?.group(0) ?? '';
    final textEnd = sourceText.length - trailingWhitespace.length;
    if (leadingWhitespace.length >= textEnd) return null;

    return _TextReplacement(
      startOffset: startOffset,
      endOffset: endOffset,
      text: sourceText.substring(leadingWhitespace.length, textEnd),
      leadingWhitespace: leadingWhitespace,
      trailingWhitespace: trailingWhitespace,
    );
  }

  final int startOffset;
  final int endOffset;
  final String text;
  final String leadingWhitespace;
  final String trailingWhitespace;
}
