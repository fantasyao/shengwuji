# 语音识别架构

## 语音识别流程

```
录音 → 识别 → 纠错 → 清单提取 → 智能分割 → 存储
```

### 1. 录音阶段（Record Package）
- **库**: `record: ^6.1.2`
- **格式**: PCM16
- **采样率**: 16kHz
- **声道**: Mono（单声道）
- 通过录音流实时捕获音频数据
- **输入设备**: 开麦前按设置档位选手机麦/耳机麦（自动档按距离传感器），见下节
- **配置构建**: 五处录音入口（record_tab 手动 + 搬家模式、diary_tab、list_tab、overlay_voice_memo）统一走 `buildRecordingConfig()`，不再各自写死 RecordConfig

### 录音输入选择（手机麦 / 耳机麦，2026-11-24 用户要求）

背景：戴着耳机录音会走耳机麦（用户自评耳机麦音质差）；但手机放兜里盲按音量键时又需要耳机麦。`record` 插件默认 `manageBluetooth: true`，检测到蓝牙录音设备就自动拉起 SCO——这是「戴耳机就走耳机麦」的直接原因，不是系统随机切。

**不做「双份同时录」**：Android 同一时刻基本只有一条录音通路（同一 App 内开两个 `AudioRecord`，多数机型两路同源或第二路拿不到数据；蓝牙只有一条 SCO 链路，用耳机麦时手机麦常被 HAL 关闭做回音参考）。跨机型不可靠，改为**每次开麦前选一路**。

三档（prefs `recording_input_mode`，默认 `auto`）：

| 档位 | 行为 |
|---|---|
| 自动（推荐） | 距离传感器被遮挡（口袋/贴耳）→ 耳机麦；否则手机麦 |
| 手机麦克风 | `AndroidRecordConfig(manageBluetooth: false)` 阻止自动拉起 SCO；再用 `RecordConfig.device` 把内置麦设为偏好设备 |
| 耳机麦克风 | 维持插件默认路由（蓝牙自动 SCO、有线自动切有线麦），不指定 device |

**零延迟设计**：距离传感器在进程入口（`ShengwujiApplication.onCreate`）注册一次常驻监听、缓存遮挡布尔值；开麦前只读缓存（MethodChannel `getProximityState`，往返 <5ms），不现场注册等回调。无传感器设备 `hasSensor=false`，自动档固定手机麦。

**已知限制**：
- 有线耳机：`setPreferredDevice` 只是偏好提示，部分 ROM 会忽略并强制走耳机麦（系统限制，无法程序化强制）。
- 耳机麦档用蓝牙时会短暂切走耳机音乐（SCO/HFP 通话信道）。
- 外部输入法（fcitx5 语音输入）由输入法自己录音，不受本设置影响。
- 设置页改动立即生效：各入口开麦前 `prefs.reload()`（悬浮窗是独立 engine，不 reload 读不到主 App 的新值）。

**关键文件**：
- Dart：`lib/utils/recording_input.dart`（档位 / 自动判定 / 配置构建）、`lib/settings/recording_input_settings_page.dart`
- Kotlin：`ProximitySensor.kt`（常驻监听 + `getProximityState` 快照，主 App 与悬浮窗两个通道各注册一次）
- 测试：`test/recording_input_test.dart`（判定纯函数）、`test/recording_input_settings_page_test.dart`

### 2. 识别阶段（Sherpa-ONNX）
- **库**: `sherpa_onnx: ^1.12.21`
- **模型**: SenseVoice (离线)
- **语言**: 中文优化
- **组件**: `OfflineRecognizer`
- **执行位置**: 常驻 worker isolate（2026-08-27 起迁入，主 isolate 只收发消息——PCM 传进、文本传出，详见下文"识别 worker isolate 架构"。decode 是同步 FFI 阻塞调用，历史上在主 isolate 执行导致长录音 UI 冻结）

### 3. 文本处理（TextProcessor）

> **前置：识别出口统一清理（2026-11-24，`lib/utils/speech_text_cleaner.dart`）**
> `RecognizerSingleton.transcribe` 出口对全部识别入口统一做一次 `cleanSpeechText`：
> 清 `<|...|>` 富标签、`<|nospeech|>` 归空、只去 CJK 之间的 token 空格（**保留拉丁
> 词间空格**）、相邻标点折叠为最强的一个（数字内 `. , :` 不折叠，版本号/时间/千分位
> 安全）、保留换行。由此各调用点的 `TextProcessor.process` 统一用
> `removeSpaces: false`；唯一例外是 `list_tab` 的查询词（刻意粘合，见其注释）。
> 长录音 VAD 多段结果改用 `joinSpeechSegments` 拼接（标点叠合去重、拉丁边界补空格），
> 不再 `join('')` 拼出 `。，` / `Helloworld`。
> 借鉴 CyIME 整句定稿的纯文本处理，但**不做**句尾标点降级（降级要整段重读兜底，
> 见 `docs/plans/2026-11-24-cyime-speech-optimizations.md` 的 P2 清单）。

两阶段纠错系统：

#### 第一阶段：正则规则
- **配置文件**: assets/rules.txt
- **用途**: 基于模式的替换（如 "毫安时" → "mAh"）
- **特点**: 打包在应用中，只读

#### 第二阶段：热词修正
- **配置文件**: assets/hotwords.txt
- **用途**: 简单的错误=正确 映射
- **特点**: 用户可通过设置界面编辑，保存到应用文档目录

#### 第三阶段：同音词上下文纠错（TextProcessor 之后）
- **文件**: lib/correction/（编排入口 `ContextCorrector.correct`）
- **用途**: 「质朴/智谱」这类同音词按上下文自动选对写法，拿不准不改
- **特点**: 设置页「智能修正学习」分区可开关；自动纠错结果不回流训练数据
- 详情见 @architecture/context-correction.md

### 4. 清单提取（ListExtractor）
- **文件**: lib/list_extractor.dart
- 纠错后、智能分割前执行
- **必须以"代办"或"待办"开头才触发**（2026-06-29 加入的白名单机制，替代旧的评分制——评分制有子串重叠 bug 导致正常叙述句被误判，比如"刚刚地震了，还有点吓人"被拆成 2 条 TodoItem）
- 命中后剥离触发词，剩余内容拆分为多条 TodoItem，转 markdown 存入 diary 表
- 未命中 → 走普通日记路径（不进入清单流程）
- 详情见 @architecture/list-extractor.md

### 5. 智能分割
使用关键词分割物品和位置：
- "放在"
- "在"
- "再"

例如：`"钥匙放在客厅"` → 物品：`"钥匙"`，位置：`"客厅"`

> **复用说明**：分割逻辑已抽取到 `lib/utils/item_splitter.dart`（`ItemSplitter.detect()`），录入页和日记页"物品转存横条"共用同一套逻辑。返回 `ItemSplitResult?`，未命中返回 null。

### 6. 存储
- **库**: `sqflite: ^2.3.0`
- 识别结果保存到 SQLite 数据库
- 根据 @architecture/database.md 中的表结构存储

## 识别 worker isolate 架构（2026-08-27 起）

> 提交脉络：`342364c`（新建 RecognitionService，纯新增未接线）→ `9edb24f`（RecognizerSingleton 门面化 + diary/record/list 全部调用点切换）→ `bb769ce`（模型热切换守卫修正 + 后台恢复预热验证）

### 架构总览

```
主 isolate（UI 线程）                        worker isolate（常驻）
┌──────────────────────────────┐            ┌──────────────────────────────┐
│ UI（diary / record / list）  │            │ initBindings()               │
│ Silero VAD 轻计算             │  请求消息   │  （FFI 绑定须在 worker 内     │
│ 模型路径解析（Recognizer      │ ─────────▶ │   独立初始化）                │
│ Singleton 门面）              │            │ OfflineRecognizer（FFI）     │
│ id → Completer 请求关联       │ ◀───────── │ decode（同步 FFI 阻塞）      │
│ 超时 / 崩溃重启 / 风暴防护    │  回执事件   │ 模型内存单份                  │
└──────────────────────────────┘            └──────────────────────────────┘
```

- 跨界只传 `String / Float32List / int / bool`（可拷贝传输）；FFI 对象（`OfflineRecognizer` / `OfflineStream`）**永不跨界**
- 模型不跨界传递：worker 用主 isolate 发来的模型目录路径（`modelDir: String`）在 worker 内重建识别器
- ⚠️ FFI 绑定查找结果（NativeFunction 指针表）缓存在各 isolate 自己的 heap，互不共享——worker 入口必须自己调 `initBindings()`，主 isolate 调过的对 worker 无效；`DynamicLibrary.open` 同一 `.so` 由 OS 引用计数管理，双 isolate 同时打开安全

### 为什么（考古结论）

decode 是同步 FFI 调用，历史方案在主 isolate 直接执行，导致长录音 UI 冻结（1 分钟录音 ≈5s 卡顿）。多次"假异步"尝试均失败：

| 尝试 | 为什么失败 |
|---|---|
| Future 包装 decode | Future 只是让出事件循环，FFI 调用仍在主 isolate 阻塞 UI |
| microtask / await 让出 | 单线程模型，同步 FFI 执行期间 Dart 无处可逃 |
| isolate 预加载模型再把识别器传回主 isolate | FFI 指针不满足 isolate 传输约束，无法跨界 |

正确形态 = **识别常驻 worker、PCM（Float32List）传进、文本（String）传出**。

### 消息协议

| 方向 | 消息 | 载荷字段 | 用途 |
|---|---|---|---|
| 主 → worker | `_ReqInit` | `id, modelDir` | 加载/热切换模型；路径未变幂等回 ready，变了先建新再释旧 |
| 主 → worker | `_ReqTranscribe` | `id, samples` | 单段 PCM → 文本 |
| 主 → worker | `_ReqWarmup` | `id` | 0.1s 静音 decode 预热（幂等） |
| 主 → worker | `_ReqDispose` | `id` | free 识别器 + `Isolate.exit`（终态，之后实例不可再用） |
| worker → 主 | `_EvReady` | `id, ok, error?` | `_ReqInit` 回执 |
| worker → 主 | `_EvResult` | `id, text` | transcribe / warmup / dispose 回执 |
| worker → 主 | `_EvError` | `id, error` | worker 内处理失败回执 |

手写消息类而非 json：`Float32List` 无法 json 化；字段仅 int / String / Float32List / bool，天然满足 isolate 拷贝语义（不含闭包、不含 FFI 指针）。

### 请求关联与容错

- **id → Completer**：主侧为每个请求分配自增 id，worker 原样带回，配对 `_pending` 表里的 Completer；超时清理后的迟到回复直接丢弃，不会误配到新请求
- **单请求超时 120s**：超时即从 `_pending` 移除并抛 `TimeoutException`（防泄漏）
- **worker 崩溃自动重启**：spawn 时注入 `onError` / `onExit` 端口感知死亡（双源连续触发，标志位去重）→ 所有 in-flight 请求立即失败（不用干等 120s 超时）→ 用 `_lastModelDir` 自动重启 worker 并恢复模型
- **重启风暴防护**：60s 滑动窗口内死亡 ≥3 次 → 放弃自动重启，等下一次显式 `initialize()`（防崩溃死循环）
- worker 内每条消息处理整体 try/catch：Dart 层异常不杀 worker；真正防不住的只有 FFI 段错误等 native 崩溃，由上述重启路径兜底

### 门面语义：消费点零改动

`RecognizerSingleton` 公开 API 不变（`isReady / isInitializing / hasEverInitialized / hasModel / preloadModelPath / initialize / dispose` 语义保留），内部代理 `RecognitionService`：

- **新增** `transcribe(Float32List) → Future<String>`、`warmup()`：原直接摸 recognizer 做 decode 的调用点统一迁此——diary_tab（`_recognizeSamplesToText` / VAD 分段兜底 / `_warmupEngine`）、record_tab（`_stopListening` / `_warmupEngine` / `_recognizeAndSave` 搬家模式）、list_tab（`_processVoiceSearch` 语音搜索）
- **`recognizer` getter 已 `@Deprecated` 恒 null**（仅为兼容保留签名）：主 isolate 不再创建 `OfflineRecognizer`，FFI 对象只在 worker 内，模型内存单份

### VAD 留主 isolate 的三个理由

1. **轻**：Silero VAD 模型小、单窗计算轻（512 样本/窗 = 32ms），主 isolate 跑不卡 UI
2. **TTS 回采三层防御依赖同步 `vad.clear()`**：TTS 播报前必须同步清空已 accept 样本（防混入下一识别段），worker 异步清空会引入时序窗口
3. **段本来就要跨界**：VAD 切出的段最终要作为 `Float32List` 送 worker 识别，VAD 在主侧算完直接发即可，无需为它单独建 isolate

配套防新阻塞源：`_recognizeSamplesWithVad`（diary_tab）按 512 样本喂 VAD 的同步紧循环，60s 音频累计阻塞主 isolate 几百 ms~2s（旧代码被主 isolate decode 大卡掩盖，decode 迁走后暴露）——每喂 200 窗口（200 × 32ms ≈ 6.4s 音频）用 `Future.delayed(Duration.zero)`（走事件队列）真正让出一次事件循环，让 UI 有机会呼吸。record_tab 搬家模式不需要：流式 PCM 回调天然逐次让出。

### 模型热切换守卫链（`isServingLatestModel`）

导入新模型后，各层守卫历史上是"已就绪短路"（`isReady == true` 直接 return）——旧模型还活着 `isReady` 恒 true，新模型永远加载不上。2026-08-27 修正为**"已就绪且路径未变才短路"**，新增权威守卫：

```dart
// RecognizerSingleton：worker 实际加载目录 == 当前解析的期望路径？
bool get isServingLatestModel =>
    _service.isReady && _service.loadedModelDir == _currentModelPath;
```

完整链路：

```
设置页导入新模型 → preloadModelPath() 刷新 _currentModelPath（期望路径变了）
  → tab 切换 refreshEngine：守卫从 isReady 改判 isServingLatestModel → false，放行
  → initialize()：短路条件改为"已就绪且 worker 加载目录 == 期望路径"
  → _service.initialize(新路径) → worker 先建新识别器、成功后再 free 旧实例
     （建新失败时旧实例原封不动，服务不中断，下次 init 同路径幂等重试）
```

门面 `initialize()` 内 2 处 + diary_tab 3 处 + record_tab 3 处共 8 处守卫同步修正；后台恢复预热路径验证通过、零改动。

### worker FIFO 语义与搬家模式顺序保证

worker 单线程逐条处理消息，天然 FIFO：搬家模式 VAD 连发多段时，`_ReqTranscribe` 按发送顺序依次 decode、依次回执，主侧 `await transcribe()` 的完成顺序与发送顺序一致——"上一条 / 撤销"的 10s 窗口语义不受乱序干扰。

### 关键文件

- [lib/recognition_service.dart](../../lib/recognition_service.dart) - 常驻识别 worker 服务（消息协议 / 请求关联 / 超时 / 崩溃重启 / 风暴防护）
- [lib/recognizer_singleton.dart](../../lib/recognizer_singleton.dart) - 门面（路径解析 + `isServingLatestModel` 热切换守卫）

## 主 App 引擎生命周期：退后台延迟释放 + 并行预热（2026-09-25 起）

主 App、悬浮窗、输入法 Provider 是同进程的三个独立 FlutterEngine，模型各自加载、内存不共享。悬浮窗（120s idle 释放，`overlay_voice_memo.dart`）与输入法（90s idle 释放）早有闲置释放，主 App 此前**加载后永不释放**——对"悬浮窗 + 输入法为主"的用户，主 App 那份 int8 模型（约 229MB + 运行时开销）常驻是纯浪费。本轮把主 App 改为「退后台 8s 延迟释放 + 回前台并行预热」，预期稳态任意时刻通常只有一份模型在内存。

### 退后台延迟释放（main.dart `_MainScaffoldState`）

- `paused/hidden` → 排 8s 延迟 Timer（`inactive` 是过渡态——通知栏下拉/权限弹窗也触发——不作条件）；`resumed` → 取消 Timer 并复位顺延计数。
- Timer 到点守卫（`_backgroundReleaseGuard`）：仍在后台 && `RecognitionActivity.inFlight == false` && `RecognizerSingleton.instance.isReady` → 打 `[BackgroundRelease]` 日志后 `dispose()`。
- 在途识别 > 0 时顺延：10s 后再查一轮，上限 3 轮（超长转写约 30s 后放弃本轮，待下次退后台重计——防死循环）。
- 释放后**不主动加载**：回前台的首次录音由各入口的并行预热兜住（下节）。

### 在途识别计数器（lib/utils/recognition_activity.dart）

全局 static 计数，`begin()/end()` 必须配对且 end 放 finally（transcribe 抛错也回退，防计数泄漏导致引擎永不释放）。计数点（5 对）：record_tab `_stopListening`（守卫加载 + 转写整段）、record_tab `_recognizeAndSave`（搬家模式单段）、diary_tab `_processRecognition` 与 `_retranscribeDiary`（**整场一对**——VAD 长录音逐段计数会在段间隙归零，恰好撞上释放轮询会丢段）、list_tab `_processVoiceSearch`。

### 并行预热（照抄悬浮窗 overlay_voice_memo.start）

各录音入口「开录不等模型」：开录后 `preloadModelPath()` + `unawaited(initialize())`（冷加载 1~1.5s 被说话时间盖住），转写前统一 `await initialize()` 兜底（门面 `_isInitializing` 归并，不会 double spawn）。入口与兜底：

| 入口 | 预热点 | 转写兜底 |
| --- | --- | --- |
| record_tab 普通录音 | `_startListening` 尾部（本就开录不等模型） | `_stopListening` 守卫 |
| record_tab 搬家模式 | `_enterMoveMode`（"正在初始化..."状态条保留兜底） | `_recognizeAndSave` 未就绪先 initialize |
| diary_tab 录音 | `startListening` 尾部 | `stopListening` 阶段4 守卫 |
| diary_tab `refreshEngine` | hasEverInitialized 分支改 `unawaited(initEngine())`（快速录音链不再阻塞开录） | 同上 |
| list_tab 语音查询 | 不强改（无说话时间可蹭，`startVoiceSearch` 未就绪才 await，保留 loading 提示） | `_processVoiceSearch` 未就绪提示重试 |
| diary_tab 再次转写 | 无录音时间可蹭，保持阻塞 | `_retranscribeDiary` 既有守卫（initEngine 内 isServingLatestModel 放行） |

### 释放后守卫语义（⚠️ 防再犯）

`RecognizerSingleton.dispose()` 销毁 worker 并重建 `_service`、把 `_currentModelPath` 置 null，但 `hasEverInitialized` **不回退**。因此：

1. **所有"未就绪才加载"守卫不能以 hasEverInitialized 短路**——record_tab `_stopListening` 旧双层守卫在该场景会跳过加载直接 transcribe 抛 StateError，diary_tab 阶段4 旧 else 分支无失败处理会掉进 `_engineReadyCompleter.future` 永久挂起，均已改为统一"未就绪就 initEngine + 失败处理"。
2. 重新加载前必须 `preloadModelPath()`（预热处显式调用；兜底处由 `initialize()` 内部 `_currentModelPath == null` 自动补）。
3. `diary_tab.refreshEngine` 的 hasEverInitialized 分支判 `!isReady || !isServingLatestModel` 两者其一即触发后台预热——只判 isReady 会把模型热切换（旧模型活着 isReady=true 但服务旧路径）短路掉。
4. 各 tab 本地 `isReady` 状态与门面状态可能短暂不一致（释放后本地仍 true），一律以 `_recognizerManager.isReady` 为准做转写前守卫。

## 在线识别升级（2026-11-05 起）

本地先出结果、在线升级精度、失败补跑——锤子闪电胶囊方案的倒置版。**默认关闭**：用户在设置页「在线识别」自填 API Key 并打开开关才生效，不填 = 纯本地识别，行为与旧版逐字节一致（隐私定位「离线识别，隐私放心」保住例外透明化：开启时设置页明示录音会上传到用户填写的服务商）。

### 方案定稿口径（2026-11-04 与用户讨论定稿）

- **不做网络预判**：锤子原方案是"开录时判网络不好才走本地"，网络判断天然不可靠（录一半断网/弱网 hang）。倒置为"本地永远先跑（<1s 出结果）、在线永远尝试"，网络好坏由「请求是否成功」天然判定，最坏情况延迟与纯本地一致
- **双路语义 = 本地为占位、在线为准**，不是"谁先到取谁"（本地几乎总先到，按先到取永远用不上在线精度）
- **一次性文件转写**（非流式）：同步 HTTP，上传的正是识别链路已落盘的 16kHz 单声道 WAV，零转码。流式（边说边出字）留作二期
- **服务商（2026-11-05 国内化扩充，2026-11-15 增腾讯云；逐家核实过官方文档）**：

| 服务商 | 协议形态 | 鉴权 | 默认模型 | Key 获取 |
|---|---|---|---|---|
| 硅基流动（默认） | OpenAI 兼容 `POST {base}/audio/transcriptions`，multipart 上传 → `{"text":...}` | Bearer | FunAudioLLM/SenseVoiceSmall | cloud.siliconflow.cn/account/ak |
| 阿里云百炼 | `POST {base}/chat/completions`，JSON，音频转 base64 data URI 塞 `input_audio`（**没有** multipart 转写端点）→ `choices[0].message.content` | Bearer（DashScope Key） | qwen3-asr-flash | bailian.console.aliyun.com（API Key 页） |
| 火山引擎豆包 | `POST {base}/api/v3/auc/bigmodel/recognize/flash`，JSON + base64 音频 → `result.text` | `X-Api-Key` + `X-Api-Resource-Id: volc.bigasr.auc_turbo` | bigmodel | console.volcengine.com/speech/app |
| 腾讯云 | 按时长分流：**≤60 秒一句话识别**（`POST https://asr.tencentcloudapi.com/`，JSON + base64 音频 → `Response.Result`，硬限 60 秒 / 3MB）；**超过 60 秒或一句话失败回落极速版**（`POST https://asr.cloud.tencent.com/asr/flash/v1/{appid}?{字典序参数}`，原始 WAV 字节作 body → `flash_result[0].text`，上限 100MB / 2 小时），均同步返回 | 一句话：TC3-HMAC-SHA256（云 API 通用签名）；极速版：`Authorization: Base64(HMAC-SHA1(签名原文, SecretKey))` + URL 带 APPID/SecretId | 16k_zh（一句话可选 16k_zh-PY；16k_zh_en 仅极速版支持） | console.cloud.tencent.com/cam/capi（需先在语音识别控制台开通服务） |

  协议分发在 `OnlineTranscriber`（switch provider），配置存 `online_asr_provider`；旧版用户（无 provider key）回落 openai 兼容路径，已存的自定义地址不丢。**讯飞不接**：其文件转写是异步任务制（提交+轮询）+ HMAC 签名，面向 5 分钟以上长音频，与「秒回短录音」场景错位（设置页引导卡有说明）。Groq/OpenAI 从引导卡移除（国内用户基本不用），但硅基流动一项本质是 OpenAI 兼容格式，改地址仍可接任何兼容服务商。

  腾讯云按时长分流两个接口（2026-11-15 用户要求）：**≤60 秒走一句话识别**（硬限 60 秒 / 3MB），**超过走录音文件识别极速版**（100MB / 2 小时）。动机是两个接口各有独立的免费额度包，分流让两份额度都用上，短录音延迟也更低；一句话失败（额度用尽/引擎不支持/网络抖动）自动回落极速版一次，避免短录音卡在补跑队列。时长按 WAV 文件字节估算（16k/16bit/mono = 32000 字节/秒，全 App 录音链路只产出这一种格式），安全阈值取 58 秒 / 原始 2.2MB（base64 后约 2.93MB，留 60 秒与 3MB 双重余量）。两套签名完全不同：一句话是云 API 通用 TC3-HMAC-SHA256，极速版是 HMAC-SHA1（参数按字典序拼 `POST + host + path + ? + query`）；`timestamp` 与服务器相差超 3 分钟都会报签名失败（手机时间不准时的经典坑）。凭据是 APPID + SecretId + SecretKey 三件套，三项都存 flutter_secure_storage，SecretKey 只参与本地签名、明文不上传。
- **接入范围**：diary_tab + 悬浮窗语音胶囊（真正存 WAV + diary 行的两条链路）；record_tab 不接——其识别结果是"待用户确认的表单输入/搬家模式即时入库"，无音频落盘，在线替换要改已存物品，改动大收益小；list_tab 语音搜索不接（即时查询不入库，在线往返拖慢搜索）

### 数据流

```
录音停止 → 本地识别 + 后处理 → 入库（速度兜底，链路不变）
         → fire-and-forget upgradeDiary(diaryId, localText)
             ├─ 配置不可用 → 零开销直通（不打标记不建队列）
             ├─ markDiaryPendingOnline：local_text + asr_pending=1
             ├─ OnlineTranscriber 上传 WAV → {"text": ...}
             ├─ postProcessOnlineText：清理 → 热词 → 上下文纠错 → 清单提取（与本地同管线）
             ├─ 质量守卫：语言跑飞 / 严重丢字 → clearPending，保留本地（不覆盖）
             ├─ 成功 && content == local_text（用户没改过）→ applyDiaryOnlineResult 替换
             ├─ 用户已编辑 → clearDiaryPendingOnline（尊重编辑，永不覆盖）
             └─ 失败/超时 → asr_attempts+1 留队列
补跑队列 processPendingQueue（单飞）：
  触发点 = 主 App 前台恢复(main.dart) + 每次新录音完成(diary_tab 阶段6)
           + 设置页「立即补跑」按钮
  WHERE asr_pending=1 AND audio_path 非空 AND asr_attempts<5，按 id ASC
  一条失败整轮中止（断网/坏 Key 场景不把剩余音频白传一遍）
```

### 编辑冲突保护（⚠️ 核心不变量）

DB 行存 `local_text`（本地识别最终文本）作为对比基准。在线结果落地前重读行：`content != local_text` = 用户已改 → 永不覆盖。锤子当年是系统级胶囊没有编辑机会，本应用条目可编辑，这层必须存在。

### 在线结果质量守卫（2026-11-24）

只靠 `content == local_text` 挡不住「在线把整段识别成另一种语言 / 只剩几个字」的劣化
——内容确实变了，覆盖反而伤用户。`onlineResultDegraded(local, online)` 两道保守判据，
命中即清 pending（避免每次补跑白传额度）、保留本地结果：

- **语言跑飞**：在线文本含假名/韩文/西里尔/阿拉伯等外文脚本，而本地没有
- **严重丢字**：本地有声单元 ≥ 4 且在线不足一半（标点/空白/Markdown 符号不计）

在线结果清洗后为空（如只剩 `<|nospeech|>`）同样拒收。判据刻意留宽：本地本就含假名
（用户说日文）不触发外文判据；本地过短（<4 单元）不做字数判定。

### 本月用量统计（2026-11-15 用户要求）

设置页底部展示当前服务商的「本月已识别 N 次 · 音频累计 X」。次数与时长都展示——各厂商计费口径不同（腾讯云一句话按次、极速版按时长），用户可对照自己的免费额度包或账单。

- **次数口径：成功返回才记**（含空文本响应），失败/未发出不计——与厂商「只对成功识别计费」一致，避免虚高；成功返回后即记，即使随后因用户已编辑/条目已删而未替换，额度也已消耗
- **时长口径：上传音频的实际长度**（WAV 字节估算，向上取整到秒、至少 1 秒），不是请求耗时；0.5 秒的测试请求按 1 秒记，设置页「发送测试请求」成功同样计入（它也真实消耗一次额度）
- **存储**：SharedPreferences `online_asr_usage_{yyyyMM}_{provider}_count` / `_seconds`，按服务商分开累计、按本机日期自然月分组；跨月读不到旧 key 自动归零（旧月数据留在 prefs 不展示，体积极小）
- **并发**：读-改-写在主 App 与悬浮窗两个 engine 同时上报时理论上可能丢一次，统计定位为本机近似值；识别主链路不依赖它，丢一次不影响功能

### DB v20（diary 新增 4 列）

| 列 | 语义 |
|---|---|
| `asr_source` | 0=本地 1=在线 |
| `asr_pending` | 1=待在线优化（补跑队列成员，列表卡显示「待优化」小标记） |
| `asr_attempts` | 该条已尝试次数，上限 5（坏 Key/断网不能每次前台恢复白传全队音频） |
| `local_text` | 本地识别最终文本（编辑冲突对比基准） |

打标记/清标记/计次数**不 bump updated_at**（内部状态非用户编辑，不触发云同步 LWW）；只有 `applyDiaryOnlineResult` 替换内容时才按 updateDiary 同款语义 bump（内容真变了，随云同步走）。

### 关键文件

- `lib/online_asr/online_asr_config.dart` - 配置（prefs 存开关/地址/模型；Key 存 flutter_secure_storage，与云同步密码同款）
- `lib/online_asr/online_transcriber.dart` - 多服务商转写客户端（OpenAI 兼容 multipart / 阿里·火山 base64 JSON / 腾讯云一句话 TC3 + 极速版 HMAC-SHA1 按时长分流；dio 构造注入可测）
- `lib/online_asr/online_asr_upgrade.dart` - 升级协调器（upgradeDiary / processPendingQueue / postProcessOnlineText / onContentReplaced 回调；成功转写后记用量）
- `lib/online_asr/online_asr_usage.dart` - 本月用量统计（成功次数 + 音频时长，按服务商/自然月存 prefs）
- `lib/utils/speech_text_cleaner.dart` - 识别文本清理（`cleanSpeechText` / `joinSpeechSegments` / `onlineResultDegraded`）
- `lib/settings/online_asr_settings_page.dart` - 设置二级页（开关/Key/地址/模型/发送测试请求/立即补跑/本月用量）
- `lib/db_helper.dart` - v20 迁移 `_ensureV20Schema`（PRAGMA 自愈模式）+ 5 个 asr_* 方法
- 接线点：diary_tab `_processRecognizedText`（3 处保存路径 + initState/dispose 回调 + stopListening 阶段6 补跑触发）、overlay_voice_memo 3.5 回填后、main.dart resumed
- 测试：`test/online_asr_upgrade_test.dart`（单 test 多阶段纪律）、`test/online_asr_usage_test.dart`、`test/db_upgrade_v20_test.dart`、`test/online_asr_config_test.dart`、`test/online_transcriber_test.dart`、`test/online_asr_settings_page_test.dart`、`test/speech_text_cleaner_test.dart`

### 已知代价与取舍

- 在线转写按服务商计费（用户自己的 Key，成本自担）
- 在线结果替换发生在落库后 1~3s，用户盯着列表看会看到文字被替换：同 engine 由 `onContentReplaced` 实时刷新（主 App diary_tab 与悬浮窗 overlay_home 各自注册——2026-11-15 补齐悬浮窗：此前面板正开着时永远显示本地文本，要重开浮窗才刷新）；另一侧 engine 由 `applyDiaryOnlineResult` 内的 `DiarySyncBridge.bump` 通知，回前台/展开面板时重查
- 清单提取对悬浮窗条目也执行（本地悬浮窗链路不做清单提取）——在线替换是整段重写，功能口径统一，「代办 xxx」无论哪个入口录的都成清单
- flutter_secure_storage 在极端 ROM 上 Keystore 异常 → Key 读不到 → 自动退化纯本地（容错而非报错）
- 阿里/火山走 base64 JSON 上传，约 50 分钟以上的录音（JSON 体 >100MB）打不出去——失败进补跑队列、尝试上限后停住，条目保留本地结果不受影响；硅基流动 multipart 与腾讯云原始字节均无此限制（腾讯云上限 100MB / 2 小时）
- 火山/腾讯 adapter 的请求体与签名按官方文档（2026-11 核实）实现，但无真实 Key 实测过——设置页「发送测试请求」是装机后的第一个验证点，失败时 SnackBar 透出服务端错误信息（腾讯云会透出 `code`/`Error.Code` 与 `message`）
- 腾讯云短录音一句话识别失败会静默回落极速版（额度耗尽时仍能出结果，但这一条消耗的是极速版额度）；两份额度都用尽时条目留补跑队列，本地结果不受影响

## 录音触发方式

应用支持三种录音触发方式：

### 浮动按钮（手动）
- 长按开始录音，松开停止
- 锁定模式下点击停止
- 仅在日记页显示

### 音量键（快捷）
- 长按音量键 500ms 触发快速录音
- 双击音量键 300ms 新建文本笔记
- 需启用无障碍服务
- 详情见 @architecture/volume-key-shortcuts.md

### 快捷方式（系统）
- Android 静态快捷方式：快速录音、新建文本笔记、悬浮窗语音速记（toggle，2026-09-12 起）、显示悬浮窗（toggle，2026-10-20 起）——后两者供努比亚滑动键等系统级硬件自定义映射，见 @architecture/volume-key-shortcuts.md「外部硬件快捷方式」
- 桌面长按图标触发

**快捷录音「退出即停」（2026-09-12 起）**：快捷方式/音量键拉起的录音会话（`startListening(lockedMode: true)`）在 App 退到后台**且屏幕仍亮着**时自动停止并照常转写保存（`DiaryTab.didChangeAppLifecycleState`，延迟 800ms 复核；判定纯函数 `lib/utils/quick_record_exit_policy.dart`）。背景：努比亚滑动键下滑"退出应用"后录音不停的反馈。息屏豁免——锁屏快捷录音中按电源键续录是既有行为；App 内手动点录音按钮的会话不受影响（后台续录不变）。

**快捷录音「说完自动停止」（2026-09-15 起）**：快速录音会话中检测到**说完话之后**静音满设定秒数，自动停止并走既有转写链路。覆盖两个入口：主 App 快速录音（仅 `lockedMode`，普通点按钮录音不启用——手就在屏幕上无此需求）与悬浮窗语音速记。设置项在设置页「音量键快捷操作」→「说完自动停止」开关 + 静音等待秒数 ChoiceChip（3/5/8 档，默认 3；prefs key `quick_record_auto_stop_enabled` / `quick_record_auto_stop_seconds`，两入口开录时 reload 后读，跨 engine 惯例）。实现（`lib/utils/quick_record_auto_stop.dart`）：录音流 PCM16 chunk 实时喂 Silero VAD（复用 `VadSingleton`，与搬家模式共用同一 per-isolate 单例，麦克风互斥保证两场景永不并发），逐窗 `isDetected()` 进 `SilenceTimer` 状态机——关键设计：**说过话才开始计静音**，一次都没说话永不自动停（用户可能还在组织语言，也防频繁产生空录音，该场景留给录音上限兜底）；触发后调用方走各自既有停止链路（diary 走 `stopListening` 与「退出即停」同款程序化停止；悬浮窗走 `stop()` 含 `voiceMemoStopped` 回执，与 300s 上限 Timer 自动停同款），Kotlin 侧零改动。边界：VAD 的 `isDetected()` 在实际静音约 `minSilenceDuration`（0.6s，单例固定配置）后才翻 false，实际等待 ≈ 设定秒数 + 0.6s（偏保守不易误停）；VAD 初始化与开麦并行不 await，未就绪期间喂入跳过只延迟触发起点不漏停；录音会话结束 `dispose()` 释放 VAD 单例清残留样本/段（对齐 diary 长录音分段兜底"用完即释放"惯例，后续用途 initialize 幂等重建）。静音状态机为纯逻辑（注入时钟可测），测试见 `test/quick_record_auto_stop_test.dart`。**静音倒计时可视化（用户拍板补充）**：静音倒计时进行中两端 UI 实时提示剩余秒数——悬浮窗录音胶囊把 mm:ss 换成「N 秒后自动停」（胶囊宽度按下限 `voiceMemoAutoStopMinWidth` 兜底防短录音早期文字截断），主 App 快速录音把 statusText 换成「N 秒后自动停止」（流回调里整数秒变化才 setState 节流）；恢复说话立即回到原计时/文案。状态机暴露 `countingDown` / `remainingSeconds`（说话进行中不算倒计时，避免无谓紧张感），剩余秒数向上取整。

## 搬家模式（持续录音 + VAD 切段 + TTS 播报 + 语音撤销）

搬家场景下用户双手占用、不方便按按钮。开启搬家模式后：
1. 持续录音（PCM 流不 stop-then-start）
2. Silero VAD 自动切段（minSilenceDuration 0.6s / maxSpeechDuration 15s）
3. 每段独立送 OfflineRecognizer 识别（2026-08-27 起识别调用迁 worker isolate，段按 FIFO 保序，见上文"识别 worker isolate 架构"）
4. ItemSplitter 智能分割「物品+位置」后写库（返回 rowid 用于撤销）
5. TTS 播报"已保存X到Y"
6. 10s 窗口内说"不对"/"撤销"等关键词 → 自动删上一条 + TTS 回显"已撤销"

### 录音状态机（6 态）

- 待机 / 初始化中 / 持续录音 / 识别中 / TTS 播放中 / 退出中
- 屏幕常亮（wakelock_plus）+ 10s 闲置降亮遮罩（OLED 省电）

### 回采屏蔽三层防御

TTS 播报时喇叭声音会回采到麦克风，必须屏蔽避免识别出 TTS 内容：
1. **PCM 入口**（`_onMoveModePcm`）：`_isTtsPlaying=true` 直接 return 丢 PCM
2. **VAD 段拉取**（`_drainVadSegments`）：`_isTtsPlaying=true` return
3. **识别入口**（`_recognizeAndSave`）：`_isTtsPlaying=true` return
4. **VAD 清空**：TTS 开始前 `vad.clear()` 防已 accept 样本混入

### 语音撤销命令

TTS 念错时（如"电扇"→"电脑"），用户不方便看屏幕点撤销按钮。在 `_recognizeAndSave` 拿到识别文本后做前置分流：

```
识别文本 → _isUndoCommand 检测
  ├─ 命中（白名单 + ≤5 字 + 短包含容错）→ _handleUndoCommand
  │   ├─ _recentSaves 空 → TTS"没有可撤销的记录"
  │   ├─ 上一条 >10s → TTS"上一条已超时，无法撤销"
  │   └─ 窗口内 → _undoSave 删除 + TTS"已撤销"
  └─ 未命中 → ItemSplitter 正常保存（不阻塞录入）
```

**关键设计**：撤销命令和正常录入是**同一路径的前置分流**，不是互斥状态机。10s 窗口内说新物品仍正常保存。

**白名单**：`{"不对", "撤销", "错了", "取消", "删掉", "不是这个"}`，纯中文 + 长度 ≤5，支持短包含容错（应对 SenseVoice 输出"嗯不对"前缀噪声）。

**关键文件**：
- [lib/record_tab.dart](../../lib/record_tab.dart) - 搬家模式 + 撤销命令全部实现
- [lib/vad_singleton.dart](../../lib/vad_singleton.dart) - Silero VAD 单例
- [lib/tts_singleton.dart](../../lib/tts_singleton.dart) - TTS 单例（含串行化锁）

## 智能语音检测

RecordTab 包含智能日记检测功能：

**触发关键词**：
- "记录一下"
- "记一下"

**处理逻辑**：
1. 检测语音输入是否以关键词开头
2. 如果是，去除关键词前缀
3. 将内容保存到 `diary` 表而非 `items` 表

示例：
```
输入: "记录一下今天天气不错"
→ 去除前缀: "今天天气不错"
→ 保存到: diary 表
```

## 查询语句检测（DiaryTab）

DiaryTab 在卡片渲染时对内容做查询检测，与上面 RecordTab 的智能日记检测**完全独立**：

**组件**：`QueryDetector` (`lib/utils/query_detector.dart`)

**触发关键词**（正则）：
- "在哪儿"、"在哪"、"在哪里"、"在什么地方"
- "什么地方"、"什么位置"
- "哪儿了"、"哪去了"、"放哪了"、"放在哪"

**处理逻辑**：
1. 正则匹配命中即视为查询语句
2. 提取关键词前的部分作为物品名
3. 剥离填充词前缀（"帮我说"、"我的"、"那个"等 12 个）
4. 后台调用 `DbHelper.searchItemsByName()` 查询 items 表
5. 结果缓存到内存（参考 `_timeEntitiesCache` 模式），渲染在卡片下方
6. **content 字段永不修改**——查询结果只存在内存缓存里

示例：
```
输入: "帮我说游戏机在哪儿"
→ 提取物品名: "游戏机"
→ 查询 items 表（LIKE '%游戏机%'，按 id DESC）
→ 卡片下方显示: 📍 游戏机 → 客厅电视柜
```

详见 @guides/ui-patterns.md 的"查询答案预填模式"。

## 录音期间媒体静音

快捷录音时自动静音其他媒体音频，避免干扰：
- 开始录音时保存当前媒体音量并设为 0
- 录音结束后智能恢复：
  - 如果用户在录音期间按了音量减键，保持静音（用户主动选择）
  - 否则恢复原始音量
- 通过 MethodChannel 调用原生 AudioManager
- 关键文件：`MainActivity.kt`（muteMedia/restoreMedia）

## 模型管理

### 内置模型（默认）
- SenseVoice 模型打包在 APK 的 `assets/` 目录中
- 首次启动自动拷贝到应用文档目录 `bundled_model/`
- 后续启动检测文件已存在则跳过拷贝
- 关键方法：`RecognizerSingleton._ensureBundledModel()`

### 用户导入（可选覆盖）
- 用户可通过设置页面导入自定义模型
- 模型文件复制到 `getApplicationDocumentsDirectory()/external_model/`
- 路径保存在 `SharedPreferences` 的 `custom_model_path` 键中

### 优先级
用户导入模型 > 内置模型

### 关键属性
- `hasModel` - 检查模型文件是否存在（不加载）
- `preloadModelPath()` - 预读模型路径缓存
- `isReady` - 识别器是否已初始化（2026-08-27 起语义 = worker 内模型已加载且 worker 存活）
- `hasEverInitialized` - 是否曾经初始化过（判断冷/热启动）
- `isServingLatestModel` - 🆕 2026-08-27 worker 是否正在服务当前解析路径（模型热切换守卫，见"识别 worker isolate 架构"的守卫链小节）
- `transcribe(samples)` / `warmup()` - 🆕 worker 化识别/预热入口（门面代理 RecognitionService；`recognizer` getter 已 @Deprecated 恒 null）

## 启动流程

```
main() → RecognizerSingleton.preloadModelPath()
       → SplashScreen(child: MainScaffold)
       → SplashScreen._doInit():
           1. preloadModelPath()（仅确保内置模型已拷贝，不初始化引擎）
           2. 已授权 → 直接完成；未授权 → 显示"授权并开始"按钮等待点击
           3. （用户点击后）Permission.microphone.request()
       → MainScaffold 显示（引擎延迟到首次录音时加载）
```

### 启动页（SplashScreen）
- **文件**: lib/splash_screen.dart
- 冷启动时显示，完成初始化后自动消失
- 进度条两段式：0% 预加载 → 50% 等待授权（未授权时）→ 100% 进主界面；引擎不在此加载（延迟加载，见 [postmortem-lazy-model-loading.md](../guides/postmortem-lazy-model-loading.md)）
- 展示应用图标、名称和"一键记存，快捷好用。离线识别，隐私放心。"标语（视觉设计见 [ui-patterns.md](../guides/ui-patterns.md#启动页splashscreen)）

### 模型文件
- `model.int8.onnx` - 模型权重（SenseVoice）
- `tokens.txt` - Token 列表

## Changelog

- 2026-11-24：新增「录音输入」三档（自动 / 手机麦克风 / 耳机麦克风，prefs `recording_input_mode`，默认自动）——用户反馈戴耳机录音会被切到耳机麦（自评耳机麦音质差），但手机放兜里盲按音量键时又需要耳机麦。① 不做双份同时录（Android 同一时刻基本只有一条录音通路，跨机型不可靠），改为开麦前选一路：自动档按距离传感器遮挡状态切耳机麦/手机麦，手机麦档用 `AndroidRecordConfig(manageBluetooth: false)` 防插件自动拉 SCO 并用 `RecordConfig.device` 把内置麦设为偏好设备；② 零延迟：`ProximitySensor.kt` 在 `ShengwujiApplication.onCreate` 常驻监听并缓存遮挡布尔值，录音入口只读缓存（`getProximityState`，主 App 与悬浮窗两个通道各注册），不现场采样；③ 五处录音入口（record_tab 手动+搬家、diary_tab、list_tab、overlay_voice_memo）统一走 `buildRecordingConfig()`，设置页切档立即生效（各入口 `prefs.reload()` 兼顾独立 overlay engine）；④ 设置页二级页 + 入口行摘要，页面展示传感器状态与「当前实际」；有线耳机设备提示可能被部分 ROM 忽略、蓝牙耳机麦会切走音乐、fcitx 外部输入法不受影响等限制写入设置页说明；新增判定纯函数 7 例 + 设置页 3 例；flutter analyze 0 error、flutter test 1258 全过、compileDebugKotlin 通过；真机（蓝牙/有线耳机）待装包验证
