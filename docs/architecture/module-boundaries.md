# 模块边界

每个类型只列它现在负责的事。文件名和类型名不一致的地方照实写。

## LyriaCore

规则和可单测的值。`ArtworkThumbnails` 是例外：它读写缩略图缓存目录，并在有 ImageIO 时编码 JPEG。其余文件只 import Foundation。

播放决策在 `PlaybackQueue` / `PlaybackQueueRules`。`AudioContainer.fileExtensions` 是扫描和「添加曲目」面板共用的扩展名集合；`classify` 把 FLAC 单独标出来。

`LibraryPage` / `LibrarySection` 是分区栈。界面上的 `AppRoute` / `NavItem` 是带标题和 SF Symbol 的镜像，栈键字符串必须保持一致，因为 `UISession` 会把它们写进 UserDefaults。

## 应用

| 类型 | 文件 | 职责 |
| --- | --- | --- |
| `AppSession` | `AppSession.swift` | 导航、搜索、选中、toast、播放列表、播放命令、MCP/HTTP 开关。数据库在 `library` 上 |
| `LibraryStore` | `LibraryStore.swift` | 本机曲库门面，同时做扫描、导入、删除、响度和 MusicBrainz 货架。AppKit 只用于打开面板 |
| `LibraryDatabase` | `LibraryDatabase.swift` | 一个 actor：打开、迁移、入库、扫描收尾、播放列表、专辑重算 |
| `LibraryDatabase` 扩展 | `OnlineCatalogDatabase.swift` | 同一 actor、同一连接上的元数据回填和在线曲库缓存。没有名为 `OnlineCatalogDatabase` 的类型 |
| `SQLiteConnection` | `SQLiteConnection.swift` | 连接、WAL、迁移执行、绑定参数。曲库 SQL 不在这个文件里 |
| `LibraryScanner` | `LibraryScanner.swift` | 目录行走和入库准备。扩展名来自 `AudioContainer` |
| `MetadataReader` | `MetadataReader.swift` | AVFoundation 读标签和封面。不维护自己的扩展名表 |
| `PlaybackEngine` | `PlaybackEngine.swift` | 唯一播放写入者。`prepareCurrentItem` 装载 item；`start` 与 `loadPaused` 决定开播还是暂停恢复 |
| `ResolvedTrack` | `Engine/Queue.swift` | 引擎看到的曲目。队列状态在 `TransportState.swift` 的 `PlaybackQueueState` |
| `AgentCommands` | `AgentCommands.swift` | MCP 与 HTTP 的命令层。工具参数先收成 `HTTPAction`，再进 `execute` |
| `MCPService` | `MCPServer.swift` | Unix socket 和工具分发。同文件还有 `UnixEndpoint`、`LibraryGate`、`MCPServer` |
| `HTTPService` | `HTTPServer.swift` | `127.0.0.1` 上的 HTTP/1.1。分类规则在 `HTTPContract` |

`MenuBarPlayerView` 没有挂到场景上。`LyriaApp` 的注释要求保留源码，菜单栏弹出层不再开发。

## 谁可以调用谁

- 视图调用 `AppSession`。曲库首页和专辑详情还可以调用 `LibraryStore` 的货架方法。视图不引用 `LibraryDatabase`。
- `LibraryStore` 调用 `LibraryDatabase` 和 `MusicBrainzClient`。它不引用视图。
- `AgentCommands` 调用 `PlaybackEngine`，并用会话里的曲目数组做查找。它不写 SQL。
- `LyriaCore` 不引用 `Sources/Lyria` 里的任何类型。
