"""Diffuse transfer bake for procedural landmarks. Run via Blender in background.

Each probe stores two hemisphere visibilities and one diffuse reflection of
each source. Direct sun, time, exposure and the bed tint are applied in game.
A spatial field tolerates broken panels and variable vertex order across seeds.
"""
from math import cos, pi, sin, sqrt
from pathlib import Path
import struct
import time

from mathutils import Vector
from mathutils.bvhtree import BVHTree
import numpy as np


ROOT = Path(__file__).resolve().parents[2] / ".godot" / "remnant_bake"
# Probe spacing in metres. Long, shallow pans need more vertical samples.
SPACING = {
    "dome": (1.15, 1.1, 1.15),
    "utility": (0.54, 0.49, 0.54),
    "canyon": (2.25, 1.95, 2.0),
    "canyon_1": (0.95, 0.92, 0.92),
    "salt": (2.45, 0.87, 2.45),
}
SAMPLES = 24


def hemisphere():
    for i in range(SAMPLES):
        y = (i + 0.5) / SAMPLES
        r = sqrt(1.0 - y * y)
        phi = pi * (3.0 - sqrt(5.0)) * i
        yield Vector((r * cos(phi), y, r * sin(phi)))


def bake(path):
    started = time.monotonic()
    family = path.stem.split("_")[0]
    spacing = np.array(SPACING.get(path.stem, SPACING[family]))
    with path.open("rb") as src:
        nv, nt = struct.unpack("<II", src.read(8))
        points = np.fromfile(src, "<f4", nv * 3).reshape(-1, 3)
        faces = np.fromfile(src, "<i4", nt * 3).reshape(-1, 3)
        albedo = np.fromfile(src, "<f4", nt).clip(0.0, 0.85)
    tree = BVHTree.FromPolygons(points.tolist(), faces.tolist(), all_triangles=True)
    origin = points.min(axis=0) - spacing * 2
    size = np.ceil((points.max(axis=0) - origin) / spacing).astype(int) + 3
    # Native Godot texture order is X inside Y inside Z.
    cells = np.indices(tuple(size[::-1])).reshape(3, -1)[::-1].T
    probes = origin + cells * spacing
    count = len(probes)
    direct = np.empty((count, 2), np.float32)
    indirect = np.zeros_like(direct)
    distances = np.zeros((2, SAMPLES, count), np.float32)
    surfaces = np.zeros((2, SAMPLES, count), np.int32)
    cast = tree.ray_cast
    sky = list(hemisphere())
    rays = sky + [-d for d in sky]
    # Trace both hemispheres. Remember first intersections and later sample
    # incoming flux just outside each reflector, on the side facing the probe.
    for half in range(2):
        directions = rays[half * SAMPLES:(half + 1) * SAMPLES]
        reach = distances[half]
        surface = surfaces[half]
        for i, pos in enumerate(probes.tolist()):
            p = Vector(pos)
            for j, d in enumerate(directions):
                hit = cast(p, d)
                if hit[0] is not None:
                    reach[j, i] = hit[3]
                    surface[j, i] = hit[2]
        direct[:, half] = np.mean(reach == 0, axis=0)
    for half in range(2):
        reach = distances[half]
        surface = surfaces[half]
        for j, d in enumerate(rays[half * SAMPLES:(half + 1) * SAMPLES]):
            hit = reach[j] > 0
            step = np.array(d) / spacing
            distance = np.maximum(0, reach[j, hit] - 0.8 / np.linalg.norm(step))
            location = cells[hit] + distance[:, None] * step
            indices = np.ravel_multi_index(np.rint(location).astype(int).T[::-1], size[::-1], mode="clip")
            indirect[hit] += direct[indices] * albedo[surface[j, hit], None] / (2 * SAMPLES)
    # Threefold encoding leaves precision for dark recesses. Filter a small
    # part of the neighbouring flux to damp noise in the sparse grid.
    field = np.column_stack((direct, indirect * 3)).reshape((*size[::-1], 4))
    smooth = 0.64 * field
    for axis in range(3):
        for shift in [-1, 1]:
            # Clamp at the boundary so opposite ends cannot share lighting.
            indices = np.arange(field.shape[axis]) + shift
            smooth += 0.06 * np.take(field, indices, axis=axis, mode="clip")
    assert np.isfinite(smooth).all() and direct.min() < 0.85 and indirect.max() > 0
    with path.with_suffix(".volume").open("wb") as dst:
        dst.write(struct.pack("<3I6f", *size, *origin, *spacing))
        dst.write(np.rint(255 * smooth.clip(0, 1)).astype(np.uint8).tobytes())
    print(f"{path.stem}: {count:,} probes, {time.monotonic()-started:.1f}s", flush=True)


if __name__ == "__main__":
    meshes = sorted(ROOT.glob("*.meshbin"))
    if len(meshes) != 12:
        raise RuntimeError("Export all twelve remnant variants in Godot first")
    for mesh in meshes:
        bake(mesh)
