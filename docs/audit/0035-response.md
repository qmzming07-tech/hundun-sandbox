# 审查 0035 答复（PR #36，第三批美术第 6 步）

| 编号 | 级别 | 处理 |
|---|---|---|
| F1 | major | 已修复。`TileArt.MACRO_REACH` 由 3 改为 4：一格变化先影响包含它或以它为外圈的 3×3 块（最远 3 格），3×3 块有无又会解除或恢复对相邻 2×2 的排斥（再多 1 格），共 4 格。按审查建议复核“跨 chunk 编辑”时另发现同类问题：3×3 块的外圈可能落在**斜对角**的 chunk 里，而 chunk 加载时只重画上下左右四个相邻 chunk 的边。现改为 `ChunkRenderer._refresh_band`：有大图案时，八个相邻 chunk 里离新 chunk 不超过 `MACRO_REACH + 1` 格的格子都重画（只处理有视图的 chunk）。 |

回归测试：
- `tests/game/test_macro_tiles.gd::test_review_0035_f1_two_level_dependency_reaches_4`：在全为同种方块的世界里遍历种子挖一格，最远受影响的格子正好距离 4，且重画半径覆盖它。
- `test_incremental_redraw_radius_covers_every_change`：三个固定种子各随机挖 12 格，凡是结果变化的格子都在重画半径以内。
- `tests/game/test_macro_redraw.gd`：真实 `ChunkRenderer` 渲染两个相邻 chunk 的封岩，在接缝附近随机挖 25 格，每一步逐格比较每个视图与该 chunk 完整重画的结果。初次绘制（相邻 chunk 先后加载）也比较。
- 上述测试在半径改回 3、或去掉斜邻重画时都会失败。

说明：审查里给的复现（种子 26、宽 96）在本地没有直接复现出变化，原因是测试里的匿名函数按值捕获了“挖空坐标”这个局部变量；改用数组后两级依赖可稳定复现，见上面第一个测试。

本链已与最新 main 同步，`tools/run_tests.sh` 全过（Godot 613 项，冒烟无掉帧）。
