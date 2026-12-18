# Codex 复审 0012（A2 复审 0011 修复）答复

结论文件 `review/results/0012.json`（changes_requested，1 条：F1 major，无 blocker）。采纳并修复，继续推在 PR #21 的分支（`claude/project-thread-x7lliy`，目标分支仍是 PR #20），复审包 `review/packets/0013.md`（基准 bbb7846，只含本次修复）。PR #20、#21 暂不合并，等复审结论。

| 编号 | 级别 | 处理 | 位置 | 回归测试（`tests/core/test_review_0012.gd`） |
|---|---|---|---|---|
| F1 | major | `CharacterSave.apply` 在解析储物和修行之前先检查 `cultivation`：为空字典、缺失或 `null` 时，只有迁移链经过 v1（`mig.applied.has(1)`，阶段 1–2 还没有修行）才按开局状态 `reset()`；v2–v4 迁移来的残缺旧档报“角色档 vN 缺少修行数据（残缺旧档）”，v5 报“当前版本的角色档修行数据为空”，均在改动任何对象之前返回。合法的非空旧档仍走宽松解析，缺的字段由迁移和 `apply_dict` 补默认值 | `sim/save/character_save.gd` | 8200 基点、19 枚灵石、`refine_left = 0.75` 的角色分别读 v2、v3、v4 的空字典、缺键、`null` 三种残缺档，以及删掉 `cultivation` 的 v5 档：全部报错，修为、库存、修行与储物字典、炼化计时不变，`sub_rank_changed` 未触发；v1 仍按开局状态（库存为空）；v2–v4 合法非空旧档（`conversion` 0.82、`items` 7 枚灵石）迁移为 8200 基点并入包 7 枚 |

还原修复前的 `character_save.gd` 跑新测试，空字典与缺键两组失败（与复审实测一致）；`null` 一组修复前已被 `apply_dict` 的类型检查拒绝，作为边界一并固定。

## 格式说明

存档格式与版本号不变（角色档 v5）。`serialize` 一直写出非空 `cultivation`，正常存出的档不受影响；只有残缺旧档从“按默认值读入”变成“拒绝读档、原档不动”。

## 测试结果

`tools/run_tests.sh` 全过：Godot 346 例 0 失败（新增 6 例），绕星一圈冒烟通过（1504 帧，脚本错误 0）。
