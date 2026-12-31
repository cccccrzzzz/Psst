<p align="center">
  <img src="Docs/Images/app-icon.png" width="88" alt="">
</p>
<h1 align="center">Psst</h1>
<p align="center">选中一句话，在旁边看译文。读完，点回原文继续。</p>
<p align="center">
  <a href="https://github.com/cccccrzzzz/Psst/releases/latest">下载最新版</a> ·
  <a href="#安装">Homebrew 安装</a> ·
  <a href="#第一次翻译">第一次翻译</a> ·
  <a href="#隐私与权限">隐私与权限</a> ·
  <a href="#从源码构建">从源码构建</a>
</p>

<p align="center">
  <img src="Docs/Images/source.png" alt="浅色浮窗显示选中的英语原文和简体中文译文" width="47%">
  <img src="Docs/Images/translation-dark.png" alt="深色浮窗仅显示译文" width="47%">
</p>

Psst 是一款原生 macOS 菜单栏翻译工具。支持划词、输入、剪贴板和截图识字，默认使用 Apple 翻译在本机处理，无需 API 密钥。需要第二种译法时，可选用自己的 DeepSeek 账户做一次精译。

## 安装

发布包适用于 **Apple Silicon · macOS 26 或更高版本**。

```sh
brew install --cask cccccrzzzz/tap/psst-translate
```

在「应用程序」中打开 **Psst Translate.app**。更新时运行 `brew upgrade --cask cccccrzzzz/tap/psst-translate`。请用上面的完整名称，Homebrew 官方的 [`psst`](https://formulae.brew.sh/cask/psst) 是另一个 Spotify 客户端。

也可以从 [GitHub Releases](https://github.com/cccccrzzzz/Psst/releases/latest) 下载应用 ZIP。解压后将 **Psst.app** 拖到「应用程序」再启动。如已安装同名的 Spotify 客户端，请优先使用上面的 Homebrew 命令，避免覆盖已有应用。两种安装方式选一种即可。

> 发布包使用本地临时签名（ad hoc），尚未经 Apple 公证。若首次启动时 macOS 提示无法验证开发者，请先核对下载来源。确认可信后，可按 [Apple 的说明](https://support.apple.com/zh-cn/102445) 前往「系统设置 → 隐私与安全性」，点「仍要打开」。

## 第一次翻译

第一次打开会显示设置窗口。以后在菜单栏找**引号气泡**，Psst 没有 Dock 图标。

- **先试一句**　右键点气泡 →「输入翻译…」，输入或粘贴文字，点「翻译」。这一步无需辅助功能权限。首次使用某对语言时，系统可能提示下载语言包。
- **边读边译**　单击气泡，按提示在「系统设置 → 隐私与安全性 → 辅助功能」允许 Psst 读取选区，返回后点「重新检查」。在其他应用双击单词或拖选一句话，译文就会出现在选区旁。
- **图片或扫描件**　右键点气泡 →「截图翻译…」，在一块屏幕上框选中英文文字。单击或右键取消。遇到无法读取选区的 PDF 或网页，也可以手动复制文字，再选「翻译剪贴板」。

**空心气泡表示划词关闭，实心表示开启。** 每次启动时划词默认关闭，单击气泡随时切换。右键或触控板双指点按可打开菜单，选择目标语言、进入设置或退出。

## 阅读时怎么用

| 想做的事 | 操作 |
| --- | --- |
| 核对原文 | 点浮窗上的引号，展开或收起原文。点复制图标可复制当前译文。 |
| 连续读几段 | 点图钉，再拖动浮窗顶部空白处调整位置。后续选区会更新同一个窗口，保留位置和宽度。 |
| 更换目标语言 | 点浮窗左上角的语言方向，选择目标语言，当前文字会重新翻译。 |
| 读双栏 PDF | 在「设置 → 翻译」开启「合并 PDF 换行」。Psst 连接段内换行，保留空行和普通连字符，只移除跨行的软连字符。 |
| 收起译文 | 点浮窗右上角的 ×，划词开关保持原样。没有固定时，点击其他应用也会收起划词浮窗。 |

译文浮窗使用系统液态玻璃材质。短词会收窄，长文可在窗口内滚动。手动输入窗口会保留草稿，想恢复连续划词时请先关闭输入窗口。

### 语言和外观

<p align="center">
  <img src="Docs/Images/translation-settings.png" width="48%" alt="翻译设置中的目标语言、合并 PDF 换行与原文显示选项">
  <img src="Docs/Images/appearance.png" width="48%" alt="外观设置中的深浅主题、字号和实时预览">
</p>

- **自动翻译**将中文译成英语，其他语言译成简体中文。也可指定简体中文、英语、日语、韩语、法语、德语或西班牙语作为目标语言。
- **外观**可跟随系统或固定为浅色、深色。译文字号可从 13 到 22 pt 调整，设置页会实时预览。
- **单次最多 12,000 字**。短词和专业术语可能误译，例如无线通信语境中的 *beam* 有时会被译成“光束”。可展开原文核对，或多选一句补充上下文。

## 隐私与权限

| 功能 | 何时读取数据 |
| --- | --- |
| 划词 | 开启后用系统辅助功能接口读取选区。关闭即移除全局鼠标监听并取消未完成的取词任务。无全局快捷键或键盘监听，不模拟复制。 |
| 剪贴板 | 只有点击「翻译剪贴板」或「粘贴」时才读取，点击复制译文时才写入。不轮询剪贴板，不保存翻译历史。 |
| 截图 | 主动打开截图翻译时才请求「屏幕与系统音频录制」权限。Vision 在本机识别所选区域的中英文，Psst 不将截图写入磁盘。 |
| DeepSeek 精译 | 在「设置 → 精译」保存个人 API 密钥后，主动点浮窗的星光图标才会把当前原文发给 DeepSeek，按个人 API 用量计费。再次点按可切回本机译文。密钥保存在本机钥匙串，可在设置中移除。 |

Psst 会跳过能识别的安全输入框和常见密码管理器，但无法覆盖所有第三方自绘界面。处理敏感资料时请关闭划词，避免把保密信息发给云端。更新、重新构建或移动应用后，macOS 可能要求重新授权。

## 从源码构建

需要 Swift 6.2 或更高版本和 macOS 26 或更新的 SDK。项目只依赖 Apple 提供的框架，可直接用 Xcode 打开 `Package.swift`。在仓库根目录运行下列命令。

```sh
swift test
bash Scripts/build.sh release
open dist/Psst.app
```

构建脚本生成当前机器架构的应用并校验签名。可通过 `CODE_SIGN_IDENTITY` 指定已有的签名身份。建议退出旧版本后再运行新生成的应用，以便识别菜单栏图标和权限归属。

<details>
<summary>界面检查与源码导航</summary>

```sh
bash Scripts/check-ui.sh
```

检查需要图形会话，会短暂展示窗口，把应用内的设置和浮窗截图保存至 `.build/snapshots/`。脚本使用自绘中英文样例验证 OCR。中英语言包可用时会验证翻译，否则仅验证译文布局。不会发起 DeepSeek 网络请求，也不会主动申请辅助功能或录屏权限。

| 文件 | 职责 |
| --- | --- |
| [AppController.swift](Sources/Psst/AppController.swift) | 菜单栏、权限和窗口生命周期 |
| [SelectionMonitor.swift](Sources/Psst/SelectionMonitor.swift) | 鼠标手势与跨应用选区读取 |
| [SettingsView.swift](Sources/Psst/SettingsView.swift) | 通用、翻译、外观和精译设置 |
| [TranslationPanel.swift](Sources/Psst/TranslationPanel.swift) 与 [TranslationView.swift](Sources/Psst/TranslationView.swift) | 浮窗定位、原文和译文 |
| [Preferences.swift](Sources/Psst/Preferences.swift) | 偏好保存、文本预处理和过期结果处理 |
| [LocalTranslation.swift](Sources/Psst/LocalTranslation.swift) 与 [DeepSeek.swift](Sources/Psst/DeepSeek.swift) | 本机翻译和可选的云端精译 |
| [ScreenTranslation.swift](Sources/Psst/ScreenTranslation.swift) | 多屏选区和 Vision OCR |
| [MakeIcon.swift](Tools/MakeIcon.swift) | 从矢量路径生成应用图标 |

</details>

---

[查看其他 Mac 小工具及安装说明](https://github.com/cccccrzzzz/homebrew-tap)
