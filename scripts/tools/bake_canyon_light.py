"""Trace canyon roofs, cliff kits and spire cores in Blender using Godot's Y-up coordinates."""
import math
import sys
from pathlib import Path

from mathutils import Vector
from mathutils.bvhtree import BVHTree

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from bake_tower_light import solve, surfaces

FLOOR = 8.0


def ground_cover(tree, side, x0, z0, width, depth, height, samples=256):
    # Cosine-weighted visibility from a horizontal receiver. Sample the
    # sculpted roof, including overhanging beds beyond the nominal sweep.
    rays = []
    for i in range(samples):
        u = (i + .5) / samples
        angle = i * 2.39996323
        rays.append(Vector((math.sqrt(u) * math.cos(angle), math.sqrt(1. - u),
                            math.sqrt(u) * math.sin(angle))))
    cover = bytearray()
    for row in range(side):
        z = z0 + depth * row / (side - 1)
        for col in range(side):
            x = x0 + width * col / (side - 1)
            y = height if isinstance(height, float) else height[row * side + col]
            p = Vector((x, y, z))
            blocked = sum(tree.ray_cast(p, ray)[0] is not None for ray in rays)
            cover.append(round(255 * blocked / len(rays)))
    return cover


def bake(folder, part):
    side, length, radius, soffit = (folder / (part + ".layout")).read_text().split()
    side, length, radius, soffit = int(side), float(length), float(radius), float(soffit)
    _, points, _, triangles, *_ = next(surfaces(folder, part))
    tree = BVHTree.FromPolygons(points.tolist(), triangles.tolist(), all_triangles=True)
    cover = ground_cover(tree, side, -length, -radius, 2 * length, 2 * radius, FLOOR)
    (folder / (part + ".cover")).write_bytes(cover)

    # Approximate the bank at the first steep terrace above the wash.
    bank = radius - (34. if part == "shelf" else 46.)
    rim = soffit + 38.

    def boundary(origin, ray):
        # Channels are open sky, west and east floor, and diffuse rock.
        # Reject the buried ends. A ray through the wash can still see the sky.
        floor_t = (origin.y - FLOOR) / -ray.y if ray.y < 0. else math.inf
        bank_t = (math.copysign(bank, ray.z) - origin.z) / ray.z if ray.z else math.inf
        if bank_t < floor_t and origin.y + bank_t * ray.y < rim:
            if bank_t < 0.:
                return 3, 0.
            height = origin.y + bank_t * ray.y
            exposed = min(1., abs(origin.x + bank_t * ray.x) / (.68 * length))
            return 3, (.12 + .6 * exposed ** 2 + .18 * max(0., height / rim)) / (1. + .006 * bank_t)
        if ray.y >= 0.:
            return 0, 1.
        if floor_t <= 0.:
            return 3, 0.
        floor = origin + ray * floor_t
        blocked = 0.
        if abs(floor.x) < length and abs(floor.z) < radius:
            x = round((floor.x / length + 1.) * .5 * (side - 1))
            z = round((floor.z / radius + 1.) * .5 * (side - 1))
            blocked = cover[z * side + x] / 255.
        return (1 if floor.x < 0. else 2), (1. - .96 * blocked) ** 1.65 / (1. + .005 * floor_t)

    solve(folder, [part], False, 192, boundary=boundary)


def bake_crossing(folder, part):
    """Trace the diagonal span over its actual sloping abutments and lower wash."""
    import numpy as np

    side, width, depth = (folder / (part + ".layout")).read_text().split()
    side, width, depth = int(side), float(width), float(depth)
    height = np.fromfile(folder / (part + ".bed"), "<f4")
    _, points, _, triangles, *_ = next(surfaces(folder, part))
    roof = BVHTree.FromPolygons(points.tolist(), triangles.tolist(), all_triangles=True)
    cover = ground_cover(roof, side, -width, -depth, 2 * width, 2 * depth, height + .15, 512)
    (folder / (part + ".cover")).write_bytes(cover)

    # Trace bounce against the banks too, but keep them out of the roof
    # shadow grid. Their own contact lighting is applied by the terrain.
    u, v = (side - 1) / (2 * width), (side - 1) / (2 * depth)
    vertices = [(i % side / u - width, y, i // side / v - depth) for i, y in enumerate(height)]
    cells = [row * side + col for row in range(side - 1) for col in range(side - 1)]
    faces = [(i, i + 1, i + side) for i in cells] + [(i + 1, i + side, i + side + 1) for i in cells]
    bank = BVHTree.FromPolygons(vertices, faces, all_triangles=True)

    def boundary(origin, ray):
        hit, normal, _, distance = bank.ray_cast(origin, ray)
        if hit is None:
            return (0, 1.) if ray.y > .24 else (3, .45)
        col = min(side - 1, max(0, round((hit.x + width) * u)))
        row = min(side - 1, max(0, round((hit.z + depth) * v)))
        energy = (1. - .94 * cover[row * side + col] / 255.) / (1. + .007 * distance)
        if abs(normal.y) < .7:
            return 3, .55 * energy
        return (1 if hit.x < 0. else 2), energy

    solve(folder, [part], False, 384, boundary=boundary)


def bake_spire(folder, part):
    import numpy as np

    side, extent = (folder / (part + ".layout")).read_text().split()
    side, extent = int(side), float(extent)
    _, points, _, triangles, *_ = next(surfaces(folder, part))
    tree = BVHTree.FromPolygons(points.tolist(), triangles.tolist(), all_triangles=True)
    # The low drift at the toe belongs to the floor. Trace above it so
    # this grid measures only the raised stack, without a fixed sun angle.
    cover = ground_cover(tree, side, -extent, -extent, 2 * extent, 2 * extent, 3.)
    # A probe inside the representative rock sees no sky. The exposed
    # ground beside a vertical face can lose at most half its hemisphere.
    # Filter across one cell to account for the variable eroded outline.
    grid = np.frombuffer(cover, np.uint8).reshape(side, side).clip(max=128).astype(float)
    for axis in (0, 1):
        line = np.pad(grid, 1, mode="edge")
        grid = (.25 * np.roll(line, -1, axis) + .5 * line + .25 * np.roll(line, 1, axis))[1:-1, 1:-1]
    np.rint(grid).astype(np.uint8).tofile(folder / (part + ".cover"))


def bake_bank(folder, part, *, open_plain=False):
    side, x0, z0, width, depth = (folder / (part + ".layout")).read_text().split()
    side = int(side)
    x0, z0, width, depth = map(float, (x0, z0, width, depth))
    _, points, _, triangles, *_ = next(surfaces(folder, part))
    tree = BVHTree.FromPolygons(points.tolist(), triangles.tolist(), all_triangles=True)
    cover = ground_cover(tree, side, x0, z0, width, depth, .15, 256 if open_plain else 512)
    (folder / (part + ".cover")).write_bytes(cover)

    # A low, open Badlands horizon intercepts less skylight than a canyon.
    skyline, strength = (.075, .34) if open_plain else (.24, .58)

    def boundary(origin, ray):
        # Near-horizontal rays pick up sandstone from across the channel.
        # Steeper downward rays see the sand, including the formation's
        # own penumbra. Never bake a sun direction into a rotated instance.
        if ray.y >= skyline:
            return 0, 1.
        if ray.y >= -.055 or origin.y > -ray.y * 115.:
            return 2, strength
        t = max(.0, origin.y) / -ray.y
        u = (origin.x + t * ray.x - x0) / width
        v = (origin.z + t * ray.z - z0) / depth
        blocked = 0.
        if 0. < u < 1. and 0. < v < 1.:
            blocked = cover[round(v * (side - 1)) * side + round(u * (side - 1))] / 255.
        return 1, (1. - .90 * blocked) / (1. + .009 * t)

    solve(folder, [part], False, 160 if open_plain else 256, boundary=boundary, store_visibility=True)
    if open_plain:
        # The reduced hulls share the vertex buffer, but sit slightly inside
        # the sculpt. Transfer light from its surface instead of tracing from
        # inside solid rock, which causes black patches at LOD changes.
        import numpy as np
        from mathutils.geometry import barycentric_transform
        path = folder / (part + "-0.rgba")
        data = np.fromfile(path, np.uint8).reshape(-1, 4)
        unused = np.ones(len(points), dtype=bool)
        unused[triangles] = False
        axes = [Vector(axis) for axis in np.eye(3)]
        for i in np.flatnonzero(unused):
            point, _, face, _ = tree.find_nearest(Vector(points[i]))
            indices = triangles[face]
            weights = barycentric_transform(point, *map(Vector, points[indices]), *axes)
            data[i] = np.rint(np.clip(np.array(weights) @ data[indices], 0, 255))
        data.tofile(path)


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:]
    directory = Path(args[0])
    if args[1:2] == ["badlands"]:
        worker, count = map(int, args[2:]) if args[2:] else (0, 1)
        for layout in sorted(directory.glob("mesa_*.layout"))[worker::count]:
            bake_bank(directory, layout.stem, open_plain=True)
    elif args[1:] == ["banks"]:
        for layout in sorted(directory.glob("bank_*.layout")):
            bake_bank(directory, layout.stem)
    elif args[1:] == ["spires"]:
        for name in ("spire_short", "spire_tall"):
            bake_spire(directory, name)
    else:
        for name in ("crossing_0", "crossing_1"):
            bake_crossing(directory, name)
        for name in ("bridge", "shelf", "slab", "vault"):
            bake(directory, name)
