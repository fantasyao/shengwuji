# 音量键快捷操作

> 2026-08-29 重构：从"监听哪些音量键"的两开关模型改为 **4 手势槽位 × 6 动作** 的统一矩阵（提交 `4c64d57` 契约+单测 / `a7a6b6e` Kotlin 重构 / `0d0a8cb` 设置页 UI；第 6 动作 `overlay_new_note` 后补）。本文档以新架构为准。
>
> **⚠️ 实验分支（2026-09-21）**：本分支新增第 7 动作 `ptt_record`「按住说话」（长按槽位专属，松手停录），见下方「按住说话（ptt_record）」小节。合回主干前本文档按实验状态描述。
>
> **2026-10-28**：新增第 8 动作 `overlay_clipboard_note`「剪贴板笔记」——读系统剪贴板最近一条文本直接存成随手记，不展开面板、不切前台，见下方「剪贴板笔记（overlay_clipboard_note）」小节。

## 概述

通过 Android 无障碍服务（AccessibilityService）拦截音量键事件。每个音量键的长按、双击各是一个独立"手势槽位"，共 4 个槽位，每个槽位可绑定 8 种动作之一。

### 手势槽位 × 动作矩阵

**4 个槽位**（SharedPreferences key，Dart 侧常量 `VolumeGestureSlot.*`；Kotlin 读取时加 `flutter.` 前缀）：

| 槽位 | prefs key | 出厂默认 |
| --- | --- | --- |
| 长按音量上键（阈值可调，默认 400ms） | `volume_gesture_long_press_up` | `none` |
| 长按音量下键（阈值可调，默认 400ms） | `volume_gesture_long_press_down` | `quick_record` |
| 双击音量上键（300ms 窗口） | `volume_gesture_double_click_up` | `none` |
| 双击音量下键（300ms 窗口） | `volume_gesture_double_click_down` | `quick_text_note` |

> 长按触发阈值见下方「长按触发阈值（预设档 + 自定义）」；双击窗口仍为固定 300ms 硬编码。

**8 种动作**（字符串常量，Dart `VolumeGestureAction.*` 与 Kotlin `ACTION_*` 严格一致）：

| 动作值 | 含义 |
| --- | --- |
| `none` | 无动作（槽位关闭，该手势不拦截） |
| `show_overlay` | 显示悬浮窗（toggle：显示中再触发则立即隐藏）**〔Pro〕** |
| `overlay_record` | 悬浮窗语音速记（toggle 状态机，详见 @floating-window.md）**〔Pro〕** |
| `overlay_new_note` | 悬浮窗新增笔记（浮窗未显示则先建，通知 Dart 新增空白笔记进编辑态；不做 toggle 隐藏，重复触发 = 再新增一条）**〔Pro〕** |
| `overlay_clipboard_note` | 剪贴板笔记（读系统剪贴板最近一条文本直接存成随手记，**不展开面板、不切前台**；浮窗未显示时只用不可见的临时隐藏窗借焦点，见下方专节）**〔Pro〕** |
| `quick_record` | 快速进入 APP 录音（Flutter 侧 toggle：录音中再触发则停录） |
| `quick_text_note` | 快速进入 APP 新建文本笔记 |
| `ptt_record` | 按住说话（长按槽位专属，实验分支：按住达阈值开录、松开同一键停录转写，见下方专节）**〔Pro〕** |

> **Pro 门禁（2026-09-03；2026-09-19 反馈升级）**：悬浮窗系动作（`show_overlay` / `overlay_record` / `overlay_new_note` / `overlay_clipboard_note`）为 Pro 付费功能。不可用（未解锁且试用过期）时：① 设置页手势选择器的对应 chip 标 Pro 徽章且点击弹付费弹窗（不写 prefs）；② Kotlin 侧执行动作前读落盘 `flutter.is_pro_unlocked` / `flutter.pro_trial_deadline_ms` 拦截——在原录音胶囊位置弹「暂未解锁，无法使用」提示胶囊 3 秒（旧 Toast 已替换），但**放行 toggle 分支**——已显示的浮窗/进行中的录音，未解锁用户必须关得掉、停得掉。详见 @floating-window.md 的"Pro 门禁"小节与 @pro-license.md。

出厂默认对齐重构前旧版的默认行为（音量减键长按录音 + 双击笔记、音量加键不监听）。

### 长按触发阈值（预设档 + 自定义，2026-09-19；2026-09-21 档位下调；2026-09-23 自定义档）

两个「长按」槽位共用一个触发阈值，设置页「音量键快捷操作」ChoiceChip 选预设档（很快 200 / 快 300 / 标准 400 / 慢 700ms，默认 400ms）或「自定义」档——点自定义 chip 弹输入对话框，输入 [50, 2000]ms 内任意整数，确认按钮在输入合法前禁用（「选中自定义就必须有值」由构造保证，不存在「选中了但没值」的落盘中间态），取消/清空不改任何状态；再点已选中的自定义 chip 重新打开对话框微调（预填当前值），输入值恰为某预设时 UI 归位到该预设 chip。2026-09-21 按用户实测反馈整体下调（原快 400 / 标准 500 / 慢 800 / 很慢 1200、默认 500=1.1.0~1.2.0 的历史硬编码值——旧最短档 400 体感仍偏钝，重度使用者宁愿改用双击）；2026-09-23 应「最短 200 仍太长」的用户反馈加自定义档。

- **prefs key**：`volume_long_press_ms`（⚠️ 落盘类型 **Long**——Flutter `setInt` 在 Android 端即走 `putLong`（Dart int 64 位），Kotlin 必须 `getLong` 读，`getInt` 会 ClassCastException 崩服务进程，2026-09-19 真机炸过；同 `pro_trial_deadline_ms` 先例；读取加 `flutter.` 前缀）。Dart 写入方为二级页 `volume_key_settings_page.dart` 的 `_saveLongPressMs`（唯一写入方，自定义值走同一 key），Kotlin `getLongPressDurationMs()` 每次 `ACTION_DOWN` 实时读落盘——与手势槽位动作同模式，无 MethodChannel、App 未打开也生效
- **校验双侧同规则（2026-09-23 起范围取代集合）**：[50, 2000] 闭区间内的值（含预设档与自定义档）原样生效，缺失/脏值/越界回落 400。此前校验是「预设集合白名单，不在集合内回落 400」（旧默认 500 就近迁移）；放开自定义后范围成为合法域，旧档位 500/800/1200 都落在范围内，老用户升级后按原值继续生效（设置页显示为「自定义」档——刻意选择：尊重其当年显式选的档位，不再二次改写）。范围边界是跨端硬编码副本（Dart `VolumeLongPressMs.minMs/maxMs` ↔ Kotlin `LONG_PRESS_MS_MIN/MAX`），改边界必须双侧同步；预设集合（`VolumeLongPressMs.choices`）只剩 Dart 侧 chip 展示用途，Kotlin 已不引用
- **超短阈值的代价（值 < ~100ms 时选择器下显警示文案）**：刻意单击的按压时长约 100~300ms，阈值低于它后不再只是「可能误判偏重单击」（200 档的权衡，副文案保留），而是每次按下都先到长按阈值、UP 被 `wasLongPress` 短路——该键上的**单击调音量、同键双击手势、按音量减保持静音（`keep_muted` 只在 `adjustVolume` 内标记）以及「单击键结束录音」的单击路径全部失效**；按住说话（ptt_record）反而是受益者（按住即录，松手即停不受影响）。这些失效都是「手势被挤掉」而非「误触发危险动作」，无需自动关任何开关，文案说清即可
- **与单击/双击的结构关系**：三者时钟互相独立（长按计 DOWN 持续时长、双击计两次 UP 间隔、单击是双击窗口超时兜底），`wasLongPress` 短路保证长按后的 UP 不进双击序列——状态机本身任何档位下均无冲突；但阈值低于单击时长时该键实际上只剩长按一个手势可达（见上条）

### 录音中单击结束录音（与保持静音互斥，2026-09-19）

设置页「录音静音」卡片的开关（`single_click_stop_recording`，默认关）：开启后**录音中**（主 APP 录音或悬浮窗语音速记）单击音量键立即停录并转写，无需再长按 toggle。

- **prefs key**：`single_click_stop_recording`（Bool；Dart 常量 `kSingleClickStopRecordingKey`，Kotlin 读取加 `flutter.` 前缀）。写入方为二级页 `_saveSingleClickStop`（唯一），Kotlin `isSingleClickStopEnabled()` 每次按键实时读落盘（同 4 槽位 key 模式）
- **与「按音量减保持静音」互斥二选一**（用户拍板）：单击停录开启后录音中单击音量减被拦截停录、不再走 `adjustVolume`，`keep_muted` 标记失去触发入口，两开关同开语义自相矛盾。互斥由设置页保证——**开一个自动关另一个**（`_saveSingleClickStop` / `_saveKeepMutedOnVolumeDown` 双向联动，关闭保持静音时连同其联动的静音提示一起关），Kotlin 侧不重复校验。停录路径 `stopActiveRecording()` 复用既有 toggle 链路（悬浮窗语音速记走 `stopVoiceMemo` + 3s 回执超时兜底；主 APP 录音复用 `triggerQuickRecord`，内部按 `is_recording` 分流出 tick 停录震 + quick_record Intent）
- **与双击/长按槽位的兼容**：单击停录挂在单击路径上（双击槽有动作的键等 300ms 窗口超时后执行、双击槽 none 的键立即执行），双击确认仍执行槽位动作、长按 toggle 停录仍由 `wasLongPress` 短路保护，三者互不干扰；单击执行时**实时重读**开关与录音状态（排定 300ms 窗口期间录音可能已由说完自动停结束，此时回落调音量）
- **额外覆盖的实体键**（`STOP_RECORDING_EXTRA_KEYCODES`）：耳机线控中键 `KEYCODE_HEADSETHOOK` / 蓝牙耳机播放键 `KEYCODE_MEDIA_PLAY_PAUSE` / 实体相机键 `KEYCODE_CAMERA`——仅录音中 + 开关开启时消费（DOWN/repeat/UP 全拦，停录只认非 repeat 的 UP），**平时完全放行**（线控切歌、相机键启动相机不受影响）
- **覆盖边界（Android 平台限制，无法突破）**：电源键、Home 等系统保留键任何第三方应用（含无障碍服务）都收不到 KeyEvent；厂商自定义侧键（努比亚滑动键、小米 AI 键等）不广播标准 KeyEvent——后者接入靠系统「应用快捷方式」映射（见下方「外部硬件快捷方式」，映射动作的 toggle 语义天然支持"再触发=停"）。部分 ROM 对媒体键的派发路径有魔改，耳机键实际可达性以真机为准
- **悬浮窗停止提示随开关切换**：语音速记 controller `start()` 开录时读同一 key 存快照 `singleClickStopEnabled`，`_StopHintPill` 据此选文案（开 →「单击音量键，停止并转写」；关 →「再次长按音量上键，停止并转写」）——文案必须与实际交互一致，措辞不准会让用户照做后只看到音量条、录音没停

### 按住说话（ptt_record，实验分支 2026-09-21）

**松手即停**的录音手势：绑定在长按槽位上，按住达阈值（复用 `volume_long_press_ms` 档位）即开录，**松开同一键**立即停录转写——与 `quick_record` / `overlay_record` 的 toggle 制（松手后继续录、再长按才停）根本不同。后端复用悬浮窗语音速记整条链路（隐藏窗直建 / pendingVoiceMemoStart 握手 / 四级 watchdog / 3s stop 回执兜底 / Pro 门禁），只改触发与收尾时机。

- **动作值 `ptt_record`**：Dart `VolumeGestureAction.pttRecord` ↔ Kotlin `ACTION_PTT_RECORD` 严格一致（跨端硬编码副本）；合法值集合双侧同步扩为 7 个；迁移推导永不产出它（只由设置页写入）
- **仅长按两槽位提供**（设置页 chip 只在长按行渲染）：松手停录依附「按住中态」，双击槽位触发即抬手、无按住中态
- **与既有手势的冲突面（刻意收敛到最小）**：短按不受影响——阈值未到即松手 = 长按计时取消，回落双击检测/调音量路径，**无需把其他槽位设成 none 即可共存**；`wasLongPress` 短路保证 PTT 松手不进双击；单击停录/watchdog 等路径提前收尾会话时，PTT 松手走幂等 no-op
- **Kotlin 会话跟踪**（`pttHoldActive` / `pttHoldKeyCode` / `pttReleasePending`）：UP 只认发起会话的那一键（键码 DOWN 时随 `currentLongPressAction` 一并缓存），按住 A 键录音时另一键的 UP 不会误停；`executeGestureAction` 分发入口不变，键码经 `currentLongPressKeyCode` 传入 trigger
- **竞态兜底（PTT 短按住让两条旧竞态变成常态，Kotlin 侧必须兜）**：
  1. 松手早于 Dart 就绪（`pendingVoiceMemoStart` 仍挂着）→ 取消挂起启动 + `hideOverlay()` 收掉未揭示隐藏窗——照发 stop 会被未注册的 handler 静默丢弃，等 dartReady 补发启动后录音开始却没人停
  2. 松手早于 Dart 开录完成（start 的 await 链在跑，`stop()` 非录音态守卫会 no-op 丢弃早发的 stop）→ 置 `pttReleasePending`，`voiceMemoStarted` 回执到达时补发一次 stopVoiceMemo（3s 回执超时兜底照排）
- **麦克风互斥的让位差异**：主 APP 录音中触发 PTT 直接不开录（与 `overlay_record` 的「退回显示浮窗」不同——松手即停的瞬时手势不该顺手改变浮窗可见性）
- **停止提示文案**：`startVoiceMemo` 负载新增 `ptt` key，Dart `OverlayVoiceMemoController.isPttSession` 快照，`_StopHintPill` 切「松开音量键，停止并转写」（优先级高于单击停录文案）；旧版本 Kotlin 不带此 key 按 false 兼容
- **不做主 APP 快捷录音版 PTT 的原因**：quick_record 靠 Intent 冷启动 Activity，启动期间 `is_recording` 未落盘，快速松手的 toggle 停录会被 Flutter 侧当成「开始」反向误触——松手即停要求停录指令低延迟且不依赖 Activity

### 剪贴板笔记（overlay_clipboard_note，2026-10-28）

用户需求：给一个手势槽位（如双击音量减）绑上后，按一下就把系统剪贴板**最近一条文本**直接存成随手记，**不需要展开悬浮窗再点 header 的剪贴按钮**。落库链路完全复用 2026-10-27 的 header 剪贴按钮（`_saveClipboardToNote`：`readClipboard` → `trim` → `insertDiary` → `DiarySyncBridge.bump()` → 静默刷新），只是触发入口从面板按钮换成音量键。

- **动作值 `overlay_clipboard_note`**：Dart `VolumeGestureAction.overlayClipboardNote` ↔ Kotlin `ACTION_OVERLAY_CLIPBOARD_NOTE` 严格一致（跨端硬编码副本）；合法值集合双侧同步扩为 8 个；迁移推导永不产出它（只由设置页写入）；4 个槽位都提供（双击也可用——它没有"按住中态"依赖，与 `ptt_record` 不同）
- **⚠️ 核心难点：不展开面板就没有窗口可借焦点**。Android 10+ 只允许持有输入焦点的应用读剪贴板，而展开面板刻意是 `FLAG_NOT_FOCUSABLE`（不抢用户 App 焦点，见 @floating-window.md「剪贴板存为笔记」小节）。浮窗**已显示**（把手/竖线/面板）→ 复用现有窗口走 `readClipboardWithFocus` 的临时提权；浮窗**不存在** → Kotlin 直建一个 `alpha=0 + NOT_TOUCHABLE` 的**临时隐藏窗**（复用语音速记冷启动的 312×84 直建机制，`showOverlay(hidden=true, revealOnUiReady=false)`），只为这次读取借焦点
- **临时窗的收尾（两层兜底）**：Dart 处理完（成功/失败/空剪贴板都发）回执 `clipboardNoteDone` → Kotlin 立即收窗；10s 超时（`CLIPBOARD_NOTE_TIMEOUT_MS`）兜底收窗，防 Dart 卡死留下看不见的窗口。收窗按 **View 身份比对**（`clipboardNoteView`），等待期间用户用别的动作重建了浮窗不会被误关；所有移窗路径（`hideOverlay` / `destroyOverlayEngine`）清空临时窗与挂起请求
- **`revealOnUiReady=false`**：`showOverlay` 新增该参数（默认 true 保持语音速记/按住说话/Pro 提示胶囊行为不变）；剪贴板临时窗**永不揭示**，不置 `pendingVoiceMemoReveal`——置了会让后续动作把"还有隐藏窗在场"误判成待揭示状态
- **Dart 未就绪**：`pendingClipboardNote` + `pendingClipboardNoteEphemeral` 挂起，`dartReady` 握手后补发（与 `pendingNewNote` 同机制）；持 `{ephemeral: bool}` 负载，Dart 只用于日志（收窗判断在原生侧）
- **互斥与门禁**：录音中直接 Toast「录音中，先结束录音再存剪贴板」不建窗（该判断先于 Pro 门禁——录音中但试用已过期的用户不该被提示胶囊顶掉正在录的胶囊）；其余走 `blockOverlayIfProLocked()`；震动一次（50ms/50）在原生触发时发出，Dart 成功路径 `haptic:false` 不再震，防两次震动贴脸
- **边界**：剪贴板为空/图片等非文本/系统拒绝读取 → Toast「剪贴板里没有可保存的文字」不落库；编辑中提示「先完成当前编辑」；`_savingClipboard` 防连点重复入库
- **未验证风险（需真机确认）**：`alpha=0` 临时窗能否拿到输入焦点理论上可行（焦点判定与 alpha 无关），但 `readClipboardWithFocus` 500ms 等焦点超时会安全降级为「剪贴板里没有可保存的文字」并收窗，不会卡死

### 代调音量的回退链与「被 ROM 拦截」检测（2026-11-14）

音量键上绑了**任何**手势（哪怕只有长按）后，无障碍服务必须消费全部按键事件（`return true` 防系统二次处理），系统原生调音量就永远不会发生，单击调音量全靠服务代调（亮屏 `adjustVolume`；熄屏态 `adjustVolumeFallbackChain`）。

1. **`adjustVolume(USE_DEFAULT_STREAM_TYPE, FLAG_SHOW_UI)`**——目标流由系统按场景解析（亮屏路径；熄屏路径直接跳本步之后的回退链）；
2. **回退链 `adjustVolumeFallbackChain`**（原名 `adjustVolumeInDoze`，2026-09-20 起熄屏态使用；2026-11-13 曾扩到「交互态即时回读未生效」，2026-11-14 因双格问题收回为**仅熄屏态**）：先 `adjustStreamVolume(STREAM_MUSIC)` 显式流绕开默认流解析，仍无效再 `setStreamVolume` 显式写值 ±1（需 manifest 声明 `MODIFY_AUDIO_SETTINGS`，normal 权限装包即授予）。

⚠️ **交互态为什么不能「回读未生效就当场补回退链」**（2026-11-14 真机 logcat 坐实）：`adjustVolume` 在部分 ROM（HyperOS 实测）是**异步落地**——调用返回后立刻回读仍是旧值；此时补一次回退链，等异步那次再落地就叠加成**单击 +2 格**（日志里 `adjustVolume 未生效 → 立刻回退链 → 媒体 66→86`，且上一拍的 adjustVolume 还会迟到近 1 秒，在下一拍补调时落地）。这不是 ROM 的双改，是本服务自己补出来的。熄屏路径没有前一次异步 `adjustVolume` 在飞，才可安全使用同级回退链。

- **为什么需要检测**：厂商管控（小米「媒体音量控制」/ vivo i管家权限、Android 17 后台音频限制等）会把代调请求**静默吞掉**——调用被收下、不抛异常、无音量条、两路音量均不变（2026-11-13 vivo X200 Pro 实测：亮屏后台态单击音量键几十次无一生效；同 HyperOS 2026-09-20 熄屏态症状）。用户侧表现是「绑了手势后单击音量键彻底没反应」，且**与绑了哪个手势无关**（双击/长按都会触发整键消费）。这类管控不在 Android 权限体系内：无法弹窗申请、无法查询状态，只能行为探测
- **探测与自动切换（`noteVolumeAdjustResult` → `verifyVolumeAdjust`）**：代调调用后媒体/铃声两路仍均未变化 → 先等 `VOLUME_VERIFY_DELAY_MS`（400ms）复核一次再判（vivo/HyperOS 实测合成调用异步落地，即时回读的「没变」不可信；当失败计数会把「只是慢」误判成「被拦」）；复核仍无变化即算一次确认失败（媒体或铃声任一路已在最大档还加 / 最小档还减属合法 no-op，不计数），**第一次确认失败就自动切入「放行式调音量」**（prefs `volume_key_passthrough`，见下节；功能由系统原生兜住，同时撤掉引导标记、失败计数清零）；**只有「本服务代调」档**连续 3 次确认失败才写 prefs 标记 `volume_adjust_blocked`（Dart 常量 `kVolumeAdjustBlockedKey`，Kotlin 写 / Flutter 设置页读）——放行态（native / auto 已放行）**不写也不累计**：此时音量由系统自己调，服务只能采样媒体/铃声两路，异步落地、边界、per-app 音量都会让「没变化」成为假信号，据此弹卡等于建议用户改成他已经在用的模式（2026-11-15 小米 15 误报）。设置页「音量键快捷操作」据此置顶显示引导卡（条件：服务开启 + 调音量方式=本服务代调 + 标记为真 + 仍有手势绑定——全解绑后按键走系统原生路径无从被拦），说明后果与解法（权限设始终允许 / 关「智能音量调节」），按钮走 MethodChannel `openAppDetailsSettings` 跳本 App 详情设置页（厂商权限页无可编程直达入口）
- **兜底坦白**：若拦截发生在 ROM 权限框架更上游，换 API 与补声明都救不回（HyperOS 实测：权限放开前 `setStreamVolume` 同样无效）——此时引导卡是唯一出口；每级回读日志（`媒体 X→X, 铃声 X→X（⚠️ 两路均未变化）`）能坐实「死在哪一层」
- **前台服务放行门槛（2026-11-14，`promoteToForeground`）**：Android 17「后台音频强化」是独立于厂商管控的一层系统门禁——调音量那一刻 App 必须有可见界面或正在运行前台服务（非 SHORT_SERVICE），否则 adjustVolume/adjustStreamVolume/setStreamVolume **全部**静默忽略（换 API 与补 manifest 权限都救不回；回读证据与 vivo X200 Pro 日志症状完全吻合，XGesture 的 VolumeControlHelper 注释也白纸黑字记载同款「ColorOS 等对非前台应用静默忽略」）。解法：无障碍服务连接时（`onServiceConnected`）自调 `startForeground` 把自己升级为 specialUse 前台服务（manifest 声明类型 + `PROPERTY_SPECIAL_USE_FGS_SUBTYPE=volume_key_gesture`）——生命周期天然等于「手势开启 = 资格在」，且绑定态服务原地升级不走 `startForegroundService`（后台调用会被 ForegroundServiceStartNotAllowedException 拒，豁免清单不含无障碍服务）。通知渠道 `IMPORTANCE_NONE`：通知栏不显示但前台资格照常成立（XGesture 同款手法）；⚠️ 必须先建渠道并回查存在再 `startForeground`（渠道缺失时 AMS 异步判非法通知强杀进程，try/catch 拦不住）；targetSdk 34+ 调 `startForeground` 必须显式传类型且与声明一致。整段 try/catch，失败只打日志不崩服务，由引导卡兜底。**待真机验证**：Android 17 设备 `adb shell cmd audio set-enable-hardening enable` 强制开加固复测 + `dumpsys audio` 查 `AudioHardening` 条目（`level: partial`=无前台服务、`level: full`=有但缺 while-in-use 能力）

### 放行式调音量：合成失败后把按键交还系统（2026-11-14）

前置结论（同日 vivo X200 Pro 日志坐实）：这台 ROM 无视前台服务资格，把第三方 App 的合成调音量**整条回退链**静默吞掉；但**系统自己处理物理按键调音量永远有效**（未绑定的音量减一键放行时音量照常变化）。规律是「系统刚处理过一次音量键、音量条在屏上」的那几秒里合成调用又能落地——说明拦截是 ROM 附加的条件门禁，只有 system uid 的按键处理不受限。

- **开关与切换**：prefs `flutter.volume_key_passthrough`（bool，默认 false），由 `verifyVolumeAdjust` 在「延迟复核仍无变化」的第一次确认失败时自动写入，`onKeyEvent` 每次按下实时读。**粘性**：拦截是条件性的（偶尔落一次地不代表性解除），不做自动回退；卸载重装或清数据复位
- **服务连接自检（`probeVolumeAdjustCapability`）**：`onServiceConnected` 后延 1.5s（`PROBE_DELAY_MS`，等系统音频服务就绪，避开开机/装包瞬间的瞬时拒绝）跑第一次——静默把媒体音量拨一格再写回（`flags=0` 不弹条、优先往下拨防还原失败变吵），400ms 后回读：变了 = 合成调用有资格，没变 = 等 1.2s（`PROBE_RETRY_DELAY_MS`）复测一次，两次都失败才预置放行态（健康 ROM 不被单次抖动误切）。这样用户在装包后**第一次按键就是原生的**，不用先白按几次；媒体正在播放时跳过（避免可闻波动），退回按键探测。还原后再复核一次并重试写回，最坏只剩差一格
- **放行态怎么走**：DOWN 不消费（`return false`），由系统原生调音量（单击 = 原生一格，也不会再出现「自己 +1 回退链又 +1」的两格）；框架 repeat 事件同样放行 → **原生「按住连调」自动恢复**，旧 `holdVolumeRunnable` 自排连调在放行态下不启动
- **手势不背音量副作用**：DOWN 时快照媒体/铃声当前值（`passthroughMusicBefore/RingBefore`），长按触发或双击确认时 `restorePassthroughVolume()` 用 `setStreamVolume(..., flags=0)` 写回——长按/双击这类手势键第一击被系统当成调音量改了值，不还原就是「每次长按录音都顺带 +1 格」。代价：受影响的 ROM 上做双击/长按手势时音量条会闪一下再复位（原生按键处理必然弹条，无法抑制）
- **长按的 UP 必须还给系统（2026-11-15 小米真机反馈）**：放行态下 DOWN 交给系统后，部分 ROM（HyperOS 实测）会在系统侧启动自己的「按住连调」，且不依赖后续事件流；长按触发后若连 UP 一起吞掉（`gestureTakeoverKey` 的旧行为），系统会以为键一直按着，把音量一路推到最大、录音期间也停不下来——这就是「长按录音时音量自动变最大」。修正：长按的 UP `return false` 还给系统终止连调，再延时 `PASSTHROUGH_LONG_PRESS_RESTORE_DELAY_MS`（150ms）等它落地后把媒体/铃声写回长按按下前的快照（`longPressRestoreMusic/Ring` 独立副本，不复用会被另一键覆盖的 `passthroughMusicBefore`）。repeat 仍吞（减少连调步进），只有 UP 放行
- **状态机边界**（`suppressedPressKey` / `gestureTakeoverKey`）：双击第二击在放行态必须吞掉（再放行就多一格），后续 repeat 一并吞；若第二击被按住最终没确认成双击，UP 只记日志、**不回落到合成调音量**（第一击已由系统调过）；放行态 + 按住过（repeat ≥ 1）在 UP 直接退出单击/双击状态机（同「按住连调已处理」的理由，避免白跳一格与污染双击计时）
- **不能放行的场景**：单击停录开启且正在录音时仍消费整键（单击语义是停录，不该顺带改音量）；两槽均 none 时本来就走系统原生路径不受影响
- **调音量方式（2026-11-14，设置页手动出口）**：prefs `volume_key_adjust_mode`（Dart `VolumeAdjustMode.prefKey`，取值 `auto` / `native` / `synth`，Kotlin `ADJUST_MODE_*` 同值——跨端硬编码副本）。`auto`（默认）= 上面的自检 + 失败自动切换；`native` = 强制放行（跳过自检，单击=原生一格、按住可连调，代价是双击/长按手势会先让音量跳一格、闪一下系统音量条再复位）；`synth` = 强制代调（不自动切换，被拦机型上单击会没反应，连续 3 次确认失败后出引导卡提示改回 `native`）。Kotlin 每次按键实时读，脏值回落 `auto`；选 `native` 或切回 `auto` 时设置页都顺手撤掉引导卡（自动档会重新自检/探测，卡片已无意义——旧实现只清 native，误报过的用户切回自动仍一直看到卡片）；切回 `auto` 时另清掉自动判定的 `volume_key_passthrough` 并经 MethodChannel `reprobeVolumeAdjust`（MainActivity → 服务静态实例）让服务立即复检——不清旧结果的话「自动」会继续沿用上次的放行态，3 秒内再重读两次标记让 UI 反映探测结果。存在意义：自检极端情况下可能误判，需要给用户/客服一个一键纠正的出口
- **「当前实际」可见性（2026-11-15 用户要求）**：设置页三态选择器下方常驻一行「当前实际：代调/放行」——`native`/`synth` 由档位直接决定，`auto` 由原生探测写入的 `volume_key_passthrough` 决定（重读时机：进场、resume、切回自动后的 1s/3s）。动机：`auto` 档内部可能已切放行态，用户只看到「自动」二字，音量条莫名出现时无法判断是自动切换还是自己选了系统原生。同名信息进日志：每次 DOWN、服务连接、自检预置放行、失败自动切换四处都带 `调音量方式=<mode>, 实际=放行(系统原生)/代调(本服务)`，排查时不再需要猜 prefs
- **结果核对**：放行态单击后 300ms（双击槽 none 时立即）回读媒体/铃声，与快照比对交给同一个 `noteVolumeAdjustResult`——正常放行则计数清零；放行态的「没变化」只记日志、不计数也不写引导卡（2026-11-15：系统自己调音量时采样盲区太多，假阳性会把健康手机误标成「被拦」）

### 配置迁移（旧 key → 槽位推导）

旧版 4 个 key（`volume_key_mode` / `overlay_volume_up_long_press` / `overlay_volume_up_action` / `double_click_text_note`）重构后**不再被写入**，落盘保留仅作迁移 fallback 输入源。

**推导规则**（新 key 不存在/非法时生效，Dart 与 Kotlin 双侧内置同一套）：

| 槽位 | 推导规则（优先级从上到下） |
| --- | --- |
| 长按上 | `overlay_volume_up_long_press`=true →（`overlay_volume_up_action`=='record' ? `overlay_record` : `show_overlay`）；否则 mode ∈ {up, both} → `quick_record`；否则 `none` |
| 长按下 | mode ∈ {down, both} → `quick_record`；否则 `none` |
| 双击上 | mode ∈ {up, both} 且 `double_click_text_note`≠false → `quick_text_note`；否则 `none` |
| 双击下 | mode ∈ {down, both} 且 `double_click_text_note`≠false → `quick_text_note`；否则 `none` |

双侧分工：

- **Kotlin fallback 是核心**：无障碍服务常驻后台，App 未打开时也要正确分流。每次按键 `getGestureAction()` 直接读落盘 prefs——新 key 合法直接用，缺失/非法走内置迁移推导（`migrateLongPressUp` 等 4 个函数），无任何 MethodChannel 通信
- **Dart 侧仅设置页显示层推导**：`loadVolumeGestureActions()` 发现槽位缺失/非法时用 `migrateVolumeGestures()` 纯函数补齐显示，**不写回 prefs**；用户在设置页改动槽位时才写入新 key（`_saveGestureAction` 是新 key 的唯一写入方）
- 全新安装（旧 key 也不存在）按旧版默认值（mode='down' + 双击开）推出上文出厂默认

## 架构

### 原生层（Android）

- **VolumeKeyAccessibilityService.kt** - 无障碍服务，统一手势状态机（`onKeyEvent`）
  - **入口**：读该键的长按+双击两个槽位动作，都为 `none` → `return false`（音量键完全还给系统，等价旧 mode=off）
  - **ACTION_DOWN**：取消 pendingSingleClick；长按槽有动作才缓存 `currentLongPressAction` + 启动长按计时（`longPressHandler.postDelayed`，时长读 prefs 档位，默认 400ms）。长按槽=none 时不启动计时——**按住不放由「按住连调」接管**（见下）；框架 repeat DOWN 事件直接吞掉（自排驱动，不依赖 ROM 是否派发重复事件）。**放行式调音量开启时**（见前文小节）：非双击第二击的 DOWN 一律 `return false`（快照当前音量后交系统原生处理），repeat 也放行交给原生连调；双击第二击吞掉并置 `gestureTakeoverKey` / `suppressedPressKey`
  - **按住连续调音量接管（2026-09-28）**：双击槽占用整键后，系统原生「按住音量键连调」必然失效——原生连调依赖系统收到未消费的 DOWN 事件流，而双击检测必须消费整键（第一次单击延迟 300ms 确认无第二击），这是结构性冲突无法「释放」。故在**长按槽=无动作**时由服务代为还原：DOWN 排定 500ms 初始延迟（对齐原生 repeat 起始），到期按 100ms/步重复 `adjustVolume`；UP 撤销计时，已连调过的按压跳过单击/双击状态机（防抬起被当第一次单击白跳一格）。用 Handler 自排而非依赖 repeat 事件（三星 ROM 不发送重复事件，longPressHandler 同款考量）。长按槽有动作时按住归手势不接管；录音中+单击停录开启时不接管
  - **ACTION_UP**：移除长按计时 → `wasLongPress` 短路（长按已处理，不再进双击；放行态在前一阶段已由 `longPressRunnable` 还原音量）→ 放行态 + 按住过短路（原生连调已表达意图）→ 双击槽有动作走 300ms 同键双击检测（第二次抬起时**先** `restorePassthroughVolume` 再 `executeGestureAction`；录音中与非录音态同一套，2026-09-15 前录音中会短路直接调音量、导致双击停录失效）；双击槽无动作则**立即调音量**（不配双击的键单击没有 300ms 延迟，本次重构的体验优化）；放行态单击不再合成调用，只补 keep_muted 标记与结果核对
  - **`executeGestureAction(action, source)`**：4 槽位动作的唯一分发入口（`when` → `triggerQuickRecord` / `triggerQuickTextNote` / `triggerShowOverlay` / `triggerVoiceMemoOverlay` / `triggerOverlayClipboardNote` 等）；`source`（「长按」/「双击」/「外部快捷方式」默认值）只进分发入口日志定位触发来源，trigger* 内部日志不再硬编码手势名
  - **`getGestureAction(prefs, newKey, migrate)`**：新 key 合法直接用，否则 Kotlin 侧内置迁移 fallback
  - 录音状态感知：SharedPreferences 的 `is_recording` 标志
  - `onInterrupt` 补齐了长按 Handler 清理（原 DOWN/UP 清理不对称）
  - 本次重构删除：`getVolumeKeyMode` / `isKeyMonitored` / `shouldInterceptVolumeUp` / `getOverlayVolumeUpAction`（旧开关读取）、`isOverlayLongPressTriggered` / `lastKeyCode`（死字段）、`overlayLongPressHandler` / `overlayLongPressRunnable`（两套长按 Handler 合一）、`triggerQuickTextNote` 内 `double_click_text_note` 开关检查（改由双击槽位=none 表达关闭）
  - 不动：`extractShortcutType` 的 `quick_record` / `quick_text_note` intent 识别（槽位动作仍走此链路）、`show_overlay` 死分支（保留待后续清理）、锁屏 flags
- **MainActivity.kt** - Flutter-Native 桥接
  - MethodChannel 处理：`moveTaskToBack`、`openAlarmApp`、`isAccessibilityServiceEnabled`、`muteMedia`、`restoreMedia`（本次重构删除 `showAccessibilityOverlay` / `hideAccessibilityOverlay` / `openOverlaySettings` 三个方法及 MIUI 跳转私有函数）
  - Intent 路由：解析快捷方式 Action，传递给 Flutter 层
  - 冷启动处理：`handleShortcutIntentOnColdStart()`

### Flutter 层

- **main.dart** - 接收快捷方式 Intent，触发对应操作（`quick_record` / `quick_text_note` 动作仍走此链路）
- **settings_tab.dart** - "音量键快捷操作"分区：服务状态行 + 4 行手势选择器（每行 = 手势标题 + Wrap ChoiceChip：无动作 / 显示悬浮窗〔Pro〕/ 悬浮窗录音〔Pro〕/ 悬浮窗笔记〔Pro〕/ 剪贴板笔记〔Pro〕/ APP内录音 / APP内笔记 / 按住说话〔Pro，仅长按两行〕）+ 前往系统设置按钮 + 静音提示开关
- **lib/utils/volume_gesture_config.dart** - 槽位/动作常量 + 迁移推导纯函数（`VolumeGestureAction` / `VolumeGestureSlot` / `migrateVolumeGestures` / `loadVolumeGestureActions`，含 20 个单元测试）

## 事件流程

### 长按（阈值可调，默认 400ms）

```
音量键按下(DOWN) → onKeyEvent() 读长按槽动作（=none 则不启动计时）
                → 阈值计时到期（longPressRunnable，时长读 volume_long_press_ms 档位）
                → executeGestureAction(长按槽动作)
                ├─ quick_record    → 震动(100ms, 70) + quick_record Intent → Flutter 录音开始/停止(toggle)
                ├─ quick_text_note → 震动(50+50+50ms, 80) + quick_text_note Intent
                ├─ show_overlay    → 显示/隐藏悬浮窗（详见 @floating-window.md）
                ├─ overlay_clipboard_note → 读剪贴板最近一条文本存为随手记（不展开面板，见专节）
                └─ overlay_record  → 悬浮窗语音速记 toggle（详见 @floating-window.md）
音量键抬起(UP)   → 移除长按计时 → wasLongPress=true 短路返回（不进双击检测）
```

### 双击（300ms 同键窗口）

```
第一次单击抬起(UP) → 记录 lastClickTime/keyCode + 排定 300ms 延迟调音量(pendingSingleClick)
                    （录音中与非录音态同一套，见「录音期间的音量键行为」）
300ms 内同键第二次按下(DOWN) → 取消延迟调音量
第二次抬起(UP)    → 双击确认 → executeGestureAction(双击槽动作)
300ms 超时未二击  → pendingSingleClick 执行调音量（单击 = 正常调音量，只是晚 300ms）
```

## Flutter-Native 通信

### Intent

- `quick_record` - 快速录音（`quick_record` 动作触发）
- `quick_text_note` - 新建文本笔记（`quick_text_note` 动作触发）

### SharedPreferences 桥接

- `volume_gesture_long_press_up` / `volume_gesture_long_press_down` / `volume_gesture_double_click_up` / `volume_gesture_double_click_down` (String) - Flutter 写入（设置页 `_saveGestureAction`），原生每次按键直接读落盘 prefs（无需 channel 通知）
- `volume_long_press_ms` (Long) - 长按触发阈值毫秒（Flutter `setInt` 写入 `_saveLongPressMs` 但落盘即 Long，原生必须 `getLong` 读否则崩，见上文；缺失/脏值/越界（[50,2000] 范围外）回落 400）
- `single_click_stop_recording` (bool) - 录音中单击结束录音开关（Flutter 写入 `_saveSingleClickStop`，原生 `isSingleClickStopEnabled()` 每次按键实时读；与 `keep_muted_on_volume_down` 互斥由设置页保证；默认关）
- `volume_adjust_blocked` (bool) - 「代调音量被 ROM 静默拦截」引导标记（**原生写入** `noteVolumeAdjustResult`；仅「本服务代调」档连续 3 次确认失败才写，放行态不写不累计；自检通过、任一路恢复变化、切到自动/原生时自动撤销；默认 false；设置页只在「本服务代调」档展示）
- `volume_key_passthrough` (bool) - 放行式调音量开关（**原生写入**：自检两次被吞 / 「自动」档确认失败自动置位；`onKeyEvent` 每次按下实时读；粘性，默认 false；设置页切回「自动」时清空）
- `volume_key_adjust_mode` (string) - 调音量方式（`auto` / `native` / `synth`，默认 `auto`；**设置页写入**，Kotlin 每次按键实时读；脏值回落 `auto`。三档语义见「调音量方式」小节）
- `is_recording` (bool) - Flutter 写入，原生读取，录音状态感知
- `keep_muted` (bool) - 原生写入，用户按音量减时标记保持静音
- 旧 key（`volume_key_mode` / `overlay_volume_up_long_press` / `overlay_volume_up_action` / `double_click_text_note`）：仅作迁移 fallback 输入源，不再写入

### MethodChannel

- `isAccessibilityServiceEnabled` - 检查无障碍服务是否已启用
- `openAppDetailsSettings` - 跳本 App 的系统详情设置页（拦截引导卡出口；厂商权限页无可编程直达入口）
- `muteMedia` - 保存当前音量并设为 0
- `restoreMedia` - 恢复原始音量（除非 `keep_muted` 为 true）

## 录音期间的音量键行为

2 条刻意保留的行为 + 1 条 2026-09-15 的行为变更 + 1 条 2026-09-19 的可选变更：

1. **录音中长按仍触发**——`longPressRunnable`（阈值档位时长，默认 400ms）不被 `is_recording` 拦截，`quick_record` / `overlay_record` 的 toggle 停录语义依赖于此（长按一下开始、再长按一下停止）
2. **录音中与非录音态同一套单击/双击状态机**（2026-09-15 变更）——旧版录音中不进双击检测、单击立即调音量，导致「双击 quick_record 开始的录音无法再双击停止」（真机踩中：第二次双击被当成两次单击调音量，录音开始时临时静音的媒体音量条被弹出，误认为「按音量加变静音」）。现在录音中双击 = 槽位动作 toggle 停录，代价仅是录音中单击调音量延迟 300ms 等双击窗口超时（与非录音态单击体验一致）。附带差异：双击确认走 `executeGestureAction` 不经过 `adjustVolume`，录音中双击音量减**不会**再误标 `keep_muted`（旧短路版会把两次误判的单击都标记）；保持静音仅在录音中**单击**音量减（300ms 超时路径）时标记
3. **长按后的 UP 不进双击**——`wasLongPress` 短路，避免"长按 600ms 松手"被误判为双击序列的一部分
4. **录音中单击改停录**（2026-09-19，`single_click_stop_recording` 开启时）——两处单击路径（双击槽超时兜底 / 双击槽 none 立即路径）在执行时实时判定：`isSingleClickStopEnabled() && isRecordingActive()` → `stopActiveRecording()`，否则维持原 `adjustVolume` 调音量。此时 keep_muted 永不会被标记（互斥开关保证 `keep_muted_on_volume_down` 已关，且停录路径不经过 `adjustVolume`）；耳机线控/相机键同样生效（见「录音中单击结束录音」小节）

其余照旧（仅在**未开启**单击停录时成立）：

- 录音中单击音量减（300ms 超时后）→ `adjustVolume` 设置 `keep_muted` 标志
- 录音结束后恢复音量时检查 `keep_muted`：
  - `keep_muted = false` → 恢复原始音量
  - `keep_muted = true` → 保持静音

## 媒体静音机制

快捷录音时自动静音其他媒体（如音乐、视频）：

```
开始录音 → muteMedia()
         → 保存当前音量到 _savedVolume
         → 设置媒体音量为 0

停止录音 → restoreMedia()
         → 检查 keep_muted 标志
         → keep_muted=false → 恢复 _savedVolume
         → keep_muted=true → 保持静音（用户主动选择）
```

## 震动反馈模式

| 操作             | 时长       | 振幅 | 说明             |
| ---------------- | ---------- | ---- | ---------------- |
| 长按触发录音     | 100ms      | 70   | 单次震动         |
| 双击触发笔记     | 50+50+50ms | 80   | 波形震动（两段） |
| 录音开始（快捷） | 100ms      | 70   | 确认录音已开始   |
| 录音停止（快捷） | 100ms      | 70   | 确认录音已停止   |
| 显示悬浮窗       | 100ms      | 70   | 召唤确认         |
| 悬浮窗显示中 toggle 隐藏 | 50ms | 60  | 短震             |
| 悬浮窗语音速记开始 | 100ms    | 70   | 确认录音已开始   |
| 悬浮窗语音速记停止（toggle） | 50ms | 50 | 短震           |
| 剪贴板笔记       | 50ms       | 50   | 原生触发时一次；Dart 落库成功不再震（haptic:false） |

## 关键文件

| 文件                                                                              | 说明                          |
| --------------------------------------------------------------------------------- | ----------------------------- |
| `android/app/src/main/java/com/shengwuji/app/VolumeKeyAccessibilityService.kt`   | 无障碍服务（手势状态机）      |
| `android/app/src/main/java/com/shengwuji/app/MainActivity.kt`                    | 原生桥接                      |
| `lib/utils/volume_gesture_config.dart`                                            | 槽位/动作常量 + 迁移推导 + 长按阈值档位（VolumeLongPressMs） |
| `lib/main.dart`                                                                   | 快捷方式 Intent 处理          |
| `lib/settings/volume_key_settings_page.dart`                                      | 「音量键快捷操作」二级页：4 槽位手势选择器 UI + 长按阈值档位选择器（settings_tab.dart 保留入口行） |

## 外部硬件快捷方式（努比亚滑动键等，2026-09-12 起）

努比亚 Z60S Pro 等机型的侧边滑动键（及灵动键类硬件）在系统设置里只能映射到**应用快捷方式**，拿不到按键事件——此类硬件接入靠静态快捷方式 + 透明分发层，而非扩展手势槽位：

```
滑动键（系统映射快捷方式）
  → 静态快捷方式 overlay_record（shortcuts.xml，label「悬浮窗语音速记（再触发停止）」）
    或 show_overlay（label「显示悬浮窗（再触发隐藏）」，2026-10-20 新增）
  → ACTION_OVERLAY_RECORD / ACTION_SHOW_OVERLAY Intent
  → ShortcutDispatchActivity（透明无 UI，空 taskAffinity 独立 task，不拉主 App 前台）
  → VolumeKeyAccessibilityService.executeGestureAction("overlay_record" / "show_overlay")（同进程静态 instance 引用）
  → triggerVoiceMemoOverlay() / triggerShowOverlay()——与音量键手势同一链路，toggle / Pro 门禁 / 麦克风互斥 / watchdog 全部复用
```

- **两条悬浮窗快捷方式的分工**：`overlay_record` = 按一下开录再按一下停（toggle）；`show_overlay` = 按一下显示并展开面板、再按一下隐藏（toggle）——后者适合只想把悬浮窗当「随手记面板」呼出查看/手输的场景。两者共用 ShortcutDispatchActivity 同一分发层，服务不可达重试与 Toast 引导完全一致

- **服务不可达重试**：分发层以 350ms × 6 重试等服务绑定（进程刚重启的竞态窗口），仍不可达 Toast 引导开启无障碍服务——悬浮窗动作本就以服务启用为前置（与音量键手势同款要求）
- **quick_record 不走此链路**：主 App 录音需要 Activity（锁屏显示/页面切换），静态快捷方式仍直落 MainActivity（现状不变）
- 反馈来源：滑动键上滑呼出快捷录音正常，下滑（系统"退出应用"动作）后录音不停——由此同时落地了**快捷录音「退出即停」**：lockedMode 会话退后台 + 亮屏 → 自动停录转写（息屏续录/手动会话不受影响，详见 @speech-recognition.md「快捷方式（系统）」小节）

## 前置条件

- 用户需手动启用无障碍服务（设置 → 无障碍）
- 应用无法自动启用无障碍服务（Android 限制）
- 设置页面提供引导入口

## 相关文档

- @speech-recognition.md - 语音识别整体流程
- @state-management.md - 状态管理架构
- @floating-window.md - 悬浮窗（`show_overlay` / `overlay_record` 动作的实现细节）

## Changelog

- 2026-11-15：设置页可见「调音量方式」实际路径 + 日志补排查锚点（用户反馈：明明选的是「自动」却在长按录音时看到系统音量条，不知道是自动档内部切了放行）——①「调音量方式」选择器下方新增「当前实际：代调/放行」一行：native/synth 由档位决定，auto 读原生探测写入的 `volume_key_passthrough`（进场 / resume / 切回自动后 1s、3s 各重读一次，探测在原生侧异步完成）；②Kotlin 新增 `currentAdjustRoutingLabel`，DOWN 日志与服务连接日志携带 `调音量方式=<mode>, 实际=放行(系统原生)/代调(本服务)`，自检预置放行、失败自动切换两条日志也带上实际路径——音量条出现时一眼区分「自动内部切换」与用户显式选原生；③新增 `volume_key_adjust_mode` 测试 3 个断言（默认自动=代调、resume 读到放行标记、native/synth 的固定文案），延迟重读用可取消 Timer，dispose 清理；flutter analyze 0 error、flutter test 全过、compileDebugKotlin 通过；docs 同步

- 2026-11-15：修「音量键调音量被系统拦截」引导卡误报且切回自动后不消失（用户小米 15：自动档一切正常，为测试切到「系统原生」后卡片出现；再切回自动，双击/长按已确认走服务代调、不再闪系统音量条，卡片却一直挂着）——根因①放行态（native / auto 已放行）仍拿「媒体/铃声两路都没变化」判定 system uid 被拦，但此时音量由系统自己调，异步落地、边界 no-op（且边界只查媒体不查铃声）、per-app 音量都会让采样看不到变化，连点三次即误标，卡片文案却建议改成用户已经在用的「系统原生」；②设置页只在选 native 时撤卡，切回 auto 只清放行态 + 复检，复检成功也不清标记，而双击/长按手势根本不经过 `noteVolumeAdjustResult`，没有「恢复生效」机会，卡片就永久挂着。修法：①`verifyVolumeAdjust` 只在强制代调（synth）档写标记，放行态不写不累计，auto 切放行后失败计数清零；②边界 no-op 改为媒体或铃声任一路在边界都不计数；③自检成功顺手撤历史标记；④设置页切回自动也撤卡，卡片展示条件加「调音量方式=本服务代调」；widget 测试补自动/原生档不显示、切回自动清标记共 3 例
- 2026-11-15：修放行态长按录音时系统音量一路升到最大（用户在小米上把「调音量方式」设为系统原生后复现：长按音量上→录音悬浮条出现，同时音量被推到最大；录音期间只有通过按键让系统重新收到完整按键周期后才停；vivo 因系统侧不自行连调反而没暴露）——根因：放行态 DOWN 已交给系统，HyperOS 在系统侧启动「按住连调」且不依赖后续事件；长按触发后 `gestureTakeoverKey` 把 repeat 和 UP 全吞掉，系统收不到抬起，连调永不终止。① 长按的 UP 改为 `return false` 还给系统（repeat 仍吞，减少步进），系统收到 UP 才终止连调；② 新增 `restoreLongPressPassthroughVolume`：长按触发时另存媒体/铃声快照（`longPressRestoreMusic/Ring`，避免被按住期间另一键覆盖），UP 放行后延时 `PASSTHROUGH_LONG_PRESS_RESTORE_DELAY_MS`（150ms）等系统落地，再以 `flags=0` 写回按下前值，抹掉按住期间被连调抬上去的格子；③ 日志新增「UP 长按已触发（放行态：UP 还给系统终止连调…）」与「长按松手还原媒体音量 X→Y」两条排查锚点；compileDebugKotlin 通过；docs 同步（放行式小节 + changelog）；真机复测待装包
- 2026-11-14：修交互态单击音量键偶发 +2 格（用户反馈单击音量一次跳两格；20:59 logcat 坐实：`adjustVolume` 在 HyperOS 上异步落地，调用返回后即时回读仍是旧值 → 当场补回退链 → 前一次 `adjustVolume` 稍后（实测迟到近 1 秒、常在下一次按键时）落地，两次叠加成一格或两格）——① `adjustVolume` 交互态**不再**「即时回读未变化就补回退链」，只发一次 `adjustVolume`，失败判定统一交给 `noteVolumeAdjustResult` 的 400ms 延迟复核（只是慢 → 清零；确认没变 → 计数并 auto 档切放行式，下一次按键由系统原生兜住，最多白按一次；服务连上自检可提前识别被拦 ROM，实际零白按）；② 回退链 `adjustVolumeFallbackChain` 收回为**仅熄屏态**使用（该路径没有前一次异步 `adjustVolume` 在飞，不存在叠加），恢复其 2026-09-20 的定位；③ 交互态日志把「⚠️ 两路均未变化」改为「即时回读未变化：异步落地待 400ms 复核，不补调」，排查时不再误以为是失败证据；compileDebugKotlin 通过；docs 同步（代调链小节 + changelog）；真机效果待装包确认
- 2026-11-14：设置页「音量键快捷操作」新增「调音量方式」三态选择，给自动判定留手动出口（用户担心自检误判把健康 ROM 切到放行态后手势多闪音量条）——① prefs `volume_key_adjust_mode`（`auto` 默认 / `native` 强制系统原生 / `synth` 强制本服务代调），Kotlin `getVolumeAdjustMode` 每次按键实时读、脏值回落 `auto`，`isPassthroughVolumeEnabled` 改为偏好优先于自动判定结果；② `native` 跳过自检、音量键全部交系统原生（单击一定有效/按住可连调，代价是手势先跳一格再复位）；`synth` 不自动切换，确认失败满 3 次写引导标记（卡文案改为首推「改系统原生」）；③ 选 `native` 顺手撤掉引导卡；切回 `auto` 清掉 `volume_key_passthrough` 并经新增 MethodChannel `reprobeVolumeAdjust`（MainActivity → 服务静态实例）立即复检，避免「自动」沿用旧放行态；④ 自检加 `probeInProgress` 防并发探测（设置页可反复点「自动」）与延时/复测（承接 cacda4a）；新增 `volume_key_adjust_mode_test` 4 例（默认自动与文案 / 选系统原生落盘并撤卡 / 选本服务代调落盘 / 切回自动清放行态并请求复检）；flutter analyze 0 error、flutter test 1207 全过、compileDebugKotlin 通过；docs 同步（设置页结构与 prefs 清单）
- 2026-11-14：新增「放行式调音量」，合成链路连续失败后自动把音量键交还系统原生处理（同一用户装 D 版复测：前台化日志「无障碍服务已前台化」已出现但 vivo 仍吞合成调用；新日志规律铁证——只要系统刚处理过一次音量键、音量条在屏，合成调用立即落地，面板一消失又全失效，即 ROM 门禁只认 system uid 的按键处理；另「先按音量减再按音量上会+2 格」是本服务自己造成：`adjustVolume` 异步落地导致即时回读假阴性、回退链再补一次）——① prefs 粘性开关 `flutter.volume_key_passthrough`：失败判定改「延迟 400ms 复核」（异步落地的「慢」不再算被拦、也顺带解释了两格），复核确认后第一次失败即自动置位并撤引导标记（功能已由系统兜住，避免用户被误导去改系统设置），已放行仍连续 3 次失败才写 `volume_adjust_blocked`；服务连接时另有静默自检 `probeVolumeAdjustCapability`（连上 1.5s 后拨一格媒体音量再写回、`flags=0`、有媒体播放则跳过，失败 1.2s 后复测、两次都失败才预置），提前识别吞合成调用的 ROM，装包后第一次按键就是原生；② 放行态 DOWN/UP/repeat 全交系统（单击=原生一格，原生「按住连调」自动恢复、`holdVolumeRunnable` 不启动），单击停录+录音中例外仍整键消费；③ 手势不背音量副作用：DOWN 快照媒体/铃声，长按触发/双击确认时 `restorePassthroughVolume()` 以 `flags=0` 写回（代价：受影响 ROM 上双击/长按会闪一下音量条再复位）；④ 双击第二击吞掉、未确认成双击的按住不回落合成路径（`suppressedPressKey`），放行态按住过在 UP 退出单击/双击状态机；⑤ 放行态单击回读仍走同一个 `noteVolumeAdjustResult` 做结果核对；flutter analyze 0 error、flutter test 1203 全过、compileDebugKotlin 通过；真机效果待该用户装包确认
- 2026-11-14：无障碍服务前台化，过 Android 17「后台音频强化」放行门槛（借鉴 [XGesture](https://github.com/qpst4/XGesture) 的常驻 OverlayService 手法：同类产品就是靠手势开启期间常驻 specialUse 前台服务 + 低重要级隐形通知做到的，其 VolumeControlHelper 注释还记载了同款「ROM 对非前台应用静默拒音量」症状与回读回退链，反证本方向）——`onServiceConnected` 自调 `startForeground`（渠道 `IMPORTANCE_NONE` 通知栏不显示但前台资格成立；⚠️ 先建渠道并回查存在再前台化——渠道缺失时 AMS 异步判非法通知强杀进程，try/catch 拦不住，XGesture 踩过的坑；API 34+ 显式传 `FOREGROUND_SERVICE_TYPE_SPECIAL_USE` 与 manifest 新增的 `foregroundServiceType="specialUse"` + `PROPERTY_SPECIAL_USE_FGS_SUBTYPE=volume_key_gestures` 一致）；绑定态服务原地升级不走 `startForegroundService`（后台调用可能被 ForegroundServiceStartNotAllowedException 拒，豁免清单不含无障碍服务），服务销毁随系统注销无残留；整段 try/catch 失败不崩服务、由已上线的引导卡兜底；compileDebugKotlin 通过；**待真机验证**：Android 17 强制开加固（`adb shell cmd audio set-enable-hardening enable`）复测 + `dumpsys audio` 查 AudioHardening 条目消失
- 2026-11-14：调音量交互态回退链 + 「被 ROM 静默拦截」探测与设置页引导（用户反馈：vivo X200 Pro v1.6.0 绑定长按/双击快捷操作后单击音量键不调音量；日志埋点坐实是 vivo 把代调请求静默吞掉——`adjustVolume` 收下不执行、两路音量回读均不变、不抛异常，且 23:20 双击槽=none 时同样失效，证明**与绑了哪个手势无关**，只要键上有手势服务就整键消费、原生调音量必然不发生）——① manifest 补声明 `MODIFY_AUDIO_SETTINGS`（normal 权限装包即授予，部分 ROM 权限管控按此门禁放行）；② 回退链（`adjustStreamVolume(STREAM_MUSIC)` → `setStreamVolume` 写值 ±1）从熄屏态扩到交互态：`adjustVolume` 回读两路未生效即启用（`adjustVolumeInDoze` 更名 `adjustVolumeFallbackChain`，能救则救、救不回留证据）；③ 行为探测 `noteVolumeAdjustResult`：整链走完两路仍不变 → 连续计数（最大/最小档合法 no-op 不计），连续 3 次写 `volume_adjust_blocked` 标记，任一路恢复变化自动清零撤标记；④ 设置页置顶引导卡（条件：服务开启+标记为真+仍有手势绑定）：说明后果与解法（权限设始终允许/关「智能音量调节」/解绑即恢复），按钮走新增 MethodChannel `openAppDetailsSettings` 跳 App 详情设置页；厂商管控不在 Android 权限体系内无法弹窗申请也无法查询状态，行为探测+引导是唯一出路；新增 `volume_key_adjust_blocked_banner_test` 3 例（默认不显示 / 标记真+有绑定显示且按钮走对通道 / 全解绑不显示），flutter analyze 0 error、flutter test 全过、compileDebugKotlin 通过；真机效果待该用户装包确认

- 2026-10-28：新增第 8 动作 `overlay_clipboard_note`「剪贴板笔记」（用户需求：绑到双击键，一按就把最近一次复制的内容存进随手记，不用展开悬浮窗点剪贴按钮）——落库复用 header 剪贴按钮的 `_saveClipboardToNote`（读剪贴板→trim→insertDiary→DiarySyncBridge→静默刷新），只换触发入口；⚠️ 不展开面板时没有可借焦点的窗口（Android 10+ 读剪贴板需焦点），浮窗不存在时直建 `alpha=0 + NOT_TOUCHABLE` 临时隐藏窗（`showOverlay` 新增 `revealOnUiReady=false`，不置 pendingVoiceMemoReveal），Dart 回执 `clipboardNoteDone` 收窗 + 10s 超时兜底，收窗按 View 身份比对防误关用户重建的浮窗；录音中先于 Pro 门禁直接 Toast 不建窗；合法值集合 7→8（Dart/Kotlin 双侧同步）；新增通道契约测试 3 例 + 设置页 3 例 + 配置 1 例

- 2026-10-20：新增静态快捷方式 `show_overlay`「显示悬浮窗（再触发隐藏）」——把音量键手势的「显示悬浮窗」动作暴露给第三方额外按键（努比亚滑动键等）映射；复用 ShortcutDispatchActivity 分发层与 executeGestureAction 链路（toggle/Pro 门禁/震动全复用），服务侧零改动；shortcuts.xml 注册（图标：卡片蓝底+白色竖胶囊把手）+ manifest intent-filter 加 action + 分发层映射表与 Toast 文案泛化（「悬浮窗录音需要…」→「悬浮窗功能需要…」）

- 2026-09-28：新增「按住连续调音量」接管（用户反馈：双击槽位占用后，抖音/B站/微信里按住音量键无法连调音量）——根因是双击检测必须消费整键导致系统原生连调收不到事件流（结构性冲突无法「释放」，把 DOWN 还给系统则双击变成音量先跳两格+还触发动作）；长按槽=无动作时由服务代为还原：DOWN 排定 500ms 初始延迟后按 100ms/步重复 adjustVolume，UP 撤销且已连调的按压跳过单击/双击状态机（防抬起白跳一格+污染双击计时）；Handler 自排不依赖 ROM 是否派发 repeat 事件（三星不发，longPressHandler 同款考量）；长按槽有动作/录音中+单击停录开启时不接管；onInterrupt 补对称清理；compileDebugKotlin 通过
- 2026-09-28：新增「无障碍保活指南」三级页——音量键快捷操作二级页顶部常驻入口「音量键没反应？看这里」（无论服务当前开关状态都展示：此刻开着 ≠ 明天不被系统杀掉）；三级页 `lib/settings/accessibility_keepalive_page.dart` 纯说明无状态：原因解释（国产 ROM 省电策略杀后台顺带关无障碍）+ 六项自查清单（自启动 / 最近任务锁定 / 电池无限制+允许后台活动 / 后台弹出界面 / 锁屏显示 / 重开无障碍服务）+ 兜底建议（搜索引擎查「无障碍服务 保活 + 手机品牌」）+ 底部按钮直达系统无障碍设置（复用 openAccessibilitySettings）；步骤不做深链跳转——各家 ROM 路径差异大，跳不准反而误导；新增 accessibility_keepalive_page_test 2 例（六步渲染契约 + 按钮可点，视口拉高防 ListView 懒构建漏渲染下半屏）
- 2026-09-23（实验分支）：长按触发阈值新增「自定义」档——预设 200/300/400/700 之外可输入 [50,2000]ms 任意值（用户反馈「最短 200 仍太长」）；点自定义 chip 弹输入对话框，确认按钮在输入合法前禁用（「选中自定义就必须有值」由构造保证，取消/清空不落盘），再点已选中的自定义 chip 可重新编辑预填当前值，输入值恰为某预设时 UI 归位到该预设 chip；合法域从预设集合白名单放开为范围闭区间，Kotlin `getLongPressDurationMs` 同步改范围校验（`LONG_PRESS_MS_CHOICES` 集合删除，`LONG_PRESS_MS_MIN/MAX` 边界为新的跨端硬编码副本对，预设集合只剩 Dart 侧 chip 展示用途），旧档位 500/800/1200 落在范围内改为按原值继续生效（不再就近回落 400，尊重老用户当年显式选择）；行标题秒数显示非整百值改两位小数（如 0.15 秒，一位小数会误显 0.1）；值 <100ms（刻意单击的最短按压）时选择器下显警示文案：该键单击调音量/同键双击/按音量减保持静音/单击停录路径失效、每次按下直接触发长按动作（按住说话反而是受益者），均为「手势被挤掉」而非误触发，无需自动关任何开关；flutter analyze 0 error + flutter test 全过（normalize 组重写：自定义边界/旧档位存续/越界回落 + isCustom 5 例）
- 2026-09-21（实验分支）：新增第 7 动作 `ptt_record`「按住说话」（长按槽位专属，Pro 门禁同语音速记）——按住达阈值开录、松开同一键停录转写；后端复用悬浮窗语音速记全链路，Kotlin 新增 PTT 会话跟踪（pttHoldActive/pttHoldKeyCode/pttReleasePending：UP 只认发起键 + 松手两条竞态兜底：冷启动取消挂起启动 / 开录回执到达补发停录），startVoiceMemo 负载新增 ptt key（Dart isPttSession 快照切停止提示「松开音量键」）；短按不受影响（阈值未到回落双击/调音量），与其他槽位动作天然共存；设置页 chip 仅长按两行提供
- 2026-09-21：长按触发档位按用户实测反馈整体下调（400/500/800/1200 → **200/300/400/700ms**，默认 500 → 400）——旧最短档 400ms 体感仍偏钝（比 1.1.0~1.2.0 硬编码 500ms 时代的体感无实质差异），重度使用者宁愿改用双击；下限 200ms 用误触风险换响应速度（用户要求，刻意单击约 100~300ms 会误判，设置页副文案保留提示）；旧默认 500 不在新集合内，缺失/脏值/旧值统一就近回落 400（Dart normalize 与 Kotlin getLongPressDurationMs 同规则，老用户升级自动迁移无需显式迁移代码）；设置页 chips 改「很快0.2/快0.3/标准0.4/慢0.7」
- 2026-09-19：新增「录音中单击结束录音」（prefs key `single_click_stop_recording`，默认关）——录音中单击音量键/耳机线控键/相机键立即停录，无需再长按 toggle；与「按音量减保持静音」互斥二选一（设置页开一个自动关另一个，Kotlin 不重复校验）；Kotlin `stopActiveRecording()` 复用两条既有 toggle 停录链路（`stopVoiceMemo` / `triggerQuickRecord`），单击路径执行时实时重读开关与录音状态；悬浮窗停止提示文案随开关切换「单击音量键，停止并转写」；电源键/Home（系统保留）与厂商自定义侧键（不走标准 KeyEvent）无法覆盖
- 2026-09-19：长按触发阈值改为可调档位（400/500/800/1200ms，默认 500）——设置页「音量键快捷操作」新增档位选择器，prefs key `volume_long_press_ms`（Dart 写 / Kotlin 每次 DOWN 读，档位集合跨端硬编码副本须双侧同步），Kotlin `LONG_PRESS_DURATION_MS` 降级为回落默认值；下限 400ms 防刻意单击误判长按；槽位行标题「约0.5秒」随档位动态显示；双击窗口维持固定 300ms 不变
- 2026-09-15：录音中按键改走与非录音态统一的单击/双击状态机（移除「录音中单击立即调音量」短路）——修复双击 `quick_record` 开始的录音无法再双击停止；附带消除录音中双击音量减对 `keep_muted` 的误标；`executeGestureAction` 增加 `source` 来源参数（长按/双击/外部快捷方式）进分发日志，trigger* 内部日志去掉误导性手势名前缀
- 2026-08-29：重构为 4 手势槽位 × 6 动作统一矩阵（见文首引言）
