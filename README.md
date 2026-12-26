# 言外 · Yanwai

输入自己想说的话，挑出一个词，听它怎么读，再试着把它放回句子。可直接在 iPhone 的第三方键盘中使用，学习和答题不会替换正在编辑的原文。

**0.4.0 开发预览** · iPhone · iOS 18+ · SwiftUI + UIKit · 无账号，无自建翻译服务器

<img src="docs/screens/v4-home.png" width="30%" alt="新版学习首页"> <img src="docs/screens/v4-word.png" width="30%" alt="从周末野餐的句子里学词"> <img src="docs/screens/v4-museum.png" width="30%" alt="在信息中输入我想去博物馆">

截图来自 iPhone 17 Pro 模拟器（iOS 26.5）。右侧是 Apple 信息的搜索框，搜索无结果不影响下方的键盘学习提示。未发送消息。

[实际输入如何生成学习卡](docs/Dictionary.md) · [自填译文](docs/screens/picnic-focus.png) · [表达本](docs/screens/mybook.png) · [键盘练习](docs/screens/v4-quiz.png) · [听重点词](docs/screens/v4-card.png)

[产品调研](docs/Product.md) · [跨 App 验收](docs/Engineering.md) · [技术架构与决策记录](docs/Architecture.md) · [拼音性能与正确性实验](docs/Performance.md) · [持续集成](https://github.com/Duang777/Yanwai/actions)

## 跑起来

1. 推荐用 Xcode 26.5 打开 `Yanwai.xcodeproj`，选择 **Yanwai** scheme 和 iPhone 模拟器，按 ⌘R。真机调试需为主 App 与键盘两个 target 选择签名团队及可用标识。扩展标识以主 App 标识加点开头。
2. 打开 **设置 → 通用 → 键盘 → 键盘 → 添加新键盘 → 言外**。无需完全访问。回到任意支持第三方键盘的 App，点输入框，长按地球键选择「言外」。主 App 的验证框也使用系统键盘。密码框、电话键盘及部分 App 会限制第三方键盘。
3. 输入 `wolaiba`，上方会预览首选词「我来吧」的英语说法。点候选词才会把中文写入当前 App。点「接任务」换一种说法，点左侧「中 → 英」切换学习语言。键盘底部点「英」切换输入方向，试试 `hello`。
4. 点右上角调色板，选择**暖瓷、薄荷或墨夜**并点「完成」。切换 App 后保留皮肤。暖瓷与薄荷适配浅色、深色，墨夜固定深色。地球键和听写键所在的底栏由系统管理。
5. 点书签收藏，从学习设置打开「再遇到收藏时，先遮住重点」。下次遇到已收藏的表达，点空白揭晓。可随时暂停学习。

## 从一句话学到下一句

1. **用自己的句子**。输入「周末想和朋友去公园野餐」，选择「野餐」可练习 picnic。没有合适的系统语言包时，仍可查中英词义、练习部分离线句型或在主 App 自填译文。词对和完整译文会分别标明来源。
2. **看和听**。轻点译文展开讲解，或点喇叭直接听。28 条内置情景均有美式英语音标、普通话拼音、日语假名与韩语辅助读音。可听整句、慢速跟读、单独听重点。动态句卡支持整句、慢速和重点朗读，有发音数据时显示英语重点词的美音参考。
3. **先回忆再作答**。点「遮词练习」，先口头补全，再从三个选项里选一个。买单时学到 *It’s on me.*，换成「咖啡我请」就练 *Coffee’s ____.*。选错会提示该选项来自哪句话，可重试；主动看答案和独立答对分开展示。其他义项主要复习原句。
4. **回到聊天**。点「返回键盘」继续输入。小测不自动发送、替换草稿或写入主 App 的复习进度。主 App 的表达本可另外练习并安排复习。

发音使用 iOS 自带语音合成，优先选择可用的高质量语音。设备、语言资源及音频路由会影响听感。仅在主动点击时朗读，不使用麦克风，不对口语打分。

## 功能边界

| 能力 | 当前实现 |
| --- | --- |
| 输入 | 简体中文全拼、英文、数字和常用符号。支持分段选词、拼音组合和删除。还没有九宫格、模糊音、用户词频或成熟的整句纠错 |
| 学习 | 中文和英文分别记住学习语言。支持中英双向和日语、韩语译文。内置 28 条多语境示范，并支持从实际输入和自填译文生成重点、遮词练习与复习卡。日语、韩语暂不支持直接键入 |
| 自定义内容 | iOS 26+ 优先尝试已安装语言包。离线中英词典含 36,027 个基础词条，另有部分多语种组合句型。任意整句译文取决于系统语言包和设备支持 |
| 端侧 AI | 主 App 在 iOS 26+ 使用 Apple Foundation Models，按朋友、工作或初次见面讲解语气。需要已就绪的 Apple 智能、受支持的设备与语言。不可用时显示说明和已有离线用法 |
| 记忆 | 主 App 支持朗读、搜索收藏、遮词回忆和间隔复习。「我来吧」的请客义项提供咖啡场景迁移练习，其他条目以原句挖空为主。键盘内可选收藏重现时遮词 |

## 数据如何处理

- 键盘不请求完全访问。学习提示最多使用本次键入的最近 80 个字符，检查光标前文本后缀是否仍匹配，切换输入框、隐藏或暂停时清空学习片段。拼音候选使用本地索引。输入内容不写入历史记录。
- 主动收藏自定义内容时，本机保存所选词对或句对（含原文和译文）、学习重点及复习状态。未收藏的草稿不会写入表达本。主 App 和键盘各自保存，暂未做跨进程同步。键盘样式由扩展直接保存，所有支持言外的 App 共用这份偏好。
- 主 App 的系统翻译可能提示下载语言包。端侧讲解由用户主动触发。没有接入第三方云模型、广告或分析 SDK。请勿用预览版输入敏感信息。
- 设备语言资源和模型受系统条件限制。参见 [Apple 自定义键盘权限](https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard)、[TranslationSession](https://developer.apple.com/documentation/translation/translationsession) 与 [Foundation Models](https://developer.apple.com/documentation/foundationmodels)。

## 维护

```sh
xcrun swift-format lint --strict --recursive App Core Keyboard Shared Tests Tools
swift test -Xswiftc -warnings-as-errors
xcodebuild -project Yanwai.xcodeproj -scheme Yanwai -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

执行 `swift test` 验证独立核心库。App 与扩展由 Xcode 工程编译。变更目标或资源路径时编辑 `project.yml`，用 XcodeGen 2.49.1 运行 `xcodegen generate` 并提交生成的工程。早期的 [网页交互样稿](prototype.html) 只演示内置例句。

中英词典和英语读音见[数据来源及许可](docs/Dictionary.md)。拼音索引源自 [jieba 0.42.1](https://github.com/fxsjy/jieba) 词典，保留[原始 MIT 许可](Resources/Jieba-LICENSE.txt)。界面设计参考 [Stringers Sprout Knoll](https://stringers.io/styles/?pick=sprout-knoll)。
