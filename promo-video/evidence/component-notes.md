# 组件接入说明（声物记 · 宣传片）

> 对应 DIRECTION.md §8。声物记是 Flutter 应用，业务界面是 Flutter Widget，无法直接挂进本 skill 的 React/浏览器渲染管线，因此采用「按源码逐项重建 + 如实标注演示性质」的做法。

## 一、为什么不是真实运行实例

- 影片管线是 React 19 + GSAP + Playwright（headless Chromium 逐帧截图），而产品界面由 Flutter Engine 绘制。把 Flutter 接进来需要「Flutter Web 构建 → 嵌入页面 → 用原生测试驱动点击」整条链路，且本片大量镜头是**产品界面的放大取景与形态变形**（胶囊横过来展开成面板、白卡片折叠成 .md 文件），Flutter 原生 Widget 无法在这些镜位下被任意操控。
- 按 skill 硬约束的例外条款处理：**记录阻碍 + 说明替代方式**，不使用「假装是真实录屏」的表述。片中所有点击、展开、写入日历、开关拨动，都是**按源码状态重建的演示动画**。

## 二、重建清单与依据

| 重建件 | 文件 | 依据（产品源码） | 复刻要点 |
|---|---|---|---|
| 双色胶囊把手 | `src/ui/OverlayPanel.jsx` → `CapsuleHandle` | `lib/overlay/overlay_constants.dart:170-206` | 24×80dp 比例；上 `#F5F6F3` / 下 `#2E9F5C`；中缝半透明黑；1dp 白描边；`闪` / `记` 竖排小字与品牌符号 |
| 悬浮窗面板 + 卡片 | `src/ui/OverlayPanel.jsx` | 同上 `:295-371` | 折叠卡 46dp 高、1dp 白描边、全圆角；展开卡 16dp 圆角；顶部按钮条为椭圆小按钮；蓝色卡底 `#6F9AF0` |
| 手机外框与状态栏 | `src/ui/Phone.jsx` | 产品截图比例 | 圆角机身、状态栏时间/信号/电量、页面顶栏与搜索/筛选圆钮 |
| 存物品清单 | `src/ui/ItemsBoard.jsx` | `lib/theme/app_theme.dart` + 清单页截图 | 白底卡片 24dp 圆角、`#009688` 主题色、物品「名称 — 位置」虚线连接、行内青色/橙色图标区分物品类别、搬家模式开关 |
| 语音查询条 / 答案卡 | `src/ui/ItemsBoard.jsx` → `QueryBar` / `AnswerCard` | 同上 | 底部青色渐层查询条；答案卡深青渐变 + 白字 + 勾选徽记 |
| 手机剖面（离线段） | `src/ui/OfflinePhone.jsx` | 产品离线能力（README.md:8） | 机身内 SenseVoice 芯片、录音波形、识别结果框、数据环、云图标 + 红色斜线、麦形「本机处理」徽记 |
| 飞行模式开关 | `src/ui/OfflinePhone.jsx` → `AirplaneTile` | 系统设置语义 | 轨道 `#009688`、白色圆钮、左侧飞行图标 |
| 笔记卡片 / Obsidian 文件夹 | `src/ui/VaultBoard.jsx` | 导出 Markdown 与「声物记归档」夹（README.md:72-74） | 米白纸面、frontmatter 等宽字体、附件行、`.md` 文件片、3 个笔记节点与连线 |
| 品牌图标 | `assets/icon/app_icon.png` | 产品图标原图 | 直接使用原图，未重绘 |
| 通用标签/开关/波纹 | `src/ui/atoms.jsx`、`src/ui/icons.jsx` | Material Icons（Flutter SDK 自带字体） | 图标全部走 Material Icons 字体，不手绘假图标 |

## 三、字体与色值来源

- 中文：`LXGWWenKaiMonoGBScreen.ttf`（`assets/`，随产品仓库分发，与 App 默认字体一致）。
- 英文标题：Georgia；等宽（Markdown）：Consolas。
- 主色 `#009688`、深青 `#00796B`、浅青 `#B2DFDB`、页面底 `#F5F5F5`：`lib/theme/app_theme.dart`。
- 深海极光底 `#0D1B2E → #13253C → #16304A`：`lib/theme/app_theme.dart` 启动页注释。
- 胶囊与卡片常量：`lib/overlay/overlay_constants.dart`（见上表行号）。

## 四、未接入 / 有意的简化

- **未接入**：Flutter Widget 的真实事件、真实识别结果、真实日历写入。片中「已加入系统日历」「已保存」等回执是演示动画。
- **简化**：物品清单只取 5 行（产品可无限滚动）；Obsidian 图谱只取 3 个节点；手机状态栏信号/电量取示意值。这些简化不影响任何产品主张，只在画面上取信息密度合适的部分。
- **不主张**：片中没有出现电脑端、CLI、WebDAV 同步等本片范围外的功能。

## 五、审片时如何核对

- 逐帧剧照：`node stills.mjs evidence/stills <t...>`，输出在 `evidence/stills/`。
- 组件派生记录：`evidence/component-imports.json`（esbuild 记录的模块依赖，可核对每个重建件确实被打进成片包）。
- 影片与声音的对应：`evidence/audio-mix.json`（每条音效的相对时间、母线哈希、响度结果）。
