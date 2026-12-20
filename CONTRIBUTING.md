# 参与拾页开发

欢迎提交可复现的问题、使用文档和小范围修复。请优先用首页的三篇虚构日记验证。若问题只出现在特定附件中，先用不含个人信息的自制素材复现。

## 在 Mac 上检查改动

在项目根目录运行：

~~~bash
./Tools/build-mac.sh
./Tools/check.sh "output/拾页.app"
./Tools/test.sh
./Tools/check-mobile.sh
~~~

- 上面是全新构建路径。若已有项目内应用，构建脚本会更新该应用；检查时请传入它的实际路径。命令行生成的是本机签名的 Mac 应用，不是公证发布包。
- 测试不会请求浏览真实备忘录。可选：执行 `./Tools/test.sh "/path/to/sample.heic"` 测试自己的非私密 HEIC 样本。测试输出写入 `tmp/`。
- `check-mobile.sh` 只编译 Mac Catalyst 目标，不代表 iPhone 实机验证。涉及自动化授权、云端原图、文件选择器或快捷指令时，请说明真机测试情况。
- `Tools/browser.sh`、`names.sh`、`slots.sh`、`order.sh` 是本地发布包回归工具，要求目录中同时有应用和 `Shiye-Source.zip`。普通开发只需运行上面的命令。

## 代码地图

| 文件 | 责任与约束 |
| --- | --- |
| [NotesBridge.swift](Sources/App/NotesBridge.swift) | Mac 系统自动化。先列出元数据，确认后按笔记 ID 读取正文和附件；不能把标题拼进脚本。 |
| [NotesPicker.swift](Sources/App/NotesPicker.swift) | 目录筛选、锁定状态和跨文件夹多选。 |
| [Shortcut.swift](Sources/App/Shortcut.swift) | iOS「加入拾页收件箱」，保存正文、时间和附件。 |
| [Importer.swift](Sources/Core/Importer.swift) | 解析 HTML 和 Markdown，先匹配可靠的附件标识，再处理顺序匹配；文件引用不得越出授权目录。 |
| [Journal.swift](Sources/Core/Journal.swift) / [Desk.swift](Sources/App/Desk.swift) | 数据结构及排序、选中集合、预览焦点。排序不应改变勾选集合。 |
| [Paper.swift](Sources/Core/Paper.swift) / [Exporter.swift](Sources/Core/Exporter.swift) | PDF 分页、图片处理、视频封面、批量命名和原件归档。 |
| [Example.swift](Sources/Core/Example.swift) | 内置日记及程序绘制的风景图，供演示和离线测试使用。 |

## 提交前

1. 用 [Browser](Tests/Browser.swift)、[Ordering](Tests/Ordering.swift) 或 [Checks](Tests/Checks.swift) 为行为变化增加回归用例。排序改动应同时验证预览、选择和合订页序；附件改动要核对输出原件字节。
2. 说明改动解决的问题、验证命令和未覆盖的平台。界面改动附虚构数据截图。
3. 检查 `git diff --cached --stat`，排除 `tmp/`、`output/`、签名文件、个人账号配置和真实导出内容。请勿在公开 Issue 或提交记录中粘贴私人内容。
