"""Bake the two independent waterworks over a salt bed in background Blender."""
import struct
import sys
from pathlib import Path

import numpy as np
from mathutils import Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from bake_tower_light import solve


def soften(values, radius):
    # Two separable box passes give a soft penumbra in linear time.
    for axis in (0, 1, 0, 1):
        v = np.moveaxis(values, axis, 0)
        sums = np.pad(v, ((radius + 1, radius), (0, 0))).cumsum(axis=0)
        span = 2 * radius + 1
        values = np.moveaxis((sums[span:] - sums[:-span]) / span, 0, axis)
    return values


class SaltBed:
    def __init__(self, folder, part):
        self.path = folder / part
        self.width, self.height, self.density, self.x, self.z = struct.unpack(
            "<IIfff", self.path.with_suffix(".grid").read_bytes())

    @staticmethod
    def sample_positions(xyz, normals, faces):
        # The ends of long struts often sit *inside* their mounting collars.
        # Sample towards the visible span in the tangent plane, keeping hard
        # edges separate and small fittings at their authored positions.
        centers = xyz[faces].mean(axis=1)
        delta = np.zeros_like(xyz)
        for corner in faces.T:
            np.add.at(delta, corner, centers - xyz[corner])
        delta /= np.bincount(faces.ravel(), minlength=len(xyz)).clip(1)[:, None]
        delta -= normals * (delta * normals).sum(axis=1, keepdims=True)
        length = np.linalg.norm(delta, axis=1, keepdims=True)
        inset = (.47 * (length - .12)).clip(0., 1.35)
        return xyz + delta * (inset / length.clip(.001))

    def project(self, tree, normals, faces):
        # Project the actual assembly, including the broken intake and ramp.
        # The first upward exit from a closed solid is a buried foundation.
        up = Vector((0., 1., 0.))
        heights = np.full((self.height, self.width), 100.)
        top = normals[faces, 1].mean(axis=1) > 0.
        for row in range(self.height):
            z = self.z + (row + .5 - self.height * .5) / self.density
            for col in range(self.width):
                x = self.x + (col + .5 - self.width * .5) / self.density
                hit, _, face, _ = tree.ray_cast(Vector((x, .02, z)), up)
                if hit is not None:
                    heights[row, col] = 0. if top[face] else hit.y

        def blur(scale, radius):
            return soften(np.exp(-heights / scale), round(radius * self.density))

        feet = blur(.12, .12)
        footings = blur(.45, .44)
        cover = blur(6.5, 1.85)
        shade = .60 * feet + .48 * footings + .51 * cover
        # Only the tightest band touches steel. Let bare crust and light
        # through the missing sections of the walkway.
        salt = 1.75 * (blur(.16, .83) - .58 * feet)
        data = np.stack((shade, salt), axis=2)
        self.path.with_suffix(".bed").write_bytes(np.rint(data.clip(0., 1.) * 255.).astype('u1').tobytes())
        self.open = (1. - .95 * cover - .44 * footings).clip(.09, 1.).tolist()

    def exposure(self, p):
        x = int((p.x - self.x) * self.density + self.width * .5)
        y = int((p.z - self.z) * self.density + self.height * .5)
        if 0 <= x < self.width and 0 <= y < self.height:
            return self.open[y][x]
        return 1.


if __name__ == "__main__":
    folder = Path(sys.argv[sys.argv.index("--") + 1])
    for part in ("pump_station", "broken_pier"):
        solve(folder, [part], False, 144, SaltBed(folder, part))
