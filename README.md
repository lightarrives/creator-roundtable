<div align="center">

# 博主圆桌（Creator Roundtable / 博主蒸馏）

**本地优先的自媒体博主知识蒸馏、多专家圆桌问答与可追溯知识资产桌面应用**

![Flutter](https://img.shields.io/badge/Flutter-3.35%2B-02569B?logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-3.2%2B-0175C2?logo=dart&logoColor=white)
![macOS](https://img.shields.io/badge/macOS-13.0%2B%20(Apple%20Silicon%20%2F%20Intel)-000000?logo=apple&logoColor=white)
![Windows](https://img.shields.io/badge/Windows-10%2F11%20x64-0078D6?logo=windows&logoColor=white)
![Local-First](https://img.shields.io/badge/Architecture-Local--First%20SQLite-0D7A8A)

</div>

---

## ⚠️ 免责声明与合规边界

> **重要提示**：本项目仅供个人学习、知识管理与技术研究使用，请严格遵守相关法律法规及目标平台的服务条款。

- **仅处理合法可访问内容**：仅用于归档与整理用户主动提交的公开作品或本人已获授权访问的内容；**不绕过验证码、访问控制、付费墙或平台风控机制**。
- **纯本地隐私保护**：登录态 Cookie、原始音视频媒体、逐字稿、SQLite 知识库与模型 API Key 均**仅保存在用户本机私有目录**，不上传至任何第三方中转服务器；向用户自选的大模型服务发送证据片段前均有明确提示。
- **合理使用与风控约束**：内置手动触发、串行请求队列、随机休眠与 429 退避策略，不支持后台无人值守批量抓取；禁止将本项目用于商业侵权、恶意爬取或侵害创作者合法权益的任何用途。
- **责任说明**：因违反平台规则或法律法规所产生的一切后果由使用者自行承担，项目作者与维护者不承担任何法律责任。使用本项目即视为同意上述条款。

---

## 📖 项目简介

**博主圆桌（Creator Roundtable）** 是一款面向个人知识工作者的桌面端应用（支持 **macOS** 与 **Windows**），把你长期关注的优质创作者作品，在本机沉淀为一条**全链路可追溯**的知识体系：

```text
渠道授权 / 单条作品或主页链接
        │
        ▼
  作品归档 & 媒体缓存（MP4 / M4A / 图文原图 + 自定义存储目录）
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
• 多专家独立观点 + 综合结论         • 星云知识图谱（按博主/主题聚焦、回跳原片）
• 每条观点严格锚定时间戳/段落原文    • 一键生成 PDF 电子书 / 离线 HTML / Agent Skill
```

---

## ✨ 功能列表

### 1. 渠道支持矩阵

| 平台 | 单条作品导入 | 主页分页同步 | 扫码授权 | 音视频归档与转写 | 图文正文与 OCR | 状态 |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **抖音（Douyin）** | ✅ | ✅ | ✅ | ✅ | ✅ | **已支持** |
| **小红书（Xiaohongshu）** | 🚧 | 🚧 | 🚧 | 🚧 | 🚧 | 规划中 |
| **哔哩哔哩（Bilibili）** | 🚧 | 🚧 | 🚧 | 🚧 | 🚧 | 规划中 |
| **微信公众号 / YouTube** | 🚧 | 🚧 | 🚧 | 🚧 | 🚧 | 规划中 |

### 2. 核心能力一览

- **🔗 链接与主页智能导入**：支持直接粘贴抖音短链、完整链接或含链接的分享文案；主页分享支持全量分页拉取、防风控随机休眠、断点续传与随时取消。
- **🎙️ 本机全自动取证与转写**：优先提取平台字幕；无字幕时自动按平台架构按需准备私有 `whisper.cpp` 运行时与多语种模型完成本机语音转写；macOS 端支持调用原生 **Apple Vision** 对图文图片进行文字识别；支持手动补录 SRT/VTT 字幕或本地 MP4/MOV/M4A 媒体。
- **🧪 可追溯的专家 Skill 蒸馏**：对带时间码/段落锚点的证据分批提炼核心方法论，并经独立复核校验后发布为版本化专家 Skill；支持后台运行、崩溃/中断后从检查点续蒸，新版本失败不覆盖旧可用版本。
- **🪑 多专家圆桌问答**：支持在可视化圆桌场景中自由安排最多 8 位博主入座（可接入图片编辑模型基于公开头像生成统一风格的圆桌虚拟形象）；单轮提问可同时邀请多位专家，分别基于各自冻结证据作答并汇总综合结论，每条引用均可一键回看原片时间戳。
- **🌌 星云知识图谱**：支持「网络 / 散点」双视图、博主筛选、全屏浏览与缩放复位；节点较少时呈现清爽的标签图谱，大规模节点自动切换为高性能星云点阵画布（支持按博主星团收敛、悬停亮一跳邻居、限宽预览浮卡、滚轮语义缩放渐显文字），点击节点即可在右侧抽屉查看关联作品并回跳原文。
- **📦 知识资产工作台**：基于已选博主的已验证证据，一键生成三种可离线交付的成品：
  - **电子书（PDF）**：带目录书签与来源索引链接，内置应用内预览与导出。
  - **离线网页（HTML）**：单文件离线可读，内含可勾选进度的实操检查清单。
  - **可复用技能（Skill ZIP）**：包含结构化 `SKILL.md`，支持章节阅读与直接下载复用。
- **⚙️ 纯本地模型与存储配置**：内置蜂桥（BeeBridge）、深度求索（DeepSeek）及任意 OpenAI 兼容接口配置；支持独立指定「博主蒸馏默认模型」「圆桌形象生成模型」以及「博主媒体本机存储位置」（修改存储目录后历史媒体仍可无缝回看）。

---

## 🏗️ 技术原理与架构设计

- **跨平台桌面端（Flutter + Riverpod）**：统一代码库原生编译运行于 macOS（Apple Silicon / Intel）与 Windows x64，界面流畅且无 Electron 内存开销。
- **本地关系型真相源（SQLite）**：所有博主、作品、证据锚点、专家版本、圆桌会话、任务检查点与成品资产均持久化于本机 SQLite（`sqflite` / `sqflite_common_ffi`），支持事务提交与增量更新。
- **隔离的本机解析与转写运行时**：首次解析抖音链接或执行 ASR 时，客户端自动在应用私有目录按需准备解析依赖与 `whisper.cpp`，**无需用户手动配置 Python / PATH / FFmpeg**。
- **macOS 原生能力桥接**：保留极简原生通道，仅集成 **Apple Vision** 高精度中英文图文 OCR 与原生窗口控制，不含冗余音视频通话或远程代理 SDK，Apple Silicon Release 包体仅约 **40 MB**。
- **严格证据回溯与版本冻结**：每轮圆桌回答、图谱节点与生成资产均冻结当时的模型 ID、专家版本与作品证据版本，杜绝幻觉与“无依据编造”。

---

## 🚀 快速开始

### 1. 环境准备

- **Flutter**：`>= 3.35.6`（Dart SDK `>= 3.2.0 < 4.0.0`）
- **macOS 构建**：macOS 13.0+、Xcode 15+、CocoaPods
- **Windows 构建**：Windows 10/11 x64、Visual Studio 2022（勾选「使用 C++ 的桌面开发」）、WebView2 Runtime

### 2. 克隆与安装依赖

```bash
git clone https://github.com/lightarrives/creator-roundtable.git
cd creator-roundtable
flutter pub get
```

### 3. 运行测试与静态检查

```bash
flutter analyze
flutter test
```

### 4. 本地运行与打包

#### macOS（Apple Silicon / M 芯片）

```bash
# 调试运行
flutter run -d macos

# 构建纯 arm64 Release 应用包
FLUTTER_XCODE_ARCHS=arm64 FLUTTER_XCODE_ONLY_ACTIVE_ARCH=YES ./scripts/build_macos.sh --release
```

产物位于：`build/macos/Build/Products/Release/博主圆桌.app`

#### macOS（Universal 通用包）

```bash
./scripts/build_macos.sh --release
```

#### Windows（x64）

```powershell
flutter run -d windows
flutter build windows --release
```

产物位于：`build\windows\x64\runner\Release\CreatorRoundtable.exe`

---

## 🧭 使用流程（三步上手）

1. **基础配置**：点击右上角「配置」，在「模型服务商」填入 API Key 并启用模型；按需在「圆桌配置」中设置默认蒸馏模型、圆桌形象生成模型以及媒体存储目录。
2. **连接渠道**：点击右侧栏「配置渠道」，通过应用内浏览器扫码登录抖音（仅保存目标域会话于本机私有目录）。
3. **添加博主并开始蒸馏**：点击「+ 添加博主」，粘贴单条作品链接或博主主页分享文案 → 点击「读取作品」核对预览 → 点击「开始蒸馏」。完成后即可在「博主圆桌」提问，或在「知识资产」浏览星云图谱与生成电子书/网页/Skill。

---

## 📂 目录结构

```text
creator-roundtable/
├── lib/
│   ├── main.dart                         # 应用入口与桌面窗口初始化
│   ├── app/
│   │   └── roundtable_app.dart           # 独立应用壳、主题与路由
│   ├── pages/
│   │   ├── creator_roundtable/           # 圆桌主页、作品详情、图谱、对话、采集与蒸馏服务
│   │   ├── model_service/                # 模型服务商、默认模型与媒体存储配置
│   │   ├── local_workspace/              # 本地 SQLite 存储、模型客户端与选择器
│   │   └── preview/                      # 内嵌视频 / 音频 / PDF / HTML / 图片预览器
│   ├── models/                           # 模型选项数据结构
│   ├── routes/                           # 路由常量
│   ├── widgets/                          # 通用图片与顶栏组件
│   └── window/                           # 桌面窗口尺寸与标题栏管理
├── packages/
│   └── zhiban_ui/                        # 通用桌面 UI 组件库与主题
├── assets/
│   ├── images/                           # 圆桌场景、品牌与渠道图标
│   ├── icons/providers/                  # 模型厂商矢量图标
│   ├── model_catalog/                    # 内置模型目录元数据
│   ├── file_preview/                     # 离线预览器模板
│   └── tools/                            # 隔离运行的抖音解析适配脚本
├── macos/                                # macOS 原生工程（含 Apple Vision OCR）
├── windows/                              # Windows 原生工程
├── scripts/
│   └── build_macos.sh                    # macOS 构建脚本
└── test/                                 # 单元测试与组件回归测试套件
```

---

## ❓ 常见问题（FAQ）

<details>
<summary><b>1. 为什么「读取作品」预览里显示「已预读 20 / 共 N 条」？</b></summary>

粘贴博主主页分享文案时，预览阶段只先拉取第 1 页（20 条）用于快速核对博主信息；点击「开始蒸馏」后，后台会自动继续分页拉取剩余全部公开作品，并内置随机休眠防风控与断点续传。
</details>

<details>
<summary><b>2. 蒸馏中途关闭应用或网络中断怎么办？</b></summary>

同步分页和专家蒸馏均按批次落盘检查点。重新打开应用后，博主列表会清晰提示「同步未完成」或「蒸馏未完成」，点击对应入口即可从上次断点继续，不会重复抓取或重跑已通过复核的批次。
</details>

<details>
<summary><b>3. 下载的视频/图文占空间太大，可以换到外接硬盘或其他目录吗？</b></summary>

可以。进入右上角「配置 → 圆桌配置 → 媒体存储位置」，选择新的可写目录即可。新归档的媒体将写入新目录，此前归档在旧目录的文件仍可正常播放与转写。
</details>

<details>
<summary><b>4. API Key 和抖音登录状态存在哪里？会上传吗？</b></summary>

全部保存在本机应用私有目录（不会写入日志或上传到任何中间服务器）。在「配置渠道」中删除授权后，本机保存的会话 Cookie 会同步清除。
</details>

---

## 📄 开源协议

本项目遵循仓库根目录下的协议条款（发布前请按实际开源计划补充 `LICENSE` 文件）。欢迎提交 Issue 与 Pull Request 一起完善更多渠道与知识工作流。
