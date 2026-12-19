# 混沌七天 · 荒星｜第三批美术定稿交接

A 至 L 组均已获作者认可。112 张正式运行时 PNG，共 498 个帧位，含静态图、图鉴、状态变体和动画。另交 1 张 14×10 的红绫无五官脸部基准。整包为本地美术交付，未修改游戏仓库，尚未进行 Godot 实机验收。

## Claude 接入入口

1. 解压后先读本页。仅将 png/ 下 112 张图按原名合入 assets/source/，保留前两批未被替换的资源。根 manifest.json 是以素材 ID 为键的增量清单，通过项目导入工具合并，切勿直接覆盖项目 art/manifest.json。art/face-base.png 是第四版脸部绘制基准，单独对应仓库同名路径。
2. 先适配下列登记和校验差异，再按项目流程生成 assets/game/。不要递归导入整个交接目录。V0、分组试景、灰度、GIF、HTML、视频均在 reference/，仅供对照。双击 index.html 可离线导航。以本页和总清单为准，预览占位数值、旧稿对照按钮不代表运行时资产。
3. 对照打包时本地 art/manifest.json，101 项新增、11 项同 ID 更新。inventory.json 逐项给出组别、路径、操作、原尺寸、实际颜色和 SHA-256。integration/replacements.json 保存新旧登记项。接入前按当前分支重新核对差异。
4. 世界画布 960×540，1080p 按整数 2 倍、最近邻显示。UI 缩放时九宫格边线对齐整像素。镜头视野变更单独出截图确认。按组保留游戏内彩色和灰度验收截图，复核步幅、锚点、格框、墙面反差和远景重复。

## 导入前需要适配

- 本地 tools/import_art_batch.py 的 LAYOUT_KEYS 会忽略 46 项素材的部分扩展字段。integration/extended-fields.json 逐 ID 列出差异。保留逐帧时长、分段循环、掌心、受击点、挂点、发射点、受击盒、变体、排列次序等信息。导入后逐项回读比对。所有帧号从 0 开始，区间含首尾，frame_hold 为时长倍数，slice_px 顺序为上右下左。
- 本地 tools/check_assets.py 对 tile.* 默认按 16×16 规则检查。tile.rock_chest 是两帧 32×16 世界物件，@macro2 和 @macro3 分别为 32×32 和 48×48，每张 4 个静态变体。三者应单独校验。现有 parent_id 仅识别 @wall，需考虑大图案后缀。
- 本地 artlib.py 默认将 creature.* 归为核心色。K、L 借用了 terrain 中 14 种凡俗颜色，见 integration/creature-terrain.json。仅为生灵开放这部分既有颜色。两种投射物、冲锋尘浪仍用核心色。无新增颜色。生灵 ID、位格、碰撞和攻击参数请与当前 C1 数据表对齐。L 组暂按凡俗表现，受击盒为 [x,y,宽,高] 建议值。
- 登记时同步核对项目 STYLE、校验脚本与加载逻辑，覆盖 24×24 图标、fx.drop.*、ui.ability、地脉大图案和多行动画。ui.realm_ring_fill 第 0 帧是故意留空的零进度状态。

## 定稿与播放要点

- A 组 fx.rank_guard 只用新版竖直金纹。护体重构 0–5 循环，6–7 收尾。位格、护体和体魄按实际防御结果分流。
- B 组合并 B0 红绫第四稿和追加动作，18 条 89 帧。地面锚点 (28,56)，空中 (28,28)。cast 第 3 号帧停两倍。turn、land 为一次性过渡，jump 末帧保持，凝聚持续段和松手段分开。
- C 组按类别画堆。灵石、材料从 10 件起用大堆。两张拾取图按行取灵石和其他物品，采集标记按 8 组各 2 帧切换。
- D 组凝聚特效 0–5 循环四轮，6–9 单播。常速用 fx.cruise_trail，高速用 J 组 fx.flight_trail_full，完整高速尾迹已去重，停用四段拼接。
- E、F 组采用旧铜与暗岩界面。状态条填充按行选择，28×28 格中居中放 24×24 图标。G 组是正式图标来源。ui.ability 是 6 个静态索引，详见 order。字与数字由游戏绘制。
- H 组保留旧 64×96 地脉封岩基础图，新增两张大图案，仅在完整内部区铺设。错位接口试版需成对铺设，未纳入本次定稿。
- I 组 bg.stars 按 512×512 双向平铺。bg.nebula 四幅独立随机散放，可翻转。
- J 组命中时随机选 0–5，同编号取余温行和静态焦痕。只播该行 4 帧，3 fps，之后切静态，不串行播放全部 24 帧。
- K、L 组共四只生灵。M01 在帧号 2、4 刨地，3 号帧竖甲。M05 收翼再俯冲，M09 合螯后 shoot 首帧发射，M13 分层亮刺后 burst 首帧发射。化尘结束隐藏。详细建议见分组说明。

## 文件导航

| 组 | 内容 | PNG | 帧位 | 查看 |
|---|---|---:|---:|---|
|A|三层防御|7|45|[说明](reference/A/README.md) · [预览](reference/A/index.html)|
|B|红绫动作|18|89|[说明](reference/B/README.md) · [预览](reference/B/index.html)|
|C|掉落与采集|9|56|[说明](reference/C/README.md) · [预览](reference/C/index.html)|
|D|凝聚炼化与飞行|6|35|[说明](reference/D/README.md) · [预览](reference/D/index.html)|
|E|状态区|12|39|[说明](reference/E/README.md) · [预览](reference/E/index.html)|
|F|背包装备与容器|11|23|[说明](reference/F/README.md) · [预览](reference/F/index.html)|
|G|物品与能力|9|14|[说明](reference/G/README.md) · [预览](reference/G/index.html)|
|H|地脉封岩|2|8|[说明](reference/H/README.md) · [预览](reference/H/preview/comparison.png)|
|I|星海与星云|2|5|[说明](reference/I/README.md) · [预览](reference/I/index.html)|
|J|焦痕余温与高速尾迹|3|34|[说明](reference/J/README.md) · [预览](reference/J/index.html)|
|K|赤脊甲兽|9|41|[说明](reference/K/README.md) · [预览](reference/K/index.html)|
|L|剪风鳐汲灵螯晶棘蛰|24|109|[说明](reference/L/README.md) · [预览](reference/L/index.html)|

[第九版探索参考](reference/V0/mockup-09-explore.png) · [背包参考](reference/V0/mockup-09-bag.png) · [界面风格板](reference/V0/ui-board-09.png)

分组预览含制作期间的示意素材，实际导入仅认 png/ 与总清单。SHA256SUMS.txt 覆盖除自身外的全部交付文件。