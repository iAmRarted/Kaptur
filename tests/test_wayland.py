import importlib.machinery
import importlib.util
import pathlib
import sys
import unittest
from unittest import mock

sys.dont_write_bytecode = True
ROOT = pathlib.Path(__file__).resolve().parent.parent
loader = importlib.machinery.SourceFileLoader("kaptur", str(ROOT / "Kaptur"))
kaptur = importlib.util.module_from_spec(importlib.util.spec_from_loader("kaptur", loader))
loader.exec_module(kaptur)


GdkPixbuf = kaptur.GdkPixbuf
import cairo  # noqa: E402
kaptur.cairo = cairo


def frozen():
    """Monitor azul a 1.25 y, a su derecha, uno rojo a 1 con un píxel verde en (10, 20)."""
    shots = []
    for x, w, h, scale, rgb in ((0, 2048, 1152, 1.25, (0, 0, 1)), (2048, 1920, 1080, 1, (1, 0, 0))):
        surf = cairo.ImageSurface(cairo.FORMAT_RGB24, round(w * scale), round(h * scale))
        cr = cairo.Context(surf)
        cr.set_source_rgb(*rgb)
        cr.paint()
        if x:
            cr.set_source_rgb(0, 1, 0)
            cr.rectangle(10, 20, 1, 1)
            cr.fill()
        surf.flush()
        shots.append(kaptur.Shot(x, 0, w, h, scale, surf))
    return kaptur.Frozen(shots)


def size(pix):
    return pix.get_width(), pix.get_height()


class SelectionTest(unittest.TestCase):
    def test_drag_in_any_direction(self):
        self.assertEqual(kaptur.norm_rect(50, 60, 10, 20), (10, 20, 40, 40))

    def test_topmost_window_wins(self):
        wins = [(0, 0, 100, 100), (50, 50, 100, 100)]
        self.assertEqual(kaptur.window_at(wins, 60, 60), wins[1])
        self.assertEqual(kaptur.window_at(wins, 10, 10), wins[0])
        self.assertIsNone(kaptur.window_at(wins, 500, 500))


class FrozenTest(unittest.TestCase):
    def test_monitor_at_native_resolution(self):
        f = frozen()
        self.assertEqual(size(f.crop((0, 0, 2048, 1152))), (2560, 1440))
        second = f.crop((2048, 0, 1920, 1080))
        self.assertEqual(size(second), (1920, 1080))
        self.assertEqual(second.get_pixels()[:3], b"\xff\x00\x00")

    def test_window_partly_off_screen(self):
        self.assertEqual(size(frozen().crop((-100, -50, 300, 150))), (250, 125))

    def test_across_monitors_uses_sharpest(self):
        pix = frozen().crop((1948, 0, 200, 100))
        self.assertEqual(size(pix), (250, 125))
        self.assertEqual(pix.get_pixels()[:3], b"\x00\x00\xff")
        self.assertEqual(pix.get_pixels()[249 * 3:750], b"\xff\x00\x00")

    def test_free_shape_is_transparent_outside(self):
        pix = frozen().crop((2100, 100, 100, 100), [(2100, 100), (2200, 100), (2100, 200)])
        self.assertEqual(size(pix), (100, 100))
        data, row = pix.get_pixels(), pix.get_rowstride()
        self.assertEqual(data[10 * row + 10 * 4 + 3], 255)
        self.assertEqual(data[90 * row + 90 * 4 + 3], 0)


def pixel(pix, x, y):
    i = y * pix.get_rowstride() + x * pix.get_n_channels()
    return tuple(pix.get_pixels()[i:i + 3])


class NotesTest(unittest.TestCase):
    def test_size_label_matches_capture(self):
        f = frozen()
        for rect in ((0, 0, 333, 77), (1948, 0, 200, 100), (2100, 5, 31, 9), (-100, -50, 300, 150)):
            self.assertEqual(f.pixels(f.clip(rect))[:2], size(f.crop(rect)))

    def test_note_lands_in_place_at_monitor_scale(self):
        note = kaptur.Note("rect", "#FFFFFF", [(120, 120), (160, 160)])
        pix = frozen().crop((100, 100, 100, 100), None, [note])
        self.assertEqual(size(pix), (125, 125))
        self.assertEqual(pixel(pix, 25, 50), (255, 255, 255))
        self.assertEqual(pixel(pix, 50, 50), (0, 0, 255))

    def test_every_tool_draws(self):
        for _tip, tool, _icon in kaptur.TOOLS:
            tile = frozen().mosaic((2050, 15, 32, 32)) if tool == "pixel" else None
            note = kaptur.Note(tool, "#FFFFFF", [(2050, 15), (2082, 47)], "ñ", tile)
            f = frozen()
            self.assertNotEqual(f.crop((2048, 0, 100, 100), None, [note]).get_pixels(),
                                f.crop((2048, 0, 100, 100)).get_pixels(), tool)

    def test_pixelate_hides_the_original(self):
        f = frozen()
        rect = (2048, 10, 40, 40)  # contiene el píxel verde de (10, 20)
        note = kaptur.Note("pixel", "#000000", [(2048, 10), (2088, 50)], "", f.mosaic(rect))
        pix = f.crop(rect, None, [note])
        self.assertLess(max(pixel(pix, x, y)[1] for x in range(40) for y in range(40)), 10)


class QrTest(unittest.TestCase):
    def test_any_encoding(self):
        for raw in ("Año ñandú".encode(), "Año ñandú".encode("latin-1")):
            done = mock.Mock(stdout=raw + b"\n")
            with mock.patch.object(kaptur.subprocess, "run", return_value=done):
                self.assertEqual(kaptur.read_qr("x.png"), "Año ñandú")


class ColorTest(unittest.TestCase):
    def test_exact_pixel(self):
        f = frozen()
        self.assertEqual(f.pixel(2048 + 10.4, 20.9)[1:], (10, 20, (0, 255, 0)))
        self.assertEqual(f.pixel(2048 + 11, 20)[3], (255, 0, 0))
        self.assertEqual(f.pixel(2047.9, 1151.9)[1:], (2559, 1439, (0, 0, 255)))
        self.assertIsNone(f.pixel(3000, 1100))

    def test_formats(self):
        self.assertEqual(kaptur.color_text((255, 128, 0), "hex"), "#FF8000")
        self.assertEqual(kaptur.color_text((255, 128, 0), "rgb"), "rgb(255, 128, 0)")
        self.assertEqual(kaptur.color_text((255, 128, 0), "hsl"), "hsl(30, 100%, 50%)")

    def test_loupe_stays_on_monitor(self):
        geo = (2048, 0, 1920, 1080)
        for x, y in ((2050, 5), (3960, 1075)):
            lx, ly, w, h = kaptur.loupe_rect(x, y, geo)
            self.assertTrue(2048 <= lx and lx + w <= 3968 and 0 <= ly and ly + h <= 1080)


if __name__ == "__main__":
    unittest.main()
