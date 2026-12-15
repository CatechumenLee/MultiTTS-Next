# MultiTTS 逆向分析报告

样本：`MultiTTS.apk`（151,736,991 字节）
SHA256：`D3F7736B1BF162829677C0772A344696F8F5940E99F45879AA5E26070D0416AF`
分析时间：2026-12-04　分析环境：本地隔离（无设备，静态 + 资源 + 重建验证）

---

## 一、样本身份

| 项 | 值 |
|---|---|
| 包名 | `org.nobody.multitts` |
| 版本 | 1.8.3 (versionCode 84) |
| minSdk / targetSdk / compileSdk | 21 / 35 / 35 |
| 作者代号 | `nobody`（Application 类 `org.nobody.multitts.AppContext`） |
| 官方渠道 | `https://t.me/MultiTTS_`（MainActivity 内硬编码拼接） |
| 签名 | 自签名证书 CN=SHA1 `E7:0C:4C:30:69:A8:60:F2:A9:EC:48:C3:40:43:8E:A3:8F:04:62:E0`，有效期 2023-02-03 → 2048-01-28，SHA256withRSA 2048 |
| 加固 | **无**。无 360/梆梆/腾讯乐固/爱加密壳，classes.dex 直接可读 |
| 组件构成 | 3 个 dex（6191 + 4385 类），1317 个 zip 条目，73 个 arm64-v8a so，971 个 res 资源 |

**结论：这是一个典型的「单作者 + 多厂商 TTS SDK 拼装」的应用**，没有商业壳，也没有服务端账号体系。反编译、改资源、重打包、重签名这条链完全通畅（本报告已实测跑通一遍）。

---

## 二、架构拆解

### 2.1 应用自有代码（自己写的部分）

`org.nobody.multitts` 只有 **79 个 java 文件 / 约 973 KB**，其余 7.5k 个类全是三方库。自有代码分六块：

1. **TTS 引擎服务**：`service/TTSService.java`（23 KB，标准 `TextToSpeechService` 实现）、`service/ForwardService.java`（HTTP 转发）、`service/QuickHttpTileService.java`（下拉快捷开关）
2. **数据层**：`db/AppDatabase`（Room），表 `engine` / `speaker` / `VoicePair`，字段见 `tts/speaker/Speaker.java`（id/code/name/group/param/extendUI/gender/locale/speed/volume/pitch/sampleRate/type）
3. **文本处理**：`tts/role/`（角色识别 + 声音池）、`tts/replace/`（正则替换规则）、`tts/jni/`（Ner / Ngr / RNNoise / Speex 四个 JNI 桥）
4. **HTTP 引擎插件**：`plugin/httptts/`（RuleAnalyzer 25 KB，实现 `{{voiceCode}}` `{{speakText}}` 这类模板求值 + 自写 JSON 反序列化）
5. **UI**：MainActivity 45 KB、SettingActivity 80 KB（被 R8 拆成一堆 `ui/setting/a~z` 单方法监听器）、若干 Activity
6. **配置单例**：`p179z6/a.java`（`a.f18631a0` 全局偏好，50+ 个 config_* 键）

### 2.2 内置引擎（`Q6/c.java` 的 switch 分发）

按引擎 type 字符串分发，共支持：

`guagua` `azure` `mstrans` `edgetts` `peiyinya` `doubao` `espeak` `google` `namiai` `system` `bdetts`（混淆串）→ 另有 legacy 类的 `vcstts`/`sougou`/`xfpeiyin`/`msctts`/`bdotts`。

对应 so 库大致来源：

- **微软**：`libMicrosoft.CognitiveServices.Speech.*`（15 个）+ `libNuanceVocalizer.so`
- **百度**：`libbd_etts.so` / `libbd_ettm.so` / `libbd_ettf.so`
- **字节**：`libspeechengine.so`(22 MB) / `libtts-offline.so` / `libbl_vcs.so` / TTNet-Cronet
- **搜狗**：`libsgtts.so` / `libsgsplit.so` / `libsgproxy_lib.so`
- **思必驰/云知声系**：`libaisound.so` / `libevalite_uapi.so` / `libiss*.so` / `libidas.so`
- **CereProc**：`libcerevoice_eng.so`；**Google**：`libgoogle_speech_sbg_tts_jni.so`(39 MB)
- **本地神经网络**：`libonnxruntime.so` + `libsherpa-onnx-jni.so` + `libxtts.so`(21 MB) + `assets/model/*.onnx`（中文 NER 9.6 MB + NGR 19.9 MB）

> 这也是 **151 MB 体积** 的根因：73 个 so 全部只打 arm64-v8a，没做 ABI 拆分，也没有动态下发。

### 2.3 本地 HTTP 转发服务（`0.0.0.0:8774`）

`G6/b.java` 里的 NanoHTTPD 风格服务，路由只有四个：

- `/forward`：GET，参数 `text` `speed` `volume` `pitch` `voice`
- `/voices`：GET，返回所有发音人 JSON
- `/log`：GET，读日志文件
- `/legado`：GET，给「阅读」App 用的 httpTTS 源（配置里直接 `legado://import/httpTTS?src=http://localhost:8774/legado`）

**注意：绑定的是 0.0.0.0 而不是 127.0.0.1**，同网段任何人都能拉这个接口并消耗本机合成。这是后续改动清单里值得处理的点。

### 2.4 账号/登录的真实用途（容易误判的地方）

`LoginActivity` 会弹 WebView 让用户登录，看起来像账号体系，但读代码后确认它是 **「给第三方 HTTP 引擎做 cookie 提取」的通用登录器**：

- 入口在 `O3/ViewOnClickListenerC0108a.java:89`，触发条件是引擎的 `param` JSON 里有 `loginUrl` 字段，且该字段为空时提示 `msg_require_login_url`
- 登录成功后 `CookieManager.getCookie()` → 按引擎配置的 `cookies.<name>` 映射取值 → 打包成 JSON 回传给引擎
- 没有服务端校验，没有授权码，没有到期时间，没有设备指纹绑定

**所以：这个版本里不存在激活码 / VIP / 付费墙 / 试用期，也没有任何「作者服务器」**。全局硬编码的外网域名只有这些，且都是各家 TTS/翻译服务的公开 API：

`speech.platform.bing.com`、`dev.microsofttranslator.com`、`southeastasia.api.speech.microsoft.com`、`peiyin.xunfei.cn`、`translate.volcengine.com`、`www.doubao.com`、`bot.n.cn`、`pysq.shipook.com`、`translate.google.com`、`t.me`。

想「去掉登录」「破解授权」的活儿，在这份样本上是空转——**没有可破的对象**。

---

## 三、防护与隐私评估

| 项目 | 结果 |
|---|---|
| 加固壳 | 无 |
| 签名校验 / 完整性自检 | **无**（全代码搜不到 `GET_SIGNATURES`、`checkSignatures` 的业务调用；`K3/e.java` 里的 `signatures` 是 chromium/TTNet 内部用的） |
| 反调试 / 反 Frida / ptrace | 无 |
| 模拟器检测 | 无 |
| root 检测 | 无 |
| 字符串混淆 | **有**，自写 XOR：`c.l(byte[] data, byte[] key)`（`p098o0/c.java:l()`），约 8400 处调用，全部可离线还原（本报告已全量还原为 `deobf/`） |
| 遥测/统计 | 无 Firebase/Crashlytics/友盟/Bugly 上报。但**带了字节跳动 TTNet/Cronet 全套**（252 文件）+ `com.ss.ugc.effectplatform`，会向字节侧发网络探测与设备信息（`getDeviceId`/`getPackageInfo`） |
| 敏感权限 | `MANAGE_EXTERNAL_STORAGE`（全盘文件）、`RECORD_AUDIO`（录音）、vivo 私有 `com.vivo.aiengine.permission.*` |
| 明文流量 | `usesCleartextTraffic="true"`，且配了 `network_security_config` |
| 崩溃日志 | 落 `getExternalFilesDir("log")`，崩溃时复制到剪贴板（自己实现，无上报） |
| 自更新 | 无自动更新通道（`config_update_channel` 只是 UI 偏好残留，代码里没有对应实现） |

**一句话：干净的、无壳无校验的单机应用，但捆了字节的网络库，且申请了全盘存储权限。**

---

## 四、可改动点（按「大家希望的小改动」排序）

### A 类：低成本高收益（纯资源/纯配置层改动）

1. **去掉 151 MB 体积地雷**：按需剔除用不到的 `lib/arm64-v8a/*.so`（例如只用 edge/azure 的人可以砍掉 39 MB 的 google speech、22 MB 的字节离线、21 MB 的 xtts）
2. **转发服务绑回 127.0.0.1**：`G6/b.java` 构造器里 `super("0.0.0.0")` 改成 `super("127.0.0.1")`，消除同网段裸奔
3. **去掉 MANAGE_EXTERNAL_STORAGE**：`AndroidManifest.xml` 删该权限 + `requestLegacyExternalStorage`，改用 SAF；多数用户只需要 `getExternalFilesDir`
4. **取消字节 TTNet 依赖**：把 `com.bytedance.*` / `com.ttnet.*` 初始化路径断开（涉及 `AppContext.onCreate` 与 `com.bytedance.speech.speechengine.b`），换 OkHttp，能再掉 20+ MB 并减少外联
5. **应用名/图标/包名换皮**：`app_name`、`mipmap/ic_launcher`、`applicationId`（改包名需同步改 FileProvider authorities 和 `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`）

### B 类：功能层（smali / 字节码级）

6. **内置引擎免登录**：`O3/ViewOnClickListenerC0108a.java` case 3 的 `isNull("loginUrl")` 判断直接短路（仅对自带引擎有意义）
7. **HTTP 引擎模板增强**：`plugin/httptts/RuleAnalyzer.java` 支持 `{{}} ` 表达式，可加 `{{textBase64}}` `{{md5(text+key)}}` 之类占位符，接新 API 更方便
8. **`/voices` 接口加 `/forward?format=wav` 输出**：目前返回的是引擎原始格式，朗读类 App 兼容性上能再提一档
9. **增加引擎并发/超时配置**：`config_tts_time_out` 这类 key 已存在但没露出 UI

### C 类：不建议动

- **重签名必然导致「升级覆盖」失败**：新签名的 APK 不能覆盖安装原版，用户要么卸载重装（丢数据库），要么只能并行装（改包名）。分享时必须写清楚。数据库在 `/data/data/org.nobody.multitts/databases/`，卸载即失，建议先让用户用应用内「导出数据」备份。
- **别动内置 so**：这些都是各家商业 SDK 的二进制，跨版本替换会直接崩。
- **别加自动更新服务端**：作者都没了，任何「回连作者服务器」的通道都不存在，加一个只会引入新的信任问题。

---

## 五、已完成的工程化验证

在本机跑通了完整流水线，证明改动可落地：

| 步骤 | 命令 | 结果 |
|---|---|---|
| 反编译资源 | `apktool d MultiTTS.apk -o apk_src --no-src -p .apktool_fw` | ✅ Manifest、971 个 res、assets、lib 全出 |
| 反编译代码 | `jadx -d jadx_out --no-res MultiTTS.apk` | ✅ 7671 个 java（38 个方法体失败，均为 SO 无关的三方库） |
| 字符串解混淆 | 自写 XOR 还原脚本 | ✅ 8402 处 `c.l(byte[],byte[])` → `deobf/` 明文 |
| 资源重建 | `apktool b apk_src -o build_test.apk` | ✅ 144.68 MiB，资源/so/assets 与原件逐项比对一致（仅 res 条目名从短名变回长名，正常） |
| 对齐+签名 | `uber-apk-signer -a build_test.apk` | ✅ v1+v2+v3 全通过，zipalign 通过 |

也就是说：**任何资源层/清单层改动，改完 3 分钟内就能出可安装包**。

---

## 六、现状风险提示（分享前必须写进 README 的）

1. 作者失联，**Telegram 官方群已注销**，任何「新官方」都是冒充
2. 各内置引擎（微软/百度/字节/搜狗/讯飞/Google）的**授权都绑在原作者账号上**，服务端随时可能失效，改包救不了
3. 重签名 = 不能覆盖升级，卸载 = 数据库（引擎/发音人/替换规则/角色池）全丢，**必须先导出**
4. 软件自带声明：*"This software is only for non-commercial purposes such as learning and research."* 分发包里保留了原文

---

## 七、下一步需要你定的

上面 A/B 两类我列了 9 条，**告诉我做哪几条**，我直接出改好的 APK（含签名 + 安装说明 + 数据备份指引）。默认建议先做 A1+A2+A5 这三条（瘦身 + 收窄监听 + 换皮），风险最低、体感最明显。
