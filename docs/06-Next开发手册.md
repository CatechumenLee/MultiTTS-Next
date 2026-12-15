# 06 · MultiTTS-Next 开发手册

> 返回 [AGENT.md](../AGENT.md)  
> 本文档仅记录 **`MultiTTS-Next` 当前已经落地的代码结构、运行边界与本地构建方法**，不做未来假设性规划。

---

## 1. 工程与工具链配置

- **工程根目录**：`<repo-root>/MultiTTS-Next/`（可选的原版参考资产和本地工具链位于上一层仓库根目录）
- **包名与版本**：`com.multitts.next` / `1.0.0`（`versionCode = 7`）
- **SDK 配置**：`compileSdk = 35` / `targetSdk = 35` / `minSdk = 24` / Java 21
- **构建版本**（[gradle/libs.versions.toml](../MultiTTS-Next/gradle/libs.versions.toml)）：
  - AGP `8.7.3`
  - Kotlin `2.1.0`
  - KSP `2.1.0-1.0.29`、Room `2.7.2`、Preferences DataStore `1.1.7`
  - Jetpack Compose BOM `2024.12.01`（Material 3 + `material-icons-extended`）
  - AndroidX Core KTX `1.15.0`、Lifecycle Runtime / ViewModel Compose `2.8.7`、Activity Compose `1.9.3`
- **权限清单**（[AndroidManifest.xml](../MultiTTS-Next/app/src/main/AndroidManifest.xml)）：
  - 网络权限包括 `INTERNET`、`ACCESS_NETWORK_STATE`，应用允许明文 HTTP 转发（`usesCleartextTraffic="true"`）。
  - 后台运行使用 `FOREGROUND_SERVICE`、`FOREGROUND_SERVICE_MEDIA_PLAYBACK`、`POST_NOTIFICATIONS`、`WAKE_LOCK` 和 `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`。
  - `MainActivity` 响应 `CONFIGURE_ENGINE` 和 `INSTALL_TTS_DATA`，`MultiTtsService` 响应 `android.intent.action.TTS_SERVICE`。服务的 `android.speech.tts` 元数据引用 `@xml/tts_engine`，其中 `android:settingsActivity` 指向 `com.multitts.next.MainActivity`，供系统 TTS 设置齿轮使用。`MultiTtsService` 和 `ForwardForegroundService` 均声明 `foregroundServiceType="mediaPlayback"`。

---

## 2. 模块与源码结构

当前包含两个 Gradle 模块：`:core:model` 与 `:app`。

### 2.1 数据模型（`:core:model`）

- `core/model/src/main/kotlin/com/multitts/next/model/Models.kt`
  - 核心模型：`VoicePack`、`Speaker`（含所属包、资源相对路径、`avatar`、`extendUI`、语速/音调/音量、在线标识）、`EngineInfo`、`EngineKind`、`OfflinePluginStatus`、`RoleRule`、`VoicePoolGroup`、`ReplaceRule`、`LogEntry`、`ExtendUiOption`、`AppSettings`、`ThemeMode`、`ReplaceRuleDraft`、`EngineKey`

### 2.2 状态与存储（`app/.../data/`）

- `MainViewModel.kt`
  - 管理全应用状态流 `MultiTtsUiState`，包括声线、引擎、分轨、替换规则、置顶、合成管线、保活和外观设置。
  - 从 `VoiceStore` 订阅已提交的快照。三个调音滑块松手时只更新当前声线的 `speed/pitch/volume`，风格单独更新该声线的 `extraJson`。句长滑块在松手时写入 DataStore。
  - 调音详情的立即试听使用界面当前语速、音调、音量和风格。全文过滤后显示「没有可朗读的内容」并记录日志。已移除原型 `SampleData.kt`。
- Room 数据库 `databases/multitts.db` 以终态结构为 v1 基线。

| 表 | 持久化内容 |
|---|---|
| `voice_packs` | 包 ID、名称、来源、格式、目录、导入时间、版本、备注、`extraJson` 与 `sortOrder` |
| `engines` / `pack_engines` | 引擎代号与全局启用状态。包级记录保存名称、类型、备注及 `configJson`，容纳 URL、请求头、请求体、登录和插件专有配置。网络引擎编辑会按引擎代号更新包级 `configJson` 和 `note` |
| `speakers` / `speaker_order` | 所属包和引擎、声线资料、调音值、资源与头像相对路径、`extraJson`（含 `param`、`extendUI`）及置顶、取消置顶的顺序 |
| `role_profiles` | 作品档案 `id`、唯一 `name`，内置档案 ID 为 `global` |
| `role_rules` | 角色记录通过 `profileId` 归属档案，保存 `aliases`、`gender`、`speakerId`、`speakerLabel`、`poolId`、`enabled`、`speedMultiplier`、`volumeMultiplier`、`position` 和 `trailingPauseMs` |
| `voice_pool_groups` / `voice_pool_members` | 声音池、有序声线成员及成员的 `enabled` 状态 |
| `replace_groups` | 分组 ID、唯一名称、整组开关、折叠状态与顺序，支持空分组 |
| `replace_rules` | 规则 ID、必填名称、原词或正则、替换内容、正则标记、启用状态、所属分组、添加顺序及可选的所属包 |

- 进程级 `VoiceStore` 在应用协程域执行语音包导入，发布空闲、导入中和重名待决状态。界面从状态流恢复进度或待确认的冲突，无需保留原 `ViewModel` 或界面实例。
- Preferences DataStore 文件 `files/datastore/multitts_settings.preferences_pb` 保存默认声线、转发、分轨、句长、静音、保活、外观与接入引导进度。设置中重开引导会清空三步进度并显示引导，声库和默认声线保留。全新安装关闭 HTTP 转发。
- Room 遇到旧版数据库时通过 `fallbackToDestructiveMigration()` 重建 v1 表。新包排在末尾，覆盖更新沿用原包顺序。替换规则按 `position ASC` 读取，角色句尾停顿在读写时夹紧至 0–400 ms。
- `PersistedSnapshot`、`RuntimeSnapshot` 和 `MultiTtsUiState` 组合持有 `settings: AppSettings`。DataStore 的自启意图字段为 `autoStartForward`，转发运行态由 `ForwardHttpServer.stateFlow` 提供。`roleRoutingRevision` 不再写入 DataStore，而是进程内计数器。未选档案时使用「全局通用」，过滤和双人记忆默认开启。切换档案或分轨相关开关、覆盖或卸载语音包、启停或保存引擎都会递增路由版本，使已有对话记忆失效。
- 角色发现使用 `autoDiscoverRolesEnabled`、`autoDiscoverAutoBind` 和 `autoDiscoverPoolId`。两个开关默认关闭，池 ID 默认为空。原文窗口、待确认候选及忽略记录按档案保存在进程内存中。
- `CLOUD_AI` 每个引擎有一个独立托管包，`source` 和 `format` 均为 `cloud_ai`，包级 `configJson` 保存 `preset`、`baseUrl`、`model`、`apiKeys` 和 `instructions`，大小上限为 256 KiB。Android 应用数据的系统备份与设备迁移已禁用。音色写入 `speakers`，同 ID 编辑保留调音和有效绑定。保存刷新包版本并失效旧试听缓存。删除音色或引擎时清理默认声线、排序和失效池成员，角色保留原绑定以显示失效状态。
- 全新安装初始化为 0 包、0 引擎、0 声线。卸光后冷启动继续显示空库。

### 2.3 引擎与解析（`app/.../engine/`）
- `PackYamlParser.kt`
  - 支持嵌套的 `config.yaml`、`engines.yaml`、`replaces.yaml`。同包多份 `config.yaml` 为同一引擎代号声明 HTTP 配置时，优先使用首份通过模板校验的配置。`PackInstaller` 先将完整目录树解压至 `.staging-*` 临时目录并在取消时清理，SAF 拷贝、解压、YAML 解析和基础校验不持有全局写锁。解析成功后只在临界区复核冲突、执行备份换盘、提交 Room 事务并发布一次快照，失败恢复保留 `recoverBackup` 逻辑。随包规则与规则文件共用 `LegacyReplacementTranslator`，按原版 `source`、`target`、`name`、`group`、`regex` 和 `activate` 字段读取。
  - 导入与读取历史记录时去掉包名前的「【在线】」或「【离线】」，同名判断和共存编号使用清理后的名称。同包重复声线 ID 取第一条。同名或声线重合时，蓝色主按钮「作为新包共存（自动顺延编号）」在前，灰白次按钮「覆盖更新原包」在后。覆盖保留包 ID、现有包名和声线主键，沿用匹配声线的语速、音调、音量、已选风格、旁白与对话绑定以及置顶状态和顺序。共存分配独立目录和编号名称。相同引擎代号在「共享引擎开关」内使用一个开关，并列出受影响的包。取消导入清理解压目录。
  - 覆盖更新按原词与正则标记匹配包内规则。匹配项保留原开关与当前分组，规则正文及其他包内容随新包更新，新增项沿用新包默认值。非法正则及超长的包内规则以停用状态入库并记录原因，超长字段不会写入数据库。
  - 声线缺少 `type` 时参考所属引擎。离线引擎缺省为离线，在线协议和 HTTP 模板缺省为在线，显式声线类型优先。
  - YAML 节点读取保留多行单引号、双引号续行和块标量。`type: inner` 结合已知引擎和包内声线类型归类，历史包在读取快照时同步修正分类。登录检查支持 `param.webView.loginUrl`。
  - 整包卸载清理包记录和资源、失效排序和默认声线、无剩余声线的引擎与失效池成员。空池和角色继续保留。
- `TtsEngineDriver.kt` / `DriverRegistry`
  - 驱动通过 `supports(engine)` 认领包级引擎定义，并声明网络、登录、音调能力及调音范围。`TtsRuntimeHub.inspectDriver()` 提供只读可用状态、原因和能力查询，登录需求也可来自包级配置。合成请求携带声线、含 `configJson` 的引擎、包根目录、文本和来源。
  - 每次合成携带独立的 `DriverCancelToken`，驱动可以查询取消状态并注册回调。已取消的令牌会立即调用新注册的回调。讯飞驱动将签名和合成连接绑定到令牌，取消时立即断开对应连接。
  - `XfPeiyinDriver` 随运行时惰性注册。导入外部讯飞包后由驱动调用 `XfPeiyinClient` 执行在线两步签名合成。原版上游换算 `4 × 档位 - 200` 在档位 50 时得到 `speed=0`。线上参数的时长变化依声线而异，关山同句的 `speed=0/100/200/400/500/600` 实测为 `8.480/7.387/6.427/4.987/4.533/8.480` 秒。Next 用 `speed=0` 获取基准音频，非 1 倍时以 Sonic 对 PCM 做保音调变速，供试听、系统 TTS 和 HTTP 转发共用。调音台支持 0.5～3.0 倍，应用外部倍率后限制在 0.4～5.0 倍。签名、音频请求与本地处理共用 20 秒时限。1 倍以内由上游调节音量，超过 1 倍使用本地防削波增益。音调调节在详情页禁用。
  - 讯飞下载读取前 12 字节，识别 `RIFF` 与 `WAVE`、ID3 v2–v4 或 MPEG Layer III 帧头。`Content-Type: audio/mpeg` 的 WAV 响应仍按 WAV 处理。WAV 至少 44 字节，MP3 至少 256 字节。两种格式均预检 Content-Length，并在读取时执行 10 MiB 上限。签名响应最多读取 64 KiB。
  - `HttpTemplateDriver` 支持 GET、POST、Base64 音频和 Legado URL 尾部 JSON 选项。模板可读取声线、文本和调音参数，执行四则运算及嵌套 `java.encodeURI`。JSON 正文按字符串位置转义，URL 和表单中的模板值按组件编码，显式编码的值直接使用。含 JS、`synth` 或 `sign` 脚本规则的配置无法试听和合成。响应按 WAV、MP3 或 OGG 文件头识别。
  - Legado 选项中的 JSON 对象正文在未指定内容类型时默认使用 `application/json; charset=utf-8`。字符串正文默认沿用 `application/x-www-form-urlencoded`。
  - 自定义网络引擎按语音包显示、编辑和试听。单条引擎的 UTF-8 `configJson` 和备注合计最多 256 KiB，限额包含内嵌 Base64。历史超限定义需缩减后重新导入。模板展开时检查取消，展开后的 URL、请求头合计和请求体分别最多 64 KiB。上游失败使用固定摘要，401/403 提示鉴权失败。上游正文和底层连接异常原文不进入诊断或转发响应。
  - HTTP 请求与 Edge WebSocket 使用覆盖连接、写入、响应头及响应体的总时限。HTTP 模板可在 20 秒以内指定更短时限，Edge 的 403 握手重试沿用首次请求的 20 秒预算。取消会关闭活动连接。
  - `EdgeV2Driver` 使用 Sec-MS-GEC v2 WebSocket 握手。`MsTranslatorDriver` 缓存令牌和区域，按声线的语言技能、角色和风格生成 SSML。取令牌、首次合成、401/403 刷新重试和最终音频解码共享 20 秒单句时限。两者的调音台和外部音调倍率上限均为 1.5 倍（范围 0.5～1.5 倍）。微软翻译的 SSML 音量为 0～100，超过 1 倍的增益在本地 PCM16 中按峰值限制。
  - `VolcTranslatorDriver` 读取 Base64 音频并按实际文件头解码。语速经 Sonic 调整，音量由 PCM16 按峰值限制增益以防止削波，调音台禁用音调。MuMu 已验证 1.5 倍语速、50% 音量和外部倍率叠加。
  - `CloudAiDriver` 按四个协议族处理请求。OpenAI Speech、智谱 GLM-TTS 和 OpenAI 兼容使用 `OPENAI_COMPAT`，可探测并合并远端音色。GLM-TTS 请求 WAV，上游语速范围为 0.5–2.0 倍，剩余倍率由本地 Sonic 补偿。阿里百炼 `DASHSCOPE` 接受 Base64 音频，内联音频为空或缺失时可使用独立校验的签名音频 URL。Gemini `GEMINI` 可返回带采样率的单声道 PCM16。Fish Audio `FISH_AUDIO` 以请求头传模型，音色 ID 对应可选的 `reference_id`。OpenAI 兼容预设允许留空 Key。云端主服务 Base URL 禁止查询参数。云端引擎在调音台禁用音调，音量使用防削波的 PCM16 增益。
  - `CloudKeyRing` 按引擎实例轮询 Key，支持换行或逗号分隔、注释与去重。遇到 401、403、429 或 5xx 时可切换到剩余 Key，请求与后续音频下载共享总时限和取消令牌。鉴权使用 Bearer 或 `x-goog-api-key` 请求头。云端诊断使用 Key 序号和固定错误摘要，`/voices` 仅返回声线资料。
  - 新建 Gemini 预设默认模型为 `gemini-3.8-flash-tts`，现有配置保留原模型。OpenAI Speech 沿用 `/v1/audio/speech`。OpenAI Speech、OpenAI 兼容和 Gemini 支持导演指令，智谱 GLM-TTS 隐藏该字段，请求也省略 `instructions`。填写 Key 时，Base URL 使用 HTTPS，`localhost`、`127.0.0.1`、`::1` 和 RFC 1918 私网地址可使用 HTTP。音色 ID 和显示名分别最多 160 和 120 UTF-8 字节，每个引擎最多 512 条音色，ID 和显示名合计最多 64 KiB。
- `TtsRuntimeHub.kt`
  - 试听、系统 `MultiTtsService` 与 `ForwardHttpServer` 共用合成路由。`resolveRuntimeSnapshot()` 可在后台冷启动时加载 Room 与 DataStore，进程内使用同一个存储实例发布的已提交快照。可用声线要求所属引擎已启用且驱动的 `unavailableReason` 为空。
  - 合成计划先分轨并分配角色和声线，再按该声线的包规则与全局规则整段替换，最后切句并过滤纯符号与空串。显式选定的可用声线按单声线合成。停用和失效角色回落默认对话声线，其次是旁白。含旁白的朗读要求可用旁白声线。
  - 系统 TTS 和 HTTP 转发共用 PCM16 归一化。接受 8000～96000 Hz、单声道或双声道的 PCM16。双声道逐帧取平均得到单声道，后续片段按首段的实际采样率线性重采样，分配前检查单片段输出最多 32 MiB。同采样率的完整单声道帧复用原始数据。
  - HTTP WAV 缓冲预留 44 字节 RIFF PCM16 头，逐段写入归一化 PCM，累计 PCM 上限为 32 MiB，完成时回填长度与采样格式。
  - `DialogueSplitter` 处理多行引号、缺尾和段首闭引号。跨请求续读时，若新开引号先于旧对白的闭引号出现，本段按正常分轨重新归属，旧角色的未闭合轮次不追加停顿。短引号有前置或后置归因时进入对话轨。`RoleRouter` 依次查找内联标记、相邻说话提示和双人记忆，前置归因取最接近引号的引导短语。遇第三位显式说话人、章节、长旁白、超时或切换档案时重置交替记忆。系统 TTS 按调用方 UID 隔离记忆。HTTP `/v2/forward` 可传 `session`（1～128 个字母、数字或 `-_.`）延续同一阅读会话，缺省按请求隔离。合成输出成功后提交仍有效的路由候选，取消、失败和过期并发结果均丢弃。
  - 开启发现和分轨时，系统 TTS 默认朗读与未传 `voice` 的 `/v2/forward` 请求在提交路由记忆后将原文放入 8 项队列，满时丢弃最早片段。`RoleDiscoveryTracker` 按档案保留最近 4,000 字符，累计新增至少 400 字符且距上次扫描至少 3 秒时用 `SpeakerExtractor` 查找出现两次及以上的说话人。过滤当前与全局档案已有主名、别名和本次运行内忽略的名字，每档案按出现次数保留最多 30 条。
  - 「自动添加新角色」在当前档案内从指定池不放回抽取可用声线。池 ID 为空或已删除时使用排序中首个有可用声线的池，无可抽声线的候选留在待确认清单。写入后递增 `roleRoutingRevision` 并记录 `RoleDiscovery` 日志。待确认候选点「加入」后即使修改主名，保存成功也会移除原候选，并在本次运行内按原名阻止重复发现和自动添加。
  - 本地快提与听书发现均识别「角色说：『对白』」等短动词归因。单字动词须紧接冒号与开引号，允许间隔空白，以过滤叙述里的普通用法。
  - 工坊可从 `VoiceStore.state` 订阅档案、角色、声音池和路由偏好。仓库提供档案和角色维护、声音池抽取与换声、本地快提和批量建角，以及原版 YAML 与 ZIP 的导入导出。演练台由 `TtsRuntimeHub` 创建临时会话并规划片段。
  - 角色与声音池导入限制文件及目标 YAML 解压大小为 16 MiB、单行 64 KiB、单字段 32 KiB，均按 UTF-8 计。角色规则展开后的累计文本另有 16 MiB 上限。单次最多 10,000 条，含池及成员或抽象规则展开条目。校验在 `VoiceStore` 写锁外完成，超限整批拒绝。导出保留旧声线字段并附 `nextSpeakerId`，精确 ID 失效时按唯一旧代号回退。摘要聚合未知模式、缺失和歧义等原因，正文可滚动。
  - `roles.yaml` 通过 `nextPoolId`、`nextPoolName` 恢复角色来源声音池，先匹配现有池 ID，再匹配名称。新版按池导出的角色保留整组别名，原版枚举式规则展开为字面名或别名，复杂正则按原因计入跳过摘要。`nextGender`、`nextSpeedMultiplier`、`nextVolumeMultiplier` 分别保留性别、语速和音量。有效倍率夹紧到 0.5～2.0，缺省或无效时使用 1.0，未识别的性别使用「未知」。
  - 角色编辑器以 50 ms 为步进调节 0–400 ms 句尾停顿。YAML 通过可选的 `nextTrailingPauseMs` 保留停顿，旧文件默认为 0 ms。系统 TTS、HTTP 转发和演练台在静音裁剪及单声道重采样后，仅为命中角色的已闭合对白轮次追加末句停顿。会话内跨请求延续的开放对白在闭合请求中追加停顿。
  - 本地快提与 AI 分析共用粘贴文本、TXT 和 EPUB 入口。本地快提选中 TXT 后分块扫描到文件末尾，合并候选与出现次数，编辑框最多预览开头 60,000 字。AI 取样、粘贴文本与 EPUB 沿用现有上限。TXT 支持 UTF-8、带 BOM 或符合保守特征的 UTF-16 LE/BE，以及 GB18030。EPUB 暂存至应用缓存，压缩文件上限为 128 MiB，读完、失败或取消后删除。前置校验通过后，原生 `java.util.zip.ZipFile` 定位 `META-INF/container.xml` 和 OPF，按书脊读取正文，章节索引无效时按章节路径自然排序。图片和字体等资源跳过解压，正文达 60,000 字即停止打开后续章节。
  - EPUB 用原生 `ZipFile` 读取 ZIP64，临时归档最多 128 MiB，中央目录最多 100,000 个条目。按 `container.xml`、OPF 和书脊读取正文，过滤不安全路径，跳过非正文资源。选中条目解压最多 2 MiB，元数据与正文累计最多 24 MiB，并校验压缩比与目标条目 CRC。OPF 清单与书脊合计最多 4,000 项，单条路径最多 1,024 个 UTF-8 字节，累计规范化路径最多 256 KiB。元数据解析禁用 DTD，读取达到字符上限即停止。
  - `RoleAiAnalyzer` 使用独立的 DataStore 配置 `aiRoleBaseUrl`、`aiRoleModel` 和 `aiRoleApiKeys`，支持从已安装的 OpenAI、智谱及兼容语音引擎复制地址和 Key。`RoleAiConfig.fromEngine()` 复制地址时剥离末尾的 `/audio/speech`，分析请求拼接 `/chat/completions` 时也做同样处理，兼容大小写、尾斜杠和首尾空白。从文件载入 AI 正文后，点击「开始 AI 分析」才向配置的服务发送文本。最多 10,000 字单片提交，更长正文取开篇和均匀采样的中段，最多 24,000 字、三片。单片与 Key 切换共用 45 秒时限。成功响应的主名、别名、性别或简介中若含配置中的任一 Key，整条候选在合并前丢弃。其他结果合并别名与性别并跳过档案已有角色，加入时可按男、女、未知分配声音池。
  - 提取草稿、配置编辑和候选列表由 ViewModel 随旋转保留。文件打开与读取、AI 请求、导入和导出支持取消。离开工坊页停止演练试听并取消待办任务。
  - `synthesizeChunk()` 使用声线所属包的引擎定义进行驱动查找。驱动声明需要网络或声线标为在线时检查活跃网络的 `NET_CAPABILITY_INTERNET`。无匹配驱动时提示缺少对应合成驱动或扩展插件。
  - `EngineHealthTracker` 按包和引擎代号记录网络合成故障及单调时钟截止时间。连续两次 429 或 5xx 触发 60 秒冷却，其他 HTTP 4xx 直接透出上游错误并跳过计数。网络或响应故障连续三次触发 15 秒冷却，请求快速返回提示并保留原声线选择。无效的上游协议响应和音频解码失败计入故障。取消、无网络和本地校验不计入故障。正常合成须通过音频验证才清除状态。配置测试可在冷却中试听，试听结果不更新正式引擎的状态。保存配置或点击「立即恢复」会清除引擎状态。覆盖导入提交或卸载后重置对应包的全部引擎代次和冷却，旧请求结果不再计入。
- `AudioPreviewPlayer.kt` & `ReplaceProcessor.kt`
  - `SynthesisAudio` 区分编码音频（MP3、WAV、OGG）与携带采样率和声道数的裸 PCM16。在线驱动通过 `PcmPipeline.tuneUpstream` 完成本地变速和防削波增益。系统 TTS、HTTP 和需要 PCM 的试听通过 `PcmPipeline.forPlayback` 完成静音裁剪、输出格式对齐和句尾停顿。标准 PCM16 WAV 直接解析并提取数据，其余编码音频按需交给 Android 解码。转换传递合成的取消令牌。平台解码循环检查取消、18 秒截止及输入结束后的空转次数，单片段 PCM 输出上限为 32 MiB。解码结束会释放平台资源。
  - 静音检测按所有声道均不超过振幅 `512` 的帧判定，首尾各最多保留 40 毫秒，160 毫秒及以上的内部静音压缩至原时长约四分之一并至少保留 60 毫秒。全静音保留最多 10 毫秒。无完整帧时补一帧静音，关闭检测时保留原始完整帧。
  - `ReplaceProcessor` 为每段声线按添加顺序应用所属包规则及全局规则，跳过停用的分组和规则。全局规则在原词与正则标记均相同的情况下覆盖随包规则。卸载包会删除属于该包的规则。
  - 正则使用 `com.github.florianingerl.util:regex:1.1.11`，匹配器直接读取带预算的 `CharSequence`，每 256 步检查取消和耗时，到 150 毫秒或约 50 万步时停止。单段替换结果上限为原长 4 倍与 8192 字符中的较大值。语法不支持、引擎异常和熔断均在预览中提示，朗读记录原因并跳过失败规则。取消仍可中断处理。
- 列表快捷试听与调音台共用默认文本。试听 LRU 最多保存 24 项和 15 MiB。键包含声线、包版本、引擎有效配置、调音、风格、替换切句后的文本及静音开关。音频完整播放后入缓存，覆盖或卸载包时清理失效版本。

### 2.4 系统服务与 HTTP 转发（`app/.../service/` & `MultiTtsApplication.kt`）

- `MultiTtsApplication.kt`：进程冷启动即初始化 `TtsRuntimeHub` 运行上下文
- `MultiTtsService.kt`
  - `TextToSpeechService` 解析运行快照后按帧对齐推送 PCM 给系统或阅读 App。全文过滤时输出 10 毫秒静音后结束。在线网络不可用时返回 Android `ERROR_NETWORK`，有可读文本但无可用声线时返回 `ERROR_NOT_INSTALLED_YET`。
  - 服务在合成开始时记录 `SynthesisRequest.callerUid`。`onStop()` 取消当前合成并清除该 UID 的角色交替和未闭合引号记忆，已生成的旧预览无法写回。正常顺序合成继续复用同一 UID 的记忆。合成线程在保活锁外执行 `start()`、`error()` 与 `done()`。启动成功、全部推流完成且未取消后才调用 `done()`。未取消时的推流失败报告 `ERROR_OUTPUT`，`start()` 失败时结束推流。关闭本地配置优先时，系统语速和音调以 100 为 1.0 倍，与单声线调音相乘并约束结果。开启本地配置优先时忽略传入的声线和调音。
  - WakeLock 开启时对请求续期 20 分钟。最后一个请求结束后空闲 105 秒释放，有新请求即取消空闲计时。关闭设置或销毁服务时立即释放。通知保活检查应用通知总开关、Android 13 起的通知权限及 Android 8.0 起已建立的 `multitts_tts_keepalive` 通知渠道。渠道被关闭时提示在系统设置中开启「系统 TTS 朗读」通知类别。页面恢复时重新检查通知可用性。通知 `8775` 合成与句间均显示「关闭保活」，点击立即撤通知并保存 `notifyKeepAlive = false`。设置关闭、服务销毁或空闲达到 12 分钟也会撤下通知。
- `TtsSettingsActivity.kt` 和 `MultiTtsService` 按启用、驱动可用声线的实际 locale 动态宣告语言。空库返回 `CHECK_VOICE_DATA_FAIL`，不在可用声线集合中的语种返回 `LANG_NOT_SUPPORTED`。合成请求未匹配显式声线时走本地旁白和对话选择，支持中英混排。
- `MainActivity` 使用 `singleTop`，在创建和收到新 Intent 时暂存系统入口，等到本地状态加载完成后处理。`INSTALL_TTS_DATA` 切到声音首页并弹出导入入口，`CONFIGURE_ENGINE` 切到声音首页并在空库时弹出导入入口。
- `RuntimeLog` 在进程中保留最近 160 条运行日志。系统 TTS 和 HTTP 转发的外层请求及失败日志以字数记录正文。试听和驱动切片可记录最长 50 个 Unicode 码点的单行摘要，云端驱动先脱敏已配置的 API Key。切片成功日志包含声线、上游 `speed` 和本地合成倍率。单条消息超过 500 字符时截断并附标记。错误条目先写失败场景、`[异常类型]` 和简短原因，再附上下文。统一入口从异常链提取诊断并将原始完整堆栈写入 Android logcat。
- `ForwardForegroundService.kt`
  - 独立前台保活服务（`mediaPlayback`）。提升前台成功后再启动 `ForwardHttpServer`，只响应本次启动代际的错误。前台启动失败时回传错误并停止服务。
- `ForwardHttpServer.kt`
  - 轻量本地 HTTP 服务，默认绑定 `127.0.0.1:8774`，监听日志记录实际端口。启动时清理上次错误并推进代际，以 `stateFlow` 回传运行状态和本次启动失败场景及原因。接入后读头总时限为 3 秒，停服会关闭仍在读头的连接。
  - `/forward` 和 `/v2/forward` 共用 3 个合成工作线程和 10 项等待队列。同一个有效会话的默认朗读按入队顺序处理，前一段输出并提交记忆后再开始下一段合成。队列已满或等待达到 30 秒时返回 `503`。调度器跟踪排队超时，有活动请求时检测断连，空闲时停止轮询。独立的写入截止任务在回包达到 30 秒时关闭连接并释放工作线程。监听到 TCP 重置等读取错误时，取消排队或在途请求。读到 EOF 时保留写端，使半关闭客户端仍能接收完整 WAV。停服同步摘除本代状态，在后台取消请求并关闭连接。`/voices`、`/legado` 等轻量路由独立处理。
  - 提供 GET 接口 `/voices`（原版 `success/data/catalog` 分组格式）、`/legado`（生成阅读 HTTP TTS 导入配置）、`/forward`（Next 兼容接口，外部调音按 `0..100` 解析，50 对应 1.0 倍）和 `/v2/forward`（`speed`、`volume`、`pitch` 使用浮点倍率）。两版转发均返回 `audio/x-wav`，讯飞忽略 `pitch`。
  - `/v2/forward` 明确传入 `voice` 时，先精确匹配声线 ID，再匹配唯一已启用的代码或名称。未知或空声线返回 `404`，停用、不可用或别名歧义返回 `422`。省略 `voice` 时使用默认旁白。
  - `/legado` 导出的 `concurrentRate = "250"`，下发 `/v2/forward?legadoSpeed={{speakSpeed}}&text={{java.encodeURI(speakText)}}`。Legado 的 HTTP 朗读调用没有传入书籍对象，默认模板使用独立请求记忆。其他客户端可为每本书显式传入不同的 `session` 以续接对白。已有旧朗读源可重新导入来更新模板。服务端将原始 `speakSpeed` 除以 10。旧版源的 `speed={{speakSpeed/10}}` 仍可使用。关闭本地优先时，外部倍率与每条声线的本地调音相乘，省略参数时沿用本地值。开启时使用本地调音，旧版 `/forward` 也使用本地声线。阅读 3.26.112122 可按源 URL、语速和原文复用本地朗读音频，重新导入新模板可避开旧模板的缓存。切换本地优先后，已缓存的段落需在阅读清理朗读缓存或用未播放的段落验证。
  - 两版转发均使用运行快照中的句长和静音检测设置。请求文本全部过滤时返回 `200 audio/x-wav`，含 10 毫秒静音，未选旁白也可返回。`/voices` 仅列出可用声线，无候选时返回 `count: 0` 和空 `catalog`。有可读文本时，缺少可用旁白返回 `409 请先选择旁白声线`，显式请求匹配的声线不可用时返回 `422`，在线网络不可用返回 `503`。启用防休眠时入队即续期 WakeLock，空闲 105 秒、关闭设置或停止转发时释放。

阶段 2 的引导与引擎页用 `TtsRuntimeHub.inspectDriver` 和 `isVoiceAvailable` 判断声线可用性。包级驱动配置与联网需求由 `TtsEngineDriver.readiness` 提供。云端表单使用 `CloudEngineDraft` 的字段错误与 `validationError`，角色演练使用 `SynthesisChunk.trailingPauseMs`。阅读接入继续消费 `ForwardHttpServer.stateFlow` 和 `/legado`。

### 2.5 Jetpack Compose 前端（`app/.../ui/`）

- 桌面图标位于 `res/mipmap-*`。Android 12+ 由系统 Splash Screen 展示高清发光声波与蓝色斜杠，浅色和深色模式均使用 `#060606` 背景。首页就绪后与启动画面渐隐同步入场，默认时长 400 毫秒，遵循系统动画缩放设置。
- `MultiTtsApp.kt` 负责根主题、四 Tab 导航、各页滚动状态、调音台、ZIP 文件选择器和顶层提示。导入中显示居中「正在导入…」浮层和旋转进度，阻止重复操作。出现重名时切换为冲突窗，界面重建时可从 `VoiceStore` 恢复。
- 根主题覆盖加载、失败重试和主界面。配置就绪前跟随系统深浅色，就绪后应用已保存的主题。调音台进退场使用浅色状态栏图标。
- 声音、工坊、引擎和设置共用 `FintechTopBar`。顶栏和标题槽最小高度为 56 dp 和 36 dp，可随系统字号增高。标题带无障碍标题语义，声音页可切换动态标题和搜索框。语义色与离散 Token 见 [UI 设计系统速查](ui-design-system.md)。
- `screens/VoicesScreen.kt` & `screens/VoiceListRow.kt`：
  - `VoiceOnboarding` 在空库提供语音包导入和云端引擎新建入口。第 2 步列出可用旁白声线并复用行内试听。当前声线不可用或没有可用声线时，弹窗提供「前往引擎页」。
  - `ReadingIntegration.kt` 为首页与设置共用接入动作。HTTP 转发就绪后尝试打开阅读，无法打开时复制 `http://127.0.0.1:8774/legado`。引导第 3 步打开接入选项即完成，实际导入仍在阅读中确认。可从「设置 → 帮助与关于 → 接入引导」重新开始。接入反馈与 `RuntimeLogExportActions` 的导出反馈共用全局 `SnackbarHost`。
  - 安装多个语音包时，分类栏上方按包的持久化顺序显示「全部来源」及各包名称，按 `packId` 筛选声线。来源可与分类（`全部 / 女声 / 男声 / 多风格`）及关键词搜索叠加。卸载选中的包后回到「全部来源」。只剩一包时隐藏来源栏。
  - 返回键优先处理调音台和弹窗。在有声线的声音页搜索时，返回键清空关键字并收起搜索栏。卸光声线时自动清理搜索状态。有启用引擎的声线但筛选无结果时，「重置筛选」会清空关键词并恢复全部分类与全部来源。已导入声线且所属引擎均关闭时，首页提示并提供「前往引擎页」。
  - 声音首页固定使用旁白、对话双卡。分轨开启且未单独选对话声线时，右卡显示「跟随旁白」。在设置中关闭分轨后，右卡显示「分轨已关闭」，对话选择会保留。声线菜单与调音台跟随分轨状态。`DeckCollapseState` 统一把手、列表边缘和短列表手势，常规上滑列表保留双卡。调音台支持重置默认参数及从面板顶部下拉关闭。
  - 默认取消置顶后回到普通顺序。开启「取消置顶后暂留上方」时采用已置顶、暂留、普通声线三段顺序，关闭时清空暂留行。`VoiceListRow` 展示声线名称、说明、驱动状态和操作菜单，可进入调音详情。缺驱动的声线仍显示在列表中，为其绑定旁白或对话时提示先安装驱动或插件。
- 工坊「声音池」可一键创建默认男女声池，并在列表查看启用成员数和打开编辑。「角色分配」可新建并选用作品档案，手动建立角色后直接选声线或从池抽签，池绑定角色可用「换一条」重新抽取。
  - 空档案直接显示「提取与 AI 分析角色」和「新建角色」。AI 开始按钮上方显示当前模型和最多 2.4 万字的采样上限。`RoleValidator` 为手动建角、AI 分析、本地快提和导入提供主名、控制字符及最多 30 个别名的校验。
- 「多角色演练台」以绿色旁白、靛色角色名和中性色默认对话胶囊标记归属，列出声线、语速和音量，支持连续试听与停止。停用角色所用引擎或卸载其语音包后，角色与原声线名称继续显示，并分别标出「引擎停用」和「声线失效」。
- 工坊「替换规则」支持新建、折叠、停用、改名和删除分组。删组时规则移至「未分组」。列表固定按添加顺序展示，可搜索名称、原词和替换内容。新增和编辑弹窗从 DataStore 回填上次保存的测试文本，单条预览与组合转换均在 150 毫秒防抖后于后台运行。预置模板将规则和例句填入新增弹窗。组合试听使用整段转换结果直接切句，由当前旁白合成。
  - 预置模板库卡片限高。列表通过 `FintechScrollList` 支持边缘回弹，标题和底部关闭按钮固定在列表外。
  - 单条测试和组合测试输入均限制为 4000 字符，弹窗保存状态时按字段上限截断超长测试文本及规则、分组草稿。
- 规则导入导出使用系统文件选择器。规则名称、原词或正则、替换内容和分组名分别限制为 200、4000、4000 和 80 字符，编辑保存和导入共用校验。独立规则与随语音包导入的规则缺省名称时，从原词或正则生成最多 200 字符的名称。规则 YAML 严格按 UTF-8 解码，`activate` 必须是合法布尔值。ZIP 限 256 个条目和 16 MiB 压缩文件。`ZipEntryUtils` 检查路径，仅解压目标 YAML，全部目标规则 YAML 合计最多 8 MiB。导出的 `replacement.zip` 根目录只有原版格式的 `replaces.yaml`，只包含全局规则，整组关闭的规则导出为停用。
  - 旧格式 `name` / `value` 中的 `name` 同时提供原词或正则与显示名称。显示名称截为最多 200 字符，原词或正则仍按 4000 字符的上限校验。
  - 导入预览先去除包内完全重复项，再将每条规则按分组名、原词与正则标记匹配全局规则。名称、替换内容及有效启用状态一致的条目跳过，同一键下存在差异的条目进入冲突区。对比卡显示当前与导入后的名称、替换内容及启用状态，并标出启用状态变化。有语法错误的导入项按停用状态展示和存储。
  - 导入预览卡片与模板库共用 85% 屏幕高度上限。标题、统计和底部操作固定在列表外，规则与冲突列表通过 `FintechScrollList` 支持边缘弹性滚动。
  - 预览按「已跳过／无法导入」「冲突项」「新增项」顺序展示有内容的折叠区。首区默认收起，冲突默认展开且不勾选，新增默认展开且全勾。两区分别提供全选、取消全选和反选，点击整行或行尾复选框切换选中状态。同一条本地规则最多勾选一个导入版本。
  - 顶部摘要随勾选更新新增、覆盖数量及涉及的真实分组。零条选中时禁用确认按钮，勾选覆盖时先二次确认，返回预览保留勾选。导入事务重新比对本地状态，只应用仍符合预览的选中项，并汇总实际新增、覆盖和跳过数量。
- `screens/EnginesScreen.kt`：按持久化顺序展示已安装的包和声线数，按声线类型显示独立的「在线」「离线」标签。包卡手柄可直接拖动，松手保存顺序并同步到来源栏。`⋮` 或长按包名可重命名和卸载。重命名会清理首尾空白并校验空名与重名。引擎行显示驱动就绪和登录需求，支持切换启用状态和展开离线项详情。顶部仅在存在离线引擎时显示离线就绪数，网络引擎分组使用「在线语音引擎」和「自定义网络引擎」。
  - 顶部提供「+ 导入包」与「+ 云端引擎」。引擎分组依次为云端 AI、在线语音、自定义网络和离线插件。云端托管包在云端分组内管理，冷却中的网络引擎行显示倒计时、失败原因、「查看运行日志」及「立即恢复」。同代号共存时，开关标注受影响的语音包数。
  - 云端和自定义网络编辑草稿随 ViewModel 跨 Activity 重建保留，保存成功、取消或目标移除后清理。云端提交错误固定显示于底部操作栏上方，并标记对应输入框。
  - `CloudEngineDialog` 支持预设配置、API Key 显隐、音色增删和勾选合并远端音色。API Key 隐藏时禁用复制和剪切。草稿首条音色可一键试听或取消，已有引擎支持改名、排序及二次确认删除。
  - 点击自定义网络引擎可编辑请求模板、Headers JSON 和备注。测试使用未保存的配置和首条声线，试听后显示耗时或错误。保存后刷新快照并清理该引擎的试听缓存。
  - 调音台独立保存每组扩展选项。微软翻译声线的「语言技能」可选择并持久化，试听使用当前选择。导入语音包时保留声线声明的默认风格，有默认风格时「重置默认」同时恢复风格与倍率，其余声线显示「重置倍率」。
- `screens/SettingsScreen.kt` 提供转发、Legado、系统 TTS、分轨、本地配置优先、句长、静音检测、保活、电池优化、外观和日志设置。「取消置顶后暂留上方」归入「声音列表」。分轨设置描述引号内对话与旁白声线的区分，本地配置优先设置说明开启后以应用调音台为准、关闭后外部倍率与本地调音相乘。
  - 工坊「角色分配」在档案卡下提供角色设置，集中配置发现、自动添加、选声池、独白过滤和双人对话记忆。关闭自动添加时保留待确认候选，可查看出现次数、打开预填主名的编辑器或忽略候选。
- `DampedLogsSheet` 通过公共 `DragHandle` 展开、收起和下滑关闭，进退场使用遮罩淡入淡出及阻尼滑动。收起时有内容的日志区占屏幕可用高度的 44%。日志行按住时高亮，长按复制时间、级别、标签和消息。「清空」经 `FluidCardDialog` 确认后执行。「导出」通过 `ActionMenu` 分享或以系统文件选择器保存 UTF-8 日志快照，内容按界面顺序排列，含三行基础诊断信息。分享使用仅映射 `cache/logs/` 的 `FileProvider`，本地保存使用 `CreateDocument("text/plain")`，两种方式均无需存储权限。
- `components/` 与 `theme/Theme.kt`、`theme/DesignTokens.kt`
  - `SearchField` 和 `IosSwitch` 使用 `ControlSize`。替换规则使用 42 dp 搜索框和 37 × 22 dp 的紧凑开关。声音顶栏搜索为 36 dp，常规开关轨道为 46 × 27 dp。两档开关都提供 48 × 48 dp 热区，引擎开关按状态标注启用或停用。
  - `FintechSectionCard` 统一设置四组、引擎分组和工坊两组的标题、计数、20 dp 卡面、分割线和首尾按压形状。已安装语音包复用卡面。引擎和设置顶部复用 `FintechHeroCard` 以及半透明按钮。
  - 表单用 `FintechTextField`，句长和调音参数用 `FintechSlider`。导入预览用带动效的 `FintechCheckbox`，引导与空态操作使用 `FintechButton`。
  - 工坊长弹窗在可用高度不超过 500 dp 或输入法打开时使用完整可用高度，并缩小纵向留白。提取模式切换与演练输入随中部内容滚动，错误提示和底部操作固定。
  - 替换分组、替换规则、声音列表和已安装语音包共用 `RowActionMenu`。行尾按钮保留 30 dp 视觉区，声线试听保留 32 dp 视觉区，两者的点击热区均为 44 dp。菜单与分组选择器共用 `ActionMenu` 的 16 dp 圆角、主题描边、阴影和展开动效。
  - 工坊三个 Tab 的顶栏使用标准 `CircleIconButton` 与 `WideMenuWidth` 菜单。`ActionMenu` 优先从锚点下方展开，下方空间不足且上方可容纳时改为向上展开。点击卡片外围阴影会关闭菜单，点击卡内留白会保留菜单。
  - 极夜卡片、弹窗、菜单和抽屉使用较清晰的 `cardBorder` 细线，按压默认使用主题 `pressOverlay`。调音台角色和试听不可用状态使用成组的主题前景与背景色。工坊的角色、声音池列表共用 Tab 入场时间，底栏和分段控件提供选中语义。
  - 头像按实际位图分配字节计入 8 MiB LRU，覆盖或卸载包时主动清理失效版本。头像从导入包资源或旧版 `files/voice/` 读取。组件还提供调音详情页、日志弹窗、按压反馈、入场动画和越界阻尼。
  - `FintechScrollList` 组合弹性越界、惰性列表和可选右侧滚动条，用于四个主页面、替换规则、模板库、导入预览、日志和引导声线选择。开启滚动条的长列表可沿右侧边缘拖拽快滑，停止后约一秒淡出。滑块按可见项索引估算位置。声音页将越界与短列表拖动回调透传给双卡折叠逻辑。
  - 主列表和运行日志传入左右各 20 dp 的目标边距，组件在启用滚动条时自动扣除右侧 12 dp 通道。模板库和导入预览传入左右各 12 dp，引导声线列表关闭滚动条并传入左右各 8 dp。
  - 浅色与极夜深色主题统一使用蓝色表示在线、绿色表示离线。顶部声线卡在驱动状态不可用时显示灰点与「不可用」，引擎恢复后沿用原选择。调音台顶部显示可读语言和「在线」或「离线」。设置页将文字标签传给 `IosSwitch`，开关语义包含名称、角色和状态，并保留弹性按压反馈。
  - `FluidCardDialog.kt` 提供浅色和深色主题共用的 26 dp 圆角浮层。短文案双键用 `FluidCardActions` 左取消右确认。重复包处理和一键接入阅读的长选项保持竖排，主推操作置顶。弹窗图标与表单光标使用 `brandAccent`。导入中再次点击入口会提示「正在导入语音包，请稍候…」。

---

## 3. 当前已接线 vs 占位边界对照

| 能力模块 | 当前真实状态 | 说明 |
|---|---|---|
| 「声音」主页、筛选、三段置顶、调音详情 | **已贯通本地闭环** | 调音台按驱动能力禁用音调。试听采用界面当前值，松手单条持久化 |
| 空库与三步引导 | **已贯通** | ZIP 导入、搜索重选默认声线、自动开启转发并唤起 Legado、跳转系统 TTS 设置 |
| `.zip` 语音包导入、在线试听与朗读 | **已贯通** | MuMu 已试听思必驰、EdgeTTS、微软翻译、火山翻译和讯飞配音。导入冲突可覆盖、共存或取消，共存包使用独立目录 |
| 无对应驱动的外包 | **可管理** | IssTTS 可导入、筛选和卸载。列表和引擎页标注未装驱动，试听提示原因 |
| 合成取消、混合 PCM16、HTTP 排队 | **已接线** | HTTP 并发 3 路，另有 10 项等待队列，断连可取消排队或在途请求。输出统一为首段采样率的单声道 |
| 「配音工坊」角色与声音池管理 | **已贯通** | MuMu 已验证建池、建档、建角、抽签换声及分轨试听。`/v2/forward` 返回双角色音频并记录命中，停用或卸载后保留角色并回落默认对话声线 |
| 「引擎」页自定义网络引擎编辑 | **已接线** | 支持请求模板、请求头和备注编辑、草稿试听与保存。绑定离线插件和 WebView 登录仍显示提示 |
| 云端 AI 引擎与在线健康状态 | **已贯通** | MuMu 使用本机测试桩验证了草稿试听、音色管理、声音页和 `/v2/forward`，以及进入冷却和手动恢复 |
| 本地配置优先、添至阅读 | **已接线** | 本地配置优先忽略调用方指定声线及调音参数，添至阅读自动开服。无阅读 App 时复制 `/legado` 的 HTTP 配置地址 |
| WakeLock、通知保活、电池优化 | **已接线** | WakeLock 空闲 105 秒释放。系统 TTS 通知 `8775` 句间保留并可从通知关闭。设置页可进入系统电池优化授权 |
| 标点过滤、句长限制、静音检测和在线网络检查 | **已接线** | 试听、系统 TTS 和 HTTP 转发共用文本预处理与在线检查，按设置压缩解码 PCM。标点过滤与在线检查默认生效 |

---

## 4. 本机环境、构建与发布步骤

### 4.1 关键环境变量与工具路径

- JDK 21 由 `JAVA_HOME` 或 `PATH` 指定。
- Android SDK 优先读取 `ANDROID_HOME` 或 `ANDROID_SDK_ROOT`，其次查找 `<repo-root>/.android-sdk/` 和 `%LOCALAPPDATA%/Android/Sdk/`。
- `ANDROID_USER_HOME` 和 `GRADLE_USER_HOME` 允许自定义。未设置时优先使用仓库根目录下已有的 `.android-home/` 和 `.gradle-home/`。
- 通过 `-GradlePath` 指定 Gradle 8.11.1。默认查找 `<repo-root>/.gradle-dist/gradle-8.11.1/bin/gradle.bat`，随后查找 `PATH`。
- 构建和 UI 巡检脚本支持 `-AdbPath` 或 `MULTITTS_ADB_PATH`。未指定时查找 Android SDK 的 `platform-tools/adb.exe` 和 `PATH`。设备默认使用 `127.0.0.1:16384`，可用 `-Device` 覆盖。

### 4.2 构建、安装与查看日志

在仓库根目录运行 [run_mumu.ps1](../MultiTTS-Next/run_mumu.ps1)，构建 Debug APK、安装到已启动的 MuMu 实例并打开应用。可加 `-SkipInstall` 仅构建。

```powershell
./MultiTTS-Next/run_mumu.ps1

# 查看构建与安装结果日志
Get-Content -Encoding utf8 ./MultiTTS-Next/build_out.log -Tail 40
```

APK 输出位置：`MultiTTS-Next\app\build\outputs\apk\debug\app-debug.apk`。

Release 签名配置读取仓库外的 `~/.android/multitts-next-signing.properties`（Windows 下为 `%USERPROFILE%\.android\multitts-next-signing.properties`）。属性名为 `storeFile`、`storePassword`、`keyAlias` 和 `keyPassword`。相对 `storeFile` 路径从属性文件所在目录解析，签名文件也放在仓库外。缺少属性文件时仍可正常构建 Debug。

执行 `:app:assembleRelease` 生成已启用 R8 与资源裁剪的 Release APK。配置签名后，输出为 `MultiTTS-Next\app\build\outputs\apk\release\app-release.apk`。

### 4.3 UI 门禁与 MuMu 巡检

在仓库根目录用 PowerShell 7 执行以下命令。`-RunUnitTests` 同时运行 `:core:model:test` 和 `:app:testDebugUnitTest`。`UiDesignSystemGuardTest` 检查四项约定：根主题作用域、语义色、原生控件封装和缩放 Token。组件内部常规的 `.dp`、`.sp`、`spring` 与 `tween` 可直接使用。

`VoiceDatabaseTest` 验证 Room v1 建库、核心表读写及旧 v5 数据库重建。`RoleWorkshopTest` 验证旧代号回退、展开预算、YAML 兼容及复杂正则跳过计数，`RoleRoutingTest` 验证闭合轮次末句停顿及跨请求开放对白。`PackYamlOnlineTest` 验证同包多份配置中有效 HTTP 模板的选择。`OnlineDriversTest` 验证裁剪及重采样后的 WAV 长度，`AudioFormatsTest` 验证 PCM 帧格式及字节上限。`VoiceImportStorageTest` 还覆盖导包解锁后的并发读写与取消清理，`PreviewPlayerTest` 覆盖试听与演练台状态，`AppSettings` 回归覆盖 `autoStartForward` 和内存路由版本。

`EpubTextExtractorTest` 覆盖书脊顺序、路径降级、标记清洗、ZIP 与 OPF 上限，以及晚到元数据和大体积非文本资源共存时的提前截断。`RoleAiAnalyzerTest` 用本地 HTTP 桩覆盖 OpenAI 请求格式、鉴权轮询、错误脱敏、成功响应 Key 回显拦截、取消、采样合并及隐藏态 Key 保护。`VoiceImportStorageTest` 校验独立配置持久化、云端引擎保存期间的并发偏好更新、别名入库、通用池轮抽及发现候选改名保存后避免重复自动添加。`UiDesignSystemGuardTest` 检查根主题作用域、语义色、原生控件与缩放 Token。

`RoleDiscoveryTrackerTest` 覆盖默认关闭、窗口与节流、频次过滤、档案隔离、忽略、角色变更、丢弃旧片段和合成提交边界。`VoiceImportStorageTest` 覆盖自动入表、池回退、路由版本，以及 HTTP 默认朗读、显式声线、旧版转发和关闭分轨的作用域。

```powershell
./MultiTTS-Next/run_mumu.ps1 -RunUnitTests
./MultiTTS-Next/verify_ui_alignment.ps1
```

巡检连接当前 MuMu 实例 `127.0.0.1:16384`，要求应用主界面可操作。逐页打印标题与列表 `bounds`、列表距底栏的像素间隔及 PASS / FAIL，双主题四联图保存到 `scratch/`。主题和 Tab 在巡检结束时恢复。规范与阈值见 [UI 设计系统速查](ui-design-system.md#自动化验收)。

### 4.4 Git 提交与远程推送

在仓库根目录使用 `git remote get-url origin` 查看当前远程地址。网络需要代理时，使用当前环境的 Git 代理配置。
