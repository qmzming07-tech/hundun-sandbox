# 字体

三个文件都由 `tools/build_fonts.py` 生成，不要手改。

| 文件 | 用途 | 字号 | 来源与许可 |
|---|---|---|---|
| `hundun_title.ttf` | 页面标题、境界字、突破大字 | 48（24 的倍数） | 项目自绘，笔画在 `art/fonts/src/title-strokes.txt` |
| `hundun_digit.ttf` | 状态条、物品格上的小数字和按键字母 | 16（8 的倍数） | 项目自绘 |
| `hundun_body.ttf` | 其余全部文字，也是标题与小数字的后备 | 24（12 的倍数） | [缝合像素字体](https://github.com/TakWolf/fusion-pixel-font) 12px 比例模式简体中文版 2026.11.10，字形原样，补了 `‹ › − ✗` 四个符号 |

`hundun_body.ttf` 是修改版，按 SIL OFL 1.1 改了名字，仍以 SIL OFL 1.1 发布，不能单独出售。
许可全文与上游字体的版权声明在 `licenses/`，发布游戏时必须一起带上。游戏宣传不得借用原作者的名义。
