from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile
from xml.etree import ElementTree

from scripts.package_release import build, release_files


class ReleaseTest(unittest.TestCase):
    def setUp(self):
        temporary = TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name) / "QuestLoom"
        self.root.mkdir()
        self.manifest = self.root / "QuestLoom.toc"
        self.manifest.write_text("## Version: 1.2.3\nQuestLoom.lua\n", encoding="utf-8")
        (self.root / "QuestLoom.lua").write_text("return true\n", encoding="utf-8")
        (self.root / "README.md").write_text("Install instructions\n", encoding="utf-8")
        (self.root / "LICENSE").write_text("GPLv3\n", encoding="utf-8")

    def test_install_layout_and_exact_allowlist(self):
        for name in ("SavedVariables", "WTF", ".git"):
            private = self.root / name
            private.mkdir()
            (private / "QuestLoom.lua").write_text("not shipped", encoding="utf-8")
        (self.root / ".env").write_text("not shipped", encoding="utf-8")
        archive, digest = build(self.root, self.root / "dist")
        self.assertEqual(archive.name, "QuestLoom-1.2.3-forever.zip")
        with ZipFile(archive) as package:
            self.assertEqual(set(package.namelist()), {f"QuestLoom/{name}" for name in (
                "QuestLoom.lua", "QuestLoom.toc", "README.md", "LICENSE",
            )})
        self.assertEqual(build(self.root, self.root / "again")[1], digest)

    def test_bundled_icon_matches_the_manifest_and_source(self):
        source = Path(__file__).resolve().parents[1]
        archive, _ = build(source, self.root)
        with ZipFile(archive) as package:
            manifest = package.read("QuestLoom/QuestLoom.toc").decode("utf-8").splitlines()
            self.assertIn(r"## IconTexture: Interface\AddOns\QuestLoom\QuestLoom.png", manifest)
            self.assertEqual(package.read("QuestLoom/QuestLoom.png"), (source / "QuestLoom.png").read_bytes())
            self.assertEqual(package.read("QuestLoom/Strategy.tga"), (source / "Strategy.tga").read_bytes())
            mask = package.read("QuestLoom/RegionMask.tga")
            self.assertEqual(mask, (source / "RegionMask.tga").read_bytes())
            alpha = mask[21::4]
            self.assertEqual(alpha[64*128+64], 255)
            self.assertEqual(alpha[64*128+2], 0)
            self.assertEqual(alpha[123*128+64], 0)
            self.assertEqual(alpha[120*128+122], 0)
            self.assertTrue(0 < alpha[64*128+7] < 255)
            for color in ("Teal", "Green", "Gold", "Orange", "Red", "Pink", "Purple", "White"):
                self.assertEqual(len(package.read(f"QuestLoom/Area{color}.tga")), 18 + 8 * 8 * 4)

    def test_optional_header_map_binding(self):
        source = Path(__file__).resolve().parents[1]
        _, files = release_files(source)
        bindings = ElementTree.fromstring(files["Bindings.xml"])
        binding, = bindings.findall("Binding")
        self.assertEqual(binding.attrib, {"name": "QUESTLOOM_TOGGLE_HEADER_MAP", "category": "QuestLoom"})
        self.assertIn("QuestLoomTracker:ToggleHeaderMap()", binding.text)
        self.assertIn("BINDING_NAME_" + binding.attrib["name"], files["QuestTracker.lua"].decode())

    def test_reject_unsafe_or_invalid_region_mask(self):
        for name in ("../RegionMask.tga", "RegionMask.tga"):
            with self.subTest(name=name):
                (self.root / name).write_bytes(b"invalid")
                self.manifest.write_text(f"## Version: 1.2.3\n## X-RegionMask: {name}\nQuestLoom.lua\n")
                with self.assertRaises(ValueError):
                    release_files(self.root)

    def test_reject_unsafe_or_invalid_strategy_icon(self):
        for name in ("../Strategy.tga", "Strategy.tga"):
            with self.subTest(name=name):
                (self.root / name).write_bytes(b"invalid")
                self.manifest.write_text(f"## Version: 1.2.3\n## X-StrategyIcon: {name}\nQuestLoom.lua\n")
                with self.assertRaises(ValueError):
                    release_files(self.root)

    def test_reject_unsafe_or_invalid_quest_area_textures(self):
        for name in ("../AreaGold.tga", "AreaGold.tga"):
            with self.subTest(name=name):
                (self.root / name).write_bytes(b"invalid")
                self.manifest.write_text(f"## Version: 1.2.3\n## X-QuestAreaTextures: {name}\nQuestLoom.lua\n")
                with self.assertRaises(ValueError):
                    release_files(self.root)

    def test_sayings_companion_has_an_independent_install_layout(self):
        source = self.root
        companion_source = source.parent / "LoreAndDisorder"
        with self.assertRaisesRegex(ValueError, "Check out LoreAndDisorder next to QuestLoom"):
            release_files(source, "LoreAndDisorder")
        companion_source.mkdir()
        (companion_source / "LoreAndDisorder.toc").write_text(
            "## Version: 1.0.0\n## LoadOnDemand: 1\n## AllowAddOnTableAccess: 1\nDatabase.lua\nForeverEnUS.lua\n",
            encoding="utf-8",
        )
        for name in ("Database.lua", "ForeverEnUS.lua", "README.md"):
            (companion_source / name).write_text("Fixture\n", encoding="utf-8")
        (companion_source / "LICENSE").write_text("Companion license\n", encoding="utf-8")
        version, _ = release_files(source, "LoreAndDisorder")
        companion, digest = build(source, self.root, "LoreAndDisorder")
        self.assertEqual(companion.name, f"LoreAndDisorder-{version}-forever.zip")
        with ZipFile(companion) as package:
            self.assertEqual(set(package.namelist()), {f"LoreAndDisorder/{name}" for name in (
                "LoreAndDisorder.toc", "Database.lua", "ForeverEnUS.lua", "README.md", "LICENSE",
            )})
            manifest = package.read("LoreAndDisorder/LoreAndDisorder.toc").decode("utf-8").splitlines()
            self.assertIn("## LoadOnDemand: 1", manifest)
            self.assertIn("## AllowAddOnTableAccess: 1", manifest)
            self.assertEqual(package.read("LoreAndDisorder/LICENSE"), (companion_source / "LICENSE").read_bytes())
        self.assertEqual(build(source, self.root / "again", "LoreAndDisorder")[1], digest)

        main, _ = build(source, self.root)
        with ZipFile(main) as package:
            self.assertTrue(all(name.startswith("QuestLoom/") for name in package.namelist()))
            self.assertNotIn("QuestLoom/QuestSayings.lua", package.namelist())
            self.assertNotIn("QuestLoom/ForeverEnUS.lua", package.namelist())

    def test_bundled_icon_rejects_unsafe_paths_and_non_images(self):
        prefix = "## IconTexture: Interface\\AddOns\\QuestLoom\\"
        for name in ("../Private.png", "WTF\\Private.png", "QuestLoom.lua", "QuestLoom.png"):
            with self.subTest(name=name):
                self.manifest.write_text(f"## Version: 1.2.3\n{prefix}{name}\nQuestLoom.lua\n", encoding="utf-8")
                if name == "QuestLoom.png":
                    (self.root / name).write_bytes(b"invalid")
                with self.assertRaises(ValueError):
                    release_files(self.root)

    def test_manifest_rejects_non_addon_paths_and_duplicates(self):
        for entry in ("../Elsewhere.lua", "WTF/QuestLoom.lua", "QuestLoom.lua", "questloom.lua", ".env"):
            with self.subTest(entry=entry):
                self.manifest.write_text(f"## Version: 1.2.3\nQuestLoom.lua\n{entry}\n", encoding="utf-8")
                with self.assertRaises(ValueError):
                    release_files(self.root)

    def test_missing_license_and_symlink_fail_closed(self):
        license_file = self.root / "LICENSE"
        license_file.unlink()
        with self.assertRaisesRegex(ValueError, "LICENSE must be a regular file"):
            release_files(self.root)
        license_file.symlink_to(self.root / "README.md")
        with self.assertRaisesRegex(ValueError, "LICENSE must be a regular file"):
            release_files(self.root)

    def test_secret_is_rejected_without_echoing_it(self):
        credential = "g" + "hp_" + "X" * 36
        (self.root / "QuestLoom.lua").write_text(f'return "{credential}"\n', encoding="utf-8")
        with self.assertRaisesRegex(ValueError, r"QuestLoom\.lua:1: possible GitHub token") as error:
            release_files(self.root)
        self.assertNotIn(credential, str(error.exception))


if __name__ == "__main__":
    unittest.main()
