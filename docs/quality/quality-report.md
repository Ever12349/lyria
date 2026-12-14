# 质量报告

日期：2026-12-14。范围：`Sources`、`Tests`、`Package.swift`、`docs`。

## 结论

分层是成立的。`LyriaCore` 放可测试的规则，`Sources/Lyria` 放 SQLite、AVFoundation、套接字和界面。没有发现会丢曲库、改掉播放契约，或把 HTTP 绑到本机以外的问题。SQL 使用绑定参数。HTTP 听 `127.0.0.1:17890`。关闭 App Sandbox 是规格里已锁定的决定。

主要债务是应用层没有单测，以及 `LibraryStore`、`LibraryDatabase`、`PlaybackEngine`、`AppSession` 四个类型仍然过大。这次没有拆这四个类型。

## 这次收掉的问题

| 项 | 结果 |
| --- | --- |
| 音频扩展名两份清单 | 只留 `AudioContainer.fileExtensions`。扫描和添加面板改为读它。集合内容不变 |
| 缩略图失效后仍可能写回 | 编码写盘后再次核对 generation。已失效则删掉刚写的文件，不放进内存。`ArtworkThumbnailTests` 覆盖了编码过程中调用 `invalidate` |
| `popularReleases` 把 `release_mbid` 读了两次 | 删掉重复表达式。解析结果不变 |
| SQLite 驱动和曲库 SQL 同文件 | `SQLiteConnection`、`SQLValue`、`SQLiteError` 移到 `SQLiteConnection.swift`。语句未改 |
| `start` / `loadPaused` 各写一遍装载 | 共用 `prepareCurrentItem`。开播仍 toast，恢复暂停仍只记错误 |
| MCP 与 HTTP 各有一套动词分支 | MCP 先把参数收成 `HTTPAction`，再调用 `execute`。校验失败的文案不变。JSON 字段不变 |

## 检查

`swift build --product Lyria` 通过。

`swift test --filter LyriaTests`：221 个测试，1 个失败。失败是 `ChromeLayoutTests.testSearchWidthsAreFixed`，期望 `360`，`ChromeLayout.searchWidth` 实际是 `260`，界面读的也是这个常量。这次没有改 `ChromeLayout`。其余测试通过，包括新的缩略图用例和扩展名断言。

没有用忽略编译错误或删测试来得到这个结果。

## 仍在

见 `technical-debt.md`。在线刷新的空 `catch` 按约定没有动。
