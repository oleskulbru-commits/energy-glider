"""Trace diffuse transfer over the exposed lake bed in background Blender (Godot Y up)."""
import sys
from pathlib import Path

from mathutils.bvhtree import BVHTree

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from bake_canyon_light import ground_cover
from bake_tower_light import solve, surfaces


def bake(folder, name):
    _, points, _, triangles, *_ = next(surfaces(folder, name))
    tree = BVHTree.FromPolygons(points.tolist(), triangles.tolist(), all_triangles=True)
    gauge = name.endswith("_gauge")
    if gauge:
        side, x0, z0, width, depth = 33, -4., -4., 8., 8.
    else:
        layout = (folder / (name + ".layout")).read_text().split()
        side = int(layout[0])
        x0, z0, width, depth = map(float, layout[1:])
    cover = ground_cover(tree, side, x0, z0, width, depth, .035)
    if not gauge:
        (folder / (name + ".cover")).write_bytes(cover)

    def boundary(origin, ray):
        if ray.y >= 0.:
            return 0, 1.
        distance = max(0., origin.y) / -ray.y
        x = origin.x + distance * ray.x
        z = origin.z + distance * ray.z
        u = (x - x0) / width
        v = (z - z0) / depth
        blocked = 0.
        if 0. <= u <= 1. and 0. <= v <= 1.:
            blocked = cover[round(v * (side - 1)) * side + round(u * (side - 1))] / 255.
        # Divide the actual hit points into three 120 degree sectors. The
        # worker rotates their sampling directions with each instance.
        channel = 1 if z >= abs(x) / 1.73205081 else (2 if x < 0. else 3)
        return channel, (1. - .94 * blocked) / (1. + .038 * distance)

    solve(folder, [name], False, 192, boundary=boundary)


if __name__ == "__main__":
    directory = Path(sys.argv[sys.argv.index("--") + 1])
    for path in sorted(directory.glob("salt_*.layout")):
        bake(directory, path.stem)
    for part in ("east_gauge", "west_gauge"):
        bake(directory, part)
