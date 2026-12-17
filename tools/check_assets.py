#!/usr/bin/env python3
"""美术资源验收：检查 assets/source/ 下的 PNG 是否符合 art/STYLE.md。

检查项：文件名对应 world-data id、尺寸、RGBA、只有全透明或全不透明、只用调色板颜色、
凡俗方块不用超凡色。

用法：
    python3 tools/check_assets.py            # 只检查，写报告
    python3 tools/check_assets.py --apply    # 检查并把通过的素材复制到 assets/game/
退出码：全部通过为 0，有不合格素材为 1。
"""
from __future__ import annotations

import argparse
import shutil
import sys
from dataclasses import dataclass, field
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from artlib import ROOT, SUPERNATURAL_COLORS, palette_rgb, size_ok, world_entries  # noqa: E402

MAX_LISTED_PIXELS = 5


@dataclass
class AssetReport:
    file: str
    problems: list[str] = field(default_factory=list)

    @property
    def ok(self) -> bool:
        return not self.problems


def check_file(path: Path, entries: dict[str, dict], palette: dict) -> AssetReport:
    rep = AssetReport(path.name)
    asset_id = path.name[:-4] if path.name.endswith(".png") else path.name
    if not path.name.endswith(".png"):
        rep.problems.append("不是 .png 文件")
        return rep
    entry = entries.get(asset_id)
    if entry is None:
        rep.problems.append(f"文件名 {asset_id} 不是 world-data 中的 id")
    try:
        img = Image.open(path)
        img.load()
    except Exception as e:  # noqa: BLE001
        rep.problems.append(f"无法读取图片：{e}")
        return rep
    if img.mode != "RGBA":
        rep.problems.append(f"颜色模式为 {img.mode}，必须是 RGBA")
        img = img.convert("RGBA")
    w, h = img.size
    if not size_ok(asset_id, w, h):
        rep.problems.append(f"尺寸 {w}×{h} 不符合 {asset_id.split('.')[0]} 类的规范（见 art/STYLE.md）")

    semi, off_palette, super_px = [], [], []
    px = img.load()
    for xy in ((x, y) for y in range(h) for x in range(w)):
        r, g, b, a = px[xy]
        if a == 0:
            continue
        if a != 255:
            semi.append(xy)
            continue
        name = palette.get((r, g, b))
        if name is None:
            off_palette.append((xy, f"#{r:02x}{g:02x}{b:02x}"))
        elif name in SUPERNATURAL_COLORS:
            super_px.append(xy)
    if semi:
        rep.problems.append(f"{len(semi)} 个半透明像素，如 {semi[:MAX_LISTED_PIXELS]}")
    if off_palette:
        sample = ", ".join(f"{xy}{c}" for xy, c in off_palette[:MAX_LISTED_PIXELS])
        rep.problems.append(f"{len(off_palette)} 个像素不在调色板内，如 {sample}")
    if entry is not None and entry.get("is_mundane") and super_px:
        rep.problems.append(f"凡俗材质使用了超凡色（{len(super_px)} 个像素），会误导玩家")
    return rep


def write_report(reports: list[AssetReport], out: Path) -> None:
    lines = ["# 素材验收报告", "", "由 tools/check_assets.py 生成。不合格的素材请按问题修改后重新放入 assets/source/。", ""]
    bad = [r for r in reports if not r.ok]
    lines.append(f"共 {len(reports)} 个文件，{len(reports) - len(bad)} 个通过，{len(bad)} 个不合格。")
    lines.append("")
    for r in bad:
        lines.append(f"## {r.file}")
        lines += [f"- {p}" for p in r.problems]
        lines.append("")
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("\n".join(lines), encoding="utf-8")


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--source", type=Path, default=ROOT / "assets" / "source")
    ap.add_argument("--dest", type=Path, default=ROOT / "assets" / "game")
    ap.add_argument("--report", type=Path, default=ROOT / "art" / "reports" / "check_assets.md")
    ap.add_argument("--apply", action="store_true", help="把通过的素材复制到 --dest")
    args = ap.parse_args(argv)

    entries = world_entries()
    palette = palette_rgb()
    files = sorted(p for p in args.source.rglob("*") if p.is_file() and not p.name.startswith("."))
    reports = [check_file(p, entries, palette) for p in files]
    for r in reports:
        print(("通过  " if r.ok else "不合格 ") + r.file)
        for p in r.problems:
            print("        - " + p)
    write_report(reports, args.report)
    if args.apply:
        args.dest.mkdir(parents=True, exist_ok=True)
        for p, r in zip(files, reports):
            if r.ok:
                shutil.copy2(p, args.dest / p.name)
    bad = sum(not r.ok for r in reports)
    print(f"素材验收：{len(reports)} 个文件，{bad} 个不合格；报告见 {args.report}")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
