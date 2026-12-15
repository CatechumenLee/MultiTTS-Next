# MultiTTS 引擎「按需下载」可行性评估

回答两个问题：**这些 so 是公网可下载的吗？能不能改成按需下载？**

结论先说：**一半可以，一半不行；而且「按需下载 .so」在 Android 上有硬性技术限制，但有一条完全可行的中间路线。**

---

## 一、这些 so 到底是谁的

73 个 arm64-v8a 库，285.7 MB（未压缩）。逐个提取二进制内的版本/版权字符串后，来源清晰：

| 厂商 | 库 | 体积 | 公网可下载？ | 依据 |
|---|---|---|---|---|
| **Microsoft Azure Speech** | `libMicrosoft.CognitiveServices.Speech.*` (15 个) | **55.2 MB** | ✅ **可以** | 开源 repo `Azure-Samples/cognitive-services-speech-sdk`，AAR 直接带 .so；Maven Central 也有 |
| **Google Speech** | `libgoogle_speech_sbg_tts_jni.so` | **37.8 MB** | ⚠️ **不行** | 内部串 `Blaze, release blaze-2025.05.16-2 (mainline @759339575)` —— Google 内部 Blaze 构建，无公开分发，只能从其他 APK 抠 |
| **字节 SpeechEngine** | `libspeechengine.so` `libtts-offline.so` `libbl_vcs.so` 等 | **47.6 MB** | ❌ **不行** | 内部串 `speech_sdk_version_1.1.5.3`，火山引擎商用 SDK，需企业签约 |
| **Baidu 离线 TTS** | `libbd_etts/ettm/ettf.so` `libBDSpeechDecoder_V1.so` | **12.0 MB** | ⚠️ **需账号** | 内含 `LicenseManager::check_appinfo failed appid[%d] != _appid[%s]`、`VerifyLicense:PKG PREFIX failed` —— 库能从百度 AI 开放平台下，**但运行绑 appid + 包名前缀 license** |
| **Sogou TTS** | `libsgtts.so` `libsgsplit.so` `libsgproxy_lib.so` `libomp.so` | 8.9 MB | ❌ **不行** | 闭源商用，无公开下载 |
| **iFlytek 讯飞** | `libiss*.so` `libmsc.so` `libidas.so` `libevalite_uapi.so` `libAisound.so` | **26.9 MB** | ⚠️ **需账号** | 内含 `auth check fail, ability expire or device dsiable`、`ISS_ERROR_NO_LICENSE`、`ticket is expired` —— 必须 appid + 设备绑定 |
| **ONNX/XTTS 本地神经网** | `libonnxruntime.so` `libxtts.so` `libsherpa-onnx-jni.so` `libmediapipe_tasks_text_jni.so` | **47.6 MB** | ✅ **部分可以** | onnxruntime / sherpa-onnx 是 Apache-2.0 开源，GitHub 有官方 Android 预编译包；`libxtts.so` 是 `xtts emb version 4.0.1079` 私有封装，不行 |
| **CereProc** | `libcerevoice_eng.so` | 4.4 MB | ⚠️ **需授权** | 内含 `CPRC_license_delete`、`LicenseSource::load_license_string` |
| **eSpeak** | `libttsespeak.so` | 0.6 MB | ✅ **可以** | GPL 开源，`espeak-ng` GitHub releases 有 `espeak-1.52.0-signed.apk` |
| **Samsung SMT** | `libsmtloader.so` `libsmtfeloader.so` | 0.4 MB | ❌ 不行 | 三星私有 |
| **Acapela** | `libacattsandroid.so` `libttsacattsandroidextended.so` | 6.1 MB | ❌ 不行 | 内含 `License / Voice mismatch error`，商业授权 |
| **Tencent** | `libsynthesizer.so` | 9.9 MB | ❌ 不行 | 腾讯 btts，闭源 |
| **Huawei / Xiaomi / weread / Vivo** | 各 1-3 个 | 6.0 MB | ❌ 不行 | 厂商私有 |
| **编解码/工具链** | `libc++_shared` `libopencc` `libfreetype` `libopus` `libspeexdsp` `libwebsockets` `libzmq` 等 (18 个) | 22.2 MB | ✅ 大多可以 | 全是开源库 |

**能真正从公网独立下载的只有约 123 MB（Microsoft + 开源 ONNX 部分 + eSpeak + 工具链），占 43%。剩下 57% 是拿不到分发的商业 SDK。**

---

## 二、比「能不能下载」更致命：这些 so 离不开 appid/license

我从各库提取了校验字符串，这是比分发更根本的限制：

- **百度**：`VerifyLicense:PKG PREFIX failed -2.license[%s][%d] apk[%s]` —— 校验 **包名前缀 + license 文件**
- **讯飞**：`auth check fail, ability expire or device dsiable, can't use tts` / `ticket is expired` —— **appid + 设备绑定 + 有效期**
- **字节**：`License file check result:` / `Parse license file failed` / `Download license file failed` —— **要联网拉 license 文件**
- **Acapela**：`License / Voice mismatch error` —— **voice 与 license 必须配对**
- **CereProc**：`LicenseSource::load_license_string` —— **license 字符串内嵌**
- **Nuance**：`dynamiclicenseexpirationtime` / `tts_ve_SWlicenseSetGracePeriod` —— **动态到期 + 宽限期**

**原作者能跑，是因为他自己申请的 appid/license 打进了包。你把 so 抽出来让用户按需下载，license 对不上照样 NO_LICENSE。按需下载解决不了授权绑定。**

---

## 三、Android 端「按需下载 .so」的三道墙

1. **API 29+ 起应用私有目录（`filesDir` / `cacheDir` / `getExternalFilesDir`）标记为不可执行**，从这些路径 `dlopen()` 会被 SELinux 的 execmod 拒绝 —— 不是权限问题，非 root 绕不过
2. **`nativeLibraryDir` 只读**（`/data/app/.../lib/arm64`），运行时写不进去，除非 root 或系统签名
3. **APK 内 `lib/` 是唯一受信任的加载路径**，`System.loadLibrary()` 只去那里找

**所以「首次启动检测缺库 → 下载 → 塞进 lib → 加载」这条路，非 root 设备走不通。**

补充：全代码搜索确认，**没有任何 ReLinker / 自定义 dlopen / 动态库加载工具**，`extractNativeLibs="true"` 只是标准安装时解压。没有现成的按需下载基础设施。

---

## 四、那能做到什么程度：三条可行路线

### 路线 A：构建期裁剪 + 分包分发（推荐，零技术风险）

不做运行时下载，改成**按需下载不同的 APK**。

| 变体 | 保留内容 | 预估体积 |
|---|---|---|
| **Lite 版** | 去掉 Google(37.8) + 字节(47.6) + 讯飞(26.9) + 搜狗(8.9) + 腾讯(9.9) + Acapela(6.1) + 华为(5.7) + 模型(50) | **~40 MB** |
| **Azure 版** | Lite + Microsoft 全套(55.2) | ~95 MB |
| **本地神经版** | Lite + ONNX/XTTS(47.6) + 模型文件(31) | ~120 MB |
| **完整版** | 原样 | 151 MB |

**优点**：不改 Java 代码，纯 `lib/` 目录删减 + 清单清理，现有工具链 3 分钟出包（已实测跑通）
**缺点**：用户要选版本，不能一个包装所有

### 路线 B：外部数据按需下载（**只对模型数据可行**）

`.so` 不能按需，但**模型/词表数据可以**。这正好命中体积大头之一：

| 数据 | 大小 | 现状 | 可否按需 |
|---|---|---|---|
| `assets/model/ngr_cn_model.onnx` | **19.9 MB** | 启动复制到 `data/` | ✅ |
| `assets/model/ner_cn_model.onnx` | **9.6 MB** | 同上 | ✅ |
| `assets/model/ngr_cn_word.txt` | 1.9 MB | 同上 | ✅ |
| `assets/model/cn_vocab.txt` | 0.14 MB | 同上 | ✅ |
| `assets/model/language_detector.tflite` | 0.3 MB | 同上 | ✅ |
| `data/dictionary/*.bin`（HanLP 词典） | **~19 MB** | 打包内置 | ✅ |

**关键发现**：`Ner.java` / `Ngr.java` 的加载逻辑**已经天然支持外部文件**：

`java
String strQ = AppContext.c().getExternalFilesDir("data") + "/...";
File file = new File(strQ, "ner_cn_model.onnx");
if (!file.exists() || !file2.exists()) {
    d.c(AppContext.c(), "model", strQ);   // 从 assets 复制
}
this.f14987a = init(file.getAbsolutePath(), file2.getAbsolutePath());
`

只要把「缺失时从 assets 复制」改成「缺失时从 URL 下载」，改动就是一个方法。而且**模型是纯 ONNX 权重，没有 license 绑定，公网可自由分发**。

**这一条能直接砍约 50 MB（31 MB 模型 + 19 MB 词典），不影响任何引擎。**

### 路线 C：混合方案（推荐落地）

1. **`.so` 走路线 A**：按引擎家族拆 3 个 APK 变体
2. **模型/词典走路线 B**：首次启动或首次用角色识别时下载
3. **首次启动引导页**：让用户勾选要用哪些引擎，下载对应数据包

基础包可做到 **~40 MB**，真正按需扩展。

---

## 五、三个必须先知道的坑

1. **删 `lib/` 里的 so 会直接崩**：Java 侧 `System.loadLibrary("xxx")` 在 `static {}` 块里，类一加载就触发。删了 so 但留着引擎 Java 代码 → `UnsatisfiedLinkError` 闪退。**必须用 try-catch 包住 loadLibrary，或同时剔掉对应 Java 类。**
2. **删 `assets/model` 不崩，但功能降级**：模型缺失会走 `d.c()` 复制，assets 也删了就复制空，`init()` 返回 0，`recognize()` 返回空列表 —— **不崩，只是角色识别失效**。可接受。
3. **重签名老问题不变**：多个变体 = 不同包名或同签名互不兼容，换版本必须卸载重装，数据库全丢。**必须先做导出/导入。**

---

## 六、建议

**先做路线 B，再做路线 A。**

- 路线 B 改动最小（一个下载方法 + 一个引导页），立刻砍 50 MB，风险最低
- 路线 A 收益更大（能到 40 MB），但要处理 73 个 so 的依赖关系和 `UnsatisfiedLinkError` 包装
- 两条都不涉及改写授权 —— **授权本来就在原作者手里，能做的只是「不打包用不到的东西」**

只做一件事的话，做路线 B。

---

**要动手就说：B / A / 两个都做。** 我先出改动 + 下载逻辑，跑通编译签名，再给可安装的 APK。
