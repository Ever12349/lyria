# 编码约定

约定来自仓库里已经在用的写法。新代码跟着这些走。

## 放哪

能不碰系统框架就说清的规则放进 `LyriaCore`，并在 `Tests/LyriaTests` 里写分支测试。SQLite、AVFoundation、套接字和 SwiftUI 留在 `Sources/Lyria`。

不要为了「好测」给 SQLite 加协议或注入容器。现在只有一个数据库实现。

不要加只把调用转给下一个类型的包装。已有门面是 `AppSession` 和 `LibraryStore`。曲库页直接调用 `LibraryStore` 是允许的。

## 命名

新代码里标识符用 `ID`（`trackID`），不要再增加 `Id` 拼写。不要为了统一去批量重命名已有的 `artistId` 或 `selectedTrackIds`。

面向用户的中文句子放在返回这句话的规则旁边（`LyriaCore` 里的 `*Copy` 类型，或引擎的 `PlaybackCopy`）。不要在视图里再写一份相同的提示。

## 数据

SQL 用 `SQLValue` 绑定参数，不要把用户文本拼进语句。

改 `stackKey`、指纹、id 前缀、HTTP 路径或 MCP 字段之前，先写仍能读旧数据的测试。

音频扩展名只改 `AudioContainer.fileExtensions`。

## 错误

不要新增空的 `catch`。已有的空 `catch` 在 `LibraryStore` 里，见 `docs/quality/technical-debt.md`，这次没有改。

播放装载失败有两条出口：`start` 用 `refuse` 提示用户，`loadPaused` 只写 `lastError`。抽公共步骤时不要把这两条合成一种。

## 测试

`LyriaTests` 只 import `LyriaCore`。改规则时补对应该分支的断言。不要删掉失败的测试来让 `swift test` 变绿。

应用目标用 `swift build --product Lyria` 确认能编过。单测覆盖不到 `PlaybackEngine` 和 `LibraryDatabase`。
