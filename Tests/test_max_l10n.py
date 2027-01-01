"""Extra translations stay outside the upstream table when a maintainer runs l10n.py update."""
import importlib.util
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch


class MaxTranslations(unittest.TestCase):
    def test_update_skips_keys_already_translated_in_either_table(self):
        script = Path(__file__).resolve().parents[1] / "scripts/l10n.py"
        spec = importlib.util.spec_from_file_location("l10n", script)
        l10n = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(l10n)
        with tempfile.TemporaryDirectory() as root:
            l10n.L10N = root
            folder = Path(root) / "fr.lproj"
            folder.mkdir()
            local = folder / "Localizable.strings"
            local.write_text('"Open" = "Ouvrir";\n', encoding="utf-8")
            extra = folder / "Max.strings"
            extra.write_text('"Search" = "Rechercher";\n', encoding="utf-8")
            self.assertEqual(l10n.translated_keys("fr"), {"Open", "Search"})
            keys = {text: l10n.Key(text, "tr") for text in ("Open", "Search", "Close")}
            for key in keys.values():
                key.places.append("Settings.swift")
            with patch.object(l10n, "keys", return_value=keys):
                l10n.update("fr")
            updated = local.read_text(encoding="utf-8")
            self.assertEqual(updated.count('"Open"'), 1)
            self.assertNotIn('"Search"', updated)
            self.assertIn('"Close"', updated)
            self.assertEqual(extra.read_text(encoding="utf-8"), '"Search" = "Rechercher";\n')
