"""Synthetic tests: no game archive, sprite, texture, or ROM is needed."""
import json
from argparse import Namespace
from pathlib import Path
import tempfile
import unittest

import numpy as np

from ridge_avatar import FIELD_MODES, build, replace_actor
from ridge_rig import bake


def draw(actor, tex, vertex):
    return dict(actor=actor, tex=tex, vertex=vertex, stride=60,
                poses=1, start=vertex + 60, count=3)


def scene(path, chunks, data):
    path.mkdir()
    (path / "scene.json").write_text(json.dumps(dict(chunks=chunks, bytes=len(data))))
    (path / "scene.bin").write_bytes(data)
    (path / "t1.png").write_bytes(b"synthetic texture sentinel")


class RidgeTest(unittest.TestCase):
    def test_all_generated_modes(self):
        # Fake pedal positions only; no local base data is accessed here.
        pedals = {mode: np.repeat([[[100., 160., 30.], [-100., 160., 30.]]], 19, axis=0)
                  for mode in (1, 63)}
        for mode in [m for m in FIELD_MODES if m not in (191, 193)] + [410]:
            with self.subTest(mode=mode):
                chunk, binary, image, grips = bake(mode, pedals)
                self.assertEqual(len(grips), 19 if mode in (1, 2, 63) else 13)
                self.assertTrue(np.isfinite(grips).all())
                self.assertEqual(chunk["start"], chunk["stride"] * chunk["poses"])
                self.assertEqual(len(binary), chunk["start"] + 4 * chunk["count"])
                indices = np.frombuffer(binary, dtype="<u4", offset=chunk["start"])
                self.assertEqual(len(indices) % 3, 0)
                self.assertLess(indices.max(), chunk["stride"] // 20)
                self.assertEqual(image.size, (512, 512))
                self.assertEqual(image.mode, "RGB")

    def test_actor_splice_preserves_other_bytes(self):
        with tempfile.TemporaryDirectory() as work:
            base, new, out = (Path(work) / name for name in ("base", "new", "out"))
            source = b"A" * 72 + b"B" * 144 + b"C" * 72
            scene(base, [draw(1, 1, 0), draw(8, 2, 72), draw(8, 2, 144), draw(9, 3, 216)], source)
            scene(new, [draw(10, 1, 0)], b"R" * 72)
            replace_actor(base, out, new, 8, 2)
            self.assertEqual((out / "scene.bin").read_bytes(), b"A" * 72 + b"R" * 72 + b"C" * 72)
            self.assertEqual((base / "scene.bin").read_bytes(), source)
            result = json.loads((out / "scene.json").read_text())
            self.assertEqual(result["chunks"], [draw(1, 1, 0), draw(8, 2, 72), draw(9, 3, 144)])
            self.assertEqual((out / "t2.png").read_bytes(), (new / "t1.png").read_bytes())

    def test_existing_output_is_never_overwritten(self):
        with tempfile.TemporaryDirectory() as work:
            base, out = (Path(work) / name for name in ("base.dreampack", "existing.dreampack"))
            base.write_bytes(b"not a real archive")
            out.write_bytes(b"existing output")
            with self.assertRaisesRegex(ValueError, "new output"):
                build(Namespace(base=base, out=out, validator=None, sha256=None))
            self.assertEqual(out.read_bytes(), b"existing output")
            self.assertEqual(base.read_bytes(), b"not a real archive")

    def test_shared_texture_is_rejected(self):
        with tempfile.TemporaryDirectory() as work:
            base, new, out = (Path(work) / name for name in ("base", "new", "out"))
            scene(base, [draw(1, 2, 0), draw(8, 2, 72)], b"x" * 144)
            scene(new, [draw(10, 1, 0)], b"y" * 72)
            with self.assertRaisesRegex(ValueError, "shared"):
                replace_actor(base, out, new, 8, 2)
            self.assertFalse(out.exists())


if __name__ == "__main__":
    unittest.main()
