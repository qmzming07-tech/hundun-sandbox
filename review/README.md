# review/：基于文件交接的快速审查接口

Claude Code 主写代码，GPT-6.3 Astra（或任何审查者）只审不改。双方不直接调用对方，全部通过这里的文件交接：
手动把审查包贴给 Astra 能用，以后接入 CI 自动调用也能用，格式不变。

```
review/
  CHECKLIST.md         固定审查清单
  REDLINES.md          设定红线
  result.schema.json   审查结论的 JSON 格式
  packets/<编号>.md     审查包（tools/make_review_packet.py 生成，审查者的输入）
  results/<编号>.json   审查结论（审查者产出）
```

## 流程

1. 写代码的一方生成审查包：
   `python3 tools/make_review_packet.py --base main --goal "本次改动的目标"`
   会生成 `review/packets/0001.md`（编号自动递增），内含目标、完整 diff、AGENTS.md、清单、红线、涉及的设定条目与原文、测试结果、输出格式说明。
2. 把这一个文件完整交给审查者。审查者按包末尾的格式只输出一段 JSON，保存为 `review/results/0001.json`。
3. 校验结论：`python3 tools/check_review_result.py review/results/0001.json`
   - 格式不对：退出码 2，退回审查者重写。
   - 存在 blocker：退出码 1，**不得合并**。
   - 其余：退出码 0。
4. 写代码的一方对每条 finding 要么修改，要么在 PR 中写明不改的理由，由项目负责人裁决。分歧较大时写成 ADR（docs/adr/）。

## 送审范围（2026-12-18 起，项目负责人要求）

每一步（每个 PR）完成时，凡改动落在下面“必须送审”的路径里，都要生成审查包交给 Codex，结论进 `review/results/` 并校验无 blocker 后再合并。编号不与 `review/results/`、`review/packets/` 已有的重复。

**必须送审**

| 范围 | 路径 | 原因 |
|---|---|---|
| 规则与结算 | `core/**`（位格、系数、斗法、多层防御、护体体魄、灵机账、修行） | 数值和判定错了会悄悄改变玩法，试玩难以发现 |
| 存档与迁移 | `sim/save/**`、任何 `to_dict()` / `apply_dict()` 的增删字段 | 坏档、丢档不可逆 |
| 数据格式 | `draft-data/**`、Schema、`tests/core/golden/**` | 黄金用例就是规则说明，改它等于改规则 |
| 规则接入点 | `sim/**` 中调用 `core/` 结算的地方（如 `creature_field.gd`、`dissolve_queue.gd`、`terrain_lift.gd`、`world_session.gd`） | 账有没有记对、是否绕过位格判定 |
| 设定相关文本 | 玩家可见文本、`world-data` 子模块指针 | 设定红线（`REDLINES.md`），一点真不得外露 |

**可以免审**（PR 描述里写一句“免审：理由”即可）

- 只改表现层 `game/**` 的画面、UI 布局、特效、镜头与输入，且不改任何规则调用参数；
- 只改文档（`docs/**`、注释）、美术资源与 `art/manifest.json` 登记（美术另走 `check_assets.py`）；
- 只改工具与 CI（`tools/**`、`.github/**`），但 `tools/run_tests.sh` 的步骤删减或放宽必须送审；
- 只新增测试、不改被测代码。

同一 PR 跨两类时按必须送审处理。审查包用 `--base main` 生成，内容只含本 PR 的 diff。
