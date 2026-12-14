# 架构总览

本文描述仓库里实际的目录和进程，不描述 `docs/dev-spec.md` 里已经过期的 `App/`、`LibraryIndex` 树。产品行为仍以 `docs/dev-spec.md` 文首「当前状态」和已锁定决策为准。

## 进程

Lyria 是单实例 macOS 应用。`LyriaMain` 先拿实例锁，再进入 SwiftUI。`--mcp` 走 stdio 薄桥，附着到已运行进程的 Unix socket，不另起引擎。

组合根在 `LyriaApp.PlaybackRoot`：创建 `PlaybackEngine`、`AppSession`、`TransportState` 和队列镜像。退出时清系统正在播放、刷播放会话、保存界面状态。

```text
LyriaMain → 实例锁 → LyriaApp
                         │
                         ▼
                    AppSession
                    ├── LibraryStore → LibraryDatabase → SQLiteConnection
                    │                 ├── LibraryScanner / MetadataReader
                    │                 └── MusicBrainzClient
                    ├── PlaybackEngine → AVPlayer、NowPlayingRemote
                    └── AgentCommands ← MCPService / HTTPService
```

`MCPService`、`HTTPService`、`AgentCommands` 对 `AppSession` 是 weak。视图不打开 SQLite。

## 两个编译目标

`Package.swift` 在 macOS 上构建可执行文件 `Lyria`（`Sources/Lyria`）和库 `LyriaCore`（`Sources/LyriaCore`）。Linux 上只构建 `LyriaCore` 和 `LyriaTests`，因为壳依赖 SwiftUI。

| 目录 | 职责 |
| --- | --- |
| `Sources/LyriaCore` | 不碰 SwiftUI、AppKit、AVFoundation、SQLite 的规则：队列、选曲、分区栈、指纹、标签、HTTP 分类、MCP 参数、文案、封面缩略图尺寸与缓存 |
| `Sources/Lyria` | 副作用：SQLite、扫描、AVPlayer、套接字、SwiftUI / AppKit |
| `Tests/LyriaTests` | 只链接 `LyriaCore` |
| `Sources/Lyria/Library` | 本机曲库和在线曲库缓存，同一条 SQLite 连接 |
| `Sources/Lyria/Engine` | 播放写入者与界面镜像 |
| `Sources/Lyria/Agent` | MCP 薄桥、Unix socket、loopback HTTP |
| `Sources/Lyria/Views` | 窗口壳和各个分区页面 |

## 播放与曲库怎么交接

人、控制中心和 agent 共用一个 `PlaybackEngine`。队列怎么变由 `LyriaCore.PlaybackQueueRules` 决定，引擎负责把结果装进 `AVPlayer`。`start` 是开播，`loadPaused` 是恢复暂停；两者共用装载当前 item 的步骤，失败时的提示不同：开播会 toast，恢复只记下错误码。

本机曲目进库时，扩展名只认 `AudioContainer.fileExtensions`。FLAC 在这个集合里，能不能播仍由系统解码能力决定。

曲库页直接读 `LibraryStore`。本机曲库页面经 `AppSession` 再进 `LibraryStore`。不为了统一门面再加一层只转发的方法。
