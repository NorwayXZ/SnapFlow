<p align="center">
  <img src="assets/logo.png" width="156" height="156" alt="SnapFlow Logo" />
</p>

<h1 align="center">SnapFlow</h1>

<p align="center">
  <strong>轻量原生 macOS 菜单栏六合一效率神器</strong><br />
  划词瞬译 · 剪贴板历史与按日归档 · 窗口/区域截图与标注 · 滚动长截图 · 离线 OCR/二维码 · 桌面悬浮贴图
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B%20%7C%20Tahoe%20Liquid%20Glass-007AFF?style=flat-square&logo=apple" alt="macOS" />
  <img src="https://img.shields.io/badge/Swift-5.10%20Native-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift" />
  <img src="https://img.shields.io/badge/Dependencies-Zero%20Third--Party-34C759?style=flat-square" alt="Zero Dependencies" />
  <img src="https://img.shields.io/badge/License-MIT-blue?style=flat-square" alt="MIT License" />
</p>

---

## ✨ 核心特性

完全采用纯原生 Swift + Apple 官方框架打造（**零第三方依赖**，安装包仅约 **5 MB**），支持 **macOS 26 Tahoe 原生液态玻璃（`NSGlassEffectView`）** 质感，自动适配浅色/深色背景。

### 1. ⚡ 划词瞬译 & 一键原地替换
- 选中任意软件中的文字，连按 **`⌘C C`** 瞬间弹出液态玻璃译文气泡，按 **`R`** 直接把原文原地替换成译文。
- **多语种智能互译**：任意外语（英 / 法 / 西 / 日 / 韩 / 德等）自动识别译为简体中文；中文永远自动译为英文。
- **多翻译引擎支持**：内置免费极速谷歌翻译，并支持自由添加 **ChatGPT / Gemini / Claude（原生 Anthropic 协议）/ DeepSeek / 任意 OpenAI 兼容接口（含本地 Ollama）**，一键自动拉取可用模型列表，支持异常自动兜底。

### 2. 📋 剪贴板历史 & 按日自动归档
- 按 **`⇧⌘V`** 呼出液态玻璃剪贴板面板（支持最多 200 条文字与高清 PNG 图片历史，悬停右侧弹出 Retina 大图预览）。
- **图内文字可搜索**：新复制的截图会在后台通过 Apple Vision 离线建立文字索引，搜索框可直接搜出图片里的文字。
- **4 色星标分类**：红（重要 `⌥1`）/ 黄（较重要 `⌥2`）/ 绿（常用 `⌥3`）/ 蓝（备忘 `⌥4`）+ 置顶保护（`⌥P`），支持一键筛选。
- **每日归档文件夹**：自动按 `~/Documents/SnapFlow剪贴板归档/YYYY-MM/YYYY-MM-DD/` 持久化保存文字 Markdown 日志与原图，支持 30 天 / 90 天 / 永久保留策略。

### 3. 📸 全能截图、取色与矢量标注
- **自动吸附窗口**：鼠标悬停自动识别真实 App / 浏览器窗口边界（自动排除程序坞与透明悬浮层），单击整窗截取，拖拽自由框选。
- **像素放大镜取色**：框选前自带 11×11 像素级放大镜，按 **`H`** 复制 HEX、按 **`R`** 复制 RGB、按 **`F`** 全屏、按 **`D`** 复选上次区域。
- **9 种可编辑标注**：矩形、椭圆、直线、箭头、自由画笔、**框选/涂抹双模式马赛克与高斯模糊**、**可拖拽/双击修改/换色换字号的 `T` 文字标注**、步骤序号（①②③）、荧光笔；全部标注支持选中拖动、`Backspace` 删除及 `⌘Z / ⇧⌘Z` 撤销重做。
- **一键美化与多格式导出**：可选苹果风圆角与柔和阴影；支持零弹窗秒存到自定义默认文件夹（按住 `⌥` 点击可弹窗另存）或导出 PDF。

### 4. 📜 纯原生滚动长截图
- 框选滚动区域后支持 **手动滚轮** 或 **自动滚动**（滚到底自动停止），旁侧提供实时拼图预览。
- 纯原生像素特征行对齐算法，自动过滤固定顶部导航栏、底部固定栏与侧边滚动条，无需 OpenCV 或任何外部库。

### 5. 🔍 离线 OCR / 二维码 & 桌面悬浮贴图（Pin）
- **Apple Vision 离线识字 + CoreImage 扫二维码**：识别结果弹窗可直接编辑、合并换行、打开链接，或**一键直连 SnapFlow 翻译引擎**。
- **桌面贴图置顶**：截图、长截图或剪贴板历史中的任意图片均可一键钉在屏幕最顶层；支持滚轮缩放、`⌥ + 滚轮` 调透明度、右键随时 OCR/翻译/保存、双击关闭及快捷键全局隐藏/显示。

### 6. ⌨️ 全自定义快捷键 & 截图保存目录
- 菜单栏打开 **「自定义快捷键与保存文件夹…」**，7 个全局快捷键均可点击直接按键录制，冲突自动处理；支持自定义默认截图保存目录与零弹窗直存开关。

---

## ⌨️ 默认快捷键

| 功能 | 默认快捷键 | 说明 |
|---|---|---|
| 划词翻译 | `⌘C C`（连按两次） | 弹出译文气泡后按 `R` 原地替换原文 |
| 区域 / 窗口截图 | `⌥A` | 可在设置中自定义 |
| 滚动长截图 | `⌥L` | 可在设置中自定义 |
| 截屏识字 / 扫二维码 | `⌥O` | 可在设置中自定义 |
| 截屏识字并直译 | `⌥T` | 可在设置中自定义 |
| 剪贴板图片贴到桌面 | `⌥S` | 可在设置中自定义 |
| 隐藏 / 显示全部贴图 | `⌥H` | 可在设置中自定义 |
| 打开剪贴板历史 | `⇧⌘V` | 可在设置中自定义 |

---

## 🚀 从源码构建与运行

### 环境要求
- macOS 14.0+（推荐 macOS 26 Tahoe 以体验原生 Liquid Glass 液态玻璃效果）
- Xcode Command Line Tools（Swift 5.10+）

### 一键编译安装
```bash
git clone https://github.com/NorwayXZ/SnapFlow.git
cd SnapFlow
./build.sh
open /Applications/SnapFlow.app
```

### 运行内置自测
```bash
/Applications/SnapFlow.app/Contents/MacOS/SnapFlow --selftest
```

### 权限说明
首次使用需在 **系统设置 → 隐私与安全性** 中为 **SnapFlow** 勾选：
1. **辅助功能**：用于监听全局快捷键、划词替换与长截图自动滚动。
2. **录屏与系统录音**：用于区域/窗口截图、滚动长截图、屏幕取色与离线 OCR。

---

## 📁 项目结构

```text
SnapFlow/
├── Package.swift                  # Swift Package 配置（纯 Apple 系统框架，零第三方依赖）
├── build.sh                       # 一键编译、打包、签名并安装到 /Applications/SnapFlow.app
├── Resources/
│   └── AppIcon.icns               # macOS 应用图标
├── assets/
│   └── logo.png                   # Logo 展示图
└── Sources/SnapFlow/
    ├── main.swift                 # 入口与 --selftest 自动化测试套件
    ├── AppDelegate.swift          # 菜单栏图标、菜单与模块编排
    ├── Models.swift               # 配置持久化、自定义快捷键与语言模型
    ├── HotkeyAndReplaceManager.swift # 全局事件监听与一键替换
    ├── TranslationService.swift   # 多语言识别、Google 翻译与 OpenAI/Anthropic 引擎
    ├── CustomProviderStore.swift  # 本地自定义 API 配置管理（~/.secrets，600 权限）
    ├── BubblePanel.swift          # 液态玻璃译文气泡与通用玻璃窗 helper
    ├── ClipboardHistoryStore.swift# 剪贴板监听、去重、星标、后台图内 OCR 索引
    ├── ClipboardHistoryPanel.swift# 剪贴板历史与侧边大图预览面板
    ├── DailyArchiveManager.swift  # 按日自动归档与过期清理
    ├── ScreenCaptureService.swift # ScreenCaptureKit 截屏、窗口识别与滤镜导出
    ├── ScreenshotOverlay.swift    # 全屏选区、放大镜取色与 9 种可拖拽矢量标注
    ├── ScrollCaptureEngine.swift  # 纯 Swift 滚动长截图拼接算法与悬浮控制条
    ├── VisionOCRService.swift     # 离线 Vision OCR、QR 识别与结果玻璃窗
    ├── PinImageWindow.swift       # 桌面置顶贴图窗口与管理器
    ├── ProviderSettingsWindow.swift # 自定义翻译模型设置窗
    └── GeneralSettingsWindow.swift  # 快捷键录制与截图保存文件夹设置窗
```

---

## 📄 License

[MIT License](LICENSE)
