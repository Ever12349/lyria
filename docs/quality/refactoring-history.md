# 重构记录

## 2026-12-14

目标：收掉重复实现，不改播放契约、数据库格式、HTTP/MCP 字段和栈键。在线刷新的空 `catch` 明确不做。

### R1 扩展名

`AudioContainer.fileExtensions` 成为唯一清单。`MetadataReader` 不再保存一份。`LibraryScanner` 和 `LibraryStore` 的添加面板改为读核心库。集合仍是 mp3、m4a、aac、aiff、aif、wav、flac。`PlaybackQueueTests` 断言集合，并断言除 flac 外都分类为 `supported`。

### R2 缩略图

`ArtworkThumbnailCache` 在写盘之后、放入内存之前再次核对 generation。失效则删除刚写的文件。同桶旧文件的清理只在这次写入仍然有效时进行，避免过期编码删掉更新的缩略图。`testInvalidateDuringEncodeDropsTheThumbnail` 在解码挡住时调用 `invalidate`。

### R3 流行专辑字段

`MusicBrainzParse.popularReleases` 只读一次 `release_mbid`。没有猜测第二个字段名。已有解析测试通过。

### R4 驱动分文件

`SQLValue`、`SQLiteConnection`、`SQLiteError` 从 `LibraryDatabase.swift` 移到 `Library/SQLiteConnection.swift`，并加入 `Lyria.xcodeproj`。SQL 文本未改。`LibraryDatabase` 仍是同一个 actor。

### R5

未做。`LibraryStore` 的空 `catch` 保持原样。

### R6 播放装载与 agent 动词

`PlaybackEngine.prepareCurrentItem` 负责创建 item、等待就绪和登记结束回调。`start` 仍在失败时 `refuse`。`loadPaused` 仍只写 `lastError`，时长回退和恢复进度的计算保持原样。

`AgentCommands.executeTool` 把 MCP 参数解析成 `HTTPAction` 后调用 `execute`。参数不合法时的错误文案与原来相同。引擎调用只留在 `execute`。

### R7 文档

新增 `docs/architecture/`、`docs/development/coding-standards.md`、`docs/quality/`。内容按这次改完后的代码写。`docs/dev-spec.md` 的产品决策没有改写。

### 验证

`swift build --product Lyria` 通过。

`swift test --filter LyriaTests` 通过。随后把 `testSearchWidthsAreFixed` 从过期的 `360` 改成与 `ChromeLayout.searchWidth` 一致的 `260`。标题栏宽度没有改。
