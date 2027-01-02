"""Fit two-bounce rock transfer in Blender. Coordinates use Godot's Y up."""
import math
import struct
import sys
from pathlib import Path

import numpy as np
from mathutils.bvhtree import BVHTree

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from bake_canyon_light import ground_cover
from bake_tower_light import solve, surfaces


def bed(origin, ray):
    if ray.y >= 0.:
        return 0, 1.
    distance = max(0., origin.y) / -ray.y
    return 1, .92 / (1. + .12 * distance)


def transfer(folder, part):
    data = np.fromfile(folder / (part + "-0.rgba"), np.uint8).reshape(-1, 4)
    return (data / 255.) ** 2


def sites(folder):
    # The worker changes the number of blocks, beds and vertices per seed.
    # Fit the same material coordinates it already generates: seam and slope.
    samples = []
    covers = []
    for i in range(4):
        name = f"site{i}"
        solve(folder, [name], False, 128, boundary=bed, store_visibility=True)
        _, points, normals, faces, *_ = next(surfaces(folder, name))
        tree = BVHTree.FromPolygons(points.tolist(), faces.tolist(), all_triangles=True)
        # +/-1.6 local units, in the 10 x 9 x 7 metre reference frame.
        mask = ground_cover(tree, 33, -16., -11.2, 32., 22.4, .10)
        covers.append(np.frombuffer(mask, np.uint8))
        tone = np.fromfile(folder / (name + ".tones"), "<f4").reshape(-1, 2)[:, 0]
        sample = np.c_[normals[:, 1], tone, points[:, 1] / 9., transfer(folder, name)]
        samples.append(sample[points[:, 1] > 0.])
    for i in range(2):
        mean = np.mean(covers[2*i:2*i+2], axis=0)
        np.rint(mean).astype(np.uint8).tofile(folder / f"site{i}.cover")
    data = np.vstack(samples)
    rows = []
    # A cap above its neighbours receives much more sky than an identical
    # slab wedged in a pile. Keep separate fits at the crown and the foot.
    for height in (.75, 0.):
        for tone in (.40, 1.04):
            for slope in (-.72, 0., .90):
                delta = (data[:, :3] - (slope, tone, height)) / (.23, .14, .20)
                weights = np.exp(-.5 * (delta ** 2).sum(axis=1))
                rows.append(np.average(data[:, 3:], axis=0, weights=weights))
    np.asarray(rows, "<f4").tofile(folder / "formations.vec4")
    print("Formation transfer", np.round(rows, 3), flush=True)


def plates(folder):
    # A representative broken plate in metres, from the cap down past
    # the first undercut and terrace to the lower beds. Trace each row
    # against its neighbours. A second bank closes the sky across the cut.
    profile = [(-26, 0), (-2.3, 0), (-.61, .08), (0., .34), (-1.04, 2.45),
               (-.31, 3.76), (-1.82, 8.8), (-1.1, 11.), (-3.6, 21.), (-6., 86.)]
    cols = 97
    points, faces = [], []
    for row, (offset, depth) in enumerate(profile):
        for col in range(cols):
            x = (col - cols // 2) * 1.6
            z = offset + .64 * math.sin(x*.29) + .23 * math.cos(x*.57 + row)
            y = -depth + .11 * math.sin(x*.8) + .06 * math.cos(x*.63 + row)
            if row and col:
                k = len(points)
                faces.extend(((k-cols-1, k-1, k), (k-cols-1, k, k-cols)))
            points.append((x, y, z))
    points = np.asarray(points, "<f4").reshape(-1, cols, 3)
    normals = np.cross(np.gradient(points, axis=0), np.gradient(points, axis=1))
    # Match the playable mesh's split normals at the shoulder, rolled lip,
    # recessed seam and projecting shelf instead of averaging through them.
    for row, rise in enumerate((.27, .61, -.22, .26), start=2):
        normals[row, :, 1] = rise * np.linalg.norm(normals[row, :, (0, 2)], axis=0)
    normals /= np.linalg.norm(normals, axis=2, keepdims=True)
    count = len(profile) * cols
    with (folder / "bank.bin").open("wb") as stream:
        stream.write(b"Sandstone\n")
        stream.write(struct.pack("<II", count, len(faces)*3))
        points.tofile(stream)
        normals.tofile(stream)
        np.tile(np.array([.37, .28, .24, 1.], "<f4"), (count, 1)).tofile(stream)
        np.asarray(faces, "<i4").tofile(stream)

    def opposite(origin, ray):
        if ray.z > 0.:
            height = origin.y + (width - origin.z) * ray.y / ray.z
            if height < 0.:
                return 2, .86 * math.exp(.077 * height)
        return (0, 1.) if ray.y > 0. else (1, 0.)

    profiles = []
    for width in (9., 27.):
        solve(folder, ["bank"], False, 384, boundary=opposite, store_visibility=True)
        rows = transfer(folder, "bank").reshape(-1, cols, 4)
        profiles.append(rows[1:7, 16:-16].mean(axis=1))
    mean = np.mean(profiles, axis=0)
    mean.astype("<f4").tofile(folder / "plates.vec4")
    print("Plate transfer", np.round(mean, 3), flush=True)


def main(folder):
    for i in range(11):
        solve(folder, [f"chip{i}"], False, 192, boundary=bed, store_visibility=True)
    sites(folder)
    plates(folder)


if __name__ == "__main__":
    main(Path(sys.argv[sys.argv.index("--") + 1]))
