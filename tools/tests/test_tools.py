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
import font_charset  # noqa: E402
import import_art_batch  # noqa: E402
import make_review_packet  # noqa: E402
from artlib import hex_to_rgb, load_art_manifest, load_palette, parent_id, pending_ids, world_entries  # noqa: E402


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


class FontCharsetTest(unittest.TestCase):
    def test_only_displayed_strings_count(self):
        src = 'var a := "灵#机"  # 注释"不算"\npush_error("日志")\nx("""多\n行""", \'引\\\'号\')\n'
        self.assertEqual(font_charset.han_of(font_charset.gd_strings(src)), set("灵机多行引号"))
        self.assertEqual(font_charset.json_strings({"note": "说明", "options": {"a": ["澄明", 3]}}), ["澄明"])

    def test_merge_appends_without_reordering(self):
        self.assertEqual(font_charset.merged("丙甲", list("甲乙丙乙丁")), "丙甲乙丁")

    def test_committed_lists_have_no_duplicates(self):
        for p in font_charset.FONTS.glob("charset-*.txt"):
            chars = font_charset.read_list(p)
            self.assertTrue(chars)
            self.assertEqual(len(chars), len(set(chars)), p.name)


class PlayerPartsTest(unittest.TestCase):
    def test_hongling_parts_match_generator_and_approved_sample(self):
        import gen_player_parts
        src = ROOT / "assets" / "source"
        for name in gen_player_parts.ANIMS:
            built = gen_player_parts.build(name, Image.open(src / f"char.player.{name}.png"))
            self.assertEqual(built.tobytes(), Image.open(src / f"char.player.{name}@parts.png").convert("RGBA").tobytes(), name)
        approved = Image.open(ROOT / "docs/art/batch-04/M0-r2/char.player.idle@parts.png").convert("RGBA")
        self.assertEqual(approved.tobytes(), Image.open(src / "char.player.idle@parts.png").convert("RGBA").tobytes())

    def test_ramps(self):
        doc = json.loads(check_assets.RAMPS.read_text(encoding="utf-8"))
        self.assertEqual(check_assets.check_ramps(doc), [])
        doc["ramps"]["cloth"]["celadon"] = ["#3fa596", "#8ce0c8"]
        self.assertGreaterEqual(len(check_assets.check_ramps(doc)), 2)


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
        return check_assets.check_file(p, self.entries, self.manifest, pending=pending_ids()).problems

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


class ArtV12Test(TmpDir):
    """STYLE v1.2（第三批）：扩展字段、24×24 图标、大图案、世界物件、生灵色组与待建 id。"""

    def setUp(self):
        super().setUp()
        self.entries = world_entries()
        self.manifest = load_art_manifest()
        self.pending = pending_ids()
        colors = {c["name"]: hex_to_rgb(c["hex"]) for c in load_palette()}
        self.sand = colors["浅砂"] + (255,)

    def problems(self, p: Path, manifest=None) -> list[str]:
        return check_assets.check_file(p, self.entries, self.manifest if manifest is None else manifest,
                                       pending=self.pending).problems

    def png(self, name, size, color=None) -> Path:
        p = self.tmp / name
        Image.new("RGBA", size, color or self.sand).save(p)
        return p

    def spec(self, **kw) -> dict:
        d = {"size": [64, 16], "frame": [16, 16], "cols": 4, "count": 4, "fps": 8, "loop": True}
        d.update(kw)
        return d

    def ext(self, **kw) -> list[str]:
        return check_assets._check_extended(self.spec(**kw))

    def test_parent_id_suffixes(self):
        self.assertEqual(parent_id("tile.dimai_seal_rock@macro3"), "tile.dimai_seal_rock")
        self.assertEqual(parent_id("creature.m01_chiji.charge"), "creature.m01_chiji")
        self.assertEqual(parent_id("item.lingshi.low"), "item.lingshi.low")

    def test_item_icon_24_from_draft_data(self):
        self.assertEqual(self.problems(self.png("item.weathered_sand.png", (24, 24))), [])
        self.assertTrue(any("尺寸" in m for m in self.problems(self.png("item.weathered_sand.png", (20, 20)))))

    def test_extended_fields_ok(self):
        self.assertEqual(self.ext(loop_range=[0, 1], finish_range=[2, 3], frame_hold=[1, 2, 1, 1], hold_last=True,
                                  hands_px=[16, 0], hurtbox_px=[0, 0, 16, 16], event_frame=3, order=list("abcd")), [])

    def test_extended_fields_bad(self):
        self.assertTrue(self.ext(loop_range=[2, 4]))
        self.assertTrue(self.ext(loop_range=[0, 2], finish_range=[1, 3]))
        # 审查 0030 F1：区间格式错时报错而不是崩溃
        self.assertTrue(self.ext(loop_range=[], finish_range=[1, 3]))
        self.assertTrue(self.ext(loop_range=[0, 1], finish_range="x"))
        self.assertTrue(self.ext(frame_hold=[1, 1, 1]))
        self.assertTrue(self.ext(frame_hold=[1, 0, 1, 1]))
        self.assertTrue(self.ext(hands_px=[17, 0]))
        self.assertTrue(self.ext(hurtbox_px=[8, 0, 9, 16]))
        self.assertTrue(self.ext(event_frame=4))
        self.assertTrue(self.ext(rows=2, frames_per_row=3))
        self.assertTrue(self.ext(variants=["a", "b", "c"], frames_per_variant=2))
        self.assertTrue(self.ext(order=["a", "a", "b", "c"]))
        self.assertTrue(self.ext(slice_px=[8, 8, 8, 8]))
        self.assertTrue(any("未知" in m for m in self.ext(frame_holds=[1, 1, 1, 1])))
        self.assertEqual(self.ext(hurtbox_px=[0, 0, 0, 0]), [])   # 全 0 = 无受击盒

    def test_macro_size_and_seam(self):
        src = ROOT / "assets/source/tile.dimai_seal_rock@macro2.png"
        p = self.tmp / src.name
        shutil.copy(src, p)
        shutil.copy(ROOT / "assets/source/tile.dimai_seal_rock.png", self.tmp / "tile.dimai_seal_rock.png")
        self.assertEqual(self.problems(p), [])
        bad = Image.open(src).convert("RGBA")
        bad.putpixel((31, 8), self.sand)
        bad.save(p)
        self.assertTrue(any("接不上" in m for m in self.problems(p)))
        m = dict(self.manifest)
        m["tile.dimai_seal_rock@macro2"] = self.spec(size=[64, 16])
        self.assertTrue(any("大图案" in x for x in self.problems(self.png("tile.dimai_seal_rock@macro2.png", (64, 16)), m)))

    def test_blend_and_corner_overlays(self):
        self.assertEqual(parent_id("tile.red_shale@blend"), "tile.red_shale")
        for name in ("tile.weathered_sand@blend", "tile.red_shale@blend", "tile.dense_basalt@corner"):
            self.assertEqual(self.problems(ROOT / f"assets/source/{name}.png"), [], name)
        src = ROOT / "assets/source/tile.red_shale@blend.png"
        for xy, word in (((5, 0), "上沿"), ((5, 15), "下沿"), ((0, 14), "两端")):
            bad = Image.open(src).convert("RGBA")
            bad.putpixel(xy, (0, 0, 0, 0) if word == "上沿" else bad.getpixel((0, 0)))
            bad.save(self.tmp / src.name)
            self.assertTrue(any(word in m for m in self.problems(self.tmp / src.name)), word)
        self.assertTrue(any("登记" in m for m in self.problems(src, {})))

    def test_world_object_tile_borrows_item(self):
        self.assertEqual(self.problems(ROOT / "assets/source/tile.rock_chest.png"), [])
        m = dict(self.manifest)
        m["tile.nope_chest"] = m["tile.rock_chest"]
        self.assertTrue(any("world-data" in x for x in self.problems(self.png("tile.nope_chest.png", (64, 16)), m)))

    def test_creature_needs_pending_or_data_id_and_registration(self):
        self.assertEqual(self.problems(ROOT / "assets/source/creature.m01_chiji.idle.png"), [])
        m = dict(self.manifest)
        m["creature.m99_nope.idle"] = m["creature.m01_chiji.idle"]
        self.assertTrue(any("world-data" in x for x in self.problems(self.png("creature.m99_nope.idle.png", (192, 32)), m)))
        self.assertTrue(any("没有登记" in x for x in self.problems(self.png("creature.m01_chiji.swim.png", (48, 32)))))

    def test_creature_group_only_opens_listed_terrain_colors(self):
        doc = json.loads((ROOT / "art/palette.json").read_text(encoding="utf-8"))
        listed = {c["hex"] for c in doc["groups"]["creature"]["colors"]}
        terrain = {c["hex"] for c in doc["groups"]["terrain"]["colors"]}
        self.assertTrue(listed <= terrain)
        other = next(h for h in sorted(terrain - listed))
        m = dict(self.manifest)
        m["creature.m01_chiji.idle"] = {"size": [48, 32], "frame": [48, 32], "cols": 1, "count": 1, "fps": 0, "loop": False}
        ok = self.png("creature.m01_chiji.idle.png", (48, 32), hex_to_rgb(sorted(listed)[0]) + (255,))
        self.assertEqual(self.problems(ok, m), [])
        bad = self.png("creature.m01_chiji.idle.png", (48, 32), hex_to_rgb(other) + (255,))
        self.assertTrue(any("调色板" in x for x in self.problems(bad, m)))
        fx = self.png("fx.water_spike.png", (64, 8), hex_to_rgb(sorted(listed)[0]) + (255,))
        self.assertTrue(any("调色板" in x for x in self.problems(fx)))

    def test_intentional_empty_frame_only_where_listed(self):
        self.assertEqual(self.problems(ROOT / "assets/source/ui.realm_ring_fill.png"), [])
        m = dict(self.manifest)
        m["ui.cursor"] = self.spec()
        img = Image.new("RGBA", (64, 16), self.sand)
        img.paste((0, 0, 0, 0), (0, 0, 16, 16))
        p = self.tmp / "ui.cursor.png"
        img.save(p)
        self.assertTrue(any("空白" in x for x in self.problems(p, m)))


class PlayerPartsTest(TmpDir):
    """换色分层图与月白衣装。"""

    def _write(self, name: str, size, color) -> Path:
        p = self.tmp / name
        Image.new("RGBA", size, color).save(p)
        return p

    def test_parts_must_match_art(self):
        self._write("char.a.idle.png", (4, 4), (12, 12, 24, 255))
        good = self._write("char.a.idle@parts.png", (4, 4), (0, 0, 0, 255))
        self.assertEqual(check_assets.check_file(good, {}, {}).problems, [])
        for size, color in (((4, 5), (0, 0, 0, 255)), ((4, 4), (0, 0, 0, 0)), ((4, 4), (1, 0, 0, 255))):
            self._write("char.a.idle@parts.png", size, color)
            self.assertTrue(check_assets.check_file(good, {}, {}).problems)

    def test_parts_need_art(self):
        lone = self._write("char.b.idle@parts.png", (4, 4), (0, 0, 0, 255))
        self.assertTrue(check_assets.check_file(lone, {}, {}).problems)

    def test_yuebai_keeps_face_and_feet(self):
        """月白每一帧的脸与红绫逐像素相同；站立与跑步的脚底行也相同，跑动才不打滑。"""
        from tools import gen_player_yuebai as gen
        for name in gen.ROBE:
            old = Image.open(gen.SOURCE / f"char.player.{name}.png").convert("RGBA")
            new = Image.open(gen.SOURCE / f"char.player_yuebai.{name}.png").convert("RGBA")
            self.assertEqual(old.size, new.size)
            for i in range(old.width // gen.SIZE):
                box = (i * gen.SIZE, 0, (i + 1) * gen.SIZE, gen.SIZE)
                a, b = old.crop(box), new.crop(box)
                for p in gen.Base(a).face:
                    self.assertEqual(a.getpixel(p), b.getpixel(p), f"{name} 第 {i} 帧的脸")
                if name in ("idle", "walk", "run", "turn", "cast", "lift", "guard", "hurt"):
                    row = (0, 53, gen.SIZE, gen.SIZE)
                    self.assertEqual(a.crop(row).tobytes(), b.crop(row).tobytes(), f"{name} 第 {i} 帧的脚")

    def test_yuebai_files_match_generator(self):
        from tools import gen_player_yuebai as gen
        for image, suffix in zip(gen.build("idle"), ("", "@parts")):
            saved = Image.open(gen.SOURCE / f"char.player_yuebai.idle{suffix}.png")
            self.assertEqual(saved.tobytes(), image.tobytes())


class ImportArtBatchTest(TmpDir):
    def run_import(self, batch: dict, existing: dict) -> tuple[int, dict]:
        man = self.tmp / "manifest.json"
        man.write_text(json.dumps({"version": 1, "assets": existing}), encoding="utf-8")
        b = self.write("batch.json", json.dumps(batch))
        code = import_art_batch.main([str(b), "--manifest", str(man)])
        return code, json.loads(man.read_text(encoding="utf-8"))["assets"]

    def test_keeps_extended_fields_and_old_entries(self):
        spec = {"size": [16, 16], "frame": [16, 16], "cols": 1, "count": 1, "fps": 0, "loop": False,
                "frame_hold": [2], "hurtbox_px": [0, 0, 4, 4], "colors": ["#000000"]}
        code, assets = self.run_import({"fx.new": spec}, {"fx.old": {"size": [1, 1]}})
        self.assertEqual(code, 0)
        self.assertEqual(assets["fx.old"], {"size": [1, 1]})
        self.assertEqual(assets["fx.new"]["frame_hold"], [2])
        self.assertEqual(assets["fx.new"]["hurtbox_px"], [0, 0, 4, 4])
        self.assertNotIn("colors", assets["fx.new"])

    def test_unknown_field_refused(self):
        code, assets = self.run_import({"fx.new": {"size": [1, 1], "mystery": 1}}, {})
        self.assertEqual(code, 1)
        self.assertNotIn("fx.new", assets)

    def test_real_batch03_round_trips(self):
        # 后来重画的素材以新的交付清单为准（按先后顺序覆盖），其余仍须与第三批一致
        specs: dict = {}
        for batch in ["docs/art/batch-03/manifest.json", "docs/art/run-v2/manifest.json"]:
            specs.update(json.loads((ROOT / batch).read_text(encoding="utf-8")))
        assets = load_art_manifest()
        for aid, spec in specs.items():
            self.assertEqual(assets[aid], import_art_batch.entry_of(spec), aid)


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
