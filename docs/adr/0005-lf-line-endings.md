# ADR 0005：文本文件统一使用 LF 换行

- 状态：已采纳（2026-12-17，PR #1 已合并，本页为补记）
- 背景：Windows 上 Git 默认检出为 CRLF，而 Godot 导入时把 `.import` 文件写回 LF，跑完测试后 7 个内容未变的文件会被标为已修改，容易和真正的改动混淆。
- 决定：根目录加 `.gitattributes`，内容为 `* text=auto eol=lf`，仓库与工作区都用 LF，不依赖每台电脑的 `core.autocrlf` 设置。
- 后果：跑测试不再产生误报；Windows 编辑器需支持 LF。本规则不覆盖 `world-data/` 子模块，子模块由设定仓库自行决定。
- 备选：要求每位协作者关闭 `core.autocrlf`。依赖个人设置，容易遗漏，未采用。
