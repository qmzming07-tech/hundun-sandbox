# 第一批美术素材导入记录（2026-12-18）

交付：Astra 第八版，35 张 PNG（`assets/source/`），交接说明见 [Claude-feedback-batch-01.md](Claude-feedback-batch-01.md)。管线决定见 [ADR 0006](../adr/0006-art-pipeline.md)。

## 结果

- `tools/check_assets.py`：35/35 通过，已发布到 `assets/game/`。
- 已接入游戏：6 种方块的拼接图集、4 种背景墙、主角 6 个状态动画 + 破坏时的 cast、8 张视差背景、鼠标指针与选格框。
- 未接入：7 种特效与 lift 动作（阶段 2 用），4 张可选贴片（未登记）。2026-12-22 更新：过渡与内角已接入（[ADR 0021](../adr/0021-tile-blend.md)），前后对比见 [砂土与页岩](batch-01/ingame/blend-ore-before-after.png)、[页岩与玄岩](batch-01/ingame/blend-shale-before-after.png)；云层仍未接入。

## 游戏内截图（1280×720，种子 20261217，面板隐藏）

| 画面 | 文件 |
|------|------|
| 地表，1 倍 | ![](batch-01/ingame/surface-1x.png) |
| 地表，2 倍 | ![](batch-01/ingame/surface-2x.png) |
| 起伏山地，1 倍 | ![](batch-01/ingame/hills-1x.png) |
| 接缝附近与古遗迹，0.5 倍 | ![](batch-01/ingame/seam-0.5x.png) |
| 地脉封层与灵石脉，1 倍（主角用调试参数摆在岩层里） | ![](batch-01/ingame/seal-1x.png) |

截图命令：`xvfb-run godot --path . --rendering-driver opengl3 -- --seed=20261217 --x=2360 --zoom=1 --hide-hud --screenshot=out.png`。

## 需要项目负责人看一眼的地方

1. **扩色已按协调者转达的决定采用。** 色组新增 terrain 64 色、character 37 色、backdrop 203 色，其中天空渐变一张就用了 169 色。以后的素材只能用这些颜色加核心 32 色；要再加色，交付时列出来。
2. **大面积重复感**（审美判断，留给你和 Astra）：地脉封岩的方格纹在整条封层上很规整，玄岩大片区域偏平。可以考虑让 Astra 给封岩多画几张内部变体，或者把纹路做得不那么对齐网格。
3. **镜头 2 倍时**背景按 2 倍放大，天体会被推到画面上沿以外；1 倍和 0.5 倍正常。

## 性能

无窗口绕星一圈（只测 CPU）：脚本平均每帧约 0.7–0.9 ms（导入前约 0.55 ms），最慢约 4.5 ms，画面空洞 0 帧。增加主要来自每格查四邻。核显上的实际帧率仍需在本地试玩时看。
