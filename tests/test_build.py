import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent


class BuildTest(unittest.TestCase):
    def test_installer_embeds_app(self):
        text = (ROOT / "install-Kaptur.sh").read_text(encoding="utf-8")
        body = text.split("<<'KAPTUR_EOF'\n", 1)[1].split("\nKAPTUR_EOF\n", 1)[0]
        self.assertEqual(body + "\n", (ROOT / "Kaptur").read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
