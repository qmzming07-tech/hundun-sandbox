# ADR 0003：自写极简测试框架，不引入 GUT / gdUnit4

- 状态：已采纳（2026-12-17）
- 背景：阶段 0 要求黄金用例能在 headless Godot 中跑通；第三方测试插件需要随 Godot 版本更新，且安装步骤会让零散的 AI 会话多一处出错点。
- 决定：`tests/test_case.gd`（断言基类）+ `tests/run_tests.gd`（SceneTree 入口），约 150 行。通过 `Logger`（Godot 4.5+）捕获运行期脚本错误，避免出错的用例被误判为通过。
- 后果：零依赖；功能少（无异步、无 mock）。若阶段 2 以后确实需要，再写 ADR 换成 gdUnit4。
- 阶段 1 补充（2026-12-17）：测试改在 SceneTree 的第一帧运行（而不是 `_initialize`），这样测试可以把场景挂到根节点上并立即触发 `_ready`，用于表现层组装测试。
