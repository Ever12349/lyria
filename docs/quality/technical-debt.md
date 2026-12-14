# 技术债

按现在的代码记。做完一项就从这里划掉，并在 `refactoring-history.md` 补一笔。

## 高

**应用层没有单测。** `LyriaTests` 只链接 `LyriaCore`。`LibraryDatabase.ingest`、迁移、`PlaybackEngine` 的 AVPlayer 路径、MCP/HTTP 进程改坏了，现有测试不会失败。不要为此引入数据库协议。若要补，先给迁移和入库做夹具。

**四个类型仍然过大。**

| 类型 | 位置 | 还叠在一起的事 |
| --- | --- | --- |
| `LibraryStore` | `LibraryStore.swift` | 本机曲库、打开面板、废纸篓、响度、MusicBrainz 货架 |
| `LibraryDatabase` | `LibraryDatabase.swift` 加 `OnlineCatalogDatabase.swift` | 本机行、元数据回填、在线曲库缓存。驱动已经分出去 |
| `PlaybackEngine` | `PlaybackEngine.swift` | 队列落地、AVPlayer、agent 入口。装载步骤已经收成一处 |
| `AppSession` | `AppSession.swift` | 导航、选曲、播放命令、播放列表、设置开关 |

拆 `LibraryStore` 成「本机曲库」和「在线曲库」两个类型是下一次值得做的结构改动。`AppSession` 不拆。

**导航模型两套，栈键已持久化。** `Models.swift` 的 `AppRoute` / `NavItem` 镜像 `LyriaCore` 的 `LibraryPage` / `LibrarySection`。改键会让已保存的页面栈读不回来。合并之前先写旧键还原测试。

## 中

**`LibraryStore` 的空 `catch`。** 约在 248、615、628、696、777、934 行，包括在线货架刷新。失败时界面留着上一次的数据，没有记录。记日志或加 toast 会改变行为，所以 2026-12-14 没有改。

**规格目录过期。** `docs/dev-spec.md` 正文里的 `App/`、`LibraryIndex` 不是当前树。产品决策以该文件文首为准。代码结构以 `docs/architecture/` 为准。

**`ChromeLayout.searchWidth` 与测试不一致。** 常量是 `260`，`ContentView` 用它布局。`ChromeLayoutTests.testSearchWidthsAreFixed` 仍断言 `360`。这是既有失败，不是这次改动引入的。确定产品宽度后再改常量或改断言，不要两处各留一个数。

## 低

卡片、详情头和「艺人 · 年份」副标题在多个视图里各写了一份。随机按钮文案有「随机播放」和「随机」两种。

`Queue.swift` 里是 `ResolvedTrack`。`OnlineCatalogDatabase.swift` 不是一个类型名。`currentNav` 与 `currentSection` 相同，前者没有调用方。

`LyriaApp` 里四套 UserDefaults 编解码结构相同，键不同，键不能合并。

`LaunchAtLoginRules.isOn` 原样返回传入的布尔值。

`MenuBarPlayerView` 未接入场景。按 `LyriaApp` 注释保留。
