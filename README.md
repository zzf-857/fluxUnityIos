# Unity Discussions

> 面向 [Unity Discussions](https://discussions.unity.com/) 的跨平台第三方客户端

[![GitHub release](https://img.shields.io/github/v/release/zzf-857/fluxUnityIos?style=for-the-badge&logo=github&label=GitHub%20Releases)](https://github.com/zzf-857/fluxUnityIos/releases)

Unity Discussions 使用 Flutter 构建，为 Unity 社区提供移动端和桌面端一致的 Discourse 浏览、创作和消息体验。

## 功能

- 支持 Android、iOS、Windows、macOS、Linux 和 Web
- 浏览、搜索、发帖、回复、通知、私信与聊天
- 书签、草稿、浏览历史、关注列表和徽章
- Markdown 与富文本编辑、Discourse 内容预览、图片和媒体上传
- Material 3、动态配色、深色模式和多语言界面
- MessageBus 实时消息、离线缓存和本地通知
- 基于 Rust 的可选 DoH/ECH 网络代理
- 桌面端快捷键、窗口适配和系统深链

本项目是第三方客户端，与 Unity Technologies 官方没有隶属关系。

## 开始开发

### 环境

- Flutter 3.44.8（仓库通过 FVM 固定版本）
- Dart SDK 3.10.4 或更高版本
- Rust 工具链（构建 DoH 代理时需要）
- 对应平台工具链：Android Studio、Xcode、Visual Studio 或 Linux 桌面开发依赖
- [`just`](https://github.com/casey/just)（推荐）

### 初始化

```bash
git clone --recurse-submodules https://github.com/zzf-857/fluxUnityIos.git
cd fluxUnityIos
dart run melos bootstrap
just sync
```

`just sync` 会获取 Flutter 依赖、生成本地化代码，并在可用时同步代理证书资源。

### 运行与检查

```bash
just run -- -d macos
just run -- -d windows
just analyze
just test
```

不使用 `just` 时，可以直接调用仓库内的 Dart 工具：

```bash
dart run tool/project_prep.dart app
dart run tool/flutterw.dart run -d macos
dart run tool/project_tasks.dart test:all
```

## 项目结构

```text
lib/                 Flutter 应用、页面、状态与业务服务
assets/              图标、字体、证书与预构建 WebView 资源
android/ ios/        移动平台工程
macos/ windows/      桌面平台工程
linux/ web/          Linux 与 Web 平台工程
core/doh_proxy/      Rust DoH/ECH 代理子模块
packages/            本地 Dart/Flutter 包与渲染引擎
tool/                工作区、构建、测试和发布入口
scripts/ci/          CI 与分发脚本
flatpak/ altstore/   平台分发配置
```

## 常用命令

```bash
just doctor          # 检查本机工具链与生成状态
just sync            # 同步依赖、本地化与证书资源
just l10n-check      # 验证本地化生成文件
just test            # 运行工作区测试
just release-check   # 执行发版前检查
just ipa             # 构建未签名 iOS IPA
```

更多信息见：

- [开发环境与日常命令](docs/development.md)
- [发版与 iOS IPA](docs/release.md)
- [Flatpak 打包说明](docs/flatpak.md)

## 反馈与许可

问题和建议请提交到 [GitHub Issues](https://github.com/zzf-857/fluxUnityIos/issues)。

本项目基于 [GPL-3.0](LICENSE) 许可发布。
