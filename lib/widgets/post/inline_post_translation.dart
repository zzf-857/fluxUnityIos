import 'package:ai_model_manager/ai_model_manager.dart';
import 'package:app_icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/s.dart';
import '../../providers/post_translation_provider.dart';
import '../../providers/preferences_provider.dart';

class InlinePostTranslationView {
  const InlinePostTranslationView({
    required this.html,
    required this.htmlParts,
    required this.translated,
  });

  final String html;
  final List<String> htmlParts;
  final bool translated;
}

typedef InlinePostTranslationBuilder =
    Widget Function(BuildContext context, InlinePostTranslationView view);

/// 仿 X 的帖子翻译：按钮在正文附近，译文直接复用正文原位置。
///
/// 翻译状态按 [request] 共享，因此长帖的多个 chunk 会一次请求、同步切换。
class InlinePostTranslation extends ConsumerWidget {
  const InlinePostTranslation({
    super.key,
    required this.request,
    required this.builder,
    this.partIndex = 0,
    this.showAction = true,
    this.compact = false,
  });

  final PostTranslationRequest request;
  final InlinePostTranslationBuilder builder;
  final int partIndex;
  final bool showAction;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    assert(partIndex >= 0 && partIndex < request.htmlParts.length);
    final enabled = ref.watch(
      preferencesProvider.select(
        (preferences) => preferences.aiTranslationEnabled,
      ),
    );
    if (!enabled) {
      return builder(
        context,
        InlinePostTranslationView(
          html: request.htmlParts[partIndex],
          htmlParts: request.htmlParts,
          translated: false,
        ),
      );
    }
    final provider = postTranslationProvider(request);
    final state = ref.watch(provider);
    final translatedParts = state.translatedParts;
    final useTranslation =
        state.showTranslated &&
        translatedParts != null &&
        translatedParts.length == request.htmlParts.length;
    final activeParts = useTranslation ? translatedParts : request.htmlParts;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        builder(
          context,
          InlinePostTranslationView(
            html: activeParts[partIndex],
            htmlParts: activeParts,
            translated: useTranslation,
          ),
        ),
        if (showAction)
          _TranslationAction(
            state: state,
            compact: compact,
            onTranslate: (mode) => ref.read(provider.notifier).translate(mode),
            onShowOriginal: () => ref.read(provider.notifier).showOriginal(),
            onRetry: () => ref.read(provider.notifier).retry(),
          ),
      ],
    );
  }
}

/// 当正文与操作栏不在同一 widget（例如长帖 chunk/footer）时使用的纯按钮。
class InlinePostTranslationAction extends ConsumerWidget {
  const InlinePostTranslationAction({
    super.key,
    required this.request,
    this.compact = false,
  });

  final PostTranslationRequest request;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(
      preferencesProvider.select(
        (preferences) => preferences.aiTranslationEnabled,
      ),
    );
    if (!enabled) return const SizedBox.shrink();
    final provider = postTranslationProvider(request);
    final state = ref.watch(provider);
    return _TranslationAction(
      state: state,
      compact: compact,
      onTranslate: (mode) => ref.read(provider.notifier).translate(mode),
      onShowOriginal: () => ref.read(provider.notifier).showOriginal(),
      onRetry: () => ref.read(provider.notifier).retry(),
    );
  }
}

class _TranslationAction extends StatelessWidget {
  const _TranslationAction({
    required this.state,
    required this.compact,
    required this.onTranslate,
    required this.onShowOriginal,
    required this.onRetry,
  });

  final PostTranslationState state;
  final bool compact;
  final ValueChanged<PostTranslationMode> onTranslate;
  final VoidCallback onShowOriginal;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final actionLabel = state.loading
        ? state.loadingMode == PostTranslationMode.onDevice
              ? l10n.ai_inlineTranslatingOnDevice
              : l10n.ai_inlineTranslatingByAi
        : state.showTranslated
        ? l10n.ai_inlineHideTranslation
        : l10n.ai_translationMenuLabel;
    final labelStyle =
        (compact ? theme.textTheme.labelSmall : theme.textTheme.labelMedium)
            ?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
            );

    return Padding(
      padding: EdgeInsets.only(top: compact ? 3 : 5, bottom: compact ? 0 : 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (state.loading)
            _LoadingAction(
              label: actionLabel,
              labelStyle: labelStyle,
              compact: compact,
            )
          else if (state.showTranslated)
            Wrap(
              spacing: 9,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _TextAction(
                  label: actionLabel,
                  labelStyle: labelStyle,
                  compact: compact,
                  onTap: onShowOriginal,
                ),
                _TranslationModeMenu(
                  compact: compact,
                  onSelected: onTranslate,
                  label: state.activeMode == PostTranslationMode.onDevice
                      ? l10n.ai_inlineTranslatedByApple
                      : l10n.ai_inlineTranslatedByAi,
                ),
              ],
            )
          else
            _TranslationModeMenu(
              compact: compact,
              onSelected: onTranslate,
              label: actionLabel,
              emphasized: true,
            ),
          if (state.errorKind != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    _errorMessage(l10n, state.errorKind!),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                  if (state.errorKind == PostTranslationErrorKind.noModel ||
                      state.errorKind == PostTranslationErrorKind.noApiKey)
                    TextButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const AiProviderListPage(),
                        ),
                      ),
                      icon: const Icon(Symbols.settings_rounded, size: 14),
                      label: Text(l10n.ai_translationConfigureService),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                    )
                  else
                    TextButton(
                      onPressed: onRetry,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      child: Text(l10n.common_retry),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _errorMessage(AppLocalizations l10n, PostTranslationErrorKind error) {
    return switch (error) {
      PostTranslationErrorKind.emptyContent => l10n.ai_translationEmptyContent,
      PostTranslationErrorKind.noModel => l10n.ai_translationNoModel,
      PostTranslationErrorKind.noApiKey => l10n.ai_translationNoApiKey,
      PostTranslationErrorKind.nativeUnavailable =>
        l10n.ai_inlineNativeUnavailable,
      PostTranslationErrorKind.failed => l10n.ai_translationFailed,
    };
  }
}

class _LoadingAction extends StatelessWidget {
  const _LoadingAction({
    required this.label,
    required this.labelStyle,
    required this.compact,
  });

  final String label;
  final TextStyle? labelStyle;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: compact ? 12 : 14,
            height: compact ? 12 : 14,
            child: CircularProgressIndicator(
              strokeWidth: 1.8,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          const SizedBox(width: 5),
          Text(label, style: labelStyle),
        ],
      ),
    );
  }
}

class _TextAction extends StatelessWidget {
  const _TextAction({
    required this.label,
    required this.labelStyle,
    required this.compact,
    required this.onTap,
  });

  final String label;
  final TextStyle? labelStyle;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Symbols.translate_rounded,
                size: compact ? 13 : 15,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 5),
              Text(label, style: labelStyle),
            ],
          ),
        ),
      ),
    );
  }
}

class _TranslationModeMenu extends StatelessWidget {
  const _TranslationModeMenu({
    required this.compact,
    required this.onSelected,
    required this.label,
    this.emphasized = false,
  });

  final bool compact;
  final ValueChanged<PostTranslationMode> onSelected;
  final String label;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final style =
        (compact
                ? theme.textTheme.labelSmall
                : emphasized
                ? theme.textTheme.labelMedium
                : theme.textTheme.labelSmall)
            ?.copyWith(
              color: emphasized
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant,
              fontWeight: emphasized ? FontWeight.w600 : FontWeight.w500,
            );

    return PopupMenuButton<PostTranslationMode>(
      tooltip: l10n.ai_translationMenuLabel,
      onSelected: onSelected,
      padding: EdgeInsets.zero,
      position: PopupMenuPosition.under,
      itemBuilder: (context) => [
        PopupMenuItem(
          value: PostTranslationMode.onDevice,
          child: Row(
            children: [
              const Icon(Symbols.smartphone_rounded, size: 18),
              const SizedBox(width: 10),
              Text(l10n.ai_inlineOnDeviceTranslation),
            ],
          ),
        ),
        PopupMenuItem(
          value: PostTranslationMode.ai,
          child: Row(
            children: [
              const Icon(Symbols.psychology_alt_rounded, size: 18),
              const SizedBox(width: 10),
              Text(l10n.ai_inlineAiTranslation),
            ],
          ),
        ),
      ],
      child: Semantics(
        button: true,
        label: label,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (emphasized) ...[
                Icon(
                  Symbols.translate_rounded,
                  size: compact ? 13 : 15,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 5),
              ],
              Text(label, style: style),
              const SizedBox(width: 2),
              Icon(
                Symbols.arrow_drop_down_rounded,
                size: compact ? 15 : 17,
                color: style?.color,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
