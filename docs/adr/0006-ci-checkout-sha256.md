# ADR 0006：CI 使用 actions/checkout v7，并用只读令牌拉取设定仓库

- 状态：已采纳（2026-12-17，PR #2 已合并，本页为补记）
- 背景：两个仓库都使用 Git 的 SHA-256 对象格式，提交编号为 64 位。`actions/checkout@v4` 不支持，拉取代码时报 `couldn't find remote ref`，CI 从未跑到测试。
- 决定：升级到 `actions/checkout@v7`（官方从 v6.0.3 起修复）。私有的 hundun-lore 通过 Secret `LORE_READ_TOKEN` 读取，令牌只授权该仓库的 Contents 只读权限。
- 后果：不得把 checkout 降回 v6.0.3 之前的版本；新引入的 Git 相关工具要先确认支持 SHA-256。令牌到期后 CI 会报 `Repository not found`，需更换令牌并更新 Secret。
- 备选：把仓库重建为 SHA-1 格式。会改变全部提交编号与子模块指针，未采用。
