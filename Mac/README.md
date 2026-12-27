# 言外拼音 · macOS 本地开发版

目标系统为 macOS 14 及以上。输入源使用系统 [InputMethodKit](https://developer.apple.com/documentation/inputmethodkit)，与 iOS 版共用仓库里的 Core 和键盘词表。Mac 版仅处理拼音转中文与中文学英语，数据保存在本机独立的偏好域中。

## 不接触桌面的验证

在仓库根目录运行。测试只需要命令行，不要求安装输入法、切换输入源或授权辅助功能。

```sh
Mac/build.sh test
Mac/build.sh check
swift test -Xswiftc -warnings-as-errors
```

- `test` 编译 [Headless.swift](Tests/Headless.swift)、输入会话、复习逻辑和共享核心。测试文稿、光标、练习按键和显示结果全部是内存数据。脚本先检查可执行文件的直接链接项，若包含 AppKit、InputMethodKit 或 SwiftUI 就拒绝运行。测试只用临时偏好域，不加载真实收藏。
- `check` 严格编译正式入口和原生测试宿主，两个入口都不执行。界面代码只做编译验证。
- `swift test` 验证共享的拼音、词库、整句学习和复习逻辑。

## 构建

`Mac/build.sh build` 输出当前架构的 `.build/mac/Yanwai.app` 和 ZIP，使用本地临时签名。没有开发者分发签名或公证。构建不会安装、注册、启用或启动输入法。工作区的代码更新不会自动替换之前的构建。

## 输入和学习

| 操作 | 效果 |
| --- | --- |
| 小写拼音、首字母或混拼 | 插入点旁预览拼音和候选。确认前不写入文字 |
| 空格或 1–5 | 选择当前页首项或对应候选 |
| Tab | 首屏显示续写提示时接上整段。空格仍选普通首项 |
| ↑ ↓ 和 ← → | 翻页或移动拼音光标 |
| 删除键 | 删除拼音光标前一键 |
| Return | 原样输入字母 |
| Esc | 取消草稿或收起学习卡 |
| Control Shift E | 无草稿时切换当前会话的英文直通 |
| Control Shift R | 无草稿时主动复习中译英收藏，再按一次跳到下一张。数字 1–3 选答案，Esc 退出 |
| Control Shift L | 学习卡可见时请求系统美式英语朗读 |
| Control Shift S | 学习卡可见时收藏。重复按不会删除收藏 |

例如输入 `wokaiwanhuizaigeinihuidianhua` 或 `wkwhzgnhdh` 并确认，宿主收到「我开完会再给你回电话」。本地句型给出 “I’ll call you back after the meeting.”，标出 call you back 并提供释义、逐词音标和用法。也可以先选「我开完会」再选「再给你回电话」。部分陌生句只展示局部词义。继续输入会收起旧卡，学习卡约 8 秒后自动消失。首字母大写的英文词和常用系统快捷键交回宿主处理。

输入「我开完会」后继续打 `zgn`，可按 Tab 补上「再给你回电话」。复习优先展示到期收藏，只记录每题第一次作答。跳过不计分，复习卡 30 秒后收起。

也可先输入 `wmmtxw`，选中「我们明天下午」，再输入 `zgs` 并按 Tab。学习栏给出 “We’re meeting at the office tomorrow afternoon.”，重点是 at the office。

## 边界与证据

- [Main.swift](Main.swift) 按 [IMKServer 的配置约定](https://developer.apple.com/documentation/inputmethodkit/imkserver/init%28name%3Abundleidentifier%3A%29) 读取 [Info.plist](Info.plist)。[InputController.swift](Sources/InputController.swift) 采用 [IMKServerInput](https://developer.apple.com/documentation/inputmethodkit/imkserverinput) 的原始事件入口。只接收系统交给当前输入源的事件，未使用全局事件监听、剪贴板、辅助功能接口或网络翻译。
- [MacInputSession.swift](Sources/MacInputSession.swift) 不读取宿主正文。全程使用浮窗草稿，确认时只调用一次客户端插入。提交后复核客户端、UTF-16 光标位置、安全输入与任务版本，避免重复提交、旧结果晚到或跨输入框带出提示。应用命令会结束当前草稿，不触发额外写入。缺少有效选区或浮窗无法显示时，当前字母交回宿主。如果此前有可见草稿，只有在输入框和选区仍然匹配且不处于安全输入时才恢复此前的原始拼写。
- [InputPanel.swift](Sources/InputPanel.swift) 通过 IMK 当前选区的行高矩形定位。面板不激活、不接收鼠标，只有用户按听读键时才调用语音合成。检测到系统安全输入时不组词、不展示学习卡。上屏后的敏感标记过滤继承自 Core，不能识别任意未标注的私密内容。
- [Host.swift](Tests/Host.swift) 保留 AppKit 控件验收代码。本轮只编译该入口，不运行原生窗口，不合成系统按键，不控制任何桌面应用。
- 之前跨进程试打中出现过拼音原样上屏和焦点切换，旧版已经停用并移出输入法目录。当前改动仅在工作区，未做真实跨 App 复验。内存回放能检查提交次数、键位分流和状态清理，无法验证系统激活回调、真实宿主焦点、浮窗位置或语音输出。
