# 目之所言 · SightSpeak

SightSpeak 是面向中国大学生的 iOS 情景英语词汇与口语训练应用，服务于大学英语四、六级学习需求，也是移动应用开发课程的单人期末项目。

用户从拍摄页选择难度并拍照或选图，AI 理解场景、检索对应 CET 词库，依次提出一个整体问题与两个局部问题。每轮录音自动转写或手动输入英文，三次发送结束后提供总体反馈、示例回答与词汇诊断。

## 核心功能

| 模块 | 功能 |
| --- | --- |
| 情景问题生成 | 选择 CET-4 或 CET-6，拍摄或相册选图，图片理解与真实词库检索，生成三个顺序问题 |
| 三轮表达 | 逐轮看图回答，底部录音停止自动转写，可编辑文字后发送 |
| 总体反馈与学习记录 | 三轮结束一次评价、示例回答、词汇诊断，自动保存历史与重点词 |

**选择场景 → 整体描述 → 细节追问 → 细节追问 → 总体反馈与示例 → 历史及重点词**

界面采用清透钴蓝（`#2563EB`）搭配冷白背景与纯白卡片，全局主题在 `SightSpeak/App/Theme.swift` 中定义。[首页](documentation/validation/BlueTheme-home.png) · [拍摄](documentation/validation/BlueTheme-capture.png) · [练习](documentation/validation/BlueTheme-practice.png) · [反馈](documentation/validation/BlueTheme-feedback.png)

## 技术方案

| 层 | 技术 |
| --- | --- |
| iOS 客户端 | SwiftUI、Swift、MVVM，最低部署目标 iOS 17+ |
| 媒体与语音 | AVFoundation、PhotosUI、Core Graphics / Image I/O、Speech、本机 whisper.cpp 英语转写 |
| 并发与网络 | Swift Concurrency、DispatchQueue、URLSession、Codable |
| 本地学习记录 | SwiftData 存储历史评价与重点单词，支持离线查看和本地管理 |
| 模型代理服务 | Python、FastAPI、SQLite |
| AI | 同济 AGI 服务（Qwen4-35B-A3B）、四/六级词库检索增强生成（RAG）、结构化反馈 |

项目实现课程技术要求中的 **b（AI）、d（多线程与网络）、e（图像/音视频）**。

## 项目状态

M0–M6.1 已完成；原始双轮练习、持久化及语音转写修复记录见下方文档。M6.2 技术验收已完成，当前主流程改为三轮顺序问答及最终总体评价，首页采用历史 / 拍摄 / 单词固定底栏与最近练习卡片。模拟器本机 Whisper 自动转写、真实 CET 词库与同济模型、SwiftData 本地存储继续沿用，旧练习历史可回顾。M7 答辩材料和当日模拟器复验已完成（27 项服务端测试及 36 项客户端测试通过），真人试用和正式现场答辩留待后续。

## 项目文档

| 文档 | 用途 |
| --- | --- |
| [期末项目要求](documentation/期末项目要求.md) | 课程原始任务、MVP 范围与技术要求 |
| [项目设计文档](documentation/项目设计文档.md) | 产品功能、交互流程、AI 检索、技术架构、数据接口与验收标准 |
| [开发实施计划](documentation/开发实施计划.md) | 开发顺序、任务拆解、里程碑、测试及答辩交付清单 |
| [素材与词库来源](documentation/素材与词库来源.md) | 图片、合成音频和真实分级词库的来源与版本 |
| [M1 与 M2 验证记录](documentation/M1-M2验证记录.md) | 实测结果、测试方法、当前限制及待验证条件 |
| [M3 验证记录](documentation/M3验证记录.md) | 正式 API、词库追溯、错误恢复和真实场景双轮评价 |
| [M4 验证记录](documentation/M4验证记录.md) | 模拟器真实照片、分级任务、词卡、图片处理和取消重试 |
| [M5 验证记录](documentation/M5验证记录.md) | 实时两轮评价、词汇诊断、音频生命周期及模拟器验收 |
| [M6 验证记录](documentation/M6验证记录.md) | 稳定性、三种屏幕布局、权限恢复、真实三组双轮练习及 T01–T14 技术验收 |
| [M6.1 验证记录](documentation/M6.1验证记录.md) | SwiftData 持久化、两组实时评价、重点词、重启离线读取与独立删除验收 |
| [语音转写修复记录](documentation/语音转写修复记录.md) | 系统 Speech 初始化失败复现、本机模型转写与模拟器成功验证 |
| [M6.2 验证记录](documentation/M6.2验证记录.md) | 三轮问答、固定底栏、自动转写及历史兼容 |
| [M7 验证记录](documentation/M7验证记录.md) | 最终三组真实练习复验、请求等待、技术证据及答辩材料 |
| [答辩幻灯片](documentation/答辩材料/SightSpeak-五分钟答辩.pdf) | 八页离线 PDF，整体答辩含软件演示控制在 5 分钟内 |
| [五分钟答辩讲稿](documentation/答辩材料/五分钟答辩讲稿.md) | 时间轴、客户画像、架构、AI 辅助与竞品比较、三组英文表达 |
| [演示检查清单](documentation/答辩材料/演示检查清单.md) | 答辩前环境准备、时间切换和备用截图 |
| [AGENTS.md](AGENTS.md) | 仓库开发与协作指引 |

## 工程结构

| 目录 | 内容 |
| --- | --- |
| `SightSpeak/` | SwiftUI 页面、练习会话、模型接口、图像和音频服务、SwiftData 存储 |
| `SightSpeak.xcodeproj/` | Xcode 工程及共享运行 scheme |
| `SightSpeakTests/`、`SightSpeakUITests/` | 单元测试和 iPhone 模拟器 UI 验收 |
| `model-proxy/` | FastAPI 代理、提示词、SQLite 词库源文件、导入脚本及服务端测试 |
| `documentation/` | 设计、实施计划、素材来源、各阶段技术验收、答辩幻灯片和讲稿 |

## 开发环境

- 本机已安装 Xcode 27.2，主要使用 iPhone 18 Pro 模拟器（iOS 27.2）；备选 iPhone 17 Pro（iOS 26.4）。开发和验收均使用本机模拟器。
- 使用模拟器相册导入真实场景照片，使用可用的 Mac 麦克风或导入预录音频；系统转写不可用时支持确认或手动输入文本。
- 本机模型代理采用 Python/FastAPI 与 SQLite，已导入 ECDICT 派生的公开分级词库，共 5,760 个归一化词条。

### 模型服务配置

复制 [model-proxy/.env.example](model-proxy/.env.example) 至 `model-proxy/.env`（若该文件尚不存在），填写 `MODEL_API_KEY`。项目使用以下已指定的配置：

```dotenv
MODEL_BASE_URL=https://agi.tongji.edu.cn/v1
MODEL_NAME=Qwen4-35B-A3B
MODEL_API_KEY=
MODEL_TRUST_ENV=false
```

`.env` 由 Git 忽略，模型代理在启动时从环境变量或该文件读取配置。`MODEL_TRUST_ENV=false` 让面向同济服务的 HTTP 客户端单独直连，避免继承 Clash Verge 的系统代理；已实测全局代理开启时同济文本与图片请求均可正常使用。若换用需要代理的模型供应商，可将此配置设为 `true`。

## 本地运行

### iOS 客户端

打开 `SightSpeak.xcodeproj`，选择共享 scheme `SightSpeak`、iPhone 18 Pro（iOS 27.2）模拟器，运行应用。

- 首页：固定底栏的「历史」「拍摄」「单词」分别进入练习历史、独立拍摄页和重点词表。最近练习卡片可直接打开其详细反馈。
- 实时练习：点击「拍摄」，选 CET-4 或 CET-6，拍摄或从相册选图，确认照片并点击「开始练习」。三个问题由整体到局部依次展示。底栏左侧点击录音并停止后自动通过本机 Whisper 转写，也可直接输入和编辑英文，右侧发送。前两轮立即推进，第三轮提交完整回答后显示总体反馈、示例回答、内容覆盖及目标词诊断。
- 学习资料：总体评价成功后自动保存完整三轮记录；重点词基于遗漏、误用及同义表达自动积累，可手动收藏。历史及词表支持离线查看、筛选、搜索及独立删除。旧版单轮、双轮历史保留原始反馈。
- 内置示范：进入拍摄页「内置示范」，确认场景，每轮点击「填入示范回答」并发送。三轮结束展示预设反馈，支持离线练习。
- 从项目公开样本导入模拟器相册（先启动模拟器）：

```sh
xcrun simctl addmedia booted SightSpeak/Resources/park-walkway.jpg model-proxy/tests/samples/study-desk.jpg model-proxy/tests/samples/rice-vegetables.jpg
```

模拟器不提供相机时隐藏拍照入口。选取的照片在后台转为方向正确、长边最多 1280 px、大小不超过 2 MiB 的 JPEG，清除原始元数据，随当前练习保存在内存中。

### 模型代理及词库

在仓库根目录执行：

```sh
cd model-proxy
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements.txt
.venv/bin/python -m app.vocabulary
./scripts/setup_asr.sh
.venv/bin/python -m uvicorn app.main:app --host 127.0.0.1 --port 8000 --limit-concurrency 8
```

首次准备语音转写需安装 CMake，并执行 `scripts/setup_asr.sh`。脚本编译 whisper.cpp v1.8.3，下载约 60 MB 的英语 base.en-q5_1 模型并核对 SHA-256，文件位于 Git 忽略的 `model-proxy/.asr/`。若模型下载需走当前 Clash 代理，可在执行脚本时设 `HTTPS_PROXY=http://127.0.0.1:7890`。完成配置后，转写推理在本机 Mac 执行，上传音频仅用于本机临时转换和识别；同济远程接口仍接收图片与确认文本。系统 Speech 入口保留为备选。转写支持 60 秒及 8 MiB 以内的音频。

每次更新词库导入逻辑后运行 `app.vocabulary` 重建本地 SQLite 索引；当前为索引 v2。服务只绑定本机环回地址，模型远程请求使用上一节的直连配置。

| 接口 | 输入和输出 |
| --- | --- |
| `GET /health` | 检查本机代理及模型配置状态 |
| `POST /v1/transcriptions` | multipart 音频（60 秒、8 MiB 内），本机 Whisper 返回英文文本及来源标识 |
| `POST /v1/scenes` | multipart 图片（JPEG/PNG，2 MB 内）、`level`、`sessionId`、`requestId`；返回从真实词库生成的 `SceneTask` |
| `POST /v1/interviews` | JSON 固定 `task`、`sessionId`、`requestId` 和有序三条 `answers`；返回总体反馈与示例回答 |
| `POST /v1/assessments` | 旧版双轮评价接口，供既有客户端与回归脚本使用 |

客户端使用同一个会话 ID 和完整原始 `SceneTask` 一次提交三个有序、确认后的回答。后端和客户端校验任务绑定、词库版本、问题 ID、状态及原文证据。音频在当前回答提交前可回放，轮次推进或退出时清理。可在本机浏览器打开 `/docs` 查看 FastAPI 接口定义。

开启另一终端，在 `model-proxy` 目录执行：

```sh
.venv/bin/python -m unittest discover -s tests -v
.venv/bin/python -m scripts.verify_m3 --base-url http://127.0.0.1:8000 --output /tmp/sightspeak-m3-results.json
```

前者为无真实模型费用的回归测试；后者为 M3 历史接口回归脚本，会调用已配置的同济模型验证旧版评价接口；当前三轮流程使用下方模拟器的真实 UI 测试。也可使用 `--case park-cet6` 单独运行一个案例。

### 模拟器测试

打开 iPhone 18 Pro 模拟器后，在仓库根目录运行 `xcrun simctl addmedia booted SightSpeak/Resources/park-walkway.jpg` 导入测试照片。启动本机模型代理，必要时在模拟器中允许麦克风及语音识别，然后执行：

```sh
xcodebuild -project SightSpeak.xcodeproj -scheme SightSpeak \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.2' \
  -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO test
```

测试覆盖三轮状态推进、最终总体评价、录音停止自动转写、真实三张图片、导航及历史数据兼容。离线历史测试需在联网测试生成隔离数据后停止代理单独执行。主模拟器的本机 Whisper 成功转写公开样本；转写失败时可保留音频并手动确认文本。
