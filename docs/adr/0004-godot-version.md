# ADR 0004：引擎版本 Godot 4.8，Compatibility 渲染器，GDScript

- 状态：已采纳（2026-12-17）
- 决定：使用 Godot 4.8 stable（2026-12 最新稳定版），渲染器固定为 `gl_compatibility`，脚本语言 GDScript。默认纹理过滤为 Nearest，适配像素风。
- 理由：核显友好、保留 Web 导出；C# 项目的 Web 导出至今不稳定。
- 升级：小版本升级前先在 CI 中用新版本跑 `tools/run_tests.sh`，全过再改本 ADR 与 CI 中的版本号。
