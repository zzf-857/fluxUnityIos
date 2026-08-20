import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// iOS Apple Translation 的单段纯文本返回值。
@immutable
class NativeTranslationResult {
  const NativeTranslationResult({
    required this.text,
    this.sourceLanguage,
    this.alreadyTargetLanguage = false,
  });

  final String text;
  final String? sourceLanguage;
  final bool alreadyTargetLanguage;
}

/// Apple Translation 的 Flutter 桥。
///
/// 本服务只处理一个普通文本 segment，不解析 HTML。代码节点排除和译文回写
/// 由 `TranslationHtmlDocument` 统一负责。
class NativeTranslationService {
  NativeTranslationService({MethodChannel? channel})
    : _channel = channel ?? _defaultChannel;

  static const MethodChannel _defaultChannel = MethodChannel(
    'com.lilking.unitydiscussions/apple_translation',
  );
  static const int _maxCacheEntries = 120;

  static final LinkedHashMap<String, NativeTranslationResult> _cache =
      LinkedHashMap<String, NativeTranslationResult>();
  static final Map<String, Future<NativeTranslationResult>> _inFlight =
      <String, Future<NativeTranslationResult>>{};

  final MethodChannel _channel;

  bool get isSupportedPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  Future<NativeTranslationResult> translate({
    required String cacheKey,
    required String text,
    required String targetLanguage,
  }) {
    final normalizedTarget = targetLanguage.trim();
    if (cacheKey.isEmpty) {
      throw ArgumentError.value(cacheKey, 'cacheKey', '缓存键不能为空');
    }
    if (text.trim().isEmpty) {
      throw ArgumentError.value(text, 'text', '翻译文本不能为空');
    }
    if (normalizedTarget.isEmpty) {
      throw ArgumentError.value(targetLanguage, 'targetLanguage', '目标语言不能为空');
    }

    final scopedKey = _scopedCacheKey(
      cacheKey: cacheKey,
      text: text,
      targetLanguage: normalizedTarget,
    );
    final cachedValue = _cache.remove(scopedKey);
    if (cachedValue != null) {
      _cache[scopedKey] = cachedValue;
      return Future<NativeTranslationResult>.value(cachedValue);
    }

    final pending = _inFlight[scopedKey];
    if (pending != null) return pending;

    final translated = _translate(text: text, targetLanguage: normalizedTarget)
        .then((value) {
          _cache[scopedKey] = value;
          while (_cache.length > _maxCacheEntries) {
            _cache.remove(_cache.keys.first);
          }
          return value;
        });
    late final Future<NativeTranslationResult> request;
    request = translated.whenComplete(() {
      if (identical(_inFlight[scopedKey], request)) {
        _inFlight.remove(scopedKey);
      }
    });
    _inFlight[scopedKey] = request;
    return request;
  }

  Future<NativeTranslationResult> _translate({
    required String text,
    required String targetLanguage,
  }) async {
    if (!isSupportedPlatform) {
      throw PlatformException(
        code: 'UNAVAILABLE',
        message: '当前平台不支持 Apple Translation',
      );
    }

    final response = await _channel.invokeMapMethod<Object?, Object?>(
      'translate',
      <String, Object?>{'text': text, 'targetLanguage': targetLanguage},
    );
    final translated = response?['translatedText']?.toString() ?? '';
    if (translated.trim().isEmpty) {
      throw PlatformException(code: 'EMPTY_RESULT', message: '系统翻译没有返回内容');
    }
    return NativeTranslationResult(
      text: translated,
      sourceLanguage: response?['sourceLanguage']?.toString(),
      alreadyTargetLanguage: response?['alreadyTargetLanguage'] == true,
    );
  }

  static String _scopedCacheKey({
    required String cacheKey,
    required String text,
    required String targetLanguage,
  }) {
    return '$targetLanguage\u0000$cacheKey\u0000${text.length}\u0000${text.hashCode}';
  }

  @visibleForTesting
  static void clearMemoryCache() {
    _cache.clear();
    _inFlight.clear();
  }
}
