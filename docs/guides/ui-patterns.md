# UI 设计模式

## 布局架构

### 主脚手架（Main Scaffold）
- **键盘处理**: `resizeToAvoidBottomInset: true`
- 适配软键盘弹出时的界面调整
- **退出逻辑**: 双击返回键退出（调用 `moveTaskToBack`）

### 启动页（SplashScreen）
- **文件**: lib/splash_screen.dart
- 冷启动时显示，完成初始化后自动消失
- **视觉设计**（2026-09-24 重设计，方案 B「深海极光」，用户从配色预览中选定）：
  - 默认主题：深海三段渐变背景（`#0D1B2E→#13253C→#16304A`，`splashGradient`）+ 图标区冷蓝辉光（`#5A5E9EDC` 径向淡出，`splashGlow`）
  - 其余主题/自定义主题：回落各自纯色 `splashBackground`（SplashShell 统一处理两种路径）
  - 藏青版应用图标（120x120，`assets/icon/icon2.png` 与桌面图标同为 `#2C3E50` 底白线稿；2026-09-24 前是薄荷绿渐变底，与藏青背景撞色）
  - 应用名称 + "使用离线语音模型在本地完成识别，不上传任何数据"标语
  - 白底授权按钮（文字色随 `splashBackground`）
- **进度条（两段式，引擎延迟加载后无"加载引擎"阶段）**：
  - 0% → "正在准备语音模型..."（模型路径预加载）
  - 50% → 未授权时停在此处，页面显示"授权并开始"按钮等待用户点击；点击后 → "请求麦克风权限..."
  - 100% → 显示主界面（引擎不在此加载，首次录音时由日记页/随手记页触发，见 [postmortem-lazy-model-loading.md](postmortem-lazy-model-loading.md)）
- Android 12+ 系统启动画面背景色为 `#0D1B2E`（`values-v31/styles.xml` 的 `windowSplashScreenBackground`），与 Flutter 深海渐变衔接不跳色

### 浮动按钮定位
使用 `Positioned` widget 放置在外层 `Stack` 中：
- **目的**: 避免键盘弹出时按钮位置偏移
- **位置**: 固定在屏幕底部中央
- **两种模式**：
  - **锁定模式（isLockedRecording）**: 点击停止录音
  - **正常模式**: 长按开始录音，松开停止
- **视觉风格**: 黏土拟态（Clay Morphism），阴影质感
- **状态颜色**：
  - 灰色：禁用（模型未就绪）
  - 暗青色：模型未加载
  - 青色：就绪
  - 红色：录音中
  - 橙色：处理中

### 标签页特性

#### Record Tab（录制标签）
- **颜色主题**: 蓝色（Blue）
- **键盘处理**: 继承主脚手架设置

#### List Tab（列表标签）
- **颜色主题**: 橙色/青色（Orange/Teal）
- **功能**: 物品列表展示和搜索过滤

#### Diary Tab（日记标签）
- **颜色主题**: 青色（Teal）
- **键盘处理**: `resizeToAvoidBottomInset: false`（无文本输入框）
- **日记卡片交互**（2026-10-06 改版：长按让位大爆炸，编辑移到双击，取消双击跳 AI——AI 分享保留卡片底部按钮入口）：
  - 单击：复制内容到剪贴板（静默，无 Toast）
  - 双击：弹出底部编辑面板
  - 长按：大爆炸分词层（锤子 Big Bang 式模态，2026-10-08 起白底浅色化——白色主体 + 透出下层处压暗遮罩明暗分层、选中词块蓝底白字；词块点选/滑选/一键复制，词块区内容纵向居中；复用悬浮窗 `BigBangLayer`，经透明路由推入，层顶边按悬浮窗 8 条面板档位顶部高度取值=152dp 不撑满全屏；底部为透明关闭条——透出下层日记页、整条点击或中间 ✕ 按钮关闭，单手拇指可及；锁定打码卡先过认证、空占位行不触发）
  - 侧滑：归档（活跃日记）或删除（已归档日记）
  - **侧滑动效**：圆圈闭合动画，进度>60%图标渐变为柔红色，快速划动触发删除，动画完成后彻底隐藏防止幽灵卡片
  - **交换单击与双击**（设置页开关，prefs 历史 key `diary_card_swap_tap_longpress`）：开启后单击=编辑、双击=复制；长按大爆炸不受开关影响。修改后需重启 App 生效
- **查询答案区**：检测到"XX在哪儿"等查询语句时，卡片正文下方独立显示物品位置预填答案（详见下文"查询答案预填模式"）
- **归档视图**（2026-11-13 用户拍板，替代旧的列表内归档分区；2026-11-14 用户拍板改顶部双 tab）：已归档条目不再混排在主列表尾部分割线下方（活跃区 40~50 条时翻到底才见归档区）。入口形态演进：搜索框上方「已归档 · N 条 ›」入口行（0 条隐藏）→ **顶部「活跃 / 已归档」双 tab 切换条**（2026-11-14：入口行 + 归档视图返回行占高过多，改紧凑分段控件，高 28dp（2026-11-14 首版 34dp；2026-11-27 用户要求压缩顶部区，34 → 28，胶囊 30 → 24、字号 13 → 12.5，同时顶部留白 60 → 44、搜索行 54 → 40、列表前间距 10 → 8）；活跃在左已归档在右，打开页面默认落活跃区；已归档段常驻显示 0 条也在——tab 是常驻导航而非条件入口；已归档段文案带总数「已归档 · N」）——同一 DiaryTabState 内的模式开关（`_archiveView`，不 push 第二个实例：State 挂着生命周期观察者/录音/播放/转写监听，双实例会双重注册），切换统一走 `_switchDiaryMode`（点 tab 段或顶部横滑同入口，同时写 `_diarySlideDir` 滑动方向）→ refreshList 重查对应区块（归档视图列表只查归档行 `getDiaries archived:true`），恢复/划走删除/转写重试等交互照旧；**切换带滑动过渡**（2026-11-14 用户要求：纯瞬切不够直观）：列表区包 AnimatedSwitcher（KeyedSubtree key=`_archiveView`，数据回填不换 key 不打断动画），新旧列表整幅横向滑动（250ms，去已归档=新页从右滑入、回活跃=反向）；tab 条选中态由滑动指示 pill（AnimatedAlign+半宽浅色块）呈现，与内容滑动同向。**顶部横滑切 tab 只挂顶部区域**（tab 条+搜索框+标注筛选行，`_onHeaderHorizontalDragEnd`，velocity ±250 阈值）——笔记列表区的横滑是卡片的归档/删除手势（SwipeDismissCard），整页挂会被抢走；搜索框内横滑由 TextField 光标移动消费不误触。搜索与标注筛选在归档视图同样生效（SQL 层 AND 叠加），导出按钮不渲染（导出只覆盖活跃行）。主视图查询过滤归档行（`archived:false`），原「已归档」分隔线逻辑删除。条数为归档区总数口径（`countArchivedDiaries`，不随搜索/筛选变化），refreshList 每轮带一次 COUNT，归档/恢复/归档行真删的就地更新路径各自同步增减。**排序**：固定按归档时间，最新归档在最上（靠 v24 `diary.archived_at` 列；2026-11-14 用户拍板：回收站类视图统一按入档时刻——iOS 备忘录「最近删除」/Gmail 废纸篓同口径，同日简化掉先做的按创建时间互换切换，按原始时间找旧归档的场景由搜索+标注筛选覆盖）；存量归档/远端归档合入的行无归档时间，垫底按创建时间倒序。悬浮窗面板不受影响（归档区垫底+分隔线保持，见 floating-window.md）
- **归档后列表就地更新**（2026-11-11，2026-11-13 随归档视图简化）：左滑归档成功后不再 `refreshList()` 全量重查（会清四级解析缓存 + 每张可见卡重排 4 个 postFrame 解析，紧随划走动画占满 UI 线程，期间点底部 tab 卡约一秒），只把该行从列表移除 + tab「已归档」段计数 +1，一次 `setState` 收尾（原 `insertArchivedDiary` 插回归档块的实现随归档分区退役，工具与测试已删）；读路径用 `getDiaryById` 单行查，不再整表 `queryAllDiaries`
- **标注筛选**（2026-09-29；2026-10-20 加「普通」档；2026-10-22 去掉「全部」档改点选切换）：搜索框与导出按钮之间的筛选图标按钮展开/收起筛选行（默认收起，页面零常驻新增元素；筛选生效时图标右上角带标注色小圆点提示），单选四档 🔵普通/❗紧急/⭐收藏/💡灵感——不再设「全部」芯片（中字号下行宽放不下），改为**点一次选中、再点已选中芯片取消筛选（恢复全部）**，与搜索关键词在 SQL 层 AND 叠加（`DbHelper.getDiaries(keyword:, tag:)`），归档区同样参与过滤；筛选刷新同搜索走 `clearParseCaches: false` 纯过滤路径。「普通」= 无标注日记，走 `DiaryTag.filterNormal` 哨兵值（不落库，`getDiaries` SQL 层翻成 `tag IS NULL`），显示色与悬浮窗无标注卡片默认蓝 #6F9AF0 同源（`DiaryTag.normalColor`）
- **图片附件图标**（2026-10-24）：卡片日期/时长行末尾，仅有图的笔记（`image_count > 0`）显示 `Icons.image_outlined`（15dp，主题色），数量 > 1 时图标后跟张数；点击打开全屏图集（与悬浮窗共用 `OverlayImagePreview`，经 `fullscreenDialog` 路由推入，关闭回调 `maybePop`）。文件被外部清理时提示「图片文件已不存在」；锁定打码卡不显示图标（图片属笔记内容）。数量来自 `getDiaries` 计算列 `image_count`（本机截图 + `diary_images`），首图 `primary_image_path`
- **下拉刷新云同步**（2026-10-24）：列表与空态均可下拉（空态撑满视口 + `AlwaysScrollableScrollPhysics`），触发一次 WebDAV 手动同步后 `refreshList()` 重查；未配置时只刷新本地并提示「设置 → 云端同步」不联网；结果走 SnackBar，文案与悬浮窗共用 `CloudSyncResult.pullRefreshMessage`（成功无新增/带分项统计/友好错误）

#### Settings Tab（设置标签）

> **2026-09-16 二级页下沉**（commit 22906ad）：主页从 13 组长列表瘦身为「入口行 + 状态摘要」布局，低频配置移入 `lib/settings/` 二级页——识别与修正（热词替换 + 智能修正学习合并）、AI 应用分享、悬浮窗设置、音量键快捷操作、关于（更新日志/导出日志/开源许可），2026-10-06 起新增大爆炸搜索（搜索引擎 + 浏览器选择）。入口行返回后刷新摘要；prefs key 全部不变，各读取方零影响。共享组件在 `lib/settings/settings_widgets.dart`（SectionTitle/Card/EntryRow/ProBadge，主页 `_buildSectionTitle`/`_buildCard` 已改为委托）。预览稿见 [docs/previews/settings_refactor_preview.html](../previews/settings_refactor_preview.html)。
>
> **2026-10-22 第二批下沉**：外观（主题/深色模式/图标/字号/字体 + 标签外观）、日记智能与交互（笔记锁定/智能识别/智能查询/单击双击交换）、眼不见为净（隐藏存物品页/隐藏查物品页/后台隐藏）三组也从一级页收成入口行——一级页不再有外观与日记智能的分区卡片，三个二级页分别为 `lib/settings/appearance_settings_page.dart` / `diary_interaction_settings_page.dart` / `visibility_settings_page.dart`；「标签外观」从日记智能挪进「外观」页。

- 模型管理（内置状态 + 可选导入，入口注释隐藏中）
- 备份与恢复
- 电脑访问（局域网日记服务，按拍板保留一级页面）
- **支持作者分区**：Pro 付费解锁入口（诊断区与关于区之间）
- 眼不见为净 → 二级页：隐藏存物品页 + 隐藏查物品页（重启生效）+ 后台隐藏（写 prefs 即真值源、通道实时生效）
- 日记智能与交互 → 二级页：笔记锁定总开关、日记智能识别物品、日记智能查询物品位置、交换单击与双击
- 外观 → 二级页：主题 / 深色模式 / 图标 / 字号 / 字体（Pro 门禁）+ 标签外观（4 槽位图标与颜色）
- 识别与修正 → 二级页：热词编辑（已并入全量备份/恢复）+ 修正对管理入口 + 同音词上下文纠错开关
- AI 应用分享 → 二级页：日记分享跳转应用单选
- 音量键快捷操作 → 二级页：无障碍服务三态状态 + 4 手势槽位配置 + 调音量方式（自动/系统原生/本服务代调，2026-11-14）+ 录音静音/说完自动停止开关（主页入口行保留无障碍状态点，resume 自动重查）
- 悬浮窗 → 二级页：自动隐藏时长/停靠侧/贴边竖线两开关（Pro 门禁走 `ProGate.tryAccess`）
- 使用帮助 → 二级页：功能说明（2026-10-22 新增，`lib/settings/feature_guide_page.dart`）——按「存物品 / 查物品 / 随手记 / 悬浮窗 / 搜索与按键 / 识别修正 / 数据同步 / 外观安全」分组的全量操作指南，覆盖录入分隔词、查询双向说法、搬家模式撤销词、各页面手势、截图/语音搜索、快捷方式与黑屏限制。与随手记内置说明卡互补：说明卡是日记行、老用户升级看不到新增基础卡且可被删除，功能说明页是常驻入口，升级用户随时可查
- 关于 → 二级页：17 版更新日志时间线 + 导出运行日志 + 开源许可

## Widget 组织

### 关键文件
- [lib/main.dart](../lib/main.dart) - 应用入口、标签导航、浮动按钮定位
- [lib/splash_screen.dart](../lib/splash_screen.dart) - 启动页
- [lib/record_tab.dart](../lib/record_tab.dart) - 语音录制界面
- [lib/list_tab.dart](../lib/list_tab.dart) - 物品列表界面
- [lib/diary_tab.dart](../lib/diary_tab.dart) - 语音日记界面
- [lib/settings_tab.dart](../lib/settings_tab.dart) - 设置界面
- [lib/theme/app_theme.dart](../lib/theme/app_theme.dart) - 主题定义注册表（5 套预设）
- [lib/theme/app_theme_extension.dart](../lib/theme/app_theme_extension.dart) - 语义化色槽 ThemeExtension
- [lib/utils/icon_pack_switcher.dart](../lib/utils/icon_pack_switcher.dart) - Android 图标包切换 MethodChannel 桥接
- [lib/widgets/checklist_widget.dart](../lib/widgets/checklist_widget.dart) - 清单 markdown 渲染组件
- [lib/widgets/swipe_dismiss_card.dart](../lib/widgets/swipe_dismiss_card.dart) - 侧滑删除组件（圆圈闭合动画）
- [lib/widgets/location_answer_widget.dart](../lib/widgets/location_answer_widget.dart) - 查询答案预填区组件（3 种状态）
- [lib/widgets/item_transfer_widget.dart](../lib/widgets/item_transfer_widget.dart) - 物品转存横条组件（浅橙）
- [lib/widgets/pro_unlock_dialog.dart](../lib/widgets/pro_unlock_dialog.dart) - Pro 付费解锁弹窗（金边 Dialog + 微信/支付宝真实付款码）
- [lib/utils/query_detector.dart](../lib/utils/query_detector.dart) - 查询语句检测器（正则+填充词剥离）

### AI 应用选择
设置页面允许用户选择首选的 AI 应用进行日记分享：
- **支持应用**: ChatGPT, DeepSeek, Kimi, WeChat 等
- **启动方式**: `external_app_launcher` 包
- **持久化**: SharedPreferences

### 应用快捷方式
支持 Android 静态快捷方式：
- **"快速录音"** (`quick_record`)
- **"新建文本笔记"** (`quick_text_note`)
- **定义位置**: `android/app/src/main/res/xml/shortcuts.xml`
- **管理器**: `ShortcutManager` 单例
- **注册方式**: 静态注册（动态注册已停用）

## 触觉反馈

### 库
- `vibration: ^3.1.5`

### 震动模式详表

| 操作 | 时长 | 振幅 | 说明 |
|------|------|------|------|
| 日记保存 | 20ms | 40 | 轻柔确认 |
| 日记归档 | 20ms | 50 | 侧滑确认 |
| 日记删除 | 20ms | 50 | 侧滑确认 |
| 复制到剪贴板 | 30ms | 40 | 轻触反馈 |
| 短录音完成 | 50ms | 50 | 录音过短提示 |
| 长按触发录音（音量键） | 100ms | 70 | 原生层触发 |
| 录音停止（音量键） | 100ms | 70 | 原生层触发 |
| 双击触发文本笔记 | 50+50+50ms | 80 | 波形震动 |

### 优化
- `_hasVibrator` 在 `initState` 时缓存，避免重复平台调用
- 归档/删除反馈在侧滑手势完成那一刻触发

## 时间实体高亮

日记内容中的时间表达式自动高亮并可设置闹钟：

### 组件
- **TimeAwareText** (`lib/widgets/time_aware_text.dart`) - 富文本渲染，时间表达式蓝色高亮 + http(s) 链接下划线（见下文「正文链接」）
- **DartChronoParser** (`lib/utils/dart_chrono_parser.dart`) - 纯 Dart 中文时间解析器
- **AlarmDialog** (`lib/widgets/alarm_dialog.dart`) - 闹钟确认对话框

### 交互流程
```
日记内容 → DartChronoParser 解析时间表达式
        → TimeAwareText 蓝色高亮显示
        → 用户点击高亮文字
        → 弹出 AlarmDialog 确认
        → AlarmManager 定时触发 AlarmReceiver
        → MediaPlayer 循环响铃 + 通知栏控制（停止按钮 / 点击打开APP）
        → 3分钟无操作自动停止
```

### 支持的时间格式
- 相对时间："明天"、"后天"、"下周一"
- 绝对时间："下午3点"、"明天早上8点"
- 月日表达（2026-10-18 起）："1月5日"（中文数字同权"十月五号"）、裸"21号/21日"（本月未过取本月、已过滚下月、本月无该日顺延）、"下个月21号/这个月/本月/下下个月"、裸"下个月"（次月1日）；物品场景防误伤（"3号电池/3号楼/21号线/第21号"不识别），"5日后"归相对偏移不重复命中

## 正文链接（2026-10-27）

随手记与悬浮窗正文里的 http(s)/www 链接显示下划线，点击用系统浏览器打开（不内嵌 WebView）：

- **识别**：`lib/utils/link_text.dart#findTextLinks` 两处共用。只认 `http://` / `https://` / `www.`（`www.` 补 `https://`）；裸域名、邮箱、版本号不识别；中文紧贴网址按 ASCII 边界截断；尾部句号/逗号/多余右括号不入链接；成对括号（Wikipedia 词条）保留。带 256 条扫描缓存。
- **随手记**：`diary_tab.dart` 正文统一走 `TimeAwareText`（时间实体/链接都为空时内部退回普通 `Text`，折叠参数透传不变）。链接色 = `AppThemeExtension.linkColor`（跟随各主题 `timeHighlight` 蓝色），归档卡叠加删除线；点击 `launchUrl(LaunchMode.externalApplication)`，失败 SnackBar 提示手动访问。
- **悬浮窗**：`OverlayDiaryCard(onLinkTap:)` → `OverlayHome._onCardLinkTap` → `AccessibilityOverlay.openUrl`。悬浮窗 engine 无 Activity，`url_launcher` 不可用；原生 `Service.startActivity(ACTION_VIEW + FLAG_ACTIVITY_NEW_TASK)`，失败原生 Toast。彩色胶囊上链接取白色下划线（详见 [floating-window.md](../architecture/floating-window.md#正文链接2026-10-27)）。
- **时间实体让位链接**：两段区间重叠时链接优先——URL 路径里的日期（`https://a.com/2026/10/27`）不做时间实体，点整段网址都跳浏览器。
- **手势**：TextSpan 内 `TapGestureRecognizer` 在竞技场胜过卡片外层手势；随手记外层有 `onDoubleTap`，单击需等 300ms 双击判定窗口关闭（与时间高亮点击同口径）。
- **已知边界**：收起态胶囊不渲染链接（单行预览，点卡片展开）；清单卡（`ChecklistWidget`）条目里的链接暂不支持（行点击是勾选）。
- **测试**：`test/link_text_test.dart`（识别/切段/缓存无关边界）、`test/time_aware_text_test.dart`（链接与时间共存、外层手势）、`test/overlay_card_link_test.dart`（不误进编辑）。

## 随手记卡片正文高度动画（2026-11-11）

正文区外包 `FullWidthAnimatedSize`（`lib/widgets/full_width_animated_size.dart`）补间展开/收起高度，**宽度恒为满宽、不参与动画**。原生 `AnimatedSize` 的 Size 补间同时含宽高，`alignment` 是「在补间后的自身尺寸里摆放子项」：占位行是 `Row`（撑满整宽）、短正文 `Text` 收缩到内容宽，转写结束从占位行切到短正文时宽度补间期间窄正文被居中，文字先出现在右半边再滑回左首（用户反馈"来回跑"）。锁死满宽后只有高度补间；`topLeft` 兜底恒靠左。回归测试 `test/full_width_animated_size_test.dart`（断言中途 x 与终态一致、高度仍在补间）。

## 查询答案预填模式

日记卡片正文下方独立显示物品位置查询答案，**不修改 content 字段**。设计上与"时间实体高亮"完全对称（同样的懒加载缓存机制）。

### 组件
- **QueryDetector** (`lib/utils/query_detector.dart`) - 正则检测查询语句 + 剥离填充词
- **LocationAnswerWidget** (`lib/widgets/location_answer_widget.dart`) - 卡片下方独立答案区

### 渲染流程
```
日记卡片 build → _parseQueryAnswer(diaryId, content)（懒加载，1 帧后异步触发）
              → QueryDetector.detect(content) 检测是否为查询语句
              → 是 → DbHelper.searchItemsByName() 查询 items 表
              → 结果缓存到 _queryAnswerCache[diaryId]
              → setState 触发重渲染
              → LocationAnswerWidget 显示在文本之后、底部信息栏之前
```

### 三种显示状态

| 状态 | 视觉 | 内容 |
|------|------|------|
| 无匹配 | 灰色背景 | `❓ 没找到「物品名」` |
| 单匹配（1 条） | 浅青背景 | `📍 物品名 → 位置` |
| 多匹配（≥2 条） | 浅青背景 + 胶囊标签 | `📍 物品名 → 最新位置  +N` |

- "+N" 标签 N = matches.length - 1
- 点击 "+N" → 触发 `widget.onJumpToSearch(itemName)` → 跳转 ListTab 并预填搜索词
- `refreshList()` 时清空 `_queryAnswerCache` 和 `_queryingDiaryIds`（与 `_timeEntitiesCache` 同步）
- **长句跳过**：cleanText 长度 > `kDiaryShortTextMax`（默认 15 字）的日记不进行查询检测，避免长句里的"在哪里"被误判（详见"物品转存横条模式"的互斥规则）

## 物品转存横条模式

日记卡片正文下方独立显示"物品+位置"拆分预览，用户点击「转存」按钮后写入 items 表并删除原日记（含录音）。设计上与"查询答案预填模式"完全对称（同样的懒加载缓存机制）。

### 组件
- **ItemSplitter** (`lib/utils/item_splitter.dart`) - 静态工具类，`detect()` 返回 `ItemSplitResult?`，与录入页 `_smartSplit` 共用同一逻辑
- **ItemTransferWidget** (`lib/widgets/item_transfer_widget.dart`) - 浅橙背景的横条，左侧 `📦 物品 → 位置` 预览，右侧「转存」按钮

### 渲染流程
```
日记卡片 build → _parseItemSplit(diaryId, content)（懒加载，1 帧后异步触发）
              → ItemSplitter.detect(content) 检测是否为"物品+位置"模式
              → 命中 → 结果缓存到 _itemSplitCache[diaryId]
              → setState 触发重渲染
              → ItemTransferWidget 显示在查询答案区之后、底部信息栏之前
```

### 视觉与交互

| 元素 | 样式 |
|------|------|
| 背景 | 浅橙 `#FFF3E0`（区别于查询答案区的浅青 `#E0F2F1`） |
| 文字 | 深橙 `#E65100`，物品名加粗 |
| 图标 | `📦`（左侧 14px） |
| 转存按钮 | 橙色胶囊，白字 |

点击转存按钮：
1. `DbHelper.insertItem(itemName, location)` 写入 items 表
2. `DbHelper.queryAllDiaries()` 取 audio_path
3. `DbHelper.deleteDiary(diaryId)` 删数据库行
4. `File(audioPath).delete()` 删录音文件（try-catch 容错）
5. 清缓存 + `_haptic('tick')` 震动 + `refreshList()` + SnackBar 提示

### 互斥规则（优先级从高到低）
- **长句跳过**（最高优先级）：cleanText 长度 > `kDiaryShortTextMax`（默认 15 字，定义在 diary_tab.dart 顶部）的日记，**转存和查询检测都跳过**。用户长句意图发散，强行拆分容易误命中——"长句 = 普通日记"
- **清单日记**：ChecklistWidget 优先，跳过转存检测
- **查询语句**：QueryDetector 命中时（如"游戏机在哪里"），`_parseItemSplit` 直接 return，不显示转存横条。否则 ItemSplitter 会把"在哪里"误拆为 location="哪里"

### 长句跳过的边界用例

| 输入 | cleanText 长度 | 判定 |
|------|---------------|------|
| `钥匙放在桌子上` | 7 | ✅ 处理 |
| `游戏机在哪里` | 6 | ✅ 处理 |
| `今天天气也不错，钥匙放在桌子上` | 13 | ✅ 处理（短复合句） |
| `今天天气也不错，哎，我突然想找一下我的钥匙，我的钥匙在哪里` | >15 | ❌ 跳过 |
| `我刚才把手机放在书包里然后就去做饭了` | 17 | ❌ 跳过 |

调整阈值只需改 `kDiaryShortTextMax` 一行常量。

- `refreshList()` 时清空 `_itemSplitCache` 和 `_parsingItemSplitIds`（与 `_queryAnswerCache` 同步）

## 全局加载遮罩（BlurLoadingOverlay）

- 全屏背景模糊（BackdropFilter, sigma 15）
- 随机加载文案（每次显示随机选择）
- 沙漏图标（静态，避免动画占用 CPU）
- 用于模型加载、后台恢复引擎预热
- 由 `MainScaffold` 管理显示/隐藏

## 字体系统

- **内置字体**: 霞鹜文楷等宽屏幕版（`LXGWWenKaiMonoGBScreen.ttf`）
- **位置**: `assets/LXGWWenKaiMonoGBScreen.ttf`
- **应用方式**: 所有 TextTheme 样式显式配置（避免 Roboto 回退）
- **字体选项**（2026-10-22）: 设置页「外观 → 字体」可切「系统默认」（平台 Roboto 系，不跟随厂商自定义字体），prefs key `app_font_family`；系统默认档由 Typography 填充平台字体

## 屏幕唤醒
- **库**: `wakelock_plus: ^1.2.8`
- 保持录制过程中屏幕常亮

## 外观设置

设置页「外观」二级页（`lib/settings/appearance_settings_page.dart`，2026-10-22 从一级页下沉）集中管理主题皮肤、深色模式、Android 桌面图标包、字号与字体，主题/皮肤与图标包切换支持 Pro 门禁；「标签外观」（4 槽位标注图标与颜色）也收在本页。

### 主题 / 皮肤系统

- **5 套预设**：默认青（Teal）、暖橙（Warm Orange）、墨绿（Forest Green）、晴空蓝（Pro）、新拟物（Pro）
- **实现**：`AppThemeExtension`（语义化色槽）+ `AppThemeDefinition` 注册表 + `AppRoot.themeNotifier` 全局切换
- **持久化**：`selected_theme` + `app_font_family`（SharedPreferences），冷启动恢复
- **Pro 门禁**：晴空蓝 / 新拟物未解锁时点击调起 `ProUnlockDialog`

### Android 图标包切换

- **4 套图标包**：默认、暖色、节日红（Pro）、极简白（Pro）
- **实现**：`activity-alias` 声明在 `AndroidManifest.xml`，`IconPackSwitcher` 通过 MethodChannel 调用原生 `setComponentEnabledSetting` 切换
- **持久化**：由 Android 系统持久化，`getCurrentIconPack()` 反查；prefs 中的 `selected_icon_pack` 仅用于 UI 显示
- **注意**：切换后 Android 会在 1-3 秒内杀死 APP 进程，UI 需明确告知用户此现象

### 关键文件
- [lib/theme/app_theme.dart](../lib/theme/app_theme.dart) - 主题定义注册表
- [lib/theme/app_theme_extension.dart](../lib/theme/app_theme_extension.dart) - 语义化色槽
- [lib/theme/app_font.dart](../lib/theme/app_font.dart) - 字体选项 + prefs 解析
- [lib/utils/icon_pack_switcher.dart](../lib/utils/icon_pack_switcher.dart) - 图标包 MethodChannel 桥接
- [lib/utils/pro_gate.dart](../lib/utils/pro_gate.dart) - Pro 门禁工具
- [android/app/src/main/AndroidManifest.xml](../android/app/src/main/AndroidManifest.xml) - activity-alias 声明

## 系统分享接收

从其他 Android App（如浏览器、微信、备忘录等）选中文字 → 系统"分享"菜单 → 选择「声物记」→ 直接保存为日记文本笔记。

### 触发条件

MainActivity + 3 个 `activity-alias` 均声明 `ACTION_SEND` / `text/plain` intent-filter。

### 处理流程

```
系统分享菜单 → MainActivity.onCreate/onNewIntent
           → handleShareIntent() 解析 EXTRA_TEXT + 来源应用
           → MethodChannel "onReceiveSharedText" → MainScaffold
           → 切换到日记页（索引 2）
           → DiaryTab.saveSharedTextNote(text, source)
           → 写入 diary 表（audio_path = null）
```

### 来源应用名（仅日志记录，不再附加正文）

原生层仍通过 `EXTRA_PACKAGE_NAME` → `getReferrer()` → `getCallingPackage()` 三级回退尝试获取来源包名并转为应用标签名，经 MethodChannel 传给 Flutter，仅写入运行日志（`source=...`），**不再附加到日记正文**。

> 历史：曾有"展示分享来源"开关（`append_share_source`）控制是否在正文前加 `"来自XXX："`。2026-08-11 移除——经系统分享面板（ChooserActivity）转发的 App（酷安/微信/QQ 等绝大多数），Android 出于隐私设计会抹空来源包名，三级回退全为 null，开关时灵时不灵（仅直接 startActivity 的如 Via 才能拿到），体验割裂。为行为一致，对所有来源停用附加。

### 关键文件
- [android/app/src/main/java/com/shengwuji/app/MainActivity.kt](../android/app/src/main/java/com/shengwuji/app/MainActivity.kt) - Intent 解析与 MethodChannel 通知
- [lib/main.dart](../lib/main.dart) - MethodChannel 监听与页面切换
- [lib/diary_tab.dart](../lib/diary_tab.dart) - `saveSharedTextNote()`

## Pro 付费解锁弹窗

设置页"支持作者"分区入口（诊断区与关于区之间），点击调起金边 Dialog。弹窗展示解锁流程说明 + 授权说明（一机一码，换机需重新付费，提示试用满意后再付费）+ 安卓 ID/开发者邮箱（一键复制）+ 微信/支付宝真实付款码缩略图 + 三按钮（扫码支付 / 输入授权码 / 试用 7 天）。已接入 Pro 功能门禁：主题/皮肤系统中的黑金主题、图标包切换中的节日红/极简白、悬浮窗整体（手势选择器 3 悬浮窗动作 chip 标 Pro 徽章 + 点击拦截弹窗；绕过设置页直接按音量键手势的，原生无障碍服务执行前读落盘 `is_pro_unlocked` 拦截，详见 @../architecture/floating-window.md 的"Pro 门禁"小节）为 Pro 专属，未解锁时点击会调起弹窗。

### 组件
- **ProUnlockDialog** (`lib/widgets/pro_unlock_dialog.dart`) - `showDialog` + 自定义 Container（不用 AlertDialog，便于做精致金边）

### 视觉结构（从上到下）
| 元素 | 样式 |
|------|------|
| 外框 | 白底 + 暖金边框 `#E6C158` 1.5px + 圆角 20 + elevation 8 |
| 徽章 | 圆形 52×52，浅金底 `#FFF8E7`，`workspace_premium` 图标 |
| 标题 | "解锁 Pro"，17pt 粗体 blueGrey |
| 正文 | 解锁流程说明 4 行（首行「¥5 起永久解锁 Pro，多多益善、上不封顶 ✨」+ 情绪两句 + 一行「① 扫码随心付 ② 发邮件附截图 + 安卓 ID ③ 输入授权码」），13pt，行高 1.5，居中——刻意保持 4 行，多一行窄屏会把试用按钮顶出可视区 |
| 授权说明 | 浅金底金边横条："授权码一机一码，换机需重新付费授权 / 请试用满意后再付费"，12pt 金色加粗居中 |
| 信息行 | 安卓 ID + 开发者邮箱两行（浅金底金边，一键复制，发邮件两要素） |
| 付款码 | 两张 90×90 金边圆角缩略图并排（微信 + 支付宝），点击放大，长按保存到相册 |
| 按钮组 | 主按钮「扫码支付 ¥5 起解锁」（暖金白字，已解锁变灰禁用）→「输入授权码解锁」（浅金描边）→「先免费试用 7 天」（未开过试用才显示，试用中显示剩余天数） |
| 关闭按钮 | TextButton 灰字 |

主色常量：`_kGoldColor #D4A437` / `_kGoldLight #FFF8E7` / `_kGoldBorder #E6C158`

### 状态流转
- **入口按钮文案**（settings_tab.dart `_buildSecondaryBtn`）：未解锁"付费解锁 Pro 功能"（金色边框）→ 已解锁"Pro 已解锁 ✓"
- **State 字段**：`_isProUnlocked`，`initState` 读 `prefs.getBool('is_pro_unlocked')`
- **解锁动作**：弹窗内点"直接解锁全部功能" → `prefs.setBool('is_pro_unlocked', true)` → SnackBar 感谢提示 → 700ms 后 pop → 设置页 `_loadProUnlockStatus()` 刷新按钮文案
- **重启行为**：杀掉 APP 重进，按钮仍是"Pro 已解锁 ✓"（持久化生效）

### 后续扩展点
- **更多付费功能门禁**：读 `is_pro_unlocked` 控制具体 Pro 功能可用性

