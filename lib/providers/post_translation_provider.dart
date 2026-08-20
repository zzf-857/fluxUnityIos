import 'dart:collection';

import 'package:ai_model_manager/ai_model_manager.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../services/translation_html_document.dart';
import 'ai_translation_provider.dart';

/// 一条帖子或评论的翻译输入。长帖会把每个 chunk 作为独立 part，保证翻译
/// 前后 sliver 数量和滚动锚点不变。
@immutable
class PostTranslationRequest {
  PostTranslationRequest({
    required this.cacheKey,
    required List<String> htmlParts,
  }) : htmlParts = List<String>.unmodifiable(htmlParts);

  final String cacheKey;
  final List<String> htmlParts;

  int get contentHash => Object.hashAll(
    htmlParts.map((part) => Object.hash(part.length, part.hashCode)),
  );

  String get effectiveCacheKey => '$cacheKey:h$contentHash';

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is PostTranslationRequest &&
            other.cacheKey == cacheKey &&
            listEquals(other.htmlParts, htmlParts);
  }

  @override
  int get hashCode => Object.hash(cacheKey, contentHash);
}

enum PostTranslationMode { onDevice, ai }

enum PostTranslationErrorKind {
  emptyContent,
  noModel,
  noApiKey,
  nativeUnavailable,
  failed,
}

const Object _unsetTranslationStateField = Object();

@immutable
class PostTranslationState {
  const PostTranslationState({
    this.loadingMode,
    this.activeMode,
    this.onDeviceTranslatedParts,
    this.aiTranslatedParts,
    this.aiConfigurationKey,
    this.targetLanguageCode,
    this.errorKind,
    this.errorMode,
  });

  final PostTranslationMode? loadingMode;
  final PostTranslationMode? activeMode;
  final List<String>? onDeviceTranslatedParts;
  final List<String>? aiTranslatedParts;
  final String? aiConfigurationKey;
  final String? targetLanguageCode;
  final PostTranslationErrorKind? errorKind;
  final PostTranslationMode? errorMode;

  bool get loading => loadingMode != null;
  bool get showTranslated => activeMode != null && translatedParts != null;
  bool get hasAnyTranslation =>
      onDeviceTranslatedParts != null || aiTranslatedParts != null;

  List<String>? get translatedParts => switch (activeMode) {
    PostTranslationMode.onDevice => onDeviceTranslatedParts,
    PostTranslationMode.ai => aiTranslatedParts,
    null => null,
  };

  PostTranslationState copyWith({
    Object? loadingMode = _unsetTranslationStateField,
    Object? activeMode = _unsetTranslationStateField,
    Object? onDeviceTranslatedParts = _unsetTranslationStateField,
    Object? aiTranslatedParts = _unsetTranslationStateField,
    Object? aiConfigurationKey = _unsetTranslationStateField,
    Object? targetLanguageCode = _unsetTranslationStateField,
    Object? errorKind = _unsetTranslationStateField,
    Object? errorMode = _unsetTranslationStateField,
  }) {
    return PostTranslationState(
      loadingMode: identical(loadingMode, _unsetTranslationStateField)
          ? this.loadingMode
          : loadingMode as PostTranslationMode?,
      activeMode: identical(activeMode, _unsetTranslationStateField)
          ? this.activeMode
          : activeMode as PostTranslationMode?,
      onDeviceTranslatedParts:
          identical(onDeviceTranslatedParts, _unsetTranslationStateField)
          ? this.onDeviceTranslatedParts
          : onDeviceTranslatedParts as List<String>?,
      aiTranslatedParts:
          identical(aiTranslatedParts, _unsetTranslationStateField)
          ? this.aiTranslatedParts
          : aiTranslatedParts as List<String>?,
      aiConfigurationKey:
          identical(aiConfigurationKey, _unsetTranslationStateField)
          ? this.aiConfigurationKey
          : aiConfigurationKey as String?,
      targetLanguageCode:
          identical(targetLanguageCode, _unsetTranslationStateField)
          ? this.targetLanguageCode
          : targetLanguageCode as String?,
      errorKind: identical(errorKind, _unsetTranslationStateField)
          ? this.errorKind
          : errorKind as PostTranslationErrorKind?,
      errorMode: identical(errorMode, _unsetTranslationStateField)
          ? this.errorMode
          : errorMode as PostTranslationMode?,
    );
  }
}

/// 帖子翻译状态按内容 key 共享。短帖、长帖各 chunk、footer 即使位于不同
/// widget/sliver，也会同时切换原文与译文。
final postTranslationProvider = StateNotifierProvider.autoDispose
    .family<
      PostTranslationController,
      PostTranslationState,
      PostTranslationRequest
    >((ref, request) {
      final selected = ref.watch(aiTranslationSelectedModelProvider);
      final targetLanguageCode = ref.watch(aiTranslationTargetLanguageProvider);
      final aiConfigurationKey = selected == null
          ? null
          : buildPostTranslationConfigurationKey(
              provider: selected.provider,
              model: selected.model,
              targetLanguageCode: targetLanguageCode,
            );
      return PostTranslationController(
        ref,
        request,
        selected: selected,
        targetLanguageCode: targetLanguageCode,
        aiConfigurationKey: aiConfigurationKey,
      );
    });

/// 翻译结果所绑定的 AI 配置。
///
/// API Key 不属于 [AiProvider] 的可读字段，但设置页每次保存 Key 都会创建
/// 一个新的 provider 实例。因此把实例 identity 纳入 key，可以在 Key 变更时
/// 立即废弃旧译文，同时避免把任何凭据内容写进内存缓存键。
String buildPostTranslationConfigurationKey({
  required AiProvider provider,
  required AiModel model,
  required String targetLanguageCode,
}) {
  return Object.hash(
    provider.id,
    provider.type.name,
    provider.baseUrl.trim(),
    identityHashCode(provider),
    model.id,
    targetLanguageCode,
  ).toUnsigned(64).toRadixString(16);
}

class PostTranslationController extends StateNotifier<PostTranslationState> {
  PostTranslationController(
    this._ref,
    this.request, {
    required PostTranslationSelectedModel? selected,
    required this.targetLanguageCode,
    required this.aiConfigurationKey,
  }) : _selected = selected,
       super(
         _cachedStateFor(
           request,
           targetLanguageCode: targetLanguageCode,
           aiConfigurationKey: aiConfigurationKey,
         ),
       ) {
    _ref.onDispose(() => _generation += 1);
  }

  static const int _maxBatchCharacters = 12000;
  static const int _maxBatchSegments = 80;

  final Ref _ref;
  final PostTranslationRequest request;
  final PostTranslationSelectedModel? _selected;
  final String targetLanguageCode;
  final String? aiConfigurationKey;
  int _generation = 0;

  void showOriginal() {
    if (state.loading) return;
    state = state.copyWith(activeMode: null, errorKind: null, errorMode: null);
    _cacheCurrentState();
  }

  Future<void> translate(PostTranslationMode mode) async {
    if (state.loading) return;

    final cachedParts = switch (mode) {
      PostTranslationMode.onDevice => state.onDeviceTranslatedParts,
      PostTranslationMode.ai =>
        state.aiConfigurationKey == aiConfigurationKey
            ? state.aiTranslatedParts
            : null,
    };
    if (cachedParts != null) {
      state = state.copyWith(
        activeMode: mode,
        errorKind: null,
        errorMode: null,
      );
      _cacheCurrentState();
      return;
    }

    if (mode == PostTranslationMode.ai && _selected == null) {
      state = state.copyWith(
        activeMode: null,
        errorKind: PostTranslationErrorKind.noModel,
        errorMode: mode,
      );
      return;
    }

    final documents = request.htmlParts
        .map(TranslationHtmlDocument.parse)
        .toList(growable: false);
    final texts = <String>[
      for (final document in documents) ...document.nodeTexts,
    ];
    if (texts.isEmpty) {
      state = state.copyWith(
        activeMode: null,
        errorKind: PostTranslationErrorKind.emptyContent,
        errorMode: mode,
      );
      return;
    }

    final chunks = <_TranslationTextChunk>[
      for (final entry in texts.indexed)
        ..._splitOversizedText(entry.$1, entry.$2),
    ];
    final generation = ++_generation;
    state = state.copyWith(
      loadingMode: mode,
      activeMode: null,
      errorKind: null,
      errorMode: null,
    );

    // 长帖可能需要多轮请求。正文滑出虚拟列表后仍让翻译完成并写入缓存，
    // 避免白耗用户的 AI 额度，也避免中断系统语言包准备。
    final keepAliveLink = _ref.keepAlive();
    try {
      final translations = switch (mode) {
        PostTranslationMode.onDevice => await _translateOnDevice(
          chunks,
          generation,
        ),
        PostTranslationMode.ai => await _translateWithAi(chunks, generation),
      };
      _ensureCurrentGeneration(generation);
      final translatedParts = _applyTranslations(documents, translations);

      state = switch (mode) {
        PostTranslationMode.onDevice => state.copyWith(
          loadingMode: null,
          activeMode: mode,
          onDeviceTranslatedParts: translatedParts,
          errorKind: null,
          errorMode: null,
        ),
        PostTranslationMode.ai => state.copyWith(
          loadingMode: null,
          activeMode: mode,
          aiTranslatedParts: translatedParts,
          aiConfigurationKey: aiConfigurationKey,
          errorKind: null,
          errorMode: null,
        ),
      };
      _cacheCurrentState();
    } on _TranslationCancelled {
      return;
    } on _PostTranslationFailure catch (error) {
      if (generation != _generation) return;
      state = state.copyWith(
        loadingMode: null,
        activeMode: null,
        errorKind: error.kind,
        errorMode: mode,
      );
    } catch (error, stackTrace) {
      debugPrint(
        '[PostTranslation] ${request.effectiveCacheKey} ${mode.name}: $error',
      );
      debugPrintStack(stackTrace: stackTrace);
      if (generation != _generation) return;
      state = state.copyWith(
        loadingMode: null,
        activeMode: null,
        errorKind: mode == PostTranslationMode.onDevice
            ? PostTranslationErrorKind.nativeUnavailable
            : PostTranslationErrorKind.failed,
        errorMode: mode,
      );
    } finally {
      keepAliveLink.close();
    }
  }

  Future<void> retry() async {
    final mode = state.errorMode;
    if (mode != null) await translate(mode);
  }

  Future<List<String>> _translateWithAi(
    List<_TranslationTextChunk> chunks,
    int generation,
  ) async {
    final selected = _selected;
    if (selected == null) {
      throw const _PostTranslationFailure(PostTranslationErrorKind.noModel);
    }
    final apiKey = await _ref.read(aiTranslationApiKeyLoaderProvider)(
      selected.provider.id,
    );
    _ensureCurrentGeneration(generation);
    if (apiKey == null || apiKey.trim().isEmpty) {
      throw const _PostTranslationFailure(PostTranslationErrorKind.noApiKey);
    }

    final service = _ref.read(aiTranslationServiceProvider);
    final translatedChunks = <String>[];
    for (final batch in _partitionChunks(chunks)) {
      final translated = await service.translateTextSegments(
        provider: selected.provider,
        model: selected.model,
        apiKey: apiKey.trim(),
        texts: batch.map((chunk) => chunk.text).toList(growable: false),
        targetLanguage: aiTranslationLanguageLabel(targetLanguageCode),
      );
      _ensureCurrentGeneration(generation);
      translatedChunks.addAll(translated);
    }
    return _assembleTranslatedTexts(chunks, translatedChunks);
  }

  Future<List<String>> _translateOnDevice(
    List<_TranslationTextChunk> chunks,
    int generation,
  ) async {
    final service = _ref.read(nativeTranslationServiceProvider);
    if (!service.isSupportedPlatform) {
      throw const _PostTranslationFailure(
        PostTranslationErrorKind.nativeUnavailable,
      );
    }

    final translatedChunks = <String>[];
    for (final entry in chunks.indexed) {
      final chunk = entry.$2;
      final result = await service.translate(
        cacheKey:
            '${request.effectiveCacheKey}:$targetLanguageCode:'
            '${chunk.sourceIndex}:${entry.$1}:'
            '${Object.hash(chunk.text.length, chunk.text.hashCode)}',
        text: chunk.text,
        targetLanguage: targetLanguageCode,
      );
      _ensureCurrentGeneration(generation);
      translatedChunks.add(result.text);
    }
    return _assembleTranslatedTexts(chunks, translatedChunks);
  }

  void _ensureCurrentGeneration(int generation) {
    if (generation != _generation) throw const _TranslationCancelled();
  }

  static List<String> _assembleTranslatedTexts(
    List<_TranslationTextChunk> chunks,
    List<String> translatedChunks,
  ) {
    if (chunks.length != translatedChunks.length) {
      throw StateError(
        '译文分片数量不一致：期望 ${chunks.length}，实际 ${translatedChunks.length}',
      );
    }
    final sourceCount = chunks.isEmpty
        ? 0
        : chunks
                  .map((chunk) => chunk.sourceIndex)
                  .reduce((a, b) => a > b ? a : b) +
              1;
    final buffers = List<StringBuffer>.generate(
      sourceCount,
      (_) => StringBuffer(),
    );
    for (var index = 0; index < chunks.length; index++) {
      final chunk = chunks[index];
      buffers[chunk.sourceIndex]
        ..write(translatedChunks[index])
        ..write(chunk.separatorAfter);
    }
    return buffers.map((buffer) => buffer.toString()).toList(growable: false);
  }

  static List<String> _applyTranslations(
    List<TranslationHtmlDocument> documents,
    List<String> translations,
  ) {
    var offset = 0;
    final translatedParts = <String>[];
    for (final document in documents) {
      final count = document.nodeTexts.length;
      translatedParts.add(
        document.applyTranslations(
          translations.sublist(offset, offset + count),
        ),
      );
      offset += count;
    }
    return List<String>.unmodifiable(translatedParts);
  }

  static Iterable<List<_TranslationTextChunk>> _partitionChunks(
    List<_TranslationTextChunk> chunks,
  ) sync* {
    var batch = <_TranslationTextChunk>[];
    var characters = 0;
    for (final chunk in chunks) {
      final exceedsLimit =
          batch.isNotEmpty &&
          (batch.length >= _maxBatchSegments ||
              characters + chunk.text.length > _maxBatchCharacters);
      if (exceedsLimit) {
        yield List<_TranslationTextChunk>.unmodifiable(batch);
        batch = <_TranslationTextChunk>[];
        characters = 0;
      }
      batch.add(chunk);
      characters += chunk.text.length;
    }
    if (batch.isNotEmpty) {
      yield List<_TranslationTextChunk>.unmodifiable(batch);
    }
  }

  static Iterable<_TranslationTextChunk> _splitOversizedText(
    int sourceIndex,
    String text,
  ) sync* {
    var start = 0;
    while (text.length - start > _maxBatchCharacters) {
      final maxEnd = start + _maxBatchCharacters;
      final cut = _preferredSplitOffset(text, start, maxEnd);
      var nextStart = cut;
      while (nextStart < text.length &&
          _isTranslationBoundaryWhitespace(text.codeUnitAt(nextStart))) {
        nextStart += 1;
      }
      yield _TranslationTextChunk(
        sourceIndex: sourceIndex,
        text: text.substring(start, cut),
        separatorAfter: text.substring(cut, nextStart),
      );
      start = nextStart;
    }
    if (start < text.length) {
      yield _TranslationTextChunk(
        sourceIndex: sourceIndex,
        text: text.substring(start),
      );
    }
  }

  static int _preferredSplitOffset(String text, int start, int maxEnd) {
    final minimum = start + (_maxBatchCharacters ~/ 2);
    for (var index = maxEnd - 1; index >= minimum; index--) {
      final codeUnit = text.codeUnitAt(index);
      if (codeUnit == 0x0A || codeUnit == 0x0D) return index;
    }
    for (var index = maxEnd - 1; index >= minimum; index--) {
      if (_isTranslationBoundaryWhitespace(text.codeUnitAt(index))) {
        return index;
      }
    }
    const sentenceEndings = '.!?;。！？；';
    for (var index = maxEnd - 1; index >= minimum; index--) {
      if (sentenceEndings.contains(text[index])) return index + 1;
    }
    return maxEnd;
  }

  static bool _isTranslationBoundaryWhitespace(int codeUnit) {
    return codeUnit == 0x20 ||
        codeUnit == 0x09 ||
        codeUnit == 0x0A ||
        codeUnit == 0x0D ||
        codeUnit == 0xA0;
  }

  void _cacheCurrentState() {
    if (!state.hasAnyTranslation) return;
    final key = _translationCacheKey(request, targetLanguageCode);
    _postTranslationMemoryCache.remove(key);
    _postTranslationMemoryCache[key] = state;
    while (_postTranslationMemoryCache.length > _maxTranslationCacheEntries) {
      _postTranslationMemoryCache.remove(
        _postTranslationMemoryCache.keys.first,
      );
    }
  }
}

const int _maxTranslationCacheEntries = 120;
final LinkedHashMap<String, PostTranslationState> _postTranslationMemoryCache =
    LinkedHashMap<String, PostTranslationState>();

String _translationCacheKey(
  PostTranslationRequest request,
  String targetLanguageCode,
) => '${request.effectiveCacheKey}|target:$targetLanguageCode';

PostTranslationState _cachedStateFor(
  PostTranslationRequest request, {
  required String targetLanguageCode,
  required String? aiConfigurationKey,
}) {
  final key = _translationCacheKey(request, targetLanguageCode);
  final cached = _postTranslationMemoryCache.remove(key);
  if (cached == null) {
    return PostTranslationState(
      targetLanguageCode: targetLanguageCode,
      aiConfigurationKey: aiConfigurationKey,
    );
  }

  final aiIsCurrent = cached.aiConfigurationKey == aiConfigurationKey;
  final normalized = cached.copyWith(
    loadingMode: null,
    activeMode: !aiIsCurrent && cached.activeMode == PostTranslationMode.ai
        ? null
        : cached.activeMode,
    aiTranslatedParts: aiIsCurrent ? cached.aiTranslatedParts : null,
    aiConfigurationKey: aiConfigurationKey,
    targetLanguageCode: targetLanguageCode,
    errorKind: null,
    errorMode: null,
  );
  if (normalized.hasAnyTranslation) {
    _postTranslationMemoryCache[key] = normalized;
  }
  return normalized;
}

class _TranslationTextChunk {
  const _TranslationTextChunk({
    required this.sourceIndex,
    required this.text,
    this.separatorAfter = '',
  });

  final int sourceIndex;
  final String text;
  final String separatorAfter;
}

typedef PostTranslationSelectedModel = ({AiProvider provider, AiModel model});

class _PostTranslationFailure implements Exception {
  const _PostTranslationFailure(this.kind);

  final PostTranslationErrorKind kind;
}

class _TranslationCancelled implements Exception {
  const _TranslationCancelled();
}
