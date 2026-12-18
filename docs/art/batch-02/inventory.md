# 第二批第一组 · 逐图清单

新增颜色 0。PNG 均为 RGBA，透明度仅 0 / 255。静态变体按状态或随机取一格。

| 文件 | 整图 | 单帧 | 数量 | FPS | 播放 | 用途 |
|---|---|---|---:|---:|---|---|
| [tile.dimai_seal_rock.png](png/tile.dimai_seal_rock.png) | 64×96 | 16×16 | 24 | — | 取格 | 二阶封岩，0–15 四向掩码，15–23 随机内部格 |
| [ui.power_tier.png](png/ui.power_tier.png) | 32×16 | 16×16 | 2 | — | 取格 | 收敛 / 全力，按状态取帧 |
| [ui.power_tier_frame.png](png/ui.power_tier_frame.png) | 40×20 | 20×20 | 2 | 3 | 循环 | 相对图标左上偏移 (-2,-2) |
| [ui.crush_mark.png](png/ui.crush_mark.png) | 32×16 | 16×16 | 2 | 4 | 循环 | 托举放回时将碾碎的格子 |
| [ui.range_preview.png](png/ui.range_preview.png) | 64×16 | 16×16 | 4 | 4 | 循环 | 0–1 可出手，2–3 超距；状态内交替，禁止跨组循环 |
| [fx.rank_null.png](png/fx.rank_null.png) | 384×48 | 48×48 | 8 | 16 | 单次 | 攻击被更高位格挡下，对齐命中点，末帧后隐藏 |
| [fx.rank_guard.png](png/fx.rank_guard.png) | 512×64 | 64×64 | 8 | 16 | 单次 | 右侧来袭，按来袭方向翻转；身体中心对齐 |
| [fx.charge.png](png/fx.charge.png) | 192×32 | 32×32 | 6 | 24 | 单次 | 收束至光标，0.2 秒时按进度取帧 |
| [fx.scorch.png](png/fx.scorch.png) | 128×32 | 32×32 | 4 | — | 取格 | 四种焦痕，固定随机取一个 |
| [fx.ember.png](png/fx.ember.png) | 16×4 | 4×4 | 4 | 10 | 循环 | 余烬；由粒子寿命控制移除 |
| [fx.flight_trail.png](png/fx.flight_trail.png) | 64×8 | 16×8 | 4 | 12 | 循环 | 右端接角色，向左衰减 |
| [fx.sonic_boom.png](png/fx.sonic_boom.png) | 288×48 | 48×48 | 6 | 20 | 单次 | 向右突破，锥体开口朝左 |
| [bg.sky.png](png/bg.sky.png) | 16×360 | 16×360 | 1 | — | 取格 | 可选减色夜空，横向平铺，保留原版可直接跳过 |
| [char.player.idle.png](png/char.player.idle.png) | 448×56 | 56×56 | 8 | 7 | 循环 | 站立呼吸，腰带与发尾错相 |
| [char.player.run.png](png/char.player.run.png) | 448×56 | 56×56 | 8 | 12 | 循环 | 双步，接地、缓冲、过脚、腾空 |
| [char.player.jump.png](png/char.player.jump.png) | 224×56 | 56×56 | 4 | 14 | 单次 | 蹬地后提膝，最后一帧保持 |
| [char.player.fall.png](png/char.player.fall.png) | 224×56 | 56×56 | 4 | 9 | 循环 | 张袖减速，衣摆上扬 |
| [char.player.fly.png](png/char.player.fly.png) | 448×56 | 56×56 | 8 | 12 | 循环 | 前倾悬飞，腿与衣带跟随 |
| [char.player.fly_fast.png](png/char.player.fly_fast.png) | 336×56 | 56×56 | 6 | 16 | 循环 | 侧身破风，双脚错开 |
| [char.player.cast.png](png/char.player.cast.png) | 336×56 | 56×56 | 6 | 18 | 单次 | 收势、蓄势、前推、回收，第 4 帧出手 |
| [char.player.lift.png](png/char.player.lift.png) | 448×56 | 56×56 | 8 | 9 | 循环 | 双掌承托，屈膝稳身 |

## 每张图的不透明色值

**tile.dimai_seal_rock.png**　#100e1b #20172c #39264c #4f325f #704685 #965caa #e0a8ff

**ui.power_tier.png**　#2c6f6a #3fa596 #8a786b #8ce0c8 #c07a4a #c8a26b #c9bba9 #e8d9a8 #e8ddcc #ffe6a0

**ui.power_tier_frame.png**　#2c6f6a #3fa596 #8ce0c8 #e8ddcc

**ui.crush_mark.png**　#9c5636 #b83a1e

**ui.range_preview.png**　#8ce0c8 #b83a1e

**fx.rank_null.png**　#4b2f5c #7d4d93 #c49be0

**fx.rank_guard.png**　#2c6f6a #3fa596 #8ce0c8 #ffe6a0

**fx.charge.png**　#2c6f6a #3fa596 #8ce0c8 #c9bba9 #ffe6a0

**fx.scorch.png**　#0e0b0a #1f1a18 #2b2421 #3d3430

**fx.ember.png**　#b83a1e #c07a4a #f08a2c

**fx.flight_trail.png**　#a8978a #c9bba9 #e8ddcc

**fx.sonic_boom.png**　#a8978a #c9bba9 #e8ddcc

**bg.sky.png**　#10142c #141834 #18203c #1c2448 #242c54 #2c3c60 #34446c #40547c #4c5c80 #606484 #746c8c #805450 #887490 #906458 #987c90 #a47868 #b4888c #bc8c74 #cc9488 #cc9c7c #e0ac88 #e8a484 #ecb08c #f4c094

**char.player.idle.png**　#0c0c18 #100f1d #171928 #171929 #242838 #252837 #302333 #383b49 #383e51 #515262 #542e29 #62202a #6c3940 #80675e #836040 #a82f27 #ad3129 #b7634d #b89a81 #b97452 #e0996b #e3502d #e68c62 #e7ceb3 #ed9436 #f0b35b #ffb780 #ffc488 #ffcf97 #ffd36e #ffead1 #fff1db #fff7db

**char.player.run.png**　#0c0c18 #100f1d #171928 #171929 #242838 #252837 #302333 #383b49 #383e51 #515262 #542e29 #62202a #6c3940 #80675e #836040 #a82f27 #ad3129 #b7634d #b89a81 #b97452 #e0996b #e3502d #e68c62 #e7ceb3 #ed9436 #f0b35b #ffb780 #ffc488 #ffcf97 #ffd36e #ffead1 #fff1db #fff7db

**char.player.jump.png**　#0c0c18 #100f1d #171928 #171929 #242838 #252837 #302333 #383b49 #383e51 #515262 #542e29 #62202a #6c3940 #80675e #836040 #a82f27 #ad3129 #b7634d #b89a81 #b97452 #e0996b #e3502d #e68c62 #e7ceb3 #ed9436 #f0b35b #ffb780 #ffc488 #ffcf97 #ffd36e #ffead1 #fff1db #fff7db

**char.player.fall.png**　#0c0c18 #100f1d #171928 #171929 #242838 #252837 #302333 #383b49 #383e51 #515262 #542e29 #62202a #6c3940 #80675e #836040 #a82f27 #ad3129 #b7634d #b89a81 #b97452 #e0996b #e3502d #e68c62 #e7ceb3 #ed9436 #f0b35b #ffb780 #ffc488 #ffcf97 #ffd36e #ffead1 #fff1db #fff7db

**char.player.fly.png**　#0c0c18 #100f1d #171928 #171929 #242838 #252837 #302333 #383b49 #383e51 #515262 #542e29 #62202a #6c3940 #80675e #836040 #a82f27 #ad3129 #b7634d #b89a81 #b97452 #e0996b #e3502d #e68c62 #e7ceb3 #ed9436 #f0b35b #ffb780 #ffc488 #ffcf97 #ffd36e #ffead1 #fff1db #fff7db

**char.player.fly_fast.png**　#0c0c18 #100f1d #171928 #171929 #242838 #252837 #302333 #383b49 #383e51 #515262 #542e29 #62202a #6c3940 #80675e #836040 #a82f27 #ad3129 #b7634d #b89a81 #b97452 #e0996b #e3502d #e68c62 #e7ceb3 #f0b35b #ffb780 #ffc488 #ffcf97 #ffd36e #ffead1 #fff1db #fff7db

**char.player.cast.png**　#0c0c18 #100f1d #171928 #171929 #242838 #252837 #302333 #383b49 #383e51 #515262 #542e29 #62202a #6c3940 #80675e #836040 #a82f27 #ad3129 #b7634d #b89a81 #b97452 #e0996b #e3502d #e68c62 #e7ceb3 #ed9436 #f0b35b #ffb780 #ffc488 #ffcf97 #ffd36e #ffead1 #fff1db #fff7db

**char.player.lift.png**　#0c0c18 #100f1d #171928 #171929 #242838 #252837 #302333 #383b49 #383e51 #515262 #542e29 #62202a #6c3940 #80675e #836040 #a82f27 #ad3129 #b7634d #b89a81 #b97452 #e0996b #e3502d #e68c62 #e7ceb3 #ed9436 #f0b35b #ffb780 #ffc488 #ffcf97 #ffd36e #ffead1 #fff1db #fff7db
