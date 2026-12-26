# 言外 · Yanwai

在 iPhone 上用中文或英文打字，顺便学另一种语言。打出「我来吧」，买单时是 *It’s on me.*，接任务时是 *I’ll take care of it.*。轻点语境切换说法，输入框里始终保留原文。

**0.3.0 开发预览** · iPhone · iOS 18+ · SwiftUI + UIKit · 无账号，无自建翻译服务器

<img src="docs/screens/sms-ipa-preview.png" width="30%" alt="信息中的拼音候选及美式音标"> <img src="docs/screens/listening.png" width="30%" alt="日历中听整句、慢速或重点短语"> <img src="docs/screens/recall-test.png" width="30%" alt="迁移到请朋友喝咖啡的场景">

截图来自 iPhone 17 Pro 模拟器（iOS 26.5）的实际键盘扩展。左侧为 Apple 信息搜索框，中间与右侧为 Apple 日历未保存的日程标题。选词前可看译文，跟读和答题不修改宿主文本。测试没有发消息或保存日程。

[键盘启用](docs/screens/setup.png) · [换肤](docs/screens/cal-skins.png) · [日语假名](docs/screens/kana.png) · [韩语辅助读音](docs/screens/korean.png) · [答错重试](docs/screens/recall-retry.png) · [答对后跟读](docs/screens/recall-success.png) · [主 App 学习卡](docs/screens/pro-app.png)

[产品调研](docs/Product.md) · [跨 App 验收](docs/Engineering.md) · [技术架构与决策记录](docs/Architecture.md) · [拼音性能与正确性实验](docs/Performance.md) · [持续集成](https://github.com/Duang777/Yanwai/actions)

## 跑起来

1. 推荐用 Xcode 26.5 打开 `Yanwai.xcodeproj`，选择 **Yanwai** scheme 和 iPhone 模拟器，按 ⌘R。真机调试需为主 App 与键盘两个 target 选择签名团队及可用标识。扩展标识以主 App 标识加点开头。
2. 打开 **设置 → 通用 → 键盘 → 键盘 → 添加新键盘 → 言外**。无需完全访问。回到任意支持第三方键盘的 App，点输入框，长按地球键选择「言外」。主 App 的验证框也使用系统键盘。密码框、电话键盘及部分 App 会限制第三方键盘。
3. 输入 `wolaiba`，上方会预览首选词「我来吧」的英语说法。点候选词才会把中文写入当前 App。点「接任务」换一种说法，点左侧「中 → 英」切换学习语言。键盘底部点「英」切换输入方向，试试 `hello`。
4. 点右上角调色板，选择**暖瓷、薄荷或墨夜**并点「完成」。切换 App 后保留皮肤。暖瓷与薄荷适配浅色、深色，墨夜固定深色。地球键和听写键所在的底栏由系统管理。
5. 点书签收藏，从学习设置打开「再遇到收藏时，先遮住重点」。下次遇到已收藏的表达，点空白揭晓。可随时暂停学习。

## 从一句话学到下一句

1. **看和听**。轻点译文展开讲解，或点喇叭直接听。28 条内置情景均有美式英语音标、普通话拼音、日语假名与韩语辅助读音。可听整句、慢速跟读、单独听重点。系统自定义译文可听整句及慢速，不显示未经核对的自动音标。
2. **先回忆再作答**。点「遮词练习」，先口头补全，再从三个选项里选一个。买单时学到 *It’s on me.*，换成「咖啡我请」就练 *Coffee’s ____.*。选错会提示该选项来自哪句话，可重试；主动看答案和独立答对分开展示。其他义项主要复习原句。
3. **回到聊天**。点「返回键盘」继续输入。小测不自动发送、替换草稿或写入主 App 的复习进度。主 App 的表达本可另外练习并安排复习。

发音使用 iOS 自带语音合成，优先选择可用的高质量语音。设备、语言资源及音频路由会影响听感。仅在主动点击时朗读，不使用麦克风，不对口语打分。

## 功能边界

| 能力 | 当前实现 |
| --- | --- |
| 输入 | 简体中文全拼、英文、数字和常用符号。支持分段选词、拼音组合和删除。还没有九宫格、模糊音、用户词频或成熟的整句纠错 |
| 学习 | 中文和英文分别记住学习语言。支持中英双向和日语、韩语译文。首批 28 条离线情景表达，键盘按最近一个分句和少量别名匹配。日语、韩语暂不支持直接键入 |
| 自定义内容 | 主 App 点按使用 Apple 系统翻译。iOS 26+ 键盘停顿后尝试已安装语言包；语言对或系统不可用时，仅内置短句有译文。不能保证每句话都能离线翻译 |
| 端侧 AI | 主 App 在 iOS 26+ 使用 Apple Foundation Models，按朋友、工作或初次见面讲解语气。需要已就绪的 Apple 智能、受支持的设备与语言。不可用时显示说明和已有离线用法 |
| 记忆 | 主 App 支持朗读、搜索收藏、遮词回忆和间隔复习。「我来吧」的请客义项提供咖啡场景迁移练习，其他条目以原句挖空为主。键盘内可选收藏重现时遮词 |

## 数据如何处理

- 键盘不请求完全访问。学习提示最多使用本次键入的最近 80 个字符，检查光标前文本后缀是否仍匹配，切换输入框、隐藏或暂停时清空学习片段。拼音候选使用本地索引。输入内容不写入历史记录。
- 只在本机保存偏好、内置短句编号、义项和复习状态。主 App 和键盘各自保存，暂未做跨进程同步。键盘样式由扩展直接保存，所有支持言外的 App 共用这份偏好。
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
