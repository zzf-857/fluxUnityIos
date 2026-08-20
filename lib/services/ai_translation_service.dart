import 'dart:convert';

import 'package:ai_model_manager/ai_model_manager.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

/// AI 翻译返回内容不符合约定时抛出的异常。
class AiTranslationException implements Exception {
  const AiTranslationException(this.message, {this.rawResponse});

  final String message;
  final String? rawResponse;

  @override
  String toString() => message;
}

/// 帖子内容 AI 翻译服务。
class AiTranslationService {
  AiTranslationService({
    required AiChatService chatService,
    http.Client Function()? requestClientFactory,
  }) : _chatService = chatService,
       _requestClientFactory = requestClientFactory;

  final AiChatService _chatService;
  final http.Client Function()? _requestClientFactory;

  /// 一次请求翻译多个普通文本节点。
  ///
  /// 返回列表与 [texts] 严格一一对应。上层负责在调用前排除 HTML 的代码
  /// 节点；本方法同时要求模型保留混排文本中的 API、标识符和技术术语。
  Future<List<String>> translateTextSegments({
    required AiProvider provider,
    required AiModel model,
    required String apiKey,
    required List<String> texts,
    required String targetLanguage,
  }) async {
    if (texts.isEmpty) return const <String>[];
    if (!model.output.contains(Modality.text)) {
      throw const AiTranslationException('所选模型不支持文本输出。');
    }

    final requestClient = _requestClientFactory?.call();
    final response = StringBuffer();
    try {
      await for (final chunk in _chatService.sendChatStream(
        provider: provider,
        model: model.id,
        apiKey: apiKey,
        systemPrompt: buildBatchSystemPrompt(
          targetLanguage,
          expectedCount: texts.length,
        ),
        messages: [
          AiChatMessage(
            id: 'translate-segments-request',
            role: ChatRole.user,
            content: buildBatchUserPrompt(texts),
            createdAt: DateTime.now(),
          ),
        ],
        thinkingConfig: const ThinkingConfig(),
        requestClient: requestClient,
      )) {
        if (chunk is TextDelta) response.write(chunk.text);
      }
    } finally {
      requestClient?.close();
    }

    final rawResponse = response.toString().trim();
    if (rawResponse.isEmpty) {
      throw const AiTranslationException('AI 没有返回翻译结果。');
    }
    return parseBatchResponse(rawResponse, expectedCount: texts.length);
  }

  /// 流式翻译 [text] 到 [targetLanguage]，每个事件是一段增量文本。
  Stream<String> translateStream({
    required AiProvider provider,
    required AiModel model,
    required String apiKey,
    required String text,
    required String targetLanguage,
  }) async* {
    final requestClient = _requestClientFactory?.call();
    try {
      final stream = _chatService.sendChatStream(
        provider: provider,
        model: model.id,
        apiKey: apiKey,
        systemPrompt: buildSystemPrompt(targetLanguage),
        messages: [
          AiChatMessage(
            id: 'translate-request',
            role: ChatRole.user,
            content: text,
            createdAt: DateTime.now(),
          ),
        ],
        thinkingConfig: const ThinkingConfig(),
        requestClient: requestClient,
      );
      await for (final chunk in stream) {
        if (chunk is TextDelta) yield chunk.text;
      }
    } finally {
      // 每次翻译独占一个 client，停止流时立即断开，不污染后续 AI 请求。
      requestClient?.close();
    }
  }

  static String buildSystemPrompt(String targetLanguage) {
    return '''
你是技术论坛的专业翻译。把用户发来的自然语言内容准确翻译成目标语言：$targetLanguage。

硬性要求：
1. 只输出译文本身，不要任何前言、解释或“以下是翻译”之类的话。
2. 保留原文的段落结构与列表结构。
${_technicalTranslationRules()}
9. 语气与原文一致，口语保持自然，技术表达保持准确；不要擅自补充、删减或解释。
10. 如果内容已经是目标语言，直接原样返回，不要添加任何标注。
''';
  }

  /// 批量节点翻译的严格 JSON 系统提示。
  static String buildBatchSystemPrompt(
    String targetLanguage, {
    required int expectedCount,
  }) {
    return '''
你是技术论坛的专业翻译。输入是从 HTML 中提取的普通文本节点，请把其中的自然语言准确翻译成目标语言：$targetLanguage。

硬性要求：
1. 输入中的 `segments` 一共有 $expectedCount 项。输出必须保留完全相同的数量、顺序和 index，禁止合并、拆分、遗漏或增加节点。
2. 只返回一个严格 JSON 对象，不要 Markdown 代码块、前言、解释或尾注。格式必须是：{"translations":[{"index":0,"text":"译文"}]}。
3. 每个 text 只包含该节点的最终结果；不要在末尾添加“原文即目标语言”等标记。
${_technicalTranslationRules(startAt: 4)}
10. 只翻译人类自然语言。对已经是目标语言的文本、纯技术内容或无法确认是否应翻译的片段，原样返回最安全。
11. 保持原意、语气和标点，不要擅自补充、删减、总结、解释或润色成另一种含义。
''';
  }

  static String _technicalTranslationRules({int startAt = 3}) {
    return '''
$startAt. `<pre>`、`<code>`、`<kbd>`、`<samp>` 等代码节点已由程序排除，绝不能臆造、恢复或翻译任何代码；若某个普通文本节点本身看起来仍像代码、命令、日志、堆栈、配置、JSON、XML、YAML、SQL、正则表达式或查询语句，原样返回。
${startAt + 1}. API 名称，类/接口/枚举/类型名，构造器，方法/函数名，属性/字段名，参数/变量/常量名保持原文。
${startAt + 2}. camelCase、PascalCase、snake_case、SCREAMING_SNAKE_CASE、kebab-case 等标识符保持原文。
${startAt + 3}. 命令、子命令、flags/options、命令行片段、路径、文件名、扩展名、包名、模块名、命名空间、import、URL、域名、邮箱、@用户名和 #标签保持原文。
${startAt + 4}. 产品、平台、引擎、框架、库、工具、协议、文件格式、数据库、标准、模型名、版本号、缩写和行业通用英文术语保持原文，例如 Unity、C#、GameObject、MonoBehaviour、ScriptableObject、API、SDK、URP、HDRP、HTTP、JSON、iOS、Flutter。
${startAt + 5}. 占位符、模板/插值表达式（如 {name}、{{value}}、\${value}、%s、<T>）、转义序列及 emoji shortcode（如 :smile:）必须逐字符保留。
''';
  }

  /// 将文本节点编码为不会与正文内容冲突的 JSON 请求。
  static String buildBatchUserPrompt(List<String> texts) {
    return jsonEncode({
      'segments': [
        for (final entry in texts.indexed)
          {'index': entry.$1, 'text': entry.$2},
      ],
    });
  }

  /// 解析并校验批量翻译响应。
  static List<String> parseBatchResponse(
    String rawResponse, {
    required int expectedCount,
  }) {
    final decoded = _decodeJsonResponse(rawResponse);
    if (decoded is! Map) {
      throw AiTranslationException(
        'AI 翻译结果不是 JSON 对象。',
        rawResponse: rawResponse,
      );
    }

    final translations = decoded['translations'];
    if (translations is! List || translations.length != expectedCount) {
      throw AiTranslationException(
        'AI 返回的译文数量不正确：期望 $expectedCount 个，实际 '
        '${translations is List ? translations.length : 0} 个。',
        rawResponse: rawResponse,
      );
    }

    final result = <String>[];
    for (var index = 0; index < translations.length; index++) {
      final item = translations[index];
      if (item is! Map || item['index'] != index || item['text'] is! String) {
        throw AiTranslationException(
          'AI 返回的第 $index 个译文缺失、乱序或格式错误。',
          rawResponse: rawResponse,
        );
      }
      result.add(item['text'] as String);
    }
    return List<String>.unmodifiable(result);
  }

  static dynamic _decodeJsonResponse(String rawResponse) {
    final trimmed = rawResponse.trim();
    try {
      return jsonDecode(trimmed);
    } on FormatException {
      // 部分模型即使收到严格约束，仍可能包一层 ```json；只剥离外层围栏。
      final fenced = RegExp(
        r'^```(?:json)?\s*([\s\S]*?)\s*```$',
        caseSensitive: false,
      ).firstMatch(trimmed);
      if (fenced != null) {
        try {
          return jsonDecode(fenced.group(1)!);
        } on FormatException {
          // 交给下面的统一异常。
        }
      }
      throw AiTranslationException(
        'AI 翻译结果不是有效 JSON。',
        rawResponse: rawResponse,
      );
    }
  }

  /// 单次送翻的字符上限。超长帖(转录、日志贴)整篇塞给模型会超出上下文
  /// 或烧掉大量 token(用的是用户自己的 API Key),超限截到段落边界,
  /// UI 侧注明只翻译了开头部分。
  static const int maxTranslateChars = 16000;

  /// 超过 [maxTranslateChars] 时截断,尽量截在换行处避免劈开句子。
  static ({String text, bool truncated}) clampForTranslation(String text) {
    if (text.length <= maxTranslateChars) {
      return (text: text, truncated: false);
    }
    var cut = text.lastIndexOf('\n', maxTranslateChars);
    if (cut < maxTranslateChars ~/ 2) cut = maxTranslateChars;
    return (text: text.substring(0, cut).trimRight(), truncated: true);
  }

  /// cooked HTML 转为供翻译的纯文本。
  static String extractPlainText(String cookedHtml) {
    final fragment = html_parser.parseFragment(cookedHtml);
    final buffer = StringBuffer();

    void newline({bool paragraph = false}) {
      final current = buffer.toString();
      if (current.isEmpty) return;
      final wanted = paragraph ? 2 : 1;
      final trailing =
          RegExp(r'\n+$').firstMatch(current)?.group(0)?.length ?? 0;
      if (trailing < wanted) {
        buffer.write(List<String>.filled(wanted - trailing, '\n').join());
      }
    }

    void appendInline(String value) {
      final normalized = value
          .replaceAll(RegExp(r'\r\n?'), '\n')
          .replaceAll(RegExp(r'[ \t\n]+'), ' ');
      if (normalized.trim().isEmpty) {
        if (buffer.isNotEmpty &&
            !RegExp(r'[ \n]$').hasMatch(buffer.toString())) {
          buffer.write(' ');
        }
        return;
      }
      final needsSpace =
          buffer.isNotEmpty &&
          !RegExp(r'[ \n]$').hasMatch(buffer.toString()) &&
          !RegExp(r'^[\s,.;:!?，。；：！？、)\]}]').hasMatch(normalized);
      if (needsSpace) buffer.write(' ');
      buffer.write(normalized.trim());
    }

    void visit(Node node) {
      if (node is Text) {
        appendInline(node.data);
        return;
      }
      if (node is! Element) {
        for (final child in node.nodes) {
          visit(child);
        }
        return;
      }

      final tag = node.localName;
      if (tag == 'br') {
        newline();
        return;
      }
      if (tag == 'img') {
        final alt = node.attributes['alt']?.trim();
        if (alt != null && alt.isNotEmpty) appendInline(alt);
        return;
      }
      if (tag == 'pre') {
        newline(paragraph: true);
        final code = node.text.replaceAll(RegExp(r'\r\n?'), '\n').trim();
        if (code.isNotEmpty) buffer.write('```\n$code\n```');
        newline(paragraph: true);
        return;
      }

      const blockTags = {
        'p',
        'div',
        'section',
        'article',
        'header',
        'footer',
        'blockquote',
        'h1',
        'h2',
        'h3',
        'h4',
        'h5',
        'h6',
        'table',
        'tr',
      };
      final isBlock = blockTags.contains(tag);
      if (isBlock) newline(paragraph: true);

      if (tag == 'li') {
        newline();
        final parent = node.parent;
        if (parent?.localName == 'ol') {
          final index = parent!.children.indexOf(node) + 1;
          buffer.write('$index. ');
        } else {
          buffer.write('• ');
        }
      }

      for (final child in node.nodes) {
        visit(child);
      }

      if (tag == 'li') newline();
      if (isBlock) newline(paragraph: true);
    }

    for (final node in fragment.nodes) {
      visit(node);
    }
    return buffer
        .toString()
        .replaceAll(RegExp(r'[ \t]+\n'), '\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }
}
