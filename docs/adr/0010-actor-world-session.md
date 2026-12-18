# ADR 0010：Actor 与 WorldSession，main.gd 只留输入与表现

- 状态：已采纳（2026-12-18，设计总纲落地第 1b 步）
- 背景：Codex 审查 0004 F7 指出 `game/main.gd` 把单主角的修行、重伤、地形放置与显示耦合在表现层，并假设全局唯一主角。作者要求底层现在就做扎实。本步只搬位置、不改行为：所有既有测试不改动全部通过。

## 决定

1. **`sim/entity/actor.gd`（Actor）**：一位修士 = id + Body + PlayerMotor + 位格 + Cultivation + 修行动作状态。`Actor.Intent` 继承 `PlayerMotor.Intent`，另加按住 / 刚按下的修行动作。修行动作的规则（站定才能修行、三者优先顺序、自动停下后要松开再按、开始时说明做不了的原因）从 main 搬进 `update_activity()`，返回事件码（`need_still`、`no_item`、`lingji_full`、`at_cap`、`no_lingji`、`refined`），提示文字仍由表现层决定。
2. **`sim/session/world_session.gd`（WorldSession）**：持有网格、调度器、流式加载、敌人、Actor 列表与世界时钟 `world_time`。`step(dt, intents, frozen)` 按 actor id 推进；`update_activities()`、`knockout()`、`place_block()`、`in_reach()` 是统一入口；`attacked`、`knocking_out`、`knocked_out` 信号给表现层。化尘收取表（drops）与灵石脉表从 main 搬到这里。
3. **main 的旧字段保留为只读属性**（`body`、`grid`、`cultivation`、`creatures`、`player_rank`、`activity` 等转到 session / player），表现层其余代码与测试不必一起改。
4. **主角 id 暂为 `actor.local`**；1c 起改为角色档的稳定 ID。

## 暂未做（留边界）

- 敌人只追第一个 Actor；多人拾取仲裁；化尘队列与托举仍由表现层的 `PowerController` 持有、按“本地主角”工作（地形队列按 Actor 归属留到需要时）。
- `world_time` 还不进存档（1c）。
- 放置还不扣材料、不检查位格与保护区（第 3 步建造，审查 0004 F15）。
