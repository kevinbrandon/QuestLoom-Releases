import unittest
from pathlib import Path
from scripts.build_guild_talents import CLASSES, compile_tree


class GuildSchema(unittest.TestCase):
    def test_catalog(self):
        self.assertEqual(len(CLASSES), 9)
        node = dict(maxPoints=5, definitionId=1, spellId=2, location=dict(rowIdx=0, colIdx=1))
        self.assertEqual(compile_tree(dict(talents=[node])), [(0, 1, 5, 0, 1, 2)])
        with self.assertRaises(ValueError):
            compile_tree(dict(talents=[node, node]))

    def test_no_dedicated_access(self):
        root = Path(__file__).resolve().parents[1]
        for name in (root / "QuestLoom.toc").read_text().splitlines():
            if name.endswith(".lua"):
                self.assertNotRegex((root / name).read_text(), r"GuildRosterSet|[Oo]fficerNote|[Mm]emberNote|[Pp]ublicNote|GuildInfoText|GuildNoteCodec|GuildPublisher|GuildDualCodec")
