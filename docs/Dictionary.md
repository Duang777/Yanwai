# 从输入生成学习材料

## 整句与单词分开处理

用户输入「周末想和朋友去公园野餐」时，若系统能够翻译整句，主 App 会从译文里选出可练习的词。也可以手工填入译文。选择 picnic 后，朗读、收藏和挖空都围绕这个词。若没有整句资源，中英词典会显示「野餐、公园、朋友、周末」等原句词汇，标注「从原句学词」。这条路径只保存用户选中的词对。

- 28 条编辑过的场景用于一语多义和发音讲解。其余文本依次尝试本地句型、可用的系统设备端翻译以及词义提示。主 App 也能手动请求系统翻译或自填译文。键盘只有在 iOS 26 及以上、支持的语言对已安装时才调用系统翻译。
- [EverydaySentence](../Core/EverydaySentence.swift) 对时间、去向和动作做整句匹配。只覆盖列出的目的地及句型，不尝试补全否定、疑问与未知表达。中英文输入可组合日语和韩语目标句。
- [LearningEngine](../Core/LearningEngine.swift) 在独立 actor 内查询只读 SQLite。已获整句译文时使用 NaturalLanguage 分词，优先选择可练习的实词，最多五个焦点。未获译文时，英文按字母边界查词，中文按 2–6 字最长匹配，去重后优先展示靠后的词。离线词义检索仅支持中英互查，不保证语境和多义词的最佳匹配。
- 主 App 最多 300 字符。扩展只使用本轮最多 80 字符，不处理暂停、敏感字段、未确认拼音等场景中的动态翻译。生成的临时卡片只存在内存中；主动收藏的自定义词对或句对会存入当前进程的本地偏好数据。自定义句卡含原文、译文、重点、可用的释义和读音。主 App 和键盘分开保存，删除时需在对应位置操作。勿在敏感原文下收藏。
- [StudyStore](../Core/StudyStore.swift) 按语种、原文、译文和重点去重。再次输入同一句时优先匹配已保存的焦点。选错、跳过、直接看答案都不会计为独立答对。选对后按既有复习间隔推进。练习只能检查所选重点，不等于评估真实口语。

## 数据与许可

- [ECDICT 源词典](https://github.com/skywind3000/ECDICT/tree/39cfb9672c0906b63569e0453c2e6abfb9ab182a) 按词频、学习标签和基本释义筛选，保留 [MIT 许可](../Resources/ECDICT-LICENSE.txt)。
- [CMUdict 发音词典](https://github.com/cmusphinx/cmudict/tree/74790861f652b15e4ac49015a90074ad62a27690) 提供美式英语音素，保留[许可及声明](../Resources/CMUdict-LICENSE.txt)。工具把词级音素转成简化的宽式读音，未标重音，不代表句中连读或全部变体。没有音素时不显示推测音标。中文拼音与韩语转写由系统生成，可能有多音字和连读偏差。动态日语句子提供朗读，尚未自动标注假名。
- 0.4.0 的索引含 36,027 个英语基础词条。派生词形、日常释义修正及反向映射加入后，共 64,342 个英文查询键、57,229 个中文查询键。121,571 个查询键不代表同等数量的独立单词或例句。
- 仅分发筛选后的词典、处理脚本及声明。主 App「键盘 → 词库与许可」可查看来源许可。打包检查会分别验证主 App 与键盘中的数据库和声明。

## 重新构建

从完整仓库根目录，在 macOS 用 Python 3 和 SQLite 工具执行以下步骤。脚本拒绝覆盖已有输出。替换资源前检查计数、词义和测试结果。

```sh
tmp=$(mktemp -d)
curl -fsSL https://raw.githubusercontent.com/skywind3000/ECDICT/39cfb9672c0906b63569e0453c2e6abfb9ab182a/ecdict.csv -o "$tmp/ecdict.csv"
curl -fsSL https://raw.githubusercontent.com/cmusphinx/cmudict/74790861f652b15e4ac49015a90074ad62a27690/cmudict.dict -o "$tmp/cmudict.dict"
python3 Tools/BuildDictionary.py "$tmp/ecdict.csv" "$tmp/cmudict.dict" "$tmp/Words.sqlite"
sqlite3 "$tmp/Words.sqlite" 'PRAGMA quick_check; SELECT count(*) FROM words;'
cp "$tmp/Words.sqlite" Resources/Words.sqlite
swift test -Xswiftc -warnings-as-errors
```
