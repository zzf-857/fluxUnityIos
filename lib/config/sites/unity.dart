import '../site_customization.dart';

/// Unity Discussions 站点自定义配置
///
/// Unity Discussions 是标准 Discourse 站点，无额外头像光晕、头衔特效
/// 或积分体系，此处保留空规则即可。
/// 链接安全配置仅保留 Unity 自有域名为内部链接,其余策略留空。
final unityCustomization = SiteCustomization(
  avatarGlowRules: const [],
  userTitleStyleRules: const [],
  linkSecurityConfig: _unityLinkSecurityConfig,
);

/// Unity Discussions 链接安全配置
const _unityLinkSecurityConfig = LinkSecurityConfig(
  enableExitConfirmation: true,
  internalDomains: [
    '*.unity.com',
    'discussions.unity.com',
    '*.discourse-cdn.com',
  ],
  // trustedDomains / riskyDomains / dangerousDomains / blockedDomains 暂留空,
  // 后续按 Unity 社区实际需求再补。
);
