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

## 后续步骤

按依赖分 PR 推进，见 PR 描述与接入报告（完成后写在本文件末尾）。
