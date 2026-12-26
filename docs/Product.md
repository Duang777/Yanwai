# 言外 · 概念调研与迭代设想

> 本文记录原始产品方案，包含尚未实现的内容。iOS 版当前范围见 [项目说明](../README.md)。

「言外」是样稿暂用名。产品面向平时主要用中文聊天、看得懂一些外语却常常想不起怎么说的人。第一阶段只验证一个问题：**看到自己刚打的那句话的外语说法，下次换个场景，还能自己说出来吗？**

[打开交互样稿](../prototype.html)

## 先试这三步

1. 左边打的是「我来吧」。轮流点「买单」「接任务」「先上场」，原文始终相同，英文分别是 *It’s on me.*、*I’ll take care of it.*、*I’ll go first.*。上面的聊天气泡是用来解释语境的演示道具。正式键盘不会读取对方的聊天记录。
2. 右边是反向例子。切换「买单」和「担责」，同一句 *It’s on me.* 可理解为「这顿我请」或「是我的错」。点译文左边的语言缩写切到日语、韩语，再切换输入方向。两个方向独立记忆偏好。
3. 左边回到「买单」，点译文了解 *on me*，再点「换句试试」。这次要请的是咖啡。先试着说出 *Coffee’s ___.* 中缺的部分，再点开看。正式产品只在用户开启练习后、遇到已学表达时偶尔挖空，永远不拦截输入。

这是单文件网页，模拟两端的按键与少量拼音候选。可以编辑输入框，清空后试打 `wolaiba`。只匹配内置例句，不调用模型，不发消息，不存储聊天。书签只在本页暂存，练习会载入另一条演示消息。正式键盘的练习不能改动宿主草稿。

## 已有产品和仍值得试的地方

以下为公开商店说明和评论，未做竞品真机测试。商店描述代表开发者声明，个别评论不能代表发生率。

| 产品 | 查到的能力 | 对我们的影响 |
| --- | --- | --- |
| [伴语输入法](https://apps.apple.com/cn/app/%E4%BC%B4%E8%AF%AD%E8%BE%93%E5%85%A5%E6%B3%95-%E5%AE%9E%E6%97%B6%E7%BF%BB%E8%AF%91%E8%BE%93%E5%85%A5%E6%B3%95%E5%AD%A6%E4%B9%A0%E4%BC%B4%E4%BE%A3/id6818755964) | 候选上方展示译文，标称支持 19 种学习语言，中英文分别设定 | 双向偏好从第一版就要顺手，语种数量很难单独说服人换键盘 |
| [中英输入法](https://apps.apple.com/cn/app/%E4%B8%AD%E8%8B%B1%E8%BE%93%E5%85%A5%E6%B3%95-%E6%89%93%E5%AD%97%E5%AD%A6%E8%8B%B1%E8%AF%AD/id6756459946) 与[用户评论](https://apps.apple.com/cn/app/%E4%B8%AD%E8%8B%B1%E8%BE%93%E5%85%A5%E6%B3%95-%E6%89%93%E5%AD%97%E5%AD%A6%E8%8B%B1%E8%AF%AD/id6756459946?platform=iphone&see-all=reviews) | 词语、整句、离线资源都有覆盖。有用户反馈误触译文、打字被弹窗打断 | 把选词与学习分区，点译文只解释。学习失败时保留正常键盘，键盘里不弹付费提示 |
| [Utsumana · Android](https://play.google.com/store/apps/details?id=jp.co.aaaa.utsumana) | 将查过的词做成卡，次日出题 | 重点验证在下一次自然表达时能否想起来，避免又多一个等人打开的复习页 |
| [Gboard 翻译](https://support.google.com/gboard/answer/7421372?hl=zh-Hans) | 用户主动打开翻译，输入并使用译文 | 用户的日常消息仍按原文发送。显式插入译文可以后测 |

[Stringers 的语言学习与考证指南](https://stringers.io/playbooks/niche-language-exam-prep-apps/)观察到，月收入估算超过 1,000 美元的相关应用中，约 60%–66% 已上线三年以上。其样本混合不同品类，不能推算输入法的收入。更有用的做法是先挑一群高频使用者，验证切换成本与长期使用意愿。建议从经常和外语朋友约饭、约时间、协调事情的中文用户开始。先做这三类对话，暂缓课程、排行榜、社交和订阅设计。

## AI 最有价值的三个时刻

### 1. 这句话，你指的是哪一种？

有歧义的短句显示两三个**意图**，能确定时直接给一句。确认拼音前让候选栏完整留给选字，确认后利用空闲区域展示意图。允许用户忽略，连续输入立即收起。例句只是人工编写的产品测试用例。

| 刚输入 | 主动选的语境 | 给用户看 | 可以学走的东西 |
| --- | --- | --- | --- |
| 我都可以 | 朋友选餐厅 | Anything works for me. | works for me 表示自己都能接受 |
| 我都可以 | 在两个时间中选一个 | Either time works for me. | 只有两个选择时用 either |
| 辛苦了 | 日本同事下班道别 | お疲れさまです。 | 同事之间常见的招呼语 |
| 辛苦了 | 感谢朋友专程赶来 | わざわざ来てくれてありがとう。 | 具体说出感谢的事情 |
| 我先走了 | 韩国职场、礼貌告辞 | 먼저 들어가 보겠습니다. | 对同事告辞时的一种礼貌表达 |
| 我先走了 | 熟悉的同龄朋友 | 나 먼저 갈게. | 朋友之间更随意，避免对不熟的人照搬 |

日语优先提示读音和使用场合，例如「払う（はらう）」。韩语标出语尾及礼貌程度。上线前分别找母语者审校，尤其检查关系、上下级和地域差异。键盘只能可靠利用这次输入和用户选定的场景，不能擅自假设对方身份。

### 2. 你写得没错，对方可能听到另一个意思

英文输入 *I don’t care.*，先照常显示「我不在乎」。用户选择「随和地让对方选」后，再提示这句在选餐厅时可能显得冷淡，可以说 *I’m happy with either.*（限两个选项）。如果用户真的想表达不在乎，保留原意。只在用户点开后讲差别，避免满屏纠错。

### 3. 让用户自己说出下一句

第一次展示 *It’s on me.*。用户收藏后，只保存短语编号、义项「请客」、目标语言、练习阶段和下次出现时间。以后遇到「午饭我请」时展示 *Lunch is __ __.*。答不上来也可以直接看。用户后来主动打出 *Dessert’s on me.* 时，可在本机匹配到这条表达，减少提示。**「责任在我」单独记录**，避免两种含义混在一起。点开答案不能当作已经掌握。

主 App 可进一步把用户收藏的三条表达串成一次 30 秒角色扮演。例如朋友坚持 AA、你想请客、最后敲定下次见面时间。模型只收到经过批准的表达编号和虚构情景。对话结束只给一条最值得改的建议。这样即使从未授权键盘联网，也能在主 App 练口语。

反复提取外语词汇有助于延迟回忆，见 [Karpicke 与 Roediger 的词汇实验](https://pubmed.ncbi.nlm.nih.gov/18276894/)。聊天中的可选挖空能否达到相同效果，还需要直接测试。

## 怎样接入 AI

**基础版不依赖在线服务。** 先让模型在开发阶段生成多义短句、反例和迁移练习，母语者审完打包为离线资源。设备上先做短语查找，长句按需尝试本地翻译。没有可信结果就留空，禁止凭空补充人名、金额、时间或承诺。

**按需生成。** 用户点「换个说法」或「为什么」才请求深度解释。优先在主 App 测试 [Apple Foundation Models](https://developer.apple.com/documentation/foundationmodels) 和 [Android ML Kit Prompt API](https://developers.google.com/ml-kit/genai/prompt/android/get-started)，运行时检查设备、模型和语种可用性。键盘扩展能否稳定运行、不同地区设备能否下载资源，都要真机验证。不可用时用审校过的短语库，绝不自动换成云服务。

**可选云端。** 首次使用前展示服务商、发送片段、用途和保存期限，取得明确同意。每次只发送用户主动选择的最短片段、语种、场景与语气。开启系统「完全访问」与同意第三方 AI 处理是两件独立的事。[Apple 审核指南 5.1.2(i)](https://developer.apple.com/app-store/review/guidelines/#data-use-and-sharing) 要求对涉及个人数据的第三方共享披露去向并取得明确许可。服务端调用模型，应用内不放服务商密钥，关闭原文日志，无法保证处理约定时不开放。

示例请求与期望输出，供不同模型用同一批测试集比较。

```json
{"source":"zh","target":"en","fragment":"我来吧","intent":"pay_bill","register":"friends"}
```

```json
{"translation":"It’s on me.","focus":"on me","sense":"pay_bill","note":"吃饭时表示我请客。","transfer":{"source":"咖啡我请","target":"Coffee’s on me."}}
```

输入按数据处理，模型只能返回限定字段，不得执行输入中的命令或操作键盘。未选择语境且有多个合理含义时，只返回候选义项。客户端校验语言、长度、义项和重点片段是否同时出现在两条例句中。切换语言、光标移动、删除、换输入框后丢弃旧结果。模型无权提交、替换或发送文字。

## 两端工程边界

- **iOS** 用 Swift + UIKit 的 [Keyboard Extension](https://developer.apple.com/documentation/uikit/creating-a-custom-keyboard)，主 App 用 SwiftUI。通过 [UITextDocumentProxy](https://developer.apple.com/documentation/uikit/handling-text-interactions-in-custom-keyboards) 获取有限输入上下文。无法给其他键盘加一个通用浮层。[安全输入、电话框或禁用第三方键盘的 App](https://developer.apple.com/documentation/uikit/configuring-a-custom-keyboard-interface) 会切回系统键盘。扩展有内存上限，先测词库和语言包同时加载时的峰值。
- **权限** 按 [Apple 键盘开放访问文档](https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard)，未获完全访问时不能联网，共享容器只读。语言配置由主 App 写入，扩展读取，键盘里的收藏可先存在扩展本地。此时不承诺主 App 同步，允许用户在主 App 独立选词练习。依照[审核指南 4.4.1](https://developer.apple.com/app-store/review/guidelines/#extensions)，保留切换键盘入口和完整离线输入能力。先在主 App 准备语言，验证 [TranslationSession](https://developer.apple.com/documentation/translation/translationsession) 对应系统版本、语言对和扩展可用性。
- **Android** 用 Kotlin 及 [InputMethodService、InputConnection](https://developer.android.com/develop/ui/views/touch-and-input/creating-input-method) 处理组词和提交。密码框停用学习，尊重 [IME_FLAG_NO_PERSONALIZED_LEARNING](https://developer.android.com/reference/android/view/inputmethod/EditorInfo#IME_FLAG_NO_PERSONALIZED_LEARNING)。[ML Kit 离线翻译](https://developers.google.com/ml-kit/language/translation) 可做基准，非英语之间可能经英语中转，中文到日韩语要单独评测。国内设备的语言包分发、首次下载与无网冷启动要实测。
- **共用层** 对 [librime](https://github.com/rime/librime) 做原型验证，分别检查核心库、词库及依赖的授权、内存与冷启动。双端共用短语、义项、练习规则和评测集，键盘原生实现。先只支持中文全拼和英文键入。日语、韩语先作为学习显示语言，假名转汉字、韩文组字属于后续独立工程。
- **时序** 拼音组词时只给候选。选词后或英文词边界先查本地，停顿约 350 毫秒再尝试整句。此数值为待测起点。学习任务异步执行，按键和上屏不等待。默认不读剪贴板、不保存聊天全文、不采集逐键记录。对可识别的密码、验证码、卡号、链接等关闭学习，识别并不完美，额外提供一键暂停。

## 最小验证路线

1. **先测吸引力。** 主 App 内用现有系统键盘配合自有输入框和学习条，让人先体验。招募 12–20 位经常用中文聊天的学习者，初测「看懂提示」「愿意换键盘」「担心读聊天」三个问题。测试者自愿参与，使用虚构对话。
2. **同时验证最难的一段。** 两端各做最薄的原生键盘，先跑 50 条常用短句。覆盖全拼选词、中英混输、删除改写、断网、语言包缺失、后台回收和快速切换。iOS 优先暴露内存及权限问题。观察原文误改、每百字纠错次数、按键响应和切回原键盘的原因。
3. **检验学习效果。** 同一个人随机分配两组难度相近的表达，一组只看完整译文，另一组获得语境提示与可选挖空。第 7 天换新情景，不提示，让其独立说出意思。按表达是否自然、语义是否正确盲评，接受同义说法。记录主动复用率、打字耗时和继续启用意愿。小样本只用来找方向。
4. **按结果作决定。** 如果大家喜欢解释却频繁切回原键盘，先修输入手感。如果整句展示和挖空效果相近，默认只展示译文。如果中日韩敬语效果不稳，暂时仅开放审校例句。正式扩语种前再验证用户是否持续使用。

## 早期网页样稿验证范围

已在桌面 Chrome 自动化检查网页样稿的中英方向切换、上下文切换、日语和韩语偏好、挖空与揭晓、模拟拼音、暂停、发送原文及五档宽度。这一阶段不涉及原生实现。
