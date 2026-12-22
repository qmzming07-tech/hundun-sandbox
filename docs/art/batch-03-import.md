# 第三批美术素材导入记录（2026-12-19 起，分阶段）

来源：Astra（Codex）第三批定稿包 `Astra-batch-03-Claude.zip`，A～L 组均已获作者认可。包内说明、总清单、逐项登记与集成说明原样存于 [batch-03/](batch-03/)（`README.md`、`manifest.json`、`inventory.json`、`integration/`）。`reference/` 下的截图、GIF、HTML、视频只作视觉验收，不进仓库素材目录。

## 第 1 步：管线（本 PR）

| 项 | 结果 |
|---|---|
| 素材 | `png/` 下 112 张按原名放入 `assets/source/`（101 新增、11 同 ID 更新，与打包时登记表一致，已按当前 main 复核）；`art/face-base.png` 为红绫第四版无五官脸部基准 |
| 登记 | `tools/import_art_batch.py docs/art/batch-03/manifest.json`：增量合并，新增 101、更新 11，前两批其余 34 条原样保留；回读 112 条参数与交付清单逐项一致 |
| 验收 | `tools/check_assets.py --apply`：146 个文件全部通过，发布到 `assets/game/` |
| 规范 | `art/STYLE.md` 升 v1.2 |

### 管线改动

- **扩展字段不再丢失**：旧导入工具只保留 13 个字段，会丢掉 46 项素材的扩展参数（`integration/extended-fields.json`）。现在登记全部已知字段（`check_assets.KNOWN_KEYS`），遇到未知字段整批拒绝；`--manifest` 便于测试。
- **扩展字段逐项校验**（`_check_extended`）：区间在帧范围内且收尾在循环之后、`frame_hold` 长度等于帧数且 ≥1、帧内坐标点在帧内、受击盒在帧内（全 0 = 无受击盒，如化尘）、九宫格两边相加小于帧尺寸、分行/变体/索引与帧数对得上、事件帧在范围内。
- **新规格**：物品图标 24×24；`@macro2/@macro3` 大图案（尺寸 + 四边与基础图集 9 张内部变体全部无缝，新增检查，本批 8 个图案全过）；世界物件 `tile.rock_chest`（32×16 两帧，没有同名方块时借同名可放置物品条目，不做四邻拼接检查）；生灵 `creature.<id>.<动作>` 必须登记。
- **数据 id 来源**：物品与生灵的 id 在游戏自有数据表 `draft-data/`，校验改为同时读设定仓库与 `draft-data/items.json`、`creatures.json`（占位图和需求单生成仍只读设定仓库，行为不变）。四只生灵 C1 数据表尚未建，暂登记在 `art/manifest.json` 的 `pending_ids`（位格按规格书 v0.9：M01、M05 蜕凡初，M09、M13 蜕凡中），C1 建表后删除。
- **生灵色组**：`art/palette.json` 新增 `creature` 组，只含 terrain 中 14 种既有凡俗色（`integration/creature-terrain.json`），无新颜色；投射物、尘浪等 `fx.*` 仍只能用核心色。色板与尺寸校验均未关闭。
- **有意留空的帧**：只有 `ui.realm_ring_fill` 第 0 帧（零进度），写在 `INTENTIONAL_EMPTY`，其余空白帧仍不合格。
- **Godot 读取层**：`ArtManifest` 增加 `hold / range_of / event_frames / hold_last / hurtbox / slice_ltrb / row_frame / variant_frame / name_index / ints`；新增 `ArtClip`（逐帧时长、分段循环、松手收尾、事件帧），`PlayerView` 改用它推进帧（cast 第 3 帧停两倍等参数生效）。

### 测试

- 工具测试新增 13 项（扩展字段正反例、未知字段拒绝、增量合并保留旧条目、真实第三批清单回读、大图案接缝、世界物件、生灵 id 与色组、有意空帧）。
- Godot 新增 `test_art_clip.gd` 6 项，含“第三批 112 条每个字段都进了 `assets/game/manifest.json`”。
- `test_player_view.gd` 的 cast 时长断言原来按第二批 4 帧 12 fps 写死，改为按登记的 `frame_hold` 之和 / fps 计算（断言强度不变）。
- `tools/run_tests.sh` 全部通过：Python 56 项、Godot 504 项、绕星一圈冒烟 ok。


# 第三批美术接入报告（2026-12-20）

## 总览

- 112 项正式素材全部入库、登记、验收通过并发布到 `assets/game/`：新增 101、同 ID 更新 11（与打包登记表一致，已按当时 main 复核）。46 项扩展字段逐项回读一致。
- 游戏内接入：A～J 组 79 项已接进可玩版本并实机验证；K、L 组 33 项（四只生灵）已登记发布，游戏内接入由作者 2026-12-20 决定移交 Codex（提示词 `prompts/codex-art03-KL.md`，C1 数据表一并建）。
- 视口：960×540 世界画布、1080p 整数 2 倍（作者 2026-12-19 确认视野）。
- 界面：HUD V2 与紧凑背包 V2 布局；面板按作者要求半透明（只降底色，`PANEL_ALPHA = 0.82` 待看样张）。

## PR 与审查包（叠加链，按顺序合并）

| 步 | 内容 | PR | 审查包 |
|---|---|---|---|
| 1 | 管线升级与 112 张素材 | #27 | 0030 |
| 2 | 视口 960×540 | #28 | 免审 |
| 3 | A 三层防御、E 状态区、G 图标 | #30 | 0031 |
| 4 | B 红绫动作、D 修炼与飞行 | #31 | 0032 |
| 5 | C 掉落采集、F 背包装备岩匣 | #33 | 0033 |
| 6 | H 封岩、I 星海星云、J 焦痕 | #36 | 0035 |
| 另 | 岩匣改 2×1（从 main 开出，可独立合并） | #35 | 0034 |

## 各组实现

- **A**：按 `DefensePath` 结果与 `Vitals` 状态分流：位格挡下、护体受击、护体破碎与重构、体魄受伤、重伤扬尘、命中火花。只读不改数值。
- **B**：18 组动作的状态机：优先级与打断、地面转身、落地可被移动打断、起跳停末帧、凝聚分段、入定再打坐；按实测步幅调走跑倍率防滑步；地面与空中动作脚底一致，落地不跳；掌心与受击点挂点随朝向镜像。
- **C**：按类别画堆，10 件起换大堆；包满时显示空心包；拾取光迹与胸口闪光；采集去向逐格标记（与提示文字共用一份预览）。
- **D**：凝聚持续、完成、中断三段，结算以模拟层 `condensed` 事件为准；炼化每块一次；纳灵光点来自真实灵石脉；常速气痕与高速完整尾迹（停用旧四段拼接），高速付不起时降档断流。
- **E**：快捷栏十格（6 个能力 + 随身包前四格）、采集额度、境界环 0–16 档、三条状态栏（损失段、护体破碎覆盖）、小地图（只读已加载 chunk，分帧采样）。
- **F**：背包与储物袋页签、装备面板（立像框）、岩匣面板；物品格五态、悬停详情、点击固定、拖放、右键快捷操作、Esc 逐层返回；操作经 `InventoryOps` 包进 `InventoryTx`。
- **G**：8 个物品图标按 id 取图，6 个能力图标按 `order` 取帧，数量与按键由游戏绘制。
- **H**：3×3、2×2 大图案只铺在完整内部区，固定格网 + 世界种子哈希；跨 chunk、采掘后按需重画。
- **I**：512 星点双向平铺；四幅星云稳定散放、可翻转、不切硬边。
- **J**：6 种焦痕，余温按行 3 fps 播完后换同编号静态焦痕；背景墙被破坏时焦痕一并去掉。

## 修改的代码与数据

- 工具：`tools/artlib.py`、`check_assets.py`、`import_art_batch.py`、`check_draft_data.py`（世界容器占地），`tools/tests/test_tools.py`。
- 规范与数据：`art/STYLE.md` v1.2、`art/manifest.json`、`art/palette.json`（creature 色组）、`draft-data/items.json`（岩匣 2×1，PR #35）。
- 规则与模拟：`core/gather/gather_rule.gd`（预览 routes）、`sim/power/dissolve_queue.gd`（cell_routes）、`sim/session/inventory_ops.gd`（新）；PR #35：`core/item/item_catalog.gd`、`sim/world/world_containers.gd`。
- 表现层：`game/art/art_manifest.gd`、`art_clip.gd`（新）、`game/player/player_view.gd`、`game/fx/fx_layer.gd`、`game/ui/status_hud.gd`、`inventory_panel.gd`、`ui_draw.gd`（新）、`cultivation_hud.gd`、`power_hud.gd`、`game/world/drops_view.gd`、`tile_art.gd`、`tile_set_factory.gd`、`chunk_view.gd`、`chunk_renderer.gd`、`backdrop.gd`、`game/power/power_controller.gd`、`game/main.gd`、`project.godot`。

## 自动化测试与运行验证

- 每一步都跑过 `tools/run_tests.sh`：数据校验、分层检查、工具测试、Godot 测试、绕星一圈冒烟全部通过。Godot 用例从 498 增至 541（第 6 步），PR #35 为 526；冒烟无掉帧。
- 素材验收：146 个文件全部通过；校验没有放宽（新增的例外只有写明的 `pending_ids`、`INTENTIONAL_EMPTY`、全 0 受击盒和借可放置物品条目的世界物件，都有正反用例）。
- 性能：小地图首版整张重采样导致冒烟掉帧，已改为分帧；压力测试 `--demo=barrage` 末段平均 3.8 ms、最慢 6.4 ms。
- 实机验证中发现并修正：大图案源 id 超出 TileMapLayer 16 位上限导致画成空洞；空中动作按碰撞盒中心对齐时落地错开 6 像素。

## 实机截图与动态演示

都在 `docs/art/batch-03/ingame/`（彩色 + 灰度）：`viewport/` 新旧视野；`A/` 受击连续帧与 GIF；`E/`、`G/` 状态区与快捷栏；`B/` 动作连续帧与 GIF；`D/` 凝聚连续帧；`C/` 拾取连续帧、包满、采集标记；`F/` 背包装备岩匣；`H/` 封岩三个种子；`I/` 星云 10 屏与 0.5 倍；`J/` 焦痕余温；`zoom/` 0.5 倍与 1 倍镜头下的界面与辨识度。调试参数：`--demo=creatures|hud|moves|drops|bag|full|barrage`、`--capture=目录,起始帧,间隔,张数`。

## 未完成与依赖

1. K、L 组四只生灵的游戏内接入（移交 Codex，C1 数据表未建，`art/manifest.json` 的 `pending_ids` 届时删除）。
2. 岩匣在世界中的开合图：需要 PR #35 与本链都合入 main 后，接到 `FacilityView`（打开岩匣面板时用第 1 帧）。
3. 掉落堆上的灵石品级提示还没做；快捷栏的玩家自定义与预设在 B3。
4. 与 Codex 的 PR #32（B3）都改了 `drops_view.gd`、`main.gd`，后合并的一方需要解冲突。
5. 本链基于 PR #26 合并前的 main，合并时需要与 main 同步（PR #26 改过 `main.gd`、`items.json`）。

## 需要你确认的问题

1. L 组（M05、M09、M13）算蜕凡还是凡俗（提示词里先按规格书做蜕凡，可改数据切换）。
2. 面板半透明的具体透明度（现为底色 82%）。
3. 跑步满速时动画约 3.1 倍速（防滑步），是否接受，或改跑速封顶。
4. 大图案铺设概率（3×3 30%、2×2 35%）与星云密度。
5. 阶段 3 试玩要求位格金纹至少显示 0.8 秒：定稿金纹 16 fps 只播 0.5 秒，现靠停在末帧补足，是否保留这条要求。

## 需要 Astra 补画或返修

本批未发现必须返修的素材。以下是建议，留给作者决定：
- 远山层拉远后仍有重复（旧素材，I 组说明已提及）。
- 掉落堆的灵石品级提示（下中上品共用晶簇，需要的话补一个小角标）。
- 跑步步幅偏短（6 像素/帧），满速时播放倍率偏高。

## 112 项逐项接入状态

| 组 | 素材 id | 操作 | 接入步 | 接到哪里 |
|---|---|---|---|---|
| A | `fx.body_hit` | 新增 | 3（PR #30） | FxLayer.body_hit（对准 hurt 的 hit_px） |
| A | `fx.guard_break` | 新增 | 3（PR #30） | FxLayer.guard_break（这一下打空护体） |
| A | `fx.guard_hit` | 新增 | 3（PR #30） | FxLayer.guard_hit（护体有抵消） |
| A | `fx.guard_rebuild` | 新增 | 3（PR #30） | FxLayer 重构循环 0–5，Vitals 结束后 6–7 |
| A | `fx.heavy_wound` | 新增 | 3（PR #30） | FxLayer.heavy_wound（受击脚底） |
| A | `fx.hit_spark` | 新增 | 3（PR #30） | FxLayer.hit_spark（我方命中敌方接触点） |
| A | `fx.rank_guard` | 更新 | 3（PR #30） | FxLayer.guarded（位格挡下，金纹同屏一处） |
| B | `char.player.absorb` | 新增 | 4（PR #31） | PlayerView 状态机（第 4 步） |
| B | `char.player.cast` | 更新 | 4（PR #31） | PlayerView 状态机（第 4 步） |
| B | `char.player.condense` | 新增 | 4（PR #31） | PlayerView 状态机（第 4 步） |
| B | `char.player.fall` | 更新 | 4（PR #31） | PlayerView 状态机（第 4 步） |
| B | `char.player.fly` | 更新 | 4（PR #31） | PlayerView 状态机（第 4 步） |
| B | `char.player.fly_fast` | 更新 | 4（PR #31） | PlayerView 状态机（第 4 步） |
| B | `char.player.guard` | 新增 | 4（PR #31） | PlayerView 状态机（第 4 步） |
| B | `char.player.hurt` | 新增 | 4（PR #31） | PlayerView 状态机（第 4 步） |
| B | `char.player.hurt_heavy` | 新增 | 4（PR #31） | PlayerView 状态机（第 4 步） |
| B | `char.player.idle` | 更新 | 4（PR #31） | PlayerView 状态机（第 4 步） |
| B | `char.player.jump` | 更新 | 4（PR #31） | PlayerView 状态机（第 4 步） |
| B | `char.player.land` | 新增 | 4（PR #31） | PlayerView 状态机（第 4 步） |
| B | `char.player.lift` | 更新 | 4（PR #31） | PlayerView 状态机（第 4 步） |
| B | `char.player.meditate` | 新增 | 4（PR #31） | PlayerView 状态机（第 4 步） |
| B | `char.player.meditate_in` | 新增 | 4（PR #31） | PlayerView 状态机（第 4 步） |
| B | `char.player.run` | 更新 | 4（PR #31） | PlayerView 状态机（第 4 步） |
| B | `char.player.turn` | 新增 | 4（PR #31） | PlayerView 状态机（第 4 步） |
| B | `char.player.walk` | 新增 | 4（PR #31） | PlayerView 状态机（第 4 步） |
| C | `fx.drop.full` | 新增 | 5（PR #33） | DropsView 包满空心包 |
| C | `fx.drop.item` | 新增 | 5（PR #33） | DropsView 按类别画堆 |
| C | `fx.drop.lingshi` | 新增 | 5（PR #33） | DropsView 按类别画堆 |
| C | `fx.drop.lingshi_big` | 新增 | 5（PR #33） | DropsView 按类别画堆 |
| C | `fx.drop.material` | 新增 | 5（PR #33） | DropsView 按类别画堆 |
| C | `fx.drop.material_big` | 新增 | 5（PR #33） | DropsView 按类别画堆 |
| C | `fx.pickup_flash` | 新增 | 5（PR #33） | DropsView 胸口闪光 |
| C | `fx.pickup_streak` | 新增 | 5（PR #33） | DropsView 拾取光迹 |
| C | `ui.gather_mark` | 新增 | 5（PR #33） | main 采集去向逐格标记（DissolveQueue.cell_routes） |
| D | `fx.absorb_mote` | 新增 | 4（PR #31） | main 纳灵光点（真实灵石脉位置） |
| D | `fx.boost_fail` | 新增 | 4（PR #31） | PlayerView 降档断流 |
| D | `fx.condense` | 新增 | 4（PR #31） | PlayerView 挂点特效（凝聚 / 炼化） |
| D | `fx.condense_fail` | 新增 | 4（PR #31） | PlayerView 挂点特效（凝聚 / 炼化） |
| D | `fx.cruise_trail` | 新增 | 4（PR #31） | PlayerView 常速气痕 |
| D | `fx.refine` | 新增 | 4（PR #31） | PlayerView 挂点特效（凝聚 / 炼化） |
| E | `ui.bar_cap` | 新增 | 3（PR #30） | StatusHud（HUD V2） |
| E | `ui.bar_fill` | 新增 | 3（PR #30） | StatusHud（HUD V2） |
| E | `ui.bar_frame` | 新增 | 3（PR #30） | StatusHud（HUD V2） |
| E | `ui.bar_guard_broken` | 新增 | 3（PR #30） | StatusHud（HUD V2） |
| E | `ui.bar_icon` | 新增 | 3（PR #30） | StatusHud（HUD V2） |
| E | `ui.bar_lost` | 新增 | 3（PR #30） | StatusHud（HUD V2） |
| E | `ui.hotbar_select` | 新增 | 3（PR #30） | StatusHud（HUD V2） |
| E | `ui.hotbar_slot` | 新增 | 3（PR #30） | StatusHud（HUD V2） |
| E | `ui.minimap_frame` | 新增 | 3（PR #30） | StatusHud（HUD V2） |
| E | `ui.quota_pips` | 新增 | 3（PR #30） | StatusHud（HUD V2） |
| E | `ui.realm_ring` | 新增 | 3（PR #30） | StatusHud（HUD V2） |
| E | `ui.realm_ring_fill` | 新增 | 3（PR #30） | StatusHud（HUD V2） |
| F | `tile.rock_chest` | 新增 | 5（PR #33） | tile.rock_chest：已登记；世界开合图待 PR #35 与本链合入 main 后接 FacilityView |
| F | `ui.button` | 新增 | 5（PR #33） | InventoryPanel（背包 / 装备 / 岩匣） |
| F | `ui.close` | 新增 | 5（PR #33） | InventoryPanel（背包 / 装备 / 岩匣） |
| F | `ui.drag_ghost` | 新增 | 5（PR #33） | InventoryPanel（背包 / 装备 / 岩匣） |
| F | `ui.equip_empty` | 新增 | 5（PR #33） | InventoryPanel（背包 / 装备 / 岩匣） |
| F | `ui.panel` | 新增 | 5（PR #33） | InventoryPanel（背包 / 装备 / 岩匣） |
| F | `ui.panel_header` | 新增 | 5（PR #33） | InventoryPanel（背包 / 装备 / 岩匣） |
| F | `ui.portrait_frame` | 新增 | 5（PR #33） | InventoryPanel（背包 / 装备 / 岩匣） |
| F | `ui.slot` | 新增 | 5（PR #33） | InventoryPanel（背包 / 装备 / 岩匣） |
| F | `ui.tab` | 新增 | 5（PR #33） | InventoryPanel（背包 / 装备 / 岩匣） |
| F | `ui.tooltip` | 新增 | 5（PR #33） | InventoryPanel（背包 / 装备 / 岩匣） |
| G | `item.lingshi.high` | 新增 | 3（PR #30） | StatusHud 快捷栏、InventoryPanel 物品格 |
| G | `item.lingshi.low` | 新增 | 3（PR #30） | StatusHud 快捷栏、InventoryPanel 物品格 |
| G | `item.lingshi.mid` | 新增 | 3（PR #30） | StatusHud 快捷栏、InventoryPanel 物品格 |
| G | `item.rock_brick` | 新增 | 3（PR #30） | StatusHud 快捷栏、InventoryPanel 物品格 |
| G | `item.rock_chest` | 新增 | 3（PR #30） | StatusHud 快捷栏、InventoryPanel 物品格 |
| G | `item.storage_bag` | 新增 | 3（PR #30） | StatusHud 快捷栏、InventoryPanel 物品格 |
| G | `item.weathered_sand` | 新增 | 3（PR #30） | StatusHud 快捷栏、InventoryPanel 物品格 |
| G | `item.xingyun_robe` | 新增 | 3（PR #30） | StatusHud 快捷栏、InventoryPanel 物品格 |
| G | `ui.ability` | 新增 | 3（PR #30） | StatusHud 快捷栏、InventoryPanel 物品格 |
| H | `tile.dimai_seal_rock@macro2` | 新增 | 6（PR #36） | TileArt 大图案（只铺完整内部区） |
| H | `tile.dimai_seal_rock@macro3` | 新增 | 6（PR #36） | TileArt 大图案（只铺完整内部区） |
| I | `bg.nebula` | 新增 | 6（PR #36） | Backdrop 星云散放 |
| I | `bg.stars` | 更新 | 6（PR #36） | Backdrop（星点平铺） |
| J | `fx.flight_trail_full` | 新增 | 6（PR #36） | PlayerView 高速尾迹（与 D 组共用一份） |
| J | `fx.scorch` | 更新 | 6（PR #36） | FxLayer 静态焦痕（6 种） |
| J | `fx.scorch_glow` | 新增 | 6（PR #36） | FxLayer 焦痕余温（按行 3 fps） |
| K | `creature.m01_chiji.alert` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| K | `creature.m01_chiji.charge` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| K | `creature.m01_chiji.death` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| K | `creature.m01_chiji.hurt` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| K | `creature.m01_chiji.idle` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| K | `creature.m01_chiji.portrait` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| K | `creature.m01_chiji.stun` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| K | `creature.m01_chiji.walk` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| K | `fx.charge_dust` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `creature.m05_jianfeng.death` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `creature.m05_jianfeng.dive` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `creature.m05_jianfeng.glide` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `creature.m05_jianfeng.hurt` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `creature.m05_jianfeng.lock` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `creature.m05_jianfeng.portrait` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `creature.m05_jianfeng.pullup` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `creature.m09_jiling.clamp` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `creature.m09_jiling.death` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `creature.m09_jiling.dormant` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `creature.m09_jiling.hurt` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `creature.m09_jiling.idle` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `creature.m09_jiling.portrait` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `creature.m09_jiling.shoot` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `creature.m09_jiling.walk` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `creature.m13_jingji.burst` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `creature.m13_jingji.charge` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `creature.m13_jingji.death` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `creature.m13_jingji.dormant` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `creature.m13_jingji.hurt` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `creature.m13_jingji.portrait` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `creature.m13_jingji.wake` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `fx.crystal_spike` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
| L | `fx.water_spike` | 新增 | 移交 | 已登记、已发布到 assets/game；游戏内接入移交 Codex（C1 数据表） |
