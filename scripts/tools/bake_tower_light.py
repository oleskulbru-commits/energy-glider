"""Bake relay diffuse transfer from the Godot mesh export in background Blender."""
import math
import struct
import sys
from pathlib import Path

import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree


def surfaces(folder, part):
    with (folder / (part + ".bin")).open("rb") as stream:
        index = 0
        while label := stream.readline():
            name = label.decode().strip()
            count, length = struct.unpack("<II", stream.read(8))
            points = np.fromfile(stream, "<f4", count * 3).reshape(-1, 3)
            normals = np.fromfile(stream, "<f4", count * 3).reshape(-1, 3)
            colors = np.fromfile(stream, "<f4", count * 4).reshape(-1, 4)
            reflectance = colors[:, :3] @ np.array([.21, .72, .07], dtype=np.float32)
            lamps = np.zeros((count, 2), dtype=np.float32)
            receiver = name in ("Weathered alloy", "Photovoltaic wafers", "Service", "Sandstone")
            if name == "Service":
                finish = np.fromfile(stream, "<f4", count * 2).reshape(-1, 2)
                glowing = finish[:, 0] > 1.
                warm = colors[:, 0] > colors[:, 2] if part == "station" else colors[:, 0] > .5
                lamps[glowing, 0] = warm[glowing]
                lamps[glowing, 1] = ~warm[glowing]
                reflectance *= finish[:, 1] * (1. - .4 * finish[:, 0].clip(0., 1.))
            elif name in ("Sodium strip", "Habitat light", "Cabin interior"):
                lamps[:, 0] = .5 if name == "Cabin interior" else 1.
            else:
                reflectance *= .15 if name == "Photovoltaic wafers" else .6
            faces = np.fromfile(stream, "<i4", length).reshape(-1, 3)
            # The clear glazing lets the window lights through.
            if name != "Window reflection":
                yield (part + "-" + str(index), points, normals, faces, reflectance, lamps, receiver)
            index += 1


def solis_contact(folder, tree):
    # Look up through the buried shell, ramp and rotated footplates. A high
    # overhang contributes less contact than metal touching the ground.
    span, density = map(float, (folder / "contact.txt").read_text().split())
    size = round(span * density)
    coords = (np.arange(size) + .5 - size / 2) / density
    cover = np.zeros((size, size), dtype=np.float32)
    up = Vector((0., 1., 0.))
    for row, z in enumerate(coords):
        for col, x in enumerate(coords):
            hit, _, _, _ = tree.ray_cast(Vector((x, -2., z)), up, 6.)
            if hit is not None:
                cover[row, col] = math.exp(-max(0., hit.y) * 1.6)

    def soften(radius):
        sigma = density * radius
        extent = math.ceil(3 * sigma)
        kernel = np.exp(-.5 * (np.arange(-extent, extent + 1) / sigma) ** 2)
        kernel /= kernel.sum()
        result = cover
        for axis in (0, 1):
            result = np.apply_along_axis(np.convolve, axis, result, kernel, "same")
        return result

    # A tight seam under each foot and a broad, directionless penumbra.
    # The dynamic sun is responsible for all directional shadows.
    alpha = .48 * soften(.09) + .45 * soften(.36) + .32 * soften(1.25)
    rgba = np.zeros((size, size, 4), dtype=np.uint8)
    rgba[:, :, 3] = np.rint(255 * alpha.clip(0., .8))
    rgba.tofile(folder / "contact.rgba")


def solve(folder, parts, bonus, samples, bed=None, boundary=None, *, store_visibility=False):
    xyz, normals, faces, reflectance, lights, active = [], [], [], [], [], []
    receivers = {}
    count = 0
    for part in parts:
        for label, p, n, triangles, albedo, lamps, receive in surfaces(folder, part):
            xyz.append(p)
            normals.append(n)
            faces.append(triangles + count)
            reflectance.append(albedo.clip(.025, .65))
            lights.append(lamps)
            active.append((lamps.sum(axis=1) == 0.) & receive)
            if receive:
                receivers[label] = slice(count, count + len(p))
            count += len(p)
    xyz = np.concatenate(xyz)
    normals = np.concatenate(normals)
    faces = np.concatenate(faces)
    reflectance = np.concatenate(reflectance)
    lights = np.concatenate(lights)
    active = np.concatenate(active)
    tree = BVHTree.FromPolygons(xyz.tolist(), faces.tolist(), all_triangles=True)
    if parts[0] == "structure" and "station" in parts:
        solis_contact(folder, tree)
    origins = xyz
    if bed is not None:
        bed.project(tree, normals, faces)
        origins = bed.sample_positions(xyz, normals, faces)

    # Merge coincident corners for the solve only. Keep hard edges distinct.
    keys = np.rint(np.c_[xyz[active] * 100., normals[active] * 32.]).astype(np.int32)
    _, first, remap = np.unique(keys, axis=0, return_index=True, return_inverse=True)
    remap = remap.ravel()
    n = normals[active][first]
    points = origins[active][first] + .018 * n
    print(parts, len(points), "receivers x", samples, "rays", flush=True)
    rays = []
    for k in range(samples):
        u = (k + .5) / samples
        angle = k * 2.39996323
        rays.append(Vector((math.sqrt(u) * math.cos(angle), math.sqrt(u) * math.sin(angle), math.sqrt(1.-u))))
    # Misses above the horizon see sky. Misses below sample a diffuse sand
    # plane. Dust attenuates long paths, and the sheltered core gets less sun.
    direct = np.zeros((len(points), 4), dtype=np.float32)
    hits = np.full((len(points), samples), len(faces), dtype=np.int32)
    for i, (p, normal) in enumerate(zip(points, n)):
        origin = Vector(p)
        basis = Vector((0., 0., 1.)).rotation_difference(Vector(normal))
        sky, sand, left, right = 0, 0., 0., 0.
        for k, ray in enumerate(rays):
            direction = basis @ ray
            hit, _, face, _ = tree.ray_cast(origin, direction)
            if hit is not None and (boundary is not None or hit.y > 0.):
                hits[i, k] = face
            elif boundary is not None:
                # A hanging structure has no ground plane at y = 0.
                channel, weight = boundary(origin, direction)
                direct[i, channel] += weight / samples
            elif direction.y >= 0.:
                sky += 1
            else:
                distance = max(.01, origin.y) / max(-direction.y, .00001)
                ground = origin + direction * distance
                if bed is None:
                    exposure = min(1., max(.32, (ground.length - 5.) / 10.))
                    sand += exposure / (1. + .004 * distance)
                else:
                    # A broad pool on one side can tint the outward face
                    # of a pipe without tinting the opposite face.
                    weight = bed.exposure(ground) / (1. + .012 * distance)
                    side = direction.x * weight
                    sand += weight - abs(side)
                    left += max(0., -side)
                    right += max(0., side)
        if boundary is None:
            direct[i] = (sky / samples, sand / samples, left / samples, right / samples)

    # Two diffuse bounces. R/G are independent sky/sand transfer factors.
    # B/A gather lamp spill on towers or lateral bed light on waterworks. No sun or shadow
    # direction goes into the mesh, so the real sun can move all day.
    reflected = np.zeros_like(direct)
    outgoing = np.zeros((count, 4), dtype=np.float32)
    outgoing[:, 2:] = lights
    radiance = np.zeros((len(faces)+1, 4), dtype=np.float32)
    for _ in range(2):
        outgoing[active] = (direct + reflected)[remap] * reflectance[active, None]
        radiance[:-1] = outgoing[faces].mean(axis=1)
        for start in range(0, len(points), 4096):
            batch = slice(start, start + 4096)
            reflected[batch] = radiance[hits[batch]].mean(axis=1)
    # Square root encoding retains precision in the deep recesses.
    result = np.zeros((count, 4), dtype=np.uint8)
    result[active] = np.rint(255. * np.sqrt((direct + reflected)[remap].clip(0., 1.)))
    if store_visibility:
        # Canyon banks reserve A for unoccluded solid angle, independent
        # of the two bounces and the current light palette.
        visibility = (hits == len(faces)).mean(axis=1)
        result[active, 3] = np.rint(255. * np.sqrt(visibility[remap]))
    for label, region in receivers.items():
        # Only write the near assembly once. The reduced hulls retain it as
        # an occluder but use their own corresponding corners.
        if label.startswith(("relay-", "station-", "bonus_radar-")) and parts[0] != "structure":
            continue
        block = result[region]
        suffix = "-bonus" if bonus and not label.startswith("bonus_radar") else ""
        target = folder / (label + suffix + ".rgba")
        target.write_bytes(block.tobytes())
        print(target.name, block.mean(0).round(1), flush=True)


if __name__ == "__main__":
    folder, kind = sys.argv[sys.argv.index("--") + 1:]
    if kind not in ("regular", "bonus", "solis"):
        raise ValueError("Expected regular, bonus or solis")
    if (Path(folder) / "contact.txt").exists() != (kind == "solis"):
        raise ValueError("Export the matching tower assembly before baking")
    bonus = kind == "bonus"
    for hull in ("structure", "approach", "horizon"):
        parts = [hull]
        if hull != "horizon":
            parts.append("relay")
        if kind == "solis":
            parts.append("station")
        if bonus:
            parts.append("bonus_radar_far" if hull == "horizon" else "bonus_radar")
        solve(Path(folder), parts, bonus, 144)
