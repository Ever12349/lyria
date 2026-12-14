# Lyria 文档索引

- 交互式全流程规格（Canvas）：[Lyria 全流程开发文档](https://cursor.com/canvas/store-669ca32f-ae0c-4bc0-be04-6e46150cff28/37c89944-4d8d-4256-b8f6-e516d782a9f4)
- 仓库内 Markdown 规格：[`docs/dev-spec.md`](./dev-spec.md)（产品决策；正文里的旧目录以 [`architecture/overview.md`](./architecture/overview.md) 为准）
- 当前代码结构：[`architecture/overview.md`](./architecture/overview.md)、[`module-boundaries.md`](./architecture/module-boundaries.md)、[`dependency-rules.md`](./architecture/dependency-rules.md)
- 质量与未做项：[`quality/quality-report.md`](./quality/quality-report.md)、[`technical-debt.md`](./quality/technical-debt.md)、[`refactoring-history.md`](./quality/refactoring-history.md)
- 每个按钮的操作和限制：[控件操作与限制](./dev-spec.md#控件操作与限制)
- 窗口与壳层约定：[`../.design/docs/window-chrome.md`](../.design/docs/window-chrome.md)
- UI 设计稿 PNG：[`../.design/ui-mocks/`](../.design/ui-mocks/)（01–14）
- **HTML 原型 = 壳层视觉真源（文档约定）：** [`../.design/ui-mocks/html/`](../.design/ui-mocks/html/)；Swift 壳跟踪其结构；不要求像素级 — 见 [`dev-spec.md`](./dev-spec.md)#设计稿对照
- Figma：[Lyria macOS UI](https://www.figma.com/design/JJFaj1UysoberBKEr8G8Jc)
- MCP 进程模型（已锁定：薄桥 + 单实例；socket 经 Application Support API → `Lyria/mcp.sock`；死 sock unlink；桥 ≤3s 退避；无实例带窗拉起）：见 [`dev-spec.md`](./dev-spec.md)#mcp-进程模型已锁定
- 其它已锁决策（指纹阈值、encoding_suspect 仅 U+FFFD、`alb_`=只哈希专辑名、iCloud≠tombstone、aliases 必持久化、oneShot `id:null`、`POST /play` XOR、系统 SQLite3、单根、Crockford 全零向量）。`user_hidden` 已在 2026-11-09 取消。菜单栏弹出层在 2026-11-20 决定不做。登录时启动在 2026-11-22 改为已做（B1：登录后开主窗）。播放列表拖拽排序在 2026-11-22 决定不做。见 [`dev-spec.md`](./dev-spec.md) 文首「当前状态」与「风险与未决」
- **一次性点播：** 没有菜单「试播…」。不在库里的文件用 MCP / HTTP 的 `uri: file://…`，不入库 — [`dev-spec.md`](./dev-spec.md)#播放引擎
- **C2 App Sandbox（已锁：关）：** 个人 MVP 关闭沙盒；`scan_roots.bookmark` 仍从第一天写 — [`dev-spec.md`](./dev-spec.md)#风险与未决
- **播放与主窗已落地。** 引擎、曲库、MCP、本地 HTTP 和系统正在播放都在。随机、重复、音量和库内队列会记住。播放列表不做拖拽排序（顺序按加入时间，新的在上）。音量工具、按索引删除队列和浏览接口没有做。
- **曲库切片覆盖：** 不预置 `~/Music`，启动不自动扫描；扫描入口是空曲库「扫描曲目」和标题行「扫描文件夹」，设置里没有路径/重扫行；标题行还可以添加音频文件；进度在扫描或添加时出现在任意页，可取消；取消扫描保留已入库行并 toast「已取消扫描」；取消 `user_hidden`，从曲库移除是硬删除 `tracks` 行并保留 `fingerprints`（确认可选「仅从曲库移除」或「移到废纸篓」）；`encoding_suspect` 只认 U+FFFD；扫描并发 4；清理本地数据用确认对话框（仅清除封面缩略图 / 清空曲库）
