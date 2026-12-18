# 第二批美术素材导入记录（2026-12-18）

来源：本地 Claude 推送的 `art/batch2` 分支（Astra 绘制），交付说明见 [batch-02/README.md](batch-02/README.md)、清单见 [batch-02/inventory.md](batch-02/inventory.md)。

## 验收

- `tools/import_art_batch.py docs/art/batch-02/manifest.json`：登记 21 条（新增 10、替换 11）。
- `tools/check_assets.py --apply`：45/45 通过（尺寸、帧数、调色板分类色组、凡俗禁超凡色），无新增颜色。
- `tools/run_tests.sh` 全部通过：数据校验 0 错误，Python 40 项，Godot 174 项，绕星一圈冒烟测试 ok。

## 接入情况

| 素材 | 接到哪里 | 说明 |
|---|---|---|
| ui.power_tier / ui.power_tier_frame | `game/ui/power_hud.gd` | 图标放大 2 倍画进 40 像素格；当前档位套动画选框（偏移 (-2,-2)），全力冷却仍用遮罩。缺图时退回程序画法 |
| ui.range_preview | `game/main.gd` `_draw_cursor` | 只贴在全力范围的圆盘边缘格；可出手取 0–1 帧、超距取 2–3 帧，两帧一组按 4 FPS 交替，不跨组；冷却中变淡 |
| ui.crush_mark | `game/power/lift_view.gd` | 托举时预计被碾碎的格子上叠两帧闪烁标记 |
| fx.rank_null（替换为 48×48） | `game/fx/fx_layer.gd` `resisted` | 按半帧 (24,24) 居中；去重改为比较中心点 |
| fx.rank_guard | `FxLayer.guarded(center, from_x)` | 接口已就绪，右侧来袭用原图、左侧翻转。阶段 3 有敌人后才会真正触发；`--demo=preview` 里放了一次供查看 |
| fx.charge | `FxLayer` 蓄力 | 帧号 = min(5, floor(进度×6))，保证蓄力结束时显示末帧凝光 |
| fx.scorch | `FxLayer.scorch` | 全力化尘、该格有背景墙时 4% 概率留焦痕；附近已有就不叠；最多 96 块，超出丢最早的。画在背景墙与前景之间 |
| fx.ember | 全力化尘 | 8% 概率飞出余烬，循环播放到粒子寿命结束 |
| fx.flight_trail | `game/player/player_view.gd` | 高速飞行时画在身后，朝左飞时翻转 |
| fx.sonic_boom | `PlayerView` | 进入高速飞行时触发一次，留在触发处让主角飞出去；两次至少间隔 0.6 秒，只保留一个实例 |
| tile.dimai_seal_rock、char.player.*（8 组）、bg.sky | 原有渲染路径 | 直接替换。新天空带抖动像素，整张横向拉伸会出竖条纹，已改为按像素放大横向平铺 |

调试：`--demo=preview` / `--demo=preview_far` 切全力档并把光标停在出手距离内 / 外。

截图在 [batch-02/ingame/](batch-02/ingame/)：preview（范围预览、档位图标、位格抵挡）、preview_far（超距）、full（全力一击后的焦痕、余烬、碎石）、fly_fast（尾迹）、seal（新封岩）、lift（托举）。

## 需要你本地看一眼（审美判断，留给你）

1. 主角新动画：跑步有没有滑步、起跳与下落衔接、飞行时的转身、托举时双手间距。
2. 新天空：24 色抖动版已采用（旧天空的颜色仍保留在调色板里）。不喜欢可以退回第一批。
   - 2026-12-18 负责人决定退回第一批天空：新版放大到 2 倍以上会出现扫描线状横纹，不如旧版自然（见 docs/playtest/art-batch-02.md 第 2 节）。`assets/source`、`assets/game` 的 `bg.sky.png` 已换回第一批文件，登记说明恢复为 "X"；新版仍保存在 `docs/art/batch-02/png/bg.sky.png` 备查。按像素横向平铺的绘制方式保留，对旧图同样适用。
3. 地脉封岩：新增 9 种内部变体后，大片封岩仍能看出局部重复，可接受还是交给 Astra 第三批。
4. 焦痕概率（4%）与余烬概率（8%）是拍脑袋的数，玩起来觉得太多或太少告诉我。
5. 飞行尾迹只有 16 像素长，缩远后不太显眼；要更长需要 Astra 重画或者我把它拉长平铺。

## 仍未接入

第一批的过渡贴片（blend-0/1、内角）与云层、fx.lift 起落特效；托举碾碎目前只在放下位置被占用时出现。
