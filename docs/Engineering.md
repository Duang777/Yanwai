# iOS 方案与验收

先读[技术架构](Architecture.md)了解进程、权限、错误处理和实现选择。候选算法的实测与复现见[性能实验](Performance.md)。

## 两条输入路径

- 主 App 在 `App/YanwaiApp.swift` 里使用系统输入框，精确匹配内置例句。自定义文本由用户确认后请求 AI 翻译，`Coach` 复用键盘私教和模型配置。生成结果仅供学习，不可自动插入或发送。主 App 可在「AI 设置」中配置模型。
- 系统键盘由 `Keyboard/KeyboardController.swift` 托管 SwiftUI 视图。文本代理由输入会话统一调用，覆盖输入、补全、快捷短语、手动追加与光标操作。切换义项和点开提示不写入宿主。扩展在系统要求时显示切换键；其他设备可用系统底部的地球键。
- `Keyboard/KeyboardView.swift` 仅由系统扩展加载。主 App「键盘」页提供普通输入框来验证系统启用状态。拼音阶段仅为完整首选词查找内置例句，未确认的文字不写入宿主或模型服务。未知短句延迟 350 毫秒在本地查词。输入有变化就取消旧任务，结果返回后再次核对输入标识。无包、翻译失败或旧系统都保留基本输入。
- `Core/Learning.swift` 管理例句、语境与复习。按义项、源语言和目标语言去重。答对后按 1、3、7、14、30 天安排，答错回到 10 分钟后。提前答对不会跳级。键盘可以单条复制收藏到表达本。
- `Core/StudyStore.swift` 使用各进程自己的 UserDefaults。无原文日志或用户画像。联网翻译仅由明确操作触发。针对系统标记的密码、验证码、电邮、网址、数字等输入场景限制学习。宿主未标记的敏感文本无法可靠判断，支持手动暂停。
- 共用色彩与词组标记在 `Shared/Theme.swift`，键帽与皮肤在 `Keyboard/KeyboardStyle.swift`。主 App 的四套主题与键盘设计器独立选择。原生标签栏、辅助功能和窄屏仍需更广泛的设备测试。

## 拼音索引

构建产物已在 `Resources/Pinyin.tsv`。来源是 jieba 0.42.1 的 dict.txt，按词频筛选，加入场景短句与多音字优先项，使用 macOS Foundation 标注拼音。保留 MIT 声明。按以下步骤重建，系统转写规则变化可能造成差异，提交前检查对比。

```sh
python3 -m venv /tmp/yanwai-dict
/tmp/yanwai-dict/bin/pip install jieba==0.42.1
swift Tools/MakeLexicon.swift /tmp/yanwai-dict/lib/python*/site-packages/jieba/dict.txt > /tmp/Yanwai.tsv
swift Tools/MakeLexicon.swift /tmp/yanwai-dict/lib/python*/site-packages/jieba/dict.txt --shortcuts > /tmp/YanwaiShortcuts.tsv
cp /tmp/Yanwai.tsv Resources/Pinyin.tsv
python3 Tools/BuildPreferenceMap.py > Resources/PreferenceMap.tsv
cp /tmp/YanwaiShortcuts.tsv Keyboard/PinyinShortcuts.tsv
python3 Tools/BuildKeypad.py /tmp/yanwai-dict/lib/python*/site-packages/jieba/dict.txt > /tmp/Keypad.tsv
cp /tmp/Keypad.tsv Keyboard/Keypad.tsv
swift Tools/BuildContext.swift /tmp/yanwai-dict/lib/python*/site-packages/jieba/dict.txt > /tmp/Context.tsv
cp /tmp/Context.tsv Keyboard/Context.tsv
swift Tools/BuildExtended.swift /tmp/yanwai-dict/lib/python*/site-packages/jieba/dict.txt > /tmp/Extended.tsv
cp /tmp/Extended.tsv Keyboard/Extended.tsv
swift test
```

0.14 的 [词语读音](../Resources/Readings.tsv) 供全拼、简拼、长句及手动新增词条共用。九宫格和滑行使用更新后的全拼。生成升级映射需本地含有 a99fcd5。改动词典后请检查映射与新版本兼容性。

主词库有约 4.4 万条拼音与字词的对应关系，另有 200,376 个去重后的扩展词。精确拼音索引和动态规划结合，优先分词数更少的组合，再列出可部分上屏的前缀。每次最多处理 160 个拼音按键。整句按离线词类和搭配重排，自动转写有多音字误差。请用实际输入任务衡量候选质量，不能用词条数推算首选命中率。

## 同一句里切换多个局部短语（本地开发版）

原版对「我开完会先给你回电话，回家再给她发消息」及对调两个联络动作后的句子都只返回 call back。现在两种语序分别优先展示 send a message 和 call back，还可以切换到其他命中的词对。原有工具栏选项复用到听读页，仍用 StudyPanel 显示音标与听读控件。

[内存测试](../Tests/LocalPhraseTests.swift)覆盖两种语序、两种键盘，以及整段、按逗号和更细分段输入。通过真实候选选择「她」并检查每次写入。另测末词撤回重打、重选、词典条目、重复表达、否定和转述、旧请求和隐私状态。原有输入样本的命中数与误选列表保持一致。Mac 内存宿主另测六段输入的第一条局部提示。未运行真实键盘或模拟器，未验证窄屏布局及扬声器听感。

## 预计晚到与剩余时间（本地开发版）

原九宫格对 `whzlsknhwdsfz` 给出「我会议开始可能会晚到十分钟」。26 键选对了中文，但中文数字「十」导致上屏后没有本地学习请求。[新测试](../Tests/ArrivalPlanTests.swift)使用内存宿主和仓库内的词典，验证九宫格及 26 键的连续输入、分段输入、中英文逗号、主动续写、撤回、时间改选、焦点变化、过期请求、隐私限制与三个内置句型。主例还检查了重点和词组读音存在。

复用键盘联想栏、简拼换词、重选面板与学习卡，没有新增 UI 组件。通过 219 项 Swift Testing、6 项 XCTest、格式检查和通用 iOS 未签名 Release 构建。Mac 纯内存回归和 Windows 便携会话的内存回归也通过。未运行原生 Windows 输入服务、模拟器或真实宿主，未验证触控布局、听感或跨应用焦点变化。

## 天气条件句（本地开发版）

本轮复用原有候选栏、改词、重选和学习卡，无新增 UI 组件。[天气测试](../Tests/WeatherPlanTests.swift)覆盖九宫格和 26 键简拼、分段上屏、中英文逗号、指定字母、收回过期结果、改词、更新前后文、隐私状态和续写偏好。两条主例验证完整英文、重点和词组读音存在。转述、反问、残句与多余片段不得生成完整译文。[Mac 内存宿主](../Mac/Tests/Headless.swift)用全拼验证一次提交和分段确认，输出由测试缓冲区接收。

通过 212 项 Swift Testing、6 项 XCTest、严格格式检查、iOS 通用设备未签名 Release 编译及扩展和词库资源检查。未启动模拟器、桌面输入法或真实 App，没有触控、听感和真实宿主的验收截图。[回放数据与限制](Performance.md)另列。

## 问号上屏与重选（本地开发版）

无界面的内存宿主复现了两种缺口。直接按问号时没有记录，先选候选再补问号时旧记录失效。修改后，复用 NineKeyPad 左栏和 KeyboardKeyStyle 按键，在完整简拼首选可上屏时提供问号。重选沿用 ReselectPanel 的差异高亮与英文预览。

[问号测试](../Tests/QuestionReviewTests.swift)用 4 组句子、2 种上屏顺序和 2 种问号验证 16 条路径，包含九宫格、26 键、前文、表情、英文重点与最终学习结果。分别在补问号前后模拟换框、选区、光标离开末尾、等长后缀变化、过期、暂停和受限输入。另测敏感前文、中途换框、自动首选不学习、手选偏好与撤回。重放两种布局的全拼、简拼、联络、时间、续写和单处与双处错拼样本，命中统计与前一轮相同。

通过 Swift 测试与未签名 iOS Release 编译。仅使用合成数据，未操作系统键盘、模拟器或实体设备，没有新的界面截图。尚未核实真实宿主对连续退格的回调时序、问号按键触控和重选面板布局。

## 手机长句纠错与时间问句（本地开发版）

复用键盘候选栏、RepairPanel、改词入口和现有学习卡。面板逐词标明原拼与替换按键，双处修正项有单独的提示。用 Swift 内存输入会话验证两种布局的纠错预览、光标偏移、撤销、确认只提交一次，覆盖过期请求、敏感前文、暂停、短输入与正确输入。另测时间问句、确认问句、手选与撤销、偏好学习与清除、上屏后的离线英文和重点短语。合成回放方法与限制见[性能实验](Performance.md)。

本轮只做命令行测试和通用 iOS Release 编译。没有操作桌面输入法、启动模拟器或安装到手机，也没有新的界面截图。仍需单独验证真机窄屏排版、触控与第三方 App 的键盘表现。

## 续写重选与熟词新句（本地开发版）

复用键盘的 ReselectPanel、StudyPanel 和现有遮词题。Swift 测试使用内存文稿，检查中文前文及表情符号不变、仅替换差异尾段、恢复拼音和光标、过期操作、输入框切换、个人词条排除和搭配排序回滚。跨句练习检查方向、原句进度优先、错题隔离、重复计分和新句不入库。九宫格和 26 键使用合成输入分别核验句首代词备选及字母锁定。此轮仅编译和离线验证，没有启动模拟器或系统输入法。

## 移动端联络长句与换词练习（本地开发版）

iOS 主 App、键盘扩展共用新的练习视图。已有 StudyPanel 和 PracticeButton 负责原句练习，无法单独切换派生句并隔离原句进度，因此在 Shared/VariationDrill.swift 增加了练习界面。主 App 从结果卡进入，键盘从上屏后的学习详情进入。复用词组高亮、题目、听读和键盘配色。多项续写在原有键盘顶栏中使用水平滚动的选项。

核心自动化覆盖两种布局按键、整句和分段上屏、多个续写的选择和偏好重置、过期操作、敏感输入、保留原句人称和语气、练习选错后重试。未使用模拟器、实体设备或桌面 UI。此节没有新界面截图，旧版截图不能证明这次布局及触控体验。数据详见[离线评测](Performance.md)。

## 上屏学习本地验收（基于 0.22.0）

基线 a1a529e。在 iPhone 17 Pro 模拟器的「信息」搜索框，分别用 26 键和九宫格输入「我开完会再给你回电话」，原学习栏只显示 phone。未开启完全访问，未发送消息。第一次修改后的九宫格学习栏显示英文整句并标记 call you back，详情显示逐词音标。重点朗读收到开始和完成回调，未验证实际输出音质。

最后一次本地编译调整了释义按钮和提示文字。重装后模拟器显示系统键盘，设备工具无法完成切换，未复测最终界面。自动化按两种布局分别验证整句和分段上屏、当前输入修订、会话隔离、收藏与练习。补充检查 9 句未用于规则调整的合成文本，包括 5 句适用表达和 4 句只能展示局部词组的表达。样本不代表通用翻译能力。

## 0.22.0 26 键直接组句、换词与续写

iPhone 17 Pro 模拟器，iOS 26.5，构建 21 和 22。使用同一皮肤，在「信息」搜索框逐键输入合成文本。以下是键盘扩展截图，未开启完全访问，未发送消息，结束时已清空搜索框。

| 操作 | 起点 | 结果 |
| --- | --- | --- |
| 不点简拼，直接打 wmmtxwzgsjm | [构建 21 只出现「我们」](screens/v22/before.png) | [构建 22 给整句](screens/v22/after.png) |
| 先选中「我们明天下午」再打 zgs | [构建 21 给出子公司](screens/v22/beforeNext.png) | [构建 22 保留原候选并展示续写](screens/v22/afterNext.png) → [点顶栏追加](screens/v22/confirmed.png) |
| 词内混拼 | wom + mingt + z + gs + kh | [我们明天在公司开会](screens/v22/blend.png) |
| 局部修改 | [几点切换到九点](screens/v22/question.png) | [继续输入 ma](screens/v22/chosen.png) → [撤销后保留吗](screens/v22/undo.png) |
| 中英文 | [我用 iPhone](screens/v22/mixed.png) | [thank you 连写候选](screens/v22/english.png) |

复用 KeyboardView 候选栏、顶栏按钮、ReadingSwitches 和 SentenceEditor。新增测试覆盖自动组句、词内混拼、字母和数字隔离、光标还原、过期操作、续写、完整人称词组、个人词条优先、混输及纠错共存。6 项 XCTest、169 项 Swift Testing、严格格式、词表重新生成比对、未签名 iOS Release 构建和资源检查通过。未测实体手机、窄屏和其他宿主。

## 0.21.0 九宫格续写与智能联想

iPhone 17 Pro 模拟器，iOS 26.5。以下是构建 20 和 21 的键盘扩展在「信息」搜索框里的实际截图。输入均为虚构例句，完全访问保持关闭，未发送消息，结束时清空搜索框。

| 操作 | 构建 20 | 构建 21 |
| --- | --- | --- |
| 668535923 → 简拼 | [几点可以吃饭](screens/v21/oldLong.png) | [几点可以出发](screens/v21/newLong.png)，仍可[换回吃饭](screens/v21/meal.png) |
| 点选「我们明天下午」 | [三点、两点、四点](screens/v21/oldPredict.png) | [在公司见面](screens/v21/newPredict.png) |
| 继续按 947 | [ZIP 在首位](screens/v21/oldKeys.png) | [顶栏可接整段，仍能选 ZIP](screens/v21/newKeys.png) → [点顶栏写入](screens/v21/newConfirm.png) |
| 换人称 | — | [你明天下午](screens/v21/youPredict.png) → [点选有空吗](screens/v21/youConfirm.png) |

界面复用 KeyboardView 顶栏按钮、联想栏和皮肤。新增的匹配逻辑在 Core 中，普通候选与空格路径保持独立。自动化覆盖 12 类语境、标点边界、偏好隔离、混拼、无效建议、重复点按、宿主变化、关闭开关和受限输入。严格格式检查、6 项 XCTest、161 项 Swift Testing、无签名 iOS Release 构建及资源检查通过。未验证实体手机、其他宿主和窄屏布局。

## 0.20.0 九宫格长句与选词验收

iPhone 17 Pro 模拟器，iOS 26.5，「信息」搜索框内运行键盘扩展。以下均为模拟器截图，使用合成例句。构建 19 与 20 使用相同的键盘皮肤。没有开启完全访问，没有发送消息，验收结束时已清空搜索框并关闭选词学习。

| 操作 | 起点 | 结果 |
| --- | --- | --- |
| 输入 96689994756 并切简拼 | [构建 19 出现「在我在」](screens/v20/before.png) | [构建 20 首选「我们明天下午在公司见面」](screens/v20/finalTime.png) |
| 输入 76349548 并切简拼 | [两处可换](screens/v20/defaultFinal.png) | [换成邮件](screens/v20/firstChange.png) → [再换为她](screens/v20/secondChange.png) → [撤销一步保留邮件](screens/v20/oneUndo.png) |
| 打开改词 | [先选中文件](screens/v20/editBefore.png) | [跳至下一处](screens/v20/editNext.png) → [保留两处修改继续输入](screens/v20/twiceConfirm.png) |
| 开启九宫格学习，改词后点整句两次 | [你可以帮我发个邮件吗](screens/v20/trained1.png) | [另一句优先选邮件，仍可切换他和她](screens/v20/learned.png) |
| 清理测试偏好 | [忘记这组偏好](screens/v20/forgetFinal.png) | [恢复文件](screens/v20/defaultFinal.png) → [关闭学习](screens/v20/reset.png) |

复用 KeyboardView 的顶栏、SentenceEditor 的 WordFlow 和现有键盘皮肤。单元测试覆盖增量输入、逐处撤销、换句排序、不同语境隔离、空格不计次及重选回滚。严格格式检查、6 项 XCTest、155 项 Swift Testing、未签名 iOS Release 构建和扩展资源检查通过。尚未实测真机、窄屏或其他宿主。

## 0.19.0 重选与撤回验收

iOS 26.5、iPhone 17 Pro 模拟器，使用「信息」搜索框和合成例句。以下是键盘扩展截图。未开启完全访问，未发送消息。最后清空搜索框。

| 操作 | 起点 | 结果 |
| --- | --- | --- |
| 同一简拼上屏后 | [构建 18](screens/v19/before.png) | [构建 19 增加重选入口](screens/v19/check.png) |
| 替换文件为邮件 | [确认前](screens/v19/sentmail.png) | [高亮改动](screens/v19/finalMail.png)，[替换后更新学习栏](screens/v19/finalChange.png) |
| 撤回整句 | [打开重选](screens/v19/finalPanel.png) | [恢复原来的 9 位按键和候选](screens/v19/reopened.png) |
| 入口失效 | [移动光标](screens/v19/move.png) | [超时关闭面板](screens/v19/timeout.png) |

单元测试覆盖只替换公共前缀后的内容、过期候选、输入框切换、宿主中途变化、选词习惯回滚、混排空格和个人词排除。6 项 XCTest、149 项 Swift Testing、严格格式、未签名 Release 构建和资源检查通过。真实设备及其他宿主的同步反馈差异仍需测试。

## 0.18.0 简拼换词与九宫格手势验收

iOS 26.5、iPhone 17 Pro 模拟器，在「信息」搜索框输入合成例句。未开启完全访问，未发送消息。使用原有键盘皮肤。下图均为键盘扩展实测。

| 操作 | 之前 | 之后 |
| --- | --- | --- |
| 676745945，切换简拼 | [构建 17 只能看到第二句开头](screens/v18/before.png) | [构建 18 顶栏显示差异](screens/v18/offer.png) |
| 直接修改草稿 | [点选回来](screens/v18/replaced.png) | [撤销恢复回家](screens/v18/restored.png) |
| 上滑 5，替换为 L | [替换或追加](screens/v18/precise.png) | [按限定字母重新选词](screens/v18/letter.png) |
| 再按 23，按空格 | [完整候选](screens/v18/longer.png) | [已上屏](screens/v18/commit.png) |
| 普通模式上滑 7，选 P 再按 464 | [四个字母键](screens/v18/four.png) | [按 ping 匹配](screens/v18/ping.png) |

已从辅助功能快照核对搜索框值「你什么时候可以回来吃饭」。测试后清空。6 项 XCTest 和 143 项 Swift Testing 测试、严格格式检查、Release 未签名构建和资源检查通过。测试包含过期操作、连改撤销、跨布局字母约束和长度上限。尚未测量真机滑动阈值、横屏与 VoiceOver 体验。

## 0.17.0 词库和九宫格偏好验收

iPhone 17 Pro 模拟器，iOS 26.5。主 App 和「信息」搜索框使用虚构词条、合成句。未开启完全访问或发送消息。对照组为 0.16 构建 16，其余为 0.17 构建 17。

| 操作 | 之前 | 之后 |
| --- | --- | --- |
| 输入同一串 woxiangquzixishi 对应的数字 | [旧版](screens/v17/before.png) | [新版首选](screens/v17/finalAfter.png) |
| 主动开启学习，按 64 两次点选「米」 | [默认选你](screens/v17/miBefore.png) | [重开后仍优先显示米](screens/v17/persist.png) |
| 清除一组偏好 | [展开候选](screens/v17/forgetNow.png) | [恢复原排序](screens/v17/forgot.png) |
| 手选「我明天在公司开会」两次，改用见面结尾 | [选我们](screens/v17/leadBefore.png) | [选我](screens/v17/leadAfter.png) |
| 手动添加星河书屋 | [主 App 数字搜索](screens/v17/search.png) | [简拼整句](screens/v17/personal.png) |

关闭学习后重新打开，[两条偏好](screens/v17/count.png)清至[零条](screens/v17/off.png)。最后再次[关闭开关](screens/v17/empty.png)，清除模拟器测试词。复用 WordBook、TypingOptions 与候选展开区。短码冲突、个人词撤销、容量限制和同码修改提交由核心测试覆盖。6 项 XCTest、137 项 Swift Testing、严格格式检查、未签名 iOS Release 及资源核对通过。未验证真机、满容量钥匙串读写或云端模型。

## 0.16.0 少按键和改词验收

以下为 iOS 26.5、iPhone 17 Pro 模拟器的「信息」搜索框实测，使用合成按键。未开启完全访问或发送消息，最后清空测试内容。

| 操作 | 起点 | 结果 |
| --- | --- | --- |
| 同一串 966894754 | [0.15 构建 15](screens/v16/beforeDemo.png) | [0.16 构建 16 切到简拼](screens/v16/newQuick.png) |
| 筛选开头 | [我们](screens/v16/newQuick.png) | [我](screens/v16/newLead.png) |
| 第二条候选的改词按钮 | [选「集合」所在句](screens/v16/list.png) | [同码换成「开会」](screens/v16/swap.png) |
| 续打 ba | [仍是草稿](screens/v16/fixed.png) | [按空格上屏并出现音标](screens/v16/commit.png) |
| 误判的回家和回来 | [原首选](screens/v16/ambig.png) | [改词备选](screens/v16/ambigOptions.png)和[修改后](screens/v16/ambigCorrect.png) |
| 普通九宫格选读音 | [94298](screens/v16/filter.png) | [固定 xiayu 后继续输入](screens/v16/rain.png) |

复测了 [26 键混拼](screens/v16/mixedReady.png)、进入改词再返回和跨布局切换。复用 NineKeyPad 的左侧读音区、KeyboardView 的候选栏与 SentenceEditor。展开列表增加逐句改词入口，普通候选继续使用 WordFlow。未添加独立的输入页面。

本地通过 6 项 XCTest 和 127 项 Swift Testing 测试、严格格式检查、Release 未签名构建及键盘和词库资源检查。未测真机、横屏或线上翻译。测试样本与局限见[回放记录](Performance.md)。

## 0.15.0 九宫格和长句验收

iPhone 17 Pro 模拟器、iOS 26.5，使用系统「信息」搜索框和合成拼写。未开启完全访问，未发送消息。对照为 0.14.0 构建 14（e83be85）和 0.15.0 构建 15 的键盘扩展截图。

| 操作 | 之前 | 之后 |
| --- | --- | --- |
| 同码输入 niyaobuyaoyiqiquchizaofan | [构建 14 的首选「吃完饭」](screens/v15/before.png) | [构建 15 的首选「吃早饭」及其他读法](screens/v15/finalMeal.png) |
| 在键盘上改餐食 | [构建 14 默认选第一个词](screens/v15/editorBefore.png) | [构建 15 定位歧义词，选「吃晚饭」](screens/v15/finalEdit.png) |
| 构建 15 同一串数字，只点一次时段 | [早上七点、吃早饭](screens/v15/morning.png) | [晚上七点、吃晚饭](screens/v15/evening.png) |
| 构建 15 改词后继续组句 | [搜索框为空，整句按词分行](screens/v15/finalLong.png) | [点选首项后写入](screens/v15/finalCommit.png) |

最后一项通过系统辅助功能快照核对搜索框完整值为「你要不要一起去吃晚饭然后去公园散步」。测试后清空。键盘复用 ReadingSwitches、SentenceEditor 和原有候选按钮，沿用主题配色与 WordFlow。

通过 6 项 XCTest 和 119 项 Swift Testing 测试、严格格式检查、未签名 Release 构建、扩展与词库资源检查。另见[五组整句和单处错拼实验](Performance.md)。本次未测真机手感、横屏、云端翻译。

## 0.14.0 滑行、联想和长句验收

以下表格均为 iPhone 17 Pro 模拟器、iOS 26.5 的「信息」搜索框截图。仅输入合成示例，未开启完全访问、启用听写或发送消息。

| 检查 | 起点 | 结果 |
| --- | --- | --- |
| 九宫格同一串按键 | [0.13 构建 13](screens/v14/before.png) | [0.14 构建 14](screens/v14/after.png) 首选「能不能晚半个小时」 |
| 中文滑行后点候选 | [松手预览](screens/v14/glide.png) | [上屏并显示英语音标](screens/v14/learn.png) |
| 英文滑行后按空格 | [松手预览](screens/v14/english.png) | [上屏并显示汉语拼音](screens/v14/englishLearn.png) |
| 0.14 多音字 | [连滑 ditie](screens/v14/metro.png) | [九宫格 34843](screens/v14/metro9.png) 也将「地铁」排在首位 |
| 0.14 本机搭配 | [我 → 想、要、在](screens/v14/wo.png) | [点两次后「在」排首位](screens/v14/pair.png) |

[常用搭配](screens/v14/prefs2.png)默认关闭。临时打开后检查了[一条记录](screens/v14/reset.png)，测试结束关闭并清除。确认过短的滑行会[提示重试](screens/v14/retry.png)，英文滑行候选期间按退格会保留已有文字。快速滑动中有过识别失败，模拟器路径由脚本产生，真机手感待测。

本地执行 6 项 XCTest 和 109 项 Swift Testing 测试。严格格式检查、Release 未签名构建、扩展嵌入与 SQLite 完整性均通过。没有进行真机或云端模型复测。

## 0.13.0 个人词库与单处错拼验收

- 开发构建 13，iPhone 17 Pro 模拟器，iOS 26.5。主 App 新增「星河书屋」并选择地点。在「信息」搜索框分别使用 xhsw 和 9479，整句输入「我明天去星河书屋」。将短码改为 [xhz](screens/v13/customkeyboard.png) 后复测，删除后再次调出键盘，旧词未出现。
- 在键盘四格工具的「词库」[保存「你好」](screens/v13/addedquick.png)，回到[主 App](screens/v13/quickbook.png)确认并移除。模拟器测试词已清理。未发送消息，未开启完全访问。
- 复测 [0.12 的漏键候选](screens/v13/baseline.png)、[0.13 的拼音建议](screens/v13/repair.png)与[修正后的候选](screens/v13/repaired.png)，撤销后恢复原按键。九宫格也验证了漏按一键的场景，见[修正前](screens/v13/finalnum.png)和[修正后](screens/v13/finalfixed.png)。
- 本地 107 项测试通过，包括[个人词库与纠错](../Tests/WordBookAndRepairTests.swift)。严格格式检查、未签名 Release 构建、键盘扩展与词库检查均通过。仍需真机验证签名团队、共享权限与实际键入延迟。

## 0.12.0 同码时间与接龙验收

- iPhone 17 Pro 模拟器，iOS 26.5，开发构建 12。「信息」搜索框对比[旧版首选](screens/v12/before.png)与[新版首选](screens/v12/smart.png)，同一串按键可直接切换四点半或七点半。实测「明天早上六点半」分两次改成「明天晚上九点半」，确认前搜索栏为空。
- 输入「明天」后打开接龙，试选「上午九点 → 在公司开会」再撤回最后一步，改选「在会议室开会」。确认后原文只出现一次。切换英语、日语、韩语均显示对应的离线时间表达，未发送消息。
- 本地 100 项测试通过，另通过未签名 Release 构建、键盘资源检查及严格格式检查。新用例见 [ConversationTests](../Tests/ConversationTests.swift)。真机、窄屏、横屏和 VoiceOver 仍需进一步验证。

## 0.11.0 长句与连续联想验收

- iOS 26.5，iPhone 17 Pro 模拟器，开发构建 11。对比同一「信息」搜索框、同一九宫格输入的[旧版](screens/v11/old9.png)和[新版](screens/v11/after.png)。上屏前[选中九点](screens/v11/time.png)，换成十点后确认，检查宿主中只有修改后的整句。
- 验证全键盘「我们今天晚上一起去吃饭吧」和九宫格「我想 → 去 → 博物馆 → 看展」，后者每步均显示对应的本地英文表达。测试期间完全访问关闭，未发送消息。部分宿主在识别时间等内容时会刷新输入上下文，提示可能消失。
- 本地 92 项测试、严格格式检查、未签名 iPhone Release 构建、上下文索引与扩展资源检查通过。[新增测试](../Tests/ConversationTests.swift) 覆盖跨字段隔离、退格重算、过期操作、联想开关、英文间距、整句修改与超过旧上限的输入。尚未在实体机上测延迟和键盘内存占用。

## 0.10.0 九宫格与混输验收

- 开发构建 10，iPhone 17 Pro 模拟器，iOS 26.5。「信息」搜索框按 64 切换 ni 和 mi，4663 筛选英文，324373343496 选中「发个 PDF 给我」。先按 64 再转到全键盘打 hao 得到「你好」。输入 64648426524484 首选「明天开会」。没有发送消息，没有启用完全访问。
- 主 App 键盘页试打 64426 和 969664474663，分别命中「你好」与「我用 iPhone」。重启后恢复所选布局。[候选和输入会话测试](../Tests/NineKeyTests.swift) 覆盖数字映射、完整拼写索引、歧义筛选、前缀选择、跨布局、大小写、间距、缺失词库及输入长度。
- 本地严格格式检查、83 项测试、未签名 Release 构建和键盘资源检查通过。尚未覆盖实体机、横屏、所有皮肤和第三方宿主组合。

## 0.9.0 输入与自适应练习验收

- iPhone 17 Pro 模拟器，iOS 26.5，开发构建 9。在「信息」搜索框对比 0.8.0 与 0.9.0 输入 wzlsl。旧版无候选，新版可选「我在路上了」。实测 wxqdwy、nihoa、拼音内滑动、标点提交、模糊音、重复选择「时」并关闭偏好。未开启完全访问，未发送消息。
- 输入「我想去动物园」，到期时键盘遮住 zoo，直接作答后原文不变。表达本的同句卡从选词进入拼句。主 App 用本机小模型测讲解难度。「雨停了」样例模型误解句意且两种译文相同，因重复和缺失中文提示被拒绝。语义本身未被程序验证。点练原句可继续复习。虚构开窗请求重试后生成讲解，测试后移除连接并关闭本机模型。
- 本地 75 项测试通过。新增 [候选测试](../Tests/PinyinAssistTests.swift) 和 [自适应练习测试](../Tests/AdaptiveTests.swift)，另通过严格格式检查、未签名 Release 构建、扩展资源和词典检查。未测真机、Apple 设备模型或其他线上服务。

## 0.8.0 键盘与私教验收

- iOS 26.5，iPhone 17 Pro 模拟器，开发构建 8。用「信息」搜索框输入「帮我开窗」，临时允许完全访问，真实调用 Mac 回环地址上的通用模型。切换两种说法、遮词和揭晓均保留中文。点追加后系统搜索栏为「帮我开窗 Could you please open the window for me?」。没有发送消息。测试后关闭完全访问，移除连接并停止临时服务。
- 主 App 用「可以帮我开一下窗吗？」生成对照和练习。模型有时缺少讲解或重点，结果受模型能力影响。联网键盘实测为通用场合，中译英。主 App 还验证了「工作沟通」，本机小模型曾把讲解放在 JSON 之外，开启私教结构化输出后同一句通过校验。结构正确仍可能出现语义错误。后续补充了场合选择、收藏重点开关与宿主后缀复核，关闭完全访问后用「等等我」验证最终追加逻辑。未实测其他联网语种、实体机或 Apple 端侧推理。
- 验证过展开同音字、全拼 bangwokaichuang 首选、空格滑动、双击大写、tomor 补全及中文释义、日语回复列表、常用语保存与重启后写入和移除。回归用例见 [TutorTests](../Tests/TutorTests.swift) 和 [SessionTests](../Tests/SessionTests.swift)。

## 0.7.0 自选重点与拼句验收

- iPhone 17 Pro 模拟器，iOS 26.5，开发构建 7。在「信息」搜索框使用言外全拼输入「我想去博物馆」，从 museum 改选 want to go。选错 have to go 后显示「必须去」，改对后出现逐词读音和跟读按钮。整个过程搜索框保持中文，未发送消息，未开启完全访问。本次使用离线句型，没有调用在线模型。
- 主 App 自填雨后散步的译文，选中 go for a walk，收藏并重启后进入拼句。第六块放错后保留前五块，订正后[本轮结果](screens/v7/result.png)仍记录首次答错。另从「我想去动物园」保存第二个重点，旧卡答题记录保留。
- [新增 11 项测试](../Tests/FocusAndPuzzleTests.swift)，覆盖中英日韩文本、重复词与偏移、旧卡兼容、读音缺失、对比选项、长句分块、重复块互换和首次作答。本地共 53 项通过，完成严格格式检查和未签名 Release 包及键盘资源检查。实体机音频、横屏与辅助功能仍待验证。

## 0.6.0 复习与复制验收

- iOS 26.5 模拟器的「信息」搜索框输入「我想去动物园」，勾选「同时加入表达本」后，主 App 收到对应学习卡。又从已有收藏中复制 umbrella，重复导入未增加新卡。未开启完全访问，未发送消息。
- 实测正常与慢速听写界面、拼写 zoe 时提示检查第三个字符、改成 Zoo 后展示原句和首次填写、结果页仅重练首次未答对的卡片。重新安装开发构建后仍能看到复习记录。
- 新增 [ReviewTests](../Tests/ReviewTests.swift)，覆盖到期边界、重练、拼写规范化、听写、不同重点、旧数据解码与重复复制。共 42 项自动化测试。未做实体机上的钥匙串与声音验收。

## 0.5.0 AI 与主题验收

- 在 iOS 26.5 模拟器运行主 App，真实请求本地 HY-MT。切换四套主题后，保留输入与 AI 译文。测试键盘自定义颜色、衬线字形、圆角，切换至 Apple 信息搜索框后保留设计。
- 关闭完全访问时验证联网提示。在模拟器中临时授权后输入虚构例句 i forgot my umbrella，确认预览后读到「我忘记带伞了。」与拼音。搜索框原文未变，未发送消息。验证后关闭权限、读回开关、移除测试配置并停止本机服务。
- Swift 核心测试覆盖配置、请求与响应格式、错误响应、AI 结果进入练习和卡片持久化、三个主题保存位、无效输入及文本颜色。未验证真机签名、Apple 智能翻译、第三方付费接口或所有分辨率。

## 0.4.0 实际输入验收

- 26 项测试。新增动态词义、英文词形、真实拼音组合、离线语法边界、翻译焦点、缺少资源与持久化恢复。打包检查增加两端词典完整性及许可声明。
- iOS 26.5 模拟器主 App 输入「周末想和朋友去公园野餐」，提取四项词义，手填整句后可选 picnic 练习。另存「我明天想去图书馆」，重新打开表达本选 library，完成复习。已修正原复习页打开时偶发空白。
- Apple 信息搜索框实际按键输入 coffee and sunshine，可切换两个词；键入 woxiangqubowuguan，首选「我想去博物馆」，用 museum 答题，全程保留中文。未发消息。未验证真实设备语言包的下载与翻译质量。测试中的整句来自离线组合或手动提供，非模型服务质量样本。

## 0.3.0 发音与练习验收

- 新增 [PronunciationTests](../Tests/PronunciationTests.swift)。18 项核心测试覆盖 28 个义项、4 个读音栏以及 168 种有效题目组合。结构检查不代表语言质量已获母语者认可。
- iOS 26.5 模拟器上，在「日历」标题里点喇叭，观察中、英、日、韩系统语音的开始与结束状态。英语另测慢速和重点。切换到「咖啡我请」练习，选择错误项后再选正确项，标题仍为「我来吧」。在「信息」搜索框再次确认选词前显示音标。均未发送或保存内容。
- 模拟器验证的是系统回调和界面状态，未录制或测量实际扬声器输出。真机需检查静音、蓝牙、语音包缺失、中断与连续切换，尤其是低内存设备的扩展驻留情况。

## 0.2.0 跨 App 验收

测试环境为 iPhone 17 Pro 模拟器，iOS 26.5，Xcode 26.5。先在系统设置添加言外，再在非言外应用里选择该键盘。

| 宿主与操作 | 实测结果 |
| --- | --- |
| [信息搜索框](screens/sms-porcelain.png)输入 wolaiba | 键盘出现拼音候选和首选项的英文提示，输入框仍为空 |
| 拼音未确认时切换薄荷色，点首选词 | 拼音和候选保留，[信息中只写入中文](screens/sms-mint.png)，操作键显示「搜索」 |
| 换到[日历新建日程标题](screens/cal-mint.png) | 保留薄荷色，旧输入没有出现在新输入框。输入同一句后显示三种语境 |
| 日历里点调色板，切换语境与学习语言 | [暖瓷](screens/cal-porcelain.png)、[薄荷](screens/cal-mint.png)、[墨夜](screens/cal-night.png)都能保留原文。切换到[日语「接任务」](screens/cal-jp.png)后保留当前义项 |
| 日历切到英文输入 hello | [键盘显示中文「你好」](screens/cal-en.png)，日程标题仍是英文 |

两个宿主使用了系统加载的扩展。未发送消息或保存日程，未测试微信等第三方 App 或实体 iPhone。15 项自动化测试包含未上屏预览、隐私暂停与多句输入；跨 App 检查为模拟器交互验证。无完全访问权限，主 App 不与扩展共享偏好。

## 0.1.0 验收记录

- Xcode 26.5 编译 Debug 模拟器与未签名 iPhone Release，检查键盘插件、词库、扩展权限。12 项 Swift 测试覆盖输入状态、隐私暂停、过期结果、逐行候选检查、方向与歧义、卡片序列化和间隔、例句结构、连续拼音、部分选词与 ü 拼写。
- iPhone 17 Pro 模拟器，iOS 26.5。验证主 App 切换义项、收藏、咖啡挖空练习、揭晓、重启保留收藏，以及模型不可用时的离线提示。
- 在模拟器设置添加言外，通过地球键选择实际扩展。在主 App 普通输入框输入 wolaiba，纠正拼音后选词。验证我来吧原文上屏、买单和接任务切换、韩日英切换保留接任务义项、收藏遮词、揭晓及 hello 对应你好。
- 尚未验证实体机签名安装、App Store 审核、语言包下载与任意句翻译质量、端侧模型实际输出、不同宿主输入框及长时间内存压力。截图均来自开发预览的模拟器，不代表真机。

## 迭代顺序

1. **输入可用性**。收集自愿提供的合成测试句，按 26 键全拼首选命中率、百字纠错次数、冷启动及峰值内存评估。优先补标点、纠错、候选分页和无障碍。对比现有索引与 Rime，先核对词库授权。
2. **翻译与讲解**。在 Apple 智能可用及不可用的实体机上分别测语言对、离线回退、错义、敬语、响应时间。大模型不参与逐键输入。新增表达需要母语者核对，并补齐同义场景与迁移题。
3. **验证学习效果**。用虚构聊天做一周对照，比较只看译文和遮词提示后在新场景的独立表达、打字耗时和停用意愿。通过后再扩大语种、增加对话练习，或讨论用户可控的跨进程同步。
