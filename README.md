<img src="assets/images/creator_roundtable_brand.png" width="64" alt="博主圆桌">

# 博主圆桌

**把关注的博主，请到你的圆桌前**

博主圆桌（Creator Roundtable）是一款本地优先的自媒体知识蒸馏与桌面工作区，支持 macOS 与 Windows。你可以把抖音等平台公开或已授权访问的博主作品归档到本机，自动提取逐字稿并蒸馏为带证据引用的博主专家，在圆桌场景里同时向多位专家提问，再把沉淀下来的知识整理为知识图谱、电子书、离线网页和可复用技能。所有作品、逐字稿和知识库默认保存在本机。

[下载最新版本](https://github.com/lightarrives/creator-roundtable/releases/latest) · [源码构建](#源码构建) · [常见问题](#常见问题) · [反馈问题](https://github.com/lightarrives/creator-roundtable/issues)

> **免责声明与合规边界**：本项目仅供个人学习、知识管理与技术研究使用，仅处理用户主动提交的公开作品或本人已获授权访问的内容；**不绕过验证码、访问控制、付费限制或平台风控**。登录态、原始媒体、逐字稿与 API 密钥均仅保存在本机私有目录，不上传至任何中转服务器；向自选模型发送证据片段前均有明确提示。请严格遵守适用法律法规与平台服务条款，因违规使用产生的一切责任由使用者自行承担。

## 整体链路

```text
渠道授权 / 单条作品或主页链接
        │
        ▼
  作品归档 & 媒体缓存（MP4 / M4A / 图文原图，支持自定义存储目录）
        │
        ▼
  逐字稿与文字取证（平台字幕 → 本机 whisper.cpp ASR / macOS Vision OCR）
        │
        ▼
  证据级专家蒸馏（分批提炼 + 独立复核 + 断点续蒸 + 版本冻结）
        │
   ┌────┴──────────────────────────────┐
   ▼                                   ▼
圆桌专家团问答                     知识图谱 & 资产工作台
• 多专家独立观点 + 综合结论         • 星云知识图谱（按博主筛选、悬停亮邻居、回跳原片）
• 每条引用严格锚定时间戳/段落原文    • 一键生成电子书 PDF / 离线 HTML / 技能 ZIP
```

## 渠道支持

| 平台 | 单条作品导入 | 主页分页同步 | 扫码授权 | 音视频归档与转写 | 图文正文与 OCR | 状态 |
| --- | :---: | :---: | :---: | :---: | :---: | --- |
| **抖音（Douyin）** | 支持 | 支持 | 支持 | 支持 | 支持 | 已支持 |
| **小红书（Xiaohongshu）** | 规划中 | 规划中 | 规划中 | 规划中 | 规划中 | 规划中 |
| **哔哩哔哩（Bilibili）** | 规划中 | 规划中 | 规划中 | 规划中 | 规划中 | 规划中 |
| **微信公众号 / YouTube** | 规划中 | 规划中 | 规划中 | 规划中 | 规划中 | 规划中 |

## 从这里开始

1. **配置模型与存储。** 点击右上角「配置」，在「模型服务商」填入 API Key 并启用模型（内置蜂桥、深度求索，支持添加任意 OpenAI 兼容服务商）。按需在「圆桌配置」中指定博主蒸馏模型、圆桌形象模型，以及作品媒体的本机存储位置。
2. **连接渠道并添加博主。** 点击右侧栏「配置渠道」完成抖音登录授权，再点击「+ 添加博主」，粘贴单条作品链接或博主主页分享文案。读取预览后点击「开始蒸馏」，客户端会自动分页拉取作品、归档媒体、生成逐字稿并蒸馏专家。
3. **圆桌提问与整理资产。** 专家就绪后，在底部提问栏选择一位或多位专家直接提问；切换到「知识资产」，可浏览跨博主的知识图谱，或一键生成电子书、离线网页与技能包。

## 作品归档与本机取证

支持导入单条作品或博主主页全部公开作品。分页同步内置串行请求队列、随机休眠与断点续传，遇到限流、取消或应用重启后可从上次位置继续，不会重复抓取已归档内容。

视频作品优先读取平台字幕；无字幕时按本机架构自动准备私有 `whisper.cpp` 运行时与多语种模型完成本机语音转写，无需手动安装 Python、FFmpeg 或配置环境变量。图文作品保留原图与正文顺序，macOS 端支持调用系统 Vision 识别图片文字。自动取证失败时，可在作品详情的「补充资料」里手动导入 SRT/VTT 字幕或本地音视频。

## 圆桌专家团

蒸馏按带时间码和段落锚点的证据分批提炼核心方法论，并经独立复核校验后发布为版本化专家；后台运行支持中断续蒸，新版本失败不会覆盖已可用的旧版本。

圆桌场景最多可同时入座 8 位博主；配置图片编辑模型后，可基于公开头像生成统一风格的圆桌虚拟形象。提问时，每位已选专家基于各自冻结版本的证据独立给出观点，再汇总综合结论。每条引用都标注具体出处与时间段，点击即可回到本机归档的对应作品核对原文。

## 知识图谱

「知识资产」顶部展示基于已发布专家生成的知识图谱，支持「网络 / 散点」切换、按博主筛选、拖拽缩放、复位与全屏浏览。

小规模图谱以彩色圆点与简短标签展示主题、方法与条件关系；节点数量较多时自动切换为星云点阵画布，按博主或主题聚簇排布，悬停高亮一跳邻居并弹出限宽预览，滚轮放大逐步显现方法与条件文字。点击任意节点可在右侧「关联作品」抽屉查看支撑证据并回跳原作品。

## 知识资产

资产工作台基于所选博主的已验证证据生成可离线交付的成品，生成前校验模型与来源，生成后校验结构与引用，不输出无依据的半成品。

| 成品类型 | 格式 | 适用场景 |
| --- | --- | --- |
| **电子书** | PDF | 系统化阅读与归档，带章节目录书签和来源索引链接 |
| **网页** | 单文件 HTML | 离线浏览器打开，内置可勾选进度的实操检查清单 |
| **技能** | ZIP（含 `SKILL.md`） | 沉淀为结构化操作规程，支持章节阅读与直接导入 Agent 复用 |

## 配置与本机数据

「配置」页面集中管理模型服务商、默认模型和媒体存储位置。博主、作品、证据、专家版本、圆桌会话与任务检查点保存在本机 SQLite；API 密钥与渠道登录态仅保存在应用私有目录，不写入日志，也不上传至任何中转服务器。修改媒体存储位置后，新归档文件写入新目录，此前归档在旧目录的媒体仍可正常播放与转写。

## 源码构建

环境要求：Flutter `>= 3.35.6`（Dart `>= 3.2.0`）；macOS 需 macOS 13.0+、Xcode 与 CocoaPods；Windows 需 Visual Studio 2022（C++ 桌面开发）与 WebView2 Runtime。

```bash
git clone https://github.com/lightarrives/creator-roundtable.git
cd creator-roundtable
flutter pub get
flutter analyze
flutter test
```

构建桌面应用：

```bash
# macOS（Apple Silicon / M 系列）
FLUTTER_XCODE_ARCHS=arm64 FLUTTER_XCODE_ONLY_ACTIVE_ARCH=YES ./scripts/build_macos.sh --release

# macOS（Universal 通用包）
./scripts/build_macos.sh --release

# Windows x64
flutter build windows --release
```

### 由 Agent 打包 macOS Apple 芯片公证版

1. **确认版本。** 核对当前提交、`pubspec.yaml` 的 `version`、上一份已交付安装包的版本。按用户指定的版本打包。发布新代码时，沿用版本规则并递增构建号。同一份应用仅重新压缩 DMG 时，沿用原构建号。
2. **构建 Release。** 在 Apple 芯片 Mac 上用上面的 Apple Silicon 命令构建。读取 `build/macos/Build/Products/Release/博主圆桌.app/Contents/Info.plist` 的 `CFBundleShortVersionString` 和 `CFBundleVersion`，与源码版本核对。用 `lipo -archs` 确认主程序为 `arm64`。
3. **签名应用。** 将应用复制到本次打包专用的临时目录，用本项目团队的 **Developer ID Application** 证书，从内层到外层签名嵌套框架和应用。签名启用 Hardened Runtime 和安全时间戳，主应用使用 `macos/Runner/Release.entitlements`，展开其中的 Bundle ID。完成后运行 `codesign --verify --deep --strict`。
4. **生成 LZMA DMG。** 临时目录只放已签名的 `博主圆桌.app` 和指向 `/Applications` 的快捷链接。新建镜像时用 `hdiutil create` 的 `-format ULMO`。已有同一构建的有效签名包时，可用 `hdiutil convert -format ULMO` 输出新镜像。文件名用 `CreatorRoundtable-<版本>-<构建号>-macOS-arm64-LZMA.dmg`。生成后用 Developer ID 对 DMG 签名并加安全时间戳。
5. **提交 Apple 公证。** 使用打包机已配置的团队公证凭据。用钥匙串配置时，调用 `xcrun notarytool submit`，指定 `--keychain-profile`，并加 `--no-s3-acceleration --wait --timeout 60m`。凭据通过打包机的安全渠道配置，日志只记录提交 ID 和状态。Apple 状态为 `Accepted` 后，用 `xcrun stapler staple` 嵌入票据。若提交仍在处理，沿用提交 ID 查询。若被拒，用 `xcrun notarytool log` 读取诊断。
6. **验收并交付。** 用 `xcrun stapler validate` 检查票据，用 `spctl --assess --type open --context context:primary-signature` 检查 DMG。将成品只读挂载，再核对包内版本、架构，用 `codesign --verify --deep --strict` 和 `spctl --assess --type execute` 检查应用。仅重新压缩已有包时，逐文件比对两个镜像中应用的 SHA-256。交付时报告实际文件路径、大小、版本和公证结果，保留用户已有的安装包。

## 项目结构

```text
lib/
  app/                 独立应用壳、主题与路由
  pages/
    creator_roundtable/ 圆桌、作品归档与转写、蒸馏、图谱与资产
    model_service/      模型服务商、默认模型与媒体存储配置
    local_workspace/    本机 SQLite 存储与模型客户端
    preview/            视频、音频、PDF、HTML 与图片预览器
packages/
  zhiban_ui/           桌面通用 UI 组件库与主题
assets/                圆桌场景、模型目录、预览模板与隔离解析脚本
macos/ · windows/      原生桌面工程（macOS 仅保留 Apple Vision OCR）
```

## 常见问题

<details>
<summary><b>1. 为什么「读取作品」预览里显示「已预读 20 / 共 N 条」？</b></summary>

粘贴博主主页分享文案时，预览阶段只先拉取第 1 页（20 条）用于快速核对博主信息；点击「开始蒸馏」后，后台会自动继续分页拉取剩余全部公开作品，并内置随机休眠防风控与断点续传。
</details>

<details>
<summary><b>2. 蒸馏中途关闭应用或网络中断怎么办？</b></summary>

同步分页和专家蒸馏均按批次落盘检查点。重新打开应用后，博主列表会提示「同步未完成」或「蒸馏未完成」，点击对应入口即可从上次断点继续，不会重复抓取或重跑已通过复核的批次。
</details>

<details>
<summary><b>3. 下载的视频和图文占空间太大，可以换到其他目录吗？</b></summary>

可以。进入右上角「配置 → 圆桌配置 → 媒体存储位置」，选择新的可写目录即可。新归档的媒体将写入新目录，此前归档在旧目录的文件仍可正常播放与转写。
</details>

<details>
<summary><b>4. API Key 和抖音登录状态存在哪里？会上传吗？</b></summary>

全部保存在本机应用私有目录，不会写入日志或上传至任何中转服务器。在「配置渠道」中删除授权后，本机保存的会话 Cookie 会同步清除。
</details>

## 参与社区

欢迎通过 [GitHub Issues](https://github.com/lightarrives/creator-roundtable/issues) 反馈问题和提出建议。提交问题时请附系统版本、复现步骤及脱敏日志。
