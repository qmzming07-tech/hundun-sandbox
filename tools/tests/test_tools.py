"""游戏仓库工具的自测：分层检查、审查结论校验、素材验收、审查包生成都必须能发现问题。"""
from __future__ import annotations

import json
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))

import check_assets  # noqa: E402
import check_draft_data  # noqa: E402
import check_layers  # noqa: E402
import check_review_result  # noqa: E402
import make_review_packet  # noqa: E402
from artlib import hex_to_rgb, load_art_manifest, load_palette, world_entries  # noqa: E402


class TmpDir(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="tools-"))

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def write(self, rel: str, text: str) -> Path:
        p = self.tmp / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text, encoding="utf-8")
        return p


class CheckDraftDataTest(TmpDir):
    def test_real_project_is_clean(self):
        self.assertEqual(check_draft_data.check(ROOT), [])

    def _copy_project(self) -> Path:
        root = self.tmp / "proj"
        shutil.copytree(ROOT / "draft-data", root / "draft-data")
        shutil.copytree(ROOT / "world-data" / "data", root / "world-data" / "data")
        return root

    def test_detects_canon_dup_and_bad_refs(self):
        root = self._copy_project()
        p = root / "draft-data" / "creatures.json"
        doc = json.loads(p.read_text(encoding="utf-8"))
        bad = dict(doc["entries"][0])
        bad["canon"] = "established"
        bad["rank"] = {"rank": 1, "sub_rank": 0}
        bad["drops"] = [{"item": "item.nope", "count": [1, 1]}]
        doc["entries"].append(bad)
        p.write_text(json.dumps(doc, ensure_ascii=False), encoding="utf-8")
        errs = "\n".join(check_draft_data.check(root))
        self.assertIn("id 重复", errs)
        self.assertIn("game_only", errs)
        self.assertIn("sub_rank", errs)
        self.assertIn("item.nope", errs)

    def test_world_container_size_checked(self):
        # 岩匣 2×1（2026-12-20）：世界容器也按 places.size 占地，同样要两个 1–8 的整数
        root = self._copy_project()
        p = root / "draft-data" / "items.json"
        doc = json.loads(p.read_text(encoding="utf-8"))
        chest = next(e for e in doc["entries"] if e["id"] == "item.rock_chest")
        self.assertEqual(chest["places"]["size"], [2, 1])
        chest["places"]["size"] = [0, 1]
        p.write_text(json.dumps(doc, ensure_ascii=False), encoding="utf-8")
        self.assertIn("places.size", "\n".join(check_draft_data.check(root)))

    def test_detects_bad_recipes_and_place_tiles(self):
        root = self._copy_project()
        p = root / "draft-data" / "recipes.json"
        doc = json.loads(p.read_text(encoding="utf-8"))
        bad = json.loads(json.dumps(doc["entries"][0]))
        bad["id"] = "recipe.bad"
        bad["inputs"] = [{"item": "item.nope", "count": 0}, {"item": bad["output"]["item"], "count": 1}]
        bad["seconds"] = 0
        doc["entries"].append(bad)
        p.write_text(json.dumps(doc, ensure_ascii=False), encoding="utf-8")
        ip = root / "draft-data" / "items.json"
        items = json.loads(ip.read_text(encoding="utf-8"))
        for e in items["entries"]:
            if e["id"] == "item.lingshi.mid":
                e["place_tile"] = "tile.red_shale"   # 红页岩化尘的产物不是中品灵石
        ip.write_text(json.dumps(items, ensure_ascii=False), encoding="utf-8")
        errs = "\n".join(check_draft_data.check(root))
        self.assertIn("code 缺失或重复", errs)
        self.assertIn("材料 item.nope 不是已知物品", errs)
        self.assertIn("数量必须是正整数", errs)
        self.assertIn("成品不能同时是材料", errs)
        self.assertIn("seconds 必须是正数", errs)
        self.assertIn("必须是它自己", errs)

    def test_duplicate_from_tile_reported_in_either_order(self):
        for first in (True, False):
            shutil.rmtree(self.tmp / "proj", ignore_errors=True)
            root = self._copy_project()
            ip = root / "draft-data" / "items.json"
            items = json.loads(ip.read_text(encoding="utf-8"))
            ids = [e["id"] for e in items["entries"]]
            other = "item.lingshi.low" if first else "item.guiyuan_pill"
            self.assertLess(ids.index("item.lingshi.low"), ids.index("item.weathered_sand"))
            self.assertGreater(ids.index("item.guiyuan_pill"), ids.index("item.weathered_sand"))
            for e in items["entries"]:
                if e["id"] == other:
                    e["from_tile"] = "tile.weathered_sand"
            ip.write_text(json.dumps(items, ensure_ascii=False), encoding="utf-8")
            errs = "\n".join(check_draft_data.check(root))
            self.assertIn("一种方块只能有一种产物", errs, f"other={other}")


class CheckLayersTest(TmpDir):
    def test_real_project_is_clean(self):
        self.assertEqual(check_layers.check(ROOT), [])

    def test_core_extends_node(self):
        self.write("core/a.gd", "extends Node\n")
        self.assertTrue(any("继承了 Node" in p for p in check_layers.check(self.tmp)))

    def test_core_uses_scene_tree(self):
        self.write("core/a.gd", "extends RefCounted\nfunc f():\n\tget_tree().quit()\n")
        self.assertTrue(any("场景树" in p for p in check_layers.check(self.tmp)))

    def test_core_references_game_path(self):
        self.write("core/a.gd", 'extends RefCounted\nconst X = preload("res://game/main.gd")\n')
        self.assertTrue(any("上层 game/" in p for p in check_layers.check(self.tmp)))

    def test_sim_uses_game_class(self):
        self.write("game/hud.gd", "class_name Hud\nextends Node\n")
        self.write("sim/world.gd", "extends RefCounted\nvar h: Hud\n")
        self.assertTrue(any("类 Hud" in p for p in check_layers.check(self.tmp)))

    def test_comments_and_strings_ignored(self):
        self.write("game/hud.gd", "class_name Hud\nextends Node\n")
        self.write("core/a.gd", 'extends RefCounted\n# 不要用 get_tree 或 Hud\nvar s := "Hud"\n')
        self.assertEqual(check_layers.check(self.tmp), [])

    def test_downward_dependency_allowed(self):
        self.write("core/r.gd", "class_name R\nextends RefCounted\n")
        self.write("game/m.gd", "extends Node\nvar r := R.new()\n")
        self.assertEqual(check_layers.check(self.tmp), [])


class CheckReviewResultTest(TmpDir):
    def result(self, name="0001", **over) -> Path:
        doc = {"packet": "0001", "reviewer": "gpt-6.3-astra", "verdict": "approve", "findings": []}
        doc.update(over)
        return self.write(f"{name}.json", json.dumps(doc, ensure_ascii=False))

    def finding(self, **over):
        f = {"id": "F1", "severity": "minor", "category": "tests", "issue": "缺少接缝测试"}
        f.update(over)
        return f

    def code(self, p: Path) -> int:
        return check_review_result.check(p)[0]

    def test_approve_passes(self):
        self.assertEqual(self.code(self.result()), 0)

    def test_minor_and_major_pass(self):
        p = self.result(verdict="changes_requested",
                        findings=[self.finding(), self.finding(id="F2", severity="major")])
        self.assertEqual(self.code(p), 0)

    def test_blocker_blocks(self):
        p = self.result(verdict="changes_requested", findings=[self.finding(severity="blocker")])
        self.assertEqual(self.code(p), 1)

    def test_bad_json(self):
        self.assertEqual(self.code(self.write("0001.json", "{oops")), 2)

    def test_bad_enum(self):
        self.assertEqual(self.code(self.result(verdict="lgtm")), 2)

    def test_filename_mismatch(self):
        self.assertEqual(self.code(self.result(name="0002")), 2)

    def test_redline_must_be_blocker(self):
        p = self.result(verdict="changes_requested", findings=[self.finding(redline=1)])
        self.assertEqual(self.code(p), 2)

    def test_approve_with_blocker_is_invalid(self):
        self.assertEqual(self.code(self.result(findings=[self.finding(severity="blocker")])), 2)

    def test_duplicate_finding_ids(self):
        p = self.result(verdict="comment", findings=[self.finding(), self.finding()])
        self.assertEqual(self.code(p), 2)


class CheckAssetsTest(TmpDir):
    def setUp(self):
        super().setUp()
        self.entries = world_entries()
        self.manifest = load_art_manifest()
        colors = {c["name"]: hex_to_rgb(c["hex"]) for c in load_palette()}
        self.sand = colors["浅砂"] + (255,)
        self.glow = colors["灵光"] + (255,)

    def png(self, name, size=(16, 16), color=None, mode="RGBA") -> Path:
        p = self.tmp / name
        Image.new(mode, size, color or self.sand).save(p)
        return p

    def problems(self, p: Path) -> list[str]:
        return check_assets.check_file(p, self.entries, self.manifest).problems

    def test_good_tile(self):
        self.assertEqual(self.problems(self.png("tile.weathered_sand.png")), [])

    def test_atlas_size_ok(self):
        self.assertEqual(self.problems(self.png("tile.red_shale.png", (64, 96))), [])

    def test_old_64_atlas_rejected(self):
        self.assertTrue(any("尺寸" in m for m in self.problems(self.png("tile.red_shale.png", (64, 64)))))

    def test_wall_atlas(self):
        self.assertEqual(self.problems(self.png("tile.red_shale@wall.png", (64, 64))), [])
        self.assertTrue(any("尺寸" in m for m in self.problems(self.png("tile.red_shale@wall.png", (64, 96)))))

    def test_wall_needs_tile_parent(self):
        self.assertTrue(any("world-data" in m for m in self.problems(self.png("tile.nope@wall.png", (64, 64)))))

    def test_art_asset_must_be_registered(self):
        self.assertTrue(any("没有登记" in m for m in self.problems(self.png("fx.unknown.png"))))

    def test_registered_art_asset_checks_size(self):
        self.assertTrue(any("登记" in m for m in self.problems(self.png("ui.cursor.png", (32, 32)))))

    def test_unknown_prefix(self):
        self.assertTrue(any("未知的素材类别" in m for m in self.problems(self.png("foo.bar.png"))))

    def test_group_colors_only_for_their_category(self):
        doc = json.loads((ROOT / "art/palette.json").read_text(encoding="utf-8"))
        terrain = hex_to_rgb(next(c["hex"] for c in doc["groups"]["terrain"]["colors"] if not c["supernatural"]))
        self.assertEqual(self.problems(self.png("tile.red_shale.png", color=terrain + (255,))), [])
        self.assertTrue(any("调色板" in m for m in self.problems(self.png("ui.cursor.png", color=terrain + (255,)))))

    def test_group_supernatural_color_banned_for_mundane(self):
        doc = json.loads((ROOT / "art/palette.json").read_text(encoding="utf-8"))
        glow = hex_to_rgb(next(c["hex"] for c in doc["groups"]["terrain"]["colors"] if c["supernatural"]))
        self.assertTrue(any("超凡色" in m for m in self.problems(self.png("tile.red_shale.png", color=glow + (255,)))))
        self.assertEqual(self.problems(self.png("tile.dimai_seal_rock.png", color=glow + (255,))), [])

    def test_tile_seam_mismatch_detected(self):
        src = Image.open(ROOT / "assets/source/tile.red_shale.png")
        bad = src.copy()
        # 把掩码 2（只连右）那一格的右边缘涂成别的核心色，它就接不上左侧相连的格子
        for y in range(16):
            bad.putpixel((2 * 16 + 15, y), self.sand)
        p = self.tmp / "tile.red_shale.png"
        bad.save(p)
        self.assertTrue(any("接不上" in m for m in self.problems(p)))

    def test_delivered_assets_pass(self):
        for p in sorted((ROOT / "assets/source").glob("*.png")):
            self.assertEqual(self.problems(p), [], p.name)

    def test_unknown_id(self):
        self.assertTrue(any("不是 world-data" in m for m in self.problems(self.png("tile.nope.png"))))

    def test_wrong_size(self):
        self.assertTrue(any("尺寸" in m for m in self.problems(self.png("tile.red_shale.png", (17, 16)))))

    def test_off_palette(self):
        p = self.png("tile.red_shale.png", color=(1, 2, 3, 255))
        self.assertTrue(any("调色板" in m for m in self.problems(p)))

    def test_semi_transparent(self):
        p = self.png("tile.red_shale.png", color=self.sand[:3] + (128,))
        self.assertTrue(any("半透明" in m for m in self.problems(p)))

    def test_not_rgba(self):
        p = self.png("tile.red_shale.png", color=self.sand[:3], mode="RGB")
        self.assertTrue(any("RGBA" in m for m in self.problems(p)))

    def test_mundane_with_supernatural_color(self):
        p = self.png("tile.weathered_sand.png", color=self.glow)
        self.assertTrue(any("超凡色" in m for m in self.problems(p)))

    def test_supernatural_tile_may_glow(self):
        self.assertEqual(self.problems(self.png("tile.lingshi_vein.low.png", color=self.glow)), [])

    def test_cli_apply_copies_only_passing(self):
        src, dest = self.tmp / "src", self.tmp / "dest"
        src.mkdir()
        Image.new("RGBA", (16, 16), self.sand).save(src / "tile.red_shale.png")
        Image.new("RGBA", (8, 8), self.sand).save(src / "tile.ruin_brick.png")
        code = check_assets.main(["--source", str(src), "--dest", str(dest),
                                  "--report", str(self.tmp / "r.md"), "--apply"])
        self.assertEqual(code, 1)
        self.assertEqual(sorted(p.name for p in dest.glob("*.png")), ["tile.red_shale.png"])
        self.assertIn("tile.ruin_brick.png", (self.tmp / "r.md").read_text(encoding="utf-8"))

    def test_placeholders_pass(self):
        for p in sorted((ROOT / "assets/placeholder").glob("*.png")):
            self.assertEqual(self.problems(p), [], p.name)


class ReviewPacketTest(TmpDir):
    def test_packet_contains_all_sections(self):
        code = make_review_packet.main(["--base", "HEAD", "--goal", "自测", "--skip-tests",
                                        "--id", "9999", "--out-dir", str(self.tmp)])
        self.assertEqual(code, 0)
        text = (self.tmp / "9999.md").read_text(encoding="utf-8")
        for heading in ["改动目标", "完整 diff", "设定条目", "AGENTS.md", "审查清单", "设定红线", "测试结果", "输出格式"]:
            self.assertIn(heading, text)
        self.assertIn('"packet": "9999"', text)

    def test_touched_entries_includes_canon_text(self):
        text = make_review_packet.touched_entries('+ var t := data.rank_of("realm.tuifan")')
        self.assertIn("realm.tuifan", text)
        self.assertIn("总档 三.1 原文", text)

    def test_next_id_increments(self):
        (self.tmp / "0001.md").write_text("x")
        (self.tmp / "0007.md").write_text("x")
        self.assertEqual(make_review_packet.next_id(self.tmp), "0008")


if __name__ == "__main__":
    unittest.main()
