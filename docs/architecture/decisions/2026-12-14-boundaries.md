# 2026-12-14 边界决策

这次整理只收重复实现和文件位置，不改播放契约和数据库格式。

## 保持一个数据库 actor

`LibraryDatabase` 和 `OnlineCatalogDatabase.swift` 里的扩展共用一条 SQLite 连接。入库会调用元数据回填，两边都改 `tracks` 再重算专辑。拆成两个数据库会把这个事务拆开。

`SQLiteConnection` 挪到自己的文件。SQL 语句留在曲库 actor 里。

## 不拆 AppSession

播放命令大多是一行 `Task` 转给引擎。再拆成导航、播放、播放列表三个环境对象，视图要拿三次，函数仍然是转发。

## 不合并导航类型

`AppRoute` 镜像 `LibraryPage`，`NavItem` 镜像 `LibrarySection`。栈键已经持久化。合并类型要先有「旧键仍能还原」的测试。这次没做。

## 扩展名只有一份

扫描、添加面板和可播放性判断都从 `AudioContainer.fileExtensions` 读。集合仍是 `mp3`、`m4a`、`aac`、`aiff`、`aif`、`wav`、`flac`。

## 在线刷新的空 catch 先不动

`LibraryStore` 里吞掉失败的空 `catch` 没有改。记日志或加 toast 会改变排错方式和界面，留作单独一步。

## 菜单栏播放页保留

`MenuBarExtra` 已注释。`MenuBarPlayerView` 按 `LyriaApp` 里的注释保留，不删除。
