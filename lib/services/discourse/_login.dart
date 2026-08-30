part of 'discourse_service.dart';

mixin _LoginMixin on _DiscourseServiceBase, _AuthMixin {
  /// Completes login after a supported flow has synchronized the Discourse
  /// session cookies into the shared cookie jar.
  Future<void> finalizeNativeLoginSuccess(String identifier) async {
    AuthSession().advance();

    final token = await _cookieJar.getTToken() ?? '';
    if (token.isEmpty) {
      debugPrint('[DiscourseLogin] warning: login succeeded without _t in jar');
    }

    await saveUsername(identifier);
    if (token.isNotEmpty) setToken(token);
    final forceBrowserSessionSync = !WebViewSessionCookieRefreshService.instance
        .hasFreshSyncForToken(token);

    var loginReadyNotified = false;
    try {
      await LoginReadyCoordinator(
            hydrateFromHtml: PreloadedDataService().hydrateFromHtml,
            refreshPreloadedData: PreloadedDataService().refresh,
            notifyLoginReady: (t) {
              loginReadyNotified = true;
              onLoginSuccess(
                t,
                forceBrowserSessionSync: forceBrowserSessionSync,
              );
            },
          )
          .finalize(token: token, pageHtml: null)
          .timeout(const Duration(seconds: 8));
    } catch (error) {
      debugPrint(
        '[DiscourseLogin] login bootstrap failed or timed out: $error',
      );
    } finally {
      if (!loginReadyNotified) {
        onLoginSuccess(token, forceBrowserSessionSync: forceBrowserSessionSync);
      }
    }
  }
}
