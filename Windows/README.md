# 言外 Windows 输入法原型

目前有一条离线的全拼输入和英文学习路径。共享引擎和 C++ 会话已在 macOS 通过内存测试。Windows 原生接入代码尚未在 Windows 编译，未提供安装包或注册步骤。运行仓库里的测试不会切换输入法。

## 输入与学习

| 操作 | 预期行为 |
| --- | --- |
| 逐键输入 `wokaiwanhuizaigeinihuidianhua` | 在光标附近显示草稿和最多五项完整候选，宿主文稿不变 |
| 空格或对应的数字键 | 仅写入所选中文一次，显示 I’ll **call you back** after the meeting. 与「给你回电话」 |
| 先确认 `wokaiwanhui`，再确认 `zaigeinihuidianhua` | 在同一输入框的连续插入点合并学习，两次分别只写入自己的片段 |
| 退格、Esc、Enter | 有草稿时分别删一键、取消草稿、写入原始字母。没有中文候选时，空格也按原拼提交 |
| 继续打字、切框或移开插入点 | 收起旧提示。跨输入框或不连续的片段不拼接 |
| Ctrl、Alt、Win、Shift 组合键或大写锁定 | 交还宿主，并丢弃仍未确认的草稿 |

这是面向全拼的早期版本。没有实现系统候选窗口、九宫格、独立英文模式、个人习惯存储或通用翻译。部分单音节首选仍可能不正确。连续输入只在已确认的片段上识别完整句型。未知表达不会用相似句代替。

## 代码边界

- [Engine.swift](Engine.swift) 与 [CoreSources.txt](CoreSources.txt) 直接编译手机端使用的 SentenceDecoder、Conversation、Pinyin 和 EnglishPattern。此路径不需要 Apple NaturalLanguage、SQLite 或网络。动态库目录提供 Context.tsv、Pinyin.tsv 和 Extended.tsv。避免读取宿主应用的资源包。
- [Engine.hpp](Engine.hpp) 定义 C 调用边界。输入拼音为 ASCII，输出字符串和位置均以 UTF-16 码元计数。每个线程独占自己的引擎句柄。内存仅在调用期间借用，按长度复制结果。销毁后不能继续使用句柄。
- [Session.hpp](Session.hpp) 只维护当前草稿、候选、插入点以及本次连续确认的文字。每次写入前后核对字段标识和插入点。提交前清掉待提交草稿，重入或宿主写入后失去焦点都不会再写一次。连续片段超过 80 个 UTF-16 码元或命中敏感词即停止本次学习。退出上下文即清空。没有读取剪贴板、读取宿主正文、全局按键钩子或键入日志。
- [TextService.cpp](TextService.cpp) 是进程内 COM 文本服务，处理被激活的 TSF 输入上下文。只请求同步编辑会话。检查焦点文档、顶层上下文、输入范围、选区、只读状态与 ACP 插入位置。无法验证时让宿主接管。原生回调与字段检查仍需 Windows 验证，不能作为已验证的隐私保障。
- [Popup.hpp](Popup.hpp) 用 TSF 提供的插入位置定位提示。窗口禁止激活并让鼠标事件穿透，英语和重点单独显示，学习提示设为八秒后隐藏。未通过界面或实际输入焦点测试。

## 本地验证

在仓库根目录执行 `bash Windows/test.sh`。该脚本在 macOS 临时目录中构建 Swift 动态库，并用 Clang 链接 [C++ 内存宿主](Tests/Memory.cpp)。测试中不加载 TSF 或窗口代码。测试资源来自仓库，不需要下载。覆盖整句、分成两段和五段、不同人称和事件、否定、编号选词、回调重入、拒绝写入、切框、选区、取消、连续新句、未知表达和缓冲区边界。

## Windows 待验证项

[build.ps1](build.ps1) 面向带 Windows SDK、MSVC 和 Swift 6 的 x64 Developer PowerShell。构建目标为 `.build/windows` 下的 Yanwai.dll、词表和 Memory.exe。脚本不安装或注册服务，不启动 Windows 宿主。原生构建和 Memory.exe 尚未在 Windows 上运行。

接下来需要在隔离的 Windows 环境确认 Swift 运行库分发、C++ 与 Swift 链接、DLL 导出和 COM 生命周期。系统输入法还需要语言配置、注册与卸载方案，现阶段没有交付这些操作。获得实际系统测试授权后再检查真实编辑控件中的光标定位、候选上屏、跨应用切换、组合键、密码字段及多屏缩放。对无法提供输入范围、同步编辑锁、ACP 位置或光标矩形的控件，当前设计倾向于不接管，可能无法显示候选或学习提示。
