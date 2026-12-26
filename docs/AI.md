# AI 翻译与模型连接

## 使用方式

1. **设备端**。不配置服务时，言外在请求前检查 iOS 26、[Apple Foundation Models](https://developer.apple.com/documentation/foundationmodels/supporting-languages-and-locales-with-foundation-models) 模型状态和两种语言。需要支持 Apple 智能的设备和可用的模型资源，不需要 Apple 翻译语言包。设备不支持时会显示配置入口，不会自动上传句子。
2. **自选服务**。在「学一句 → AI 设置」里填入可信的完整 HTTPS 地址（例如 `https://example.org/v1/chat/completions`，该地址仅示意）、模型 ID 和必要的 API 密钥。应使用自己可撤销、有限额的凭据，服务方可能收费。密钥不会回填到文本框，更换服务需要重新填写。移除连接会清除已保存的服务配置。
3. **逐次确认**。主 App 点击「AI 翻译」。键盘在输入至少两个字符、结束选词后显示 AI 入口。仅当预览中的句子、目标语和服务主机正确时确认。键盘联网还需用户在系统设置允许完全访问。默认离线输入、查词、读音、收藏及主题功能不需要开启此开关。
4. 模型结果经过基本格式及语种字符检查后进入学习引擎，可切换重点、朗读、练习和收藏。校验不能判断含义正误。请留意人名、数字、否定和敬语。私教使用同一模型连接，每次单独确认，不自动上传历史记录。

## 私教一次请求学三步

[私教面板](../Shared/TutorPanel.swift)在键盘和主 App 共用。选场合后，一次确认请求两种目标语说法、中文讲解、重点短语和可选的练习句对。切换语气、听读、揭晓都在本机进行。原句与练习重点会在确认前展示。针对某张错题练习时发送那条原句和重点，不提供答错次数、其他错题或历史消息。

[回复校验](../Core/Tutor.swift)要求 JSON 中的两种译文有差异、重点完整出现在日常说法内、讲解含中文。指定重点也要匹配。练习句必须包含原重点且与原句有区别，否则改练原句。模型仍可能误判语气、事实或翻译，尤其是小参数模型。追加译文前请核对。联网请求失败不会自动改用其他服务。

**私教结构化输出**。服务支持 Chat Completions 的 JSON Schema 时，可以在 AI 设置打开此选项，让服务按指定的六个字段组织结果。旧配置默认关闭，本机私教测试预设默认开启。普通翻译不附带这个参数。开启后仍会进行内容校验，不支持的服务请关闭。仅切换该选项时，地址及模型保持一致且密钥留空会保留原密钥。

**本机测试**。在 Mac 运行已有的通用对话 GGUF 模型，例如执行 `llama-server -m /path/to/instruct.gguf --alias qwen-local --host 127.0.0.1 --port 18736 --ctx-size 4096 --parallel 1`。在 Debug 模拟器的 AI 设置选择「填入 Mac 本机私教测试配置」并保存。此配置假设服务仅本机访问，测试结束后移除连接并停止服务。模拟器包不含通用模型、服务或密钥。专用翻译模型的复现方式见下文。

## 请求与数据边界

- [请求适配](../Core/AITranslation.swift)采用 Chat Completions 非流式 JSON，读取 `choices[0].message.content`。普通模型使用 system 和 user 两条消息，包含 `hy-mt` 的模型名采用翻译模型的单消息格式。不能直接使用仅提供其他协议的接口。
- 只发送预览文本、目标语言、选定场合、指定的练习重点与翻译或教学指令、模型参数及必要的认证信息。不会附带联系人、对话历史或收藏。不使用后台自动上传、URL 参数密钥、重定向或跨请求 Cookie。响应上限 128 KiB，资源超时 30 秒。外部服务收到的请求受该服务自身政策约束。勿输入隐私文本。
- 设备端模型可用性与接口配置彼此独立。失败时保留已有的本地结果，不自动换服务。输入变化、切换目标语言或关闭翻译面板会取消任务，不能撤回已经发出的网络请求。
- 共享钥匙串组为 `$(AppIdentifierPrefix)com.duang777.yanwai.ai`。两个 target 的签名和组名须一致。密钥及模型地址使用解锁时可读、仅限本机的钥匙串条目，外观配置独立存放。模型配置和外观条目不包含学习原文。另有独立的待导入条目，仅在用户主动复制到表达本时暂存所选表达，不发送到模型。真机使用自有团队签名时应为组名和 Bundle ID 选用自己的前缀，并同步修改两个 target 的配置。

## 在 Apple Silicon Mac 上复现

仅使用虚构数据。此路径需 Xcode 的 Debug 模拟器构建，模型在 Mac 运行，未打包到 iPhone，也未提供公开的免费服务。

1. 准备 [llama.cpp 的 llama-server](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md)，例如 `brew install llama.cpp`。确认接受 [HY-MT 1.5 模型的许可条件](https://huggingface.co/tencent/HY-MT1.5-1.8B-GGUF)。
2. 双击或执行 [Tools/RunSimulatorAI.command](../Tools/RunSimulatorAI.command)。首次使用时从 ModelScope 下载约 1.13 GB 的 Q4_K_M 权重并检查 SHA-256。模型保存在忽略目录 `.build/simulator-ai`。服务绑定 127.0.0.1:18735，未设置访问令牌，仅供本机开发，其他本机进程也能访问。请勿对外转发。
3. 主 App 点「AI 设置 → 填入 Mac 本机 HY-MT 测试配置 → 保存连接」。只有 Debug 模拟器接受不带密钥的 HTTP 回环地址，真机及 Release 必须使用 HTTPS。
4. 输入「雨停了，我们去河边散步吧。」后确认翻译。本次模拟器实测返回 “The rain has stopped, let’s go for a walk by the river.”。同一测试里，较小的通用模型曾错译为正在下雨，因而选择了专用翻译模型作为本地复现路径。这是单句回归案例，不代表总体准确率。
5. 测完移除测试连接，若临时开启了键盘完全访问则将其关闭，最后在终端按 Control-C 停止服务。
