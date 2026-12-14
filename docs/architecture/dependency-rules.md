# 依赖规则

新增代码沿用下面的方向。这些规则描述当前编译关系，不是打算再加的一层。

| 层 | 可以依赖 | 不要依赖 |
| --- | --- | --- |
| `LyriaCore` | Foundation。缩略图编码可以再 import ImageIO、CoreGraphics、UniformTypeIdentifiers | SwiftUI、AppKit、AVFoundation、SQLite3 |
| 视图 | `AppSession`，曲库页可以再用 `LibraryStore`，以及 `LyriaCore` 的值 | `LibraryDatabase`、`SQLiteConnection`、套接字、`AVPlayer` |
| `AppSession` | `LibraryStore`、`PlaybackEngine`、MCP/HTTP 服务、`LyriaCore` 规则 | SQL 字符串 |
| `LibraryStore` | `LibraryDatabase`、扫描器、`MusicBrainzClient`、打开文件面板 | 视图 |
| `AgentCommands` | 引擎的写入方法、会话里已经加载的曲目 | 自己改队列结构；引擎仍是唯一写入者 |
| 测试 | `LyriaCore` | `Sources/Lyria`。应用目标的接线今天没有单测 |

不允许 `LyriaCore` 反过来 import 应用目标。那会让 Linux 上的 `swift test` 编不过。

公开契约不要在重构里改掉：

- `LibraryPage` / `AppRoute` 的 `stackKey` 字符串（已写入 UserDefaults）
- 曲目 id 前缀和 Crockford 编码
- HTTP 路径、端口 `17890`、MCP 工具名和 JSON 字段
- SQLite `user_version` 和已发布的列

音频扩展名只加在 `AudioContainer.fileExtensions`。扫描和添加面板读这一份。`classify` 继续把 `flac` 报成单独的一类。
