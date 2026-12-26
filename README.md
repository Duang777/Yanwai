# 言外 · Yanwai

在 iPhone 上用中文或英文打字，顺便学另一种语言。打出「我来吧」，买单时是 *It’s on me.*，接任务时是 *I’ll take care of it.*。轻点语境切换说法，输入框里始终保留原文。

**0.1.0 开发预览** · iPhone · iOS 18+ · SwiftUI + UIKit · 无账号，无自建翻译服务器

<img src="docs/screens/home.png" width="30%" alt="主 App，买单时的说法"> <img src="docs/screens/bill.png" width="30%" alt="系统键盘给出英语提示"> <img src="docs/screens/recall.png" width="30%" alt="切换到接任务，已收藏表达遮住重点">

以上为 iPhone 17 Pro 模拟器的实际运行截图。中、右两张在主 App 的普通输入框中使用系统启用的言外键盘扩展。主 App 和键盘是两个进程，分别选择语境。

[拼音候选](docs/screens/candidate.png) · [接任务的答案](docs/screens/keyboard.png) · [英文输入看中文](docs/screens/reverse.png) · [换句练习](docs/screens/practice.png) · [产品调研与后续方案](docs/Product.md) · [工程说明与验收](docs/Engineering.md)

[技术架构与决策记录](docs/Architecture.md) · [拼音性能与正确性实验](docs/Performance.md) · [持续集成](https://github.com/Duang777/Yanwai/actions)

## 跑起来

1. 推荐用 Xcode 26.5打开 `Yanwai.xcodeproj`，选择 **Yanwai** scheme 和 iPhone 模拟器，按 ⌘R。项目已生成，无须安装第三方库。真机调试需要为主 App 与键盘两个 target 选择自己的签名团队与可用标识，扩展标识要以主 App 标识加点开头。
2. 打开首页的「试用键盘」，直接输入 `wolaiba`，点「我来吧」，切换「买单」「接任务」「先上场」。按译文左侧的语言按钮，可以改看日语或韩语。
3. 系统使用时，前往 **设置 → 通用 → 键盘 → 键盘 → 添加新键盘 → 言外**。在支持第三方键盘的输入框中长按地球键选择言外。无需完全访问。系统密码框及部分 App 会限制第三方键盘。
4. 按键盘底部的「英」切到英文，输入 `hello` 或 `it's on me`，中文释义出现在键盘上方。点书签收藏，再从设置中打开「再遇到收藏时，先遮住重点」。点空白就能揭晓。

## 功能边界

| 能力 | 当前实现 |
| --- | --- |
| 输入 | 简体中文全拼、英文、数字和常用符号。支持分段选词、拼音组合和删除。还没有九宫格、模糊音、用户词频或成熟的整句纠错 |
| 学习 | 中文和英文分别记住学习语言。支持中英双向和日语、韩语译文。首批 28 条离线情景表达，按完整短句和少量别名匹配。日语、韩语暂不支持直接键入 |
| 自定义内容 | 主 App 点按使用 Apple 系统翻译。iOS 26+ 键盘停顿后尝试已安装语言包；语言对或系统不可用时，仅内置短句有译文。不能保证每句话都能离线翻译 |
| 端侧 AI | 主 App 在 iOS 26+ 使用 Apple Foundation Models，按朋友、工作或初次见面讲解语气。需要已就绪的 Apple 智能、受支持的设备与语言。不可用时显示说明和已有离线用法 |
| 记忆 | 主 App 支持朗读、搜索收藏、遮词回忆和间隔复习。「我来吧」的请客义项提供咖啡场景迁移练习，其他条目以原句挖空为主。键盘内可选收藏重现时遮词 |

## 数据如何处理

- 键盘不请求完全访问。学习提示最多使用本次键入的最近 80 个字符，检查光标前文本后缀是否仍匹配，切换输入框、隐藏或暂停时清空学习片段。拼音候选使用本地索引。输入内容不写入历史记录。
- 只在本机保存偏好、内置短句编号、义项和复习状态。主 App 和键盘各自保存，暂未做跨进程同步。「试用键盘」属于主 App。
- 主 App 的系统翻译可能提示下载语言包。端侧讲解由用户主动触发。没有接入第三方云模型、广告或分析 SDK。请勿用预览版输入敏感信息。
- 设备语言资源和模型受系统条件限制。参见 [Apple 自定义键盘权限](https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard)、[TranslationSession](https://developer.apple.com/documentation/translation/translationsession) 与 [Foundation Models](https://developer.apple.com/documentation/foundationmodels)。

## 维护

```sh
xcrun swift-format lint --strict --recursive App Core Keyboard Shared Tests Tools
swift test -Xswiftc -warnings-as-errors
xcodebuild -project Yanwai.xcodeproj -scheme Yanwai -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

执行 `swift test` 验证独立核心库。App 与扩展由 Xcode 工程编译。变更目标或资源路径时编辑 `project.yml`，用 XcodeGen 2.49.1 运行 `xcodegen generate` 并提交生成的工程。早期的 [网页交互样稿](prototype.html) 只演示内置例句。

拼音索引源自 [jieba 0.42.1](https://github.com/fxsjy/jieba) 词典，保留[原始 MIT 许可](Resources/Jieba-LICENSE.txt)。界面设计参考 [Stringers Porcelain Deck](https://stringers.io/styles/?pick=porcelain-deck)。
