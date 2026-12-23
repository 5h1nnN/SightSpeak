# 目之所言 · SightSpeak

SightSpeak 是面向中国大学生的 iOS 情景英语词汇与口语训练应用，服务于大学英语四、六级学习需求，也是移动应用开发课程的单人期末项目。

用户拍摄日常场景，AI 理解图片并检索所选等级的词库，生成英语描述任务。用户完成第一次口述后，应用提供词汇诊断与表达建议，引导用户学习场景词汇并再次开口。

## 核心功能

| 模块 | 功能 |
| --- | --- |
| 情景任务与词汇准备 | 选择 CET-4 或 CET-6，从相册或内置场景选择真实图片，检索并筛选相关目标词，按需查看词卡。 |
| 口述练习与词汇诊断 | 录音、回放、转写确认，识别正确用词、同义表达、遗漏与误用，并提供语言建议。 |
| 针对性重练与对比 | 使用相同的场景、内容目标与词汇集合再次表达，对比两轮的内容覆盖和正确用词变化；保存历史评价及重点词，供跨会话回顾。 |

完整流程为：**选择等级 → 选择场景 → AI 理解与词库检索 → 口述 → 词汇诊断与反馈 → 重练 → 结果对比**。

## 技术方案

| 层 | 计划采用的技术 |
| --- | --- |
| iOS 客户端 | SwiftUI、Swift、MVVM，初始部署目标 iOS 17+ |
| 媒体与语音 | AVFoundation、PhotosUI、Core Graphics / Image I/O、Speech、本机 whisper.cpp 英语转写 |
| 并发与网络 | Swift Concurrency、DispatchQueue、URLSession、Codable |
| 本地学习记录 | SwiftData 存储历史评价与重点单词，支持离线查看和本地管理 |
| 模型代理服务 | Python、FastAPI、SQLite |
| AI | 同济 AGI 服务（Qwen4-35B-A3B）、四/六级词库检索增强生成（RAG）、结构化反馈 |

项目将覆盖课程技术要求中的 **b（AI）、d（多线程与网络）、e（图像/音视频）**。

## 项目状态

M1–M5 已完成，M6 技术验收已完成，真人试用留待后续。iOS 已联通真实图片处理、CET 分级词库任务、录音回放、英文文本确认、实际 AI 词汇与内容诊断及第二轮对比。实时练习复用固定任务、会话 ID 和词库版本，支持取消、重试及按需揭示词卡。内置示范可独立完成两轮练习。

M6.1 本地学习记录已完成技术验收：客户端 SwiftData 自动保存有效实时评价，包括单轮和完整双轮历史，并依据遗漏、误用及同义表达状态积累重点单词，支持手动收藏、筛选、离线查阅及独立删除。主模拟器实际联网、重启、离线和清空验证通过，iOS 26.4 辅助功能字号验证通过。下一阶段为 M7 答辩交付。模拟器系统 Speech 初始化失败已通过本机 Whisper 转写路径恢复，实际测试见 [语音转写修复记录](documentation/语音转写修复记录.md)。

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
| [AGENTS.md](AGENTS.md) | 仓库开发与协作指引 |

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

- 实时练习：先按下文启动模型代理，首页选择 CET-4 或 CET-6，从相册选图或点击「使用这张图实时练习」，确认照片后点击「生成情景任务」。查看英文任务与词汇提示，可取消、重新选图或在网络失败后重试。「去录音或输入英文」可直接定位音频区，底部「确认英文回答」可直接定位输入框。录音或导入预录音频后回放，点击「转写为英文」，模拟器优先在本机 Mac 上使用 Whisper 转写，再确认或编辑英文；本机识别不可用时尝试系统 Speech 或手动输入。点击「查看反馈」，查看内容覆盖、遗漏/同义/误用词卡和原文证据，选择至多两个重练词。底部固定显示提交、重练与完成按钮。点击「开始第二轮表达」，继续使用同一图片和固定任务，完成第二轮回答后点击「查看练习结果」，对比两个指标及新增目标词；可展开查看例句和两轮依据。
- 学习资料：在首页「练习历史」查看已经获得有效评价的实时练习，包括单轮记录、双轮对比、场景缩略图和英文回答；在「重点单词」查看自动加入的遗漏、误用及同义表达词，并可在反馈和结果页手动收藏或移除。历史和词表存入本机应用沙盒，重启后可离线查阅，支持等级筛选及独立删除。正确使用的已收藏词保留，更新最近诊断状态。完整照片与录音继续按会话清理。
- 内置示范：点击「开始示范练习」，确认场景并选择示例 1 / 2，查看两轮预设反馈与词汇变化。此流程无需启动代理，示范维持当前会话内状态。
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
| `POST /v1/assessments` | JSON 固定 `task`、`sessionId`、`requestId`、`round`、`transcript`；返回 `Assessment` |

客户端使用同一个会话 ID 和完整原始 `SceneTask` 提交两轮回答，回答内容以确认后的文本发送。后端校验任务与会话的绑定、词库版本和原文证据，客户端再次校验返回目标 ID、状态及证据。音频保存在当前会话的本地临时文件，成功提交后可随本轮回答回放，练习结束时删除。可在本机浏览器打开 `/docs` 查看 FastAPI 接口定义。

开启另一终端，在 `model-proxy` 目录执行：

```sh
.venv/bin/python -m unittest discover -s tests -v
.venv/bin/python -m scripts.verify_m3 --base-url http://127.0.0.1:8000 --output /tmp/sightspeak-m3-results.json
```

前者为无真实模型费用的回归测试；后者会调用已配置的同济模型，用有明确来源的公园、学习桌和餐食图片和自编回答验证实际两轮接口。也可使用 `--case park-cet6` 单独运行一个案例。

### 模拟器测试

打开 iPhone 18 Pro 模拟器后，在仓库根目录运行 `xcrun simctl addmedia booted SightSpeak/Resources/park-walkway.jpg` 导入测试照片。启动本机模型代理，必要时在模拟器中允许麦克风及语音识别，然后执行：

```sh
xcodebuild -project SightSpeak.xcodeproj -scheme SightSpeak \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.2' \
  -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO test
```

测试覆盖固定目标对比、分级示范、实际音频回放与录音、代理连通性及模拟器页面操作。主模拟器的本机 Whisper 成功转写公开样本；转写失败时可保留音频并手动确认文本。
