# 言外 iOS 技术架构与决策记录

本文描述 0.4.0 的实现和取舍。对照 [工程验收](Engineering.md)、[可复现实验](Performance.md) 与 [产品假设](Product.md)。文中的设备预算是后续验收目标，测量值单独标出。

## 1. 谁负责输入，谁负责教学

用户按下一个键后，最重要的结果是宿主收到正确的原文。键盘选词、显示译文和模型讲解有不同的延迟容忍度。把它们拆开后，无论系统语言包是否存在，基本输入都走同一条路径。

```mermaid
flowchart TB
  subgraph Host["宿主 App"]
    Field["UIKit 或 SwiftUI 输入框"]
  end
  subgraph Extension["YanwaiKeyboard 扩展进程"]
    Controller["KeyboardController"]
    Keys["KeyboardView"]
    Session["InputSession"]
    Pinyin["Pinyin · 只读索引"]
    Catalog["Lesson · 内置义项与动态学习卡"]
    Local["StudyStore · 扩展沙盒"]
    Hint["译文与提示"]
    Keys -->|按键| Session
    Session -->|全拼| Pinyin
    Pinyin -->|候选和消耗长度| Keys
    Session -->|插入或退格| Controller
    Session -->|当前短片段| Catalog
    Catalog --> Hint
    Keys -->|收藏编号| Local
    Local -->|是否遮词| Hint
    Session -->|已确认的片段| Engine["LearningEngine · 分词和本地查词"]
    Engine --> Catalog
  end
  Controller <-->|UITextDocumentProxy| Field
  subgraph Container["Yanwai 主 App 进程"]
    Main["LearnView / Notebook / Setup"]
    Records["StudyStore · 主 App 沙盒"]
    Coach["Coach · 用户主动请求"]
    Main --> Records
    Main --> Coach
  end
  Session -.->|iOS 26 已安装语言| Translate["Apple Translation"]
  Translate -.->|校验版本后展示| Hint
  Main <-->|按需翻译或准备语言| Translate
  Coach <-->|设备可用时| FM["Apple Foundation Models"]
```

主 App 可以不运行。系统在支持第三方键盘的宿主中加载独立扩展。扩展不能假设主 App 可唤醒、能持续后台运行或持有完整文档。Apple 说明扩展有独立内存上限，超限可能终止，且收起键盘不保证进程立刻消失。因此每次隐藏时主动清除短片段与拼音。[扩展生命周期](https://developer.apple.com/documentation/uikit/creating-a-custom-keyboard) 和 [文本代理](https://developer.apple.com/documentation/uikit/handling-text-interactions-in-custom-keyboards)

### 编译单元与依赖方向

| 位置 | 拥有的状态与职责 | 禁止依赖或行为 |
| --- | --- | --- |
| [Core](../Core) | 输入会话、拼音、例句索引、方向偏好、复习记录。使用 Foundation、Observation、NaturalLanguage 和 SQLite3 | 不引用 UIKit、SwiftUI、网络或生成模型 |
| [Shared](../Shared) | 通用色彩、短语高亮、朗读控件与语音生命周期 | 不直接调用宿主代理。翻译结果只能刷新提示 |
| [Keyboard](../Keyboard) | UIKit 控制器、焦点及输入框限制、宿主回调、键盘布局、样式与翻译任务 | 不引用主 App 模型、账号或后台服务 |
| [App](../App) | 学习卡、收藏本、系统键盘验证、系统语言准备、朗读与模型讲解 | 不反向读取扩展草稿 |
| [Tools](../Tools) | 离线词库生成、图标绘制、微基准 | 不进入 App 或扩展编译目标 |

Xcode 将 Core 和 Shared 源文件分别编译进两个 target。SwiftPM 使用同一份 Core 源文件独立跑测试。选择这一布局可避免把 SwiftUI 类型暴露给核心测试，也无需在扩展里加载额外动态框架。代价是部分重复的机器码和词库资源；若包体或 Android 复用成为瓶颈，再按实测拆分。基础设施由 [project.yml](../project.yml) 描述，手工编辑生成工程会在下一次生成时丢失。

## 2. 输入状态机与不变量

[InputSession](../Core/InputSession.swift) 在主执行器串行处理操作。扩展将写入回调绑定到系统代理，单元测试绑定到内存字符串。主 App 的验证输入框与外部宿主一样，通过 iOS 加载用户选择的输入法。键盘界面只编入扩展。

| 事件 | 状态变化 | 宿主收到的内容 |
| --- | --- | --- |
| 拼音字母 | 追加至多 48 个按键，按新拼音计算一次候选。完整首选匹配时预览当前分句的离线译文 | 空 |
| 选择部分候选 | 检查候选仍属于当前列表，只移除 consumed 指定的前缀 | 选中的汉字 |
| 按空格 | 有候选选第一项；有未识别拼音就按原样确认；否则输入空格 | 只提交对应分支 |
| 按标点 | 有整段匹配则提交整段。若只有部分匹配，保留完整原始拼音 | 确认内容加标点，不吞掉未匹配字母 |
| 退格 | 有拼音只改拼音，无拼音才请求宿主删除 | 空或一次 deleteBackward |
| 切换输入语种 | 已输入的拼音按原样确认，清除本轮学习上下文 | 未确认的拼音，或空 |
| 切换学习语种、意图、收藏、揭晓 | 仅改展示和偏好 | 空 |
| 暂停、切换输入框、光标上下文失配、隐藏 | 暂停保留输入能力，清空学习片段；重置输入框还会清空组词 | 空 |

例如 `wolaib` 可以先确认「我来」，此时留下 `b` 继续输入。若直接按句号，不能因为首候选只匹配了前五个字母就丢弃 `b`。这条约束有[回归测试](../Tests/SessionTests.swift)。

拼音保存在键盘界面内，宿主不需要支持标记文本。跨框时由 [KeyboardController](../Keyboard/KeyboardController.swift) 检查 documentIdentifier，文本或选择发生变化时检查代理提供的光标前后缀是否与本次输入相符。上下文不可用时宁可清空旧提示。同一文档中移动到相同后缀仍可能无法判断；宿主截断、富文本替换、硬件键盘及跨 App 切换须在真机测试。

## 3. 为什么先选轻量词典

拼音查询需要原始拼写、部分候选消耗长度和整段组合。只做字符串前缀搜索无法决定未上屏的部分该保留多少。当前实现按拼音索引 UTF-8 字节范围，确认某个前缀值得考虑时才解码对应汉字。动态规划从尾部找最少分词，平局优先较长前缀。每个前缀先列六个候选再补长尾，避免某个同音音节遮掉所有部分匹配。

设拼音长 n、最长词典键长 L。最多考虑 n × min(n,L) 个区间，构造键还有随区间长度变化的成本。若后缀不可达或无法改善现有解，就跳过该次查表。n 的硬上限为 48。索引只在使用拼音时创建，英文空格不加载词库。实测及冷启动限制见 [性能实验](Performance.md)。

| 方案 | 适合的情况 | 取舍 |
| --- | --- | --- |
| 当前只读词典加分词 | 小规模词典、可重复排序、免运行时依赖 | 不具备上下文重排、用户词频、简拼纠错。自动标音仍需校对 |
| SQLite 普通索引或 [FTS5 前缀索引](https://www.sqlite.org/fts5.html#prefix_indexes) | 大量可变用户词条、全文或前缀检索 | 仍要实现音节切分、部分提交与排序。可优先用于将来的表达本搜索 |
| [librime](https://github.com/rime/librime) | 需要成熟输入方案、配置或跨平台核心 | 引入 C++ 桥接、方案文件、词库部署、依赖授权与生命周期管理。尚未做同机对照，不声称优于或劣于当前方案 |

**何时换引擎**。先准备普通全拼、中英混排、长句、简拼、错拼和人名六类合成语料。冻结正确答案与可接受别名，在同一设备上比较前一、前五命中率、百字纠错、冷启动、峰值内存和切键盘失败率。单列低端设备，禁用网络。只有收益能抵消新增包体、内存与维护成本才切换。替换入口是候选生成和组合逻辑，宿主提交和教学逻辑仍由 InputSession 和 Lesson 管理。

## 4. 异步翻译与 AI 约束

1. **本地命中优先**。固定表达按输入语言、大小写和规范化文本查索引。同一句允许返回多个稳定义项。例句标记可复用的词组，讲解与练习共享同一标记。标点折叠可能混淆近似句，不能据此推断说话者真实意图。
2. **主动准备资源**。主 App 在 iOS 18+ 使用 translationTask，在用户操作后让系统处理语言下载。扩展仅在 iOS 26+ 尝试 [TranslationSession 已安装语言初始化器](https://developer.apple.com/documentation/translation/translationsession)。资源缺失、平台不支持或取消只影响译文。系统语种可用性需按设备验证。
3. **延迟与作废**。请求标识由输入修订号和语言对构成。每次编辑递增修订号，即使先删除再打回同一句也不会复用旧结果。[SwiftUI 的 task(id:)](https://developer.apple.com/documentation/swiftui/view/task%28id%3Aname%3Apriority%3Afile%3Aline%3A_%3A%29) 在标识改变时取消旧任务。键盘 350 毫秒静默期后、翻译返回后分别检查取消与请求标识。任务不持有写入宿主的职责。
4. **并发隔离**。两个 target 使用 Swift 6。主 App 的 [TranslationWork](../App/TranslationWork.swift) 仅在接收会话的异步闭包内调用系统 API，交给界面的是不可变字符串。编译时对 Swift 警告按错误处理。参见 [Apple 的 Swift 并发说明](https://developer.apple.com/videos/play/wwdc2025/268/)。
5. **用户主动请求讲解**。[Coach](../App/Coach.swift) 检查 [SystemLanguageModel](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel) 可用性及中文、目标语支持。输入只含主 App 当前句子、所选义项与场合。每次新建会话，不带历史、无工具调用、不自动改写消息。模型生成自由文本仍会误解语义或敬语。暂不把模型输出写成正式词条，避免错误长期复习。

### 动态学习卡

[动态输入方案与数据许可](Dictionary.md)说明离线词典、组合句型和用户自填译文的适用范围。主 App 和扩展共用 LiveStudy。主 App 以当前输入与方向作标识，键盘以修订号与语种作标识。每个进程中的 LearningEngine actor 串行复用只读查询。词义结果只保存所学词对；完整译文在主动收藏后会保存相应的自定义原文。键盘在保存动态内容前展示确认。

### 失败场景

| 场景 | 应有表现 | 仍需验证 |
| --- | --- | --- |
| 飞行模式、缺语言包 | 全拼、英文和内置卡片继续工作 | 系统翻译在下载中断后的提示 |
| 模型关闭、设备或区域不支持 | 显示离线说明，已知短句仍有例句 | 可用设备上的中文、日语、韩语输出 |
| 键盘被系统回收 | 下次重新初始化，不恢复打字原文 | 冷加载和重复切换的内存峰值 |
| App 禁止外接键盘、密码框 | 遵从系统切换决定，不尝试绕过 | 不同宿主对键盘类型的标记 |
| 本地记录损坏 | 丢弃非法记录或回到空集合，无法解析时不阻塞打字 | 真机升级、备份恢复和持久化迁移 |

### 跟读与练习

- [读音资料](../Core/Pronunciation.swift)由内置义项 ID 索引。美式宽式音标给出一种读法，存在口音、重音和连读差异。拼音标注基本声调，假名呈现日语读法，韩语用便于跟读的拉丁字母提示，未采用严格的学术转写。读音资料与朗读文本分离，系统合成只接收目标语正文或重点片段。
- [朗读控制器](../Shared/Pronouncer.swift)按需建立 [AVSpeechSynthesizer](https://developer.apple.com/documentation/avfaudio/avspeechsynthesizer/)，将 [usesApplicationAudioSession](https://developer.apple.com/documentation/avfaudio/avspeechsynthesizer/usesapplicationaudiosession) 设为 false，交由系统管理独立的语音会话。按目标地区选择声音，比较默认和已安装的普通语音质量。通过 utterance 身份过滤过期回调。切换文本、语种或离开学习面板停止旧朗读。语音缺失或启动超时显示提示。
- [练习逻辑](../Core/RecallQuiz.swift)使用预设对比组，重排三项并区分选错、答对和揭晓。只有中文「买单」使用咖啡场景迁移，其余先练当前句。题目只存在于键盘本地会话，不持有宿主插入或删除回调。选择练习的判定仅比较预设选项，不判断自由表达是否自然。
- 语音内容有待母语者试听校对。参考 [Cambridge 美式发音示例](https://dictionary.cambridge.org/pronunciation/english/care)和[韩国国立国语院对语尾紧音化的说明](https://www.korean.go.kr/front/onlineQna/onlineQnaView.do?mn_id=&pageIndex=1&qna_seq=317027)。Apple 的系统语音可能与所示读音存在差异。

## 5. 数据与权限决策

| 数据 | 位置与保留 | 使用目的 |
| --- | --- | --- |
| 组词与最近原文 | 会话内存，拼音最多 48 键，已提交片段最多 80 个字符 | 候选与翻译。不会写入自建历史、诊断日志或埋点 |
| 用户偏好 | 每个进程自己的 UserDefaults | 方向、目标语、暂停及遮词开关。扩展通过 AppStorage 在本机记住 keyboardSkin，无需主 App 转发 |
| 收藏 | 例句 ID、源语和目标语组成身份，另存答对次数与下次时间 | 买单和担责独立复习，自定义收藏会保存所选原文、译文和重点。不自动保存其他输入 |
| 可选语言模型 | 由系统管理 | 翻译与讲解。主 App 可以触发资源下载，不能据此承诺整个系统零流量 |

按 [Apple 开放访问文档](https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard)，默认沙盒不能联网或写共享容器。当前不启用 App Group，不请求完全访问，应用与扩展的收藏互相不可见。未来若仅需主 App 下发配置，可先评估只读共享。需要反向同步时再评估权限、冲突和删除策略。任何外部模型都会改变数据边界，须另行设计同意、预览与删除机制。[审核指南 4.4.1 与 5.1.2](https://developer.apple.com/app-store/review/guidelines/)

对系统标注的敏感字段停用学习。另对含数字、@ 或协议前缀的片段跳过自动翻译。这是降低误触的启发式措施，不保证能识别姓名、地址或所有隐私文本。输入内容本身仍会传给当前宿主。当前预览版建议敏感场景使用系统键盘。

## 6. 质量门槛与下一次发布

- 每次提交由 [GitHub Actions](../.github/workflows/ios.yml) 在 macOS 上执行严格格式检查、核心测试、未签名 iOS Release 构建，核对嵌入的扩展可执行文件、非空拼音词典及完全访问关闭状态。测试使用独立临时偏好域，不写真实用户数据。
- 导入的词典必须通过整表首选一致性、候选唯一性及消耗范围检查。例句需同时检查四种语言标记和稳定 ID，发布前再由母语者验收。
- 目前没有自动化的跨 App 键盘 UI 测试。必测场景为切换宿主、组词中移动光标、快捷删除、切换语言、无模型和语言包、动态字号、深色、VoiceOver、横屏和内存压力。模拟器不能替代真机签名与宿主验证。
- 发布前的停止条件包括任何未经操作的原文改写、输入内容落盘、跨输入框显示上一条提示、拼音按键丢失、脱机不能基本输入或扩展被反复回收。出现这些情况时，优先关闭相关学习功能，保留输入并补回归测试。
