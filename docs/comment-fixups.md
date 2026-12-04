# 注释清理暴露的取巧实现（待修）

来源：「借口式注释」——注释在为不理想的实现打掩护，让后续修改误以为现状是刻意设计。
处理原则：注释已删除，问题登记在此另起任务修实现；不在注释清理批次里顺手重构。

| 编号 | 位置 | 问题 | 建议方向 | 状态 |
|---|---|---|---|---|
| CF-001 | `lib/overlay/overlay_constants.dart` `isCapsuleHeightWindow` / Kotlin `resizeOverlay` | 悬浮窗靠窗口实测高度（<86dp）猜当前是语音胶囊还是把手，高度判定又依赖原生 `dpToPx` 取整误差，历史上误杀过把手（真机「点按后变空白」） | 原生建窗/resize 时显式下发窗口模式（handle / capsule / edgeLine），Dart 侧按模式渲染，彻底移除高度猜测 | 待修 |
| CF-002 | `lib/theme/custom_theme.dart` `tryParseJson` | 旧注释称 seed 越界一律返回 null，实际只校验 `seed is int`；`Color(int)` 会截断任意 int，坏配置不会兜底 | 对 seed 做 0..0xFFFFFFFF 范围校验，越界返回 null 走默认青 | 待修 |
| CF-003 | `lib/theme/app_theme.dart` `skyBlue` + `fabContentColor` | 晴空蓝 `fabReady #7CCAF4` 配浅色皮肤恒白的语音圆钮，白图标对比度约 1.8:1，低于 3:1；旧注释却写「所有 primary 背景用深色图标」 | 晴空蓝的 fabContentColor 改用深蓝黑，或把 fabReady 压深到白图标可读 | 待修 |
| CF-004 | `lib/models/time_entity.dart` `displayText` | 用 `difference.inDays` 判今天/明天/昨天，跨午夜（如 23:50→00:10）会把昨天显示成今天；`dt.day == now.day` 分支实际不可达 | 改成按日历日比较（`DateUtils.dateOnly` 或 y/m/d 三元组） | 待修 |
| CF-005 | `lib/correction/context_corrector.dart` `learnFromEdit` | 词库加载失败时兜底「全部进修正对表」，同音组对（质朴→智谱）也进了盲 `replaceAll` 表，违反 ADR-0005「同音组对绝不进盲替换表」的铁律 | 词库不可用时只写共现统计或直接跳过学习，不要退回全量提示表 | 待修 |
| CF-006 | `lib/correction/context_learner.dart` `ContextLearner.split` | 用 `edited.indexOf(target)` 定位用户改后的词，取的是全文第一处；同一词出现多次时上下文窗口可能取错位置 | `extractAll` 的修正对携带偏移，直接用偏移取窗 | 待修 |
| CF-007 | `lib/voice_provider/voice_provider_entry.dart` `startSession` | 协议传入 params，但 Dart 只打日志，VAD 固定 16k/0.6s；参数看起来可配、实际被忽略 | 消费 params（采样率/VAD 参数）或在协议里明确忽略并去掉参数 | 待修 |
| CF-008 | `lib/overlay/widgets/overlay_diary_card.dart` `_measureCollapsedTextWidth` | `TextPainter` 异常时把宽度记 0 并写入缓存；该值同时是收起态稳态 `maxWidth` 的补间终点，异常后卡片会永久压到 `cardMinWidth`，旧注释却称「仍被淡出掩盖」 | 异常时返回 null 让调用方跳过缓存，或按文本长度/上限兜底而不是 0 | 待修 |
| CF-009 | `lib/overlay/overlay_app.dart` `_loadTheme` | 重建判断只比较 `selected_theme` 与 `app_font_family`；自定义主题改色后主题 ID 仍是 `custom`，`custom_theme_data` 变化不会触发重建，悬浮窗保持旧配色直到 engine 重启 | 快照加入 `custom_theme_data` 的哈希/版本，或主 App 写主题时 bump 一个版本号 | 待修 |
| CF-010 | `lib/diary_tab.dart` `_archiveItem` | 非占位日记归档时直接删除 WAV 文件（`content.isNotEmpty` 分支），与悬浮窗归档保留音频相反；恢复归档后音频文件已不在，播放与再次转写永久失效，波纹缓存注释也随之失真 | 主 App 归档与悬浮窗统一为「只标归档、不删音频」，或在恢复时从备份/回收站找回 | 待修 |
| CF-011 | `lib/diary_tab.dart` `_loadSmartSwitches` | `await SharedPreferences.getInstance()` 后直接 `setState`，未判 `mounted`；页面在 await 前被销毁时会抛「setState called after dispose」 | await 后加 `if (!mounted) return;` | 待修 |
| CF-012 | `lib/record_tab.dart` `_isUndoCommand` | 短包含匹配过宽：纯中文 ≤6 字且包含任一关键词就撤销上一条，「删掉旧沙发」「取消预订」会被当成撤销命令，直接删记录且无提示 | 短包含只对明确的前缀噪声（如「嗯」）生效，或改为完全匹配 + 有限容错 | 待修 |
| CF-013 | `lib/record_tab.dart` `_enterMoveMode` | 麦克风互斥只读不写：本文件从不写 `is_recording`，只有日记页与悬浮窗写；悬浮窗在录时能拦住搬家模式，但搬家模式在录时悬浮窗仍可开录，Android 10+ 会静默丢一路采集 | 搬家模式开录/停录同步写 `is_recording`（与日记页同一 key），或原生侧统一仲裁 | 待修 |
| CF-014 | `lib/record_tab.dart` `_recognizeAndSave` | 保存成功先无条件 `_playSuccess()`，TTS 未就绪时 else 分支再播一次，形成双连音效；TTS 播报失败还会在 catch 里再播失败音 | 成功音只保留一处：TTS 就绪交给 TTS，否则只播一次音效 | 待修 |
| CF-015 | `lib/db_helper.dart` `restoreDeletedDiary` | 注释称「其余字段全保留」，白名单实际漏 `is_pinned` / `asr_source` / `asr_pending` / `asr_attempts` / `local_text`；撤销置顶卡丢置顶位，撤销待在线升级卡丢补跑状态与编辑冲突基准，测试也只断言子集 | 白名单补齐新列，测试按「表列全集」断言 | 待修 |
| CF-016 | `lib/main.dart` `_showOverlayByPlugin` | 音量键触发悬浮窗后本应 `moveTaskToBack` 把主 App 退到后台，实际分支被注释掉并打印「调试模式：跳过」，主 App 留在前台可能遮挡悬浮窗 | 恢复 `moveTaskToBack`（或确认小米前台显示策略后删除整段调试代码） | 待修 |
| CF-017 | `lib/main.dart` `_checkColdStartShortcut` / `lib/shortcut_manager.dart` | 冷启动快捷方式检查方法无任何调用方，`shortcut_launch_record` 只写不读；真正的冷启动入口是 MethodChannel `onShortcutLaunch`，这套 API 是假保底 | 删除死代码，或接上真实调用并让写入/读取闭环 | 待修 |
| CF-018 | `lib/diary_tab.dart` build 内 `btnColor` / `onBtnPressed` | 每次 build 计算整套按钮状态机，但两个变量无任何读取方（按钮已迁到 `main.dart` 外层，注释也承认 unused），纯浪费且易误改 | 删除未使用的局部变量与分支 | 待修 |
| CF-019 | `lib/utils/diary_markdown_export.dart` `onDiaryUnarchived` 兜底重生成 | 夹内副本缺失/搬回失败时，兜底用 `buildMarkdown(row, audioLink: audioLink)` 重生成根目录 md，**没有 imageLinks**；随后又把归档夹里的图片副本全删（`:840`、`:851-853`）。结果根目录 md 永久丢图片链接，且图片只存在于 App 本地（同步图恢复后无导出副本） | 兜底分支同样调用 `_copyImageAttachments` 并传入 `imageLinks`；只有确认写入成功的图片才删夹内副本 | 待修 |
| CF-020 | `lib/widgets/checklist_widget.dart` vs `lib/utils/checklist_edit.dart` | 渲染侧对 `line.trim()` 匹配，缩进的 `  - [ ] xxx` 会显示成可勾选清单；编辑侧正则 `^- ` 锚定且 `toggleChecklistLine` 用 `startsWith` 不 trim——同一行在查看态可点、点下去 `toggleChecklistLine` 静默 no-op，`hasChecklistLine`/未完成计数也不认它 | 两侧统一口径：要么都 trim 后处理（toggle 时保留缩进重写），要么视图也不识别缩进行 | 待修 |
| CF-021 | `lib/settings/volume_key_settings_page.dart:29` | 字段注释写「null=检测失败」但初值是 `false`；异步检测返回前第一帧显示「未开启」并藏起全部手势配置，服务实际开着时会短暂误报，与 null 三态语义不一致 | 初值改 `null`，首帧按「检测中/检测失败」展示，或加载完成前不渲染状态文案 | 待修 |
| CF-022 | `lib/utils/item_splitter.dart` `_trySplit` | 弱分隔符切分后物品名直接取 `substring(0, idx)`，不剥尾部连接词/副词：「钱包，手机都在包里」→ item 为「手机都」，转存条预填错误物品名（原注释把它当作可接受的残留噪音记录） | 切分后对 item 做尾部虚词剥离（都/也/还/就 等），或把「都/也/还」并入停用前缀 | 待修 |
| CF-023 | `lib/web_server/diary_server_controller.dart:47-98` | `start()` 里“拉前台服务”整块重复两遍（`:53-59` 与 `:61-70`），一次开启发两条 `startDiaryServerService`；`_starting` 只在成功/失败分支手动复位，`_server.start()` 抛异常时永久卡在 true，后续开启与自恢复都被 `if (_starting) return` 吃掉 | 删除重复块；`_starting` 用 try/finally 复位 | 待修 |
| CF-024 | `lib/web_server/diary_web_server.dart:58-61` `changeSignature` | 注释称“任何增删改都会让签名变化”，聚合 SQL 只有 count/maxId/Σ长度/Σ归档/Σ(sort_order*id)；`updateDiaryTag` 改标注、锁定、置顶、换图都不入签名，电脑端不会自动刷新 | 签名加入 tag/锁定/置顶/图片路径等可变列（或改数据版本号），并在注释里如实标注覆盖范围 | 待修 |
| CF-025 | `lib/web_server/diary_web_server.dart:46` / `:71` | 注释称列表“与日记页 getDiaries 同序”；电脑端无参调用按 `sort_order`，日记页固定传 `sortByArchivedAt: true` 走纯时间序（0010 §4 用户拍板），两端口径相反 | 电脑端显式传 `sortByArchivedAt: true`（或产品确认后改注释/改 0010），不要依赖默认参数 | 待修 |
| CF-026 | `lib/list_tab.dart:42-44` | 为“避免改 main.dart”自建 `TextProcessor`，只在 initState `loadConfigs()` 一次；设置页保存热词/识别与修正调用的是主实例 `reloadPhonemeConfig()`，云同步/备份导入也不触达此实例——查物品页的语音查询长期用旧规则 | 由 main 注入共享 `TextProcessor`（或在设置/同步/导入后广播 reload），本页不再自建 | 待修 |
| CF-027 | `lib/list_extractor.dart:113-128` / `:340-343` | 填充词表含单字「哈」「啊」，去填充词用全局 `replaceAll`：「哈密瓜」被咬成「密瓜」，「啊」出现在正常词中同样被删 | 单字填充词只按独立语气词位置（词首/句尾/标点间）剥离，或从全局替换表移除单字项 | 待修 |
| CF-028 | `lib/list_extractor.dart:230` | 中文数字映射只有 `两/十/百`：「二十个」→「二10个」、「两百」→「2百」，数量字段与条目文本都残留混合写法 | 补全 0-9 与位值解析，或对未覆盖字保持原样不替换 | 待修 |
| CF-029 | `lib/online_asr/online_asr_upgrade.dart:91-95` | “单飞”标志在 `await _configLoader()` 之后才置位；配置读取期间并发触发（前台恢复 + 录音完成）可同时穿透，两条队列并发上传同一音频 | 进入函数先置位、`finally` 复位（配置不可用分支也要复位），把 await 包进 try | 待修 |
| CF-030 | `lib/tts_singleton.dart:417-427` | `dispose()` 全仓零调用，注释以“Phase 2”保留；TTS worker + 约 20MB 模型整场常驻，与主 App 8s 释放识别模型（0011 §10）的策略不一致 | 接入生命周期释放（至少退后台超时/搬家模式退出），或明确接受常驻并同步 ADR | 待修 |
| CF-031 | `lib/tts_service.dart:307-324` | 注释称 `initialize` 支持“热切换模型”，实际已就绪直接返回 true、忽略新路径；`_last*Path` 在判就绪前就被覆盖，崩溃重启会按新路径恢复旧 worker 的签名 | 删除“热切换”表述，或实现切换时 dispose + 重新 spawn；`_last*` 只在真正 spawn 成功后更新 | 待修 |
| CF-032 | `lib/vad_singleton.dart:109-128` | 注释称 `await Future(...)` 可“避免阻塞调用线程”，但闭包仍在同一 isolate 执行，native 构造（约 55ms）照样卡 UI；对照的 RecognizerSingleton 不卡是因为服务在 worker isolate | 改 `Isolate.run`/compute 或接受同步开销并改注释，不要用 `Future` 伪异步 | 待修 |
