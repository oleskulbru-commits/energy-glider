"""Rebuild the two severed spans and their diffuse transfer in background Blender."""
import math
import struct
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector as V

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from bake_tower_light import solve

# Blender metres. X runs along the lip, +Y points into the fault, Z is up.
# Linear RGB and metallic fraction. The in-game steel adds flaking and grit.
IRON = (.082, .105, .122, .73)
WEB = (.158, .205, .228, .66)
TRIM = (.321, .358, .354, .81)
DARK = (.036, .043, .048, .42)
ENAMEL = (.68, .265, .028, .39)
CHALK = (.75, .703, .555, .24)
OXIDE = (.34, .082, .029, .56)
RUBBER = (.024, .019, .018, .03)
X, Y, Z = V((1, 0, 0)), V((0, 1, 0)), V((0, 0, 1))


class Span:
    def __init__(self, name):
        self.name = name
        self.vertices, self.faces, self.paint = [], [], []

    def loft(self, rings, color):
        # Sections wind counterclockwise looking back down the extrusion.
        n = len(rings[0])
        first = len(self.vertices)
        self.faces.append(list(reversed(range(first, first + n))))
        for row, ring in enumerate(rings):
            base = len(self.vertices)
            self.vertices.extend(ring)
            if row:
                for i in range(n):
                    a, b = base + i, base + (i + 1) % n
                    self.faces.append([a - n, b - n, b, a])
        self.faces.append(list(range(base, base + n)))
        self.paint.extend([color] * ((len(rings) - 1) * n + 2))

    def beam(self, a, b, width, height, color, lateral=X, bevel=0.):
        axis = (b - a).normalized()
        v = axis.cross(lateral).normalized()
        u = v.cross(axis)
        w, h = width / 2., height / 2.
        cut = min(bevel, .65 * min(w, h))
        points = [(-w, -h), (w, -h), (w, h), (-w, h)]
        if cut:
            points = [(-w+cut, -h), (w-cut, -h), (w, -h+cut), (w, h-cut),
                      (w-cut, h), (-w+cut, h), (-w, h-cut), (-w, -h+cut)]
        self.loft([[p + u * x + v * y for x, y in points] for p in (a, b)], color)

    def tube(self, path, radius, color, sides=8):
        rings = []
        u = X
        for i, center in enumerate(path):
            axis = (path[min(i + 1, len(path) - 1)] - path[max(0, i - 1)]).normalized()
            if abs(u.dot(axis)) > .95:
                u = Z if abs(axis.z) < .9 else X
            v = axis.cross(u).normalized()
            u = v.cross(axis)
            angles = [math.tau * j / sides for j in range(sides)]
            rings.append([center + radius * (u * math.cos(t) + v * math.sin(t)) for t in angles])
        self.loft(rings, color)

    def cable(self, a, b, sag, radius, color=RUBBER):
        self.tube([a.lerp(b, t) - Z * (4 * sag * t * (1 - t))
                   for t in np.linspace(0., 1., 13)], radius, color, 6)

    def abutment(self):
        # Anchor shoes extend back into the generated rock. Keep the whole
        # assembly below the lip, even the outer ends of the broken handrails.
        for x in (-4.15, 4.15):
            foot = X * x + Y * .73
            self.beam(foot - Z * 8.1, foot - Z * .47, 1.24, 1.4, IRON, bevel=.14)
            for level in (.95, 3., 6.8):
                p = foot - Z * level
                self.beam(p - Y * 3.6, p + Y * .91, 1.55, .82, WEB, bevel=.12)
                self.beam(p + Y * .9, p + Y * 1.05, 1.28, .65, OXIDE, bevel=.075)
                for dx in (-.46, .46):
                    pin = p + X * dx
                    self.tube([pin + Y * 1.04, pin + Y * 1.16], .125, TRIM, 6)
            self.beam(foot + Y * .72 - Z * 6., foot + Y * .72 - Z * 3.6, .8, .12, ENAMEL)
            for i in range(3):
                p = foot + Y * .79 - Z * (4.45 + .55 * i)
                self.beam(p - X * .4 - Z * .16, p + X * .4 + Z * .16, .03, .25, DARK, Y)
        for level in (1.04, 3.5):
            p = Y * .75 - Z * level
            self.beam(p - X * 5.6, p + X * 5.6, 1.12, .73, WEB, Y, .065)
            self.beam(p - X * 5.85 + Z * .36, p + X * 5.85 + Z * .36, 1.37, .12, TRIM, Y)
        self.cable(V((-4., 1.2, -3.6)), V((4., 1.27, -3.6)), 2.85, .072)
        self.cable(V((-4.1, 1.32, -3.4)), V((4.2, 1.38, -3.4)), 2.25, .049, OXIDE)

    def broken_span(self, fallen):
        self.abutment()
        pitch = math.radians(67 if fallen else 38)
        f = Y * math.cos(pitch) - Z * math.sin(pitch)
        up = X.cross(f)

        def at(x, length, h=0.):
            return X * x + Y * 1.25 - Z * .42 + f * length + up * h

        # Separate webs and flanges. The two breaks expose different lengths
        # of the Warren truss and one buckled, hanging lower chord.
        lengths = [8.8, 5.8, 4.1, 6.9] if fallen else [5.9, 4.6, 6.25, 7.45]
        for index, x in enumerate((-4.15, -1.45, 1.45, 4.15)):
            reach = lengths[index]
            self.beam(at(x, 0, -.36), at(x, reach, -.36), .18, .6, WEB)
            for h in (-.62, -.12):
                self.beam(at(x, 0, h), at(x, reach + .14, h), .54, .11, IRON, bevel=.023)
            if abs(x) < 4.:
                continue
            self.beam(at(x, 0, -2.25), at(x, reach - .7, -2.25), .36, .32, OXIDE, bevel=.05)
            for i in range(int((reach - .55) / 1.4)):
                a, b = (-.46, -2.25) if i % 2 == 0 else (-2.25, -.46)
                self.beam(at(x, i * 1.4, a), at(x, i * 1.4 + 1.4, b), .28, .24, ENAMEL, bevel=.035)
                p = at(x, i * 1.4 + 1.4, b)
                self.tube([p - X * .215, p + X * .215], .24, IRON)
                self.tube([p - X * .235, p + X * .235], .124, TRIM, 6)
            end = at(x, reach - .7, -2.25)
            self.beam(end, end - Z * 1.82 + f * .38 - X * (.16 * x), .26, .25, OXIDE)
            self.beam(V((x, 1.49, -6.86)), at(x, 3.62, -2.25), .36, .36, WEB, bevel=.05)
        for length in (1., 3.35):
            self.beam(at(-4.73, length, -.84), at(4.73, length, -.84), .46, .39, WEB, f, .045)
        # Plates tear at staggered seams. Missing infill reveals the utility
        # lines and the lit edges of the remaining ribs from above.
        for i, end in enumerate(([6.4, 3.8, 1.32, 2.7, 1.4, 4.45] if fallen else
                                 [4.7, 2.8, 1.7, 3.45, 5.1, 5.76])):
            x = (i - 2.5) * 1.5
            self.beam(at(x, -.22), at(x, end), 1.47, .17, WEB if i % 2 else IRON, bevel=.04)
            for s in (-.52, .52):
                self.beam(at(x+s, 0., .093), at(x+s, end-.18, .093), .068, .028, TRIM)
            if i in (0, 5):
                self.beam(at(x, 0., .095), at(x, end, .095), .37, .025, ENAMEL)
                for t in (1.1, 1.6, 2.1):
                    self.beam(at(x-.185, t, .114), at(x+.185, t-.21, .114), .025, .23, DARK, up)
            self.beam(at(x, end-.3, -.065), at(x, end+.54, -.24-.14*(i%3)), 1.32, .06, OXIDE)
        for x, reach in ((-4.45, lengths[0]), (4.45, lengths[-1])):
            post = at(x, 1.95, 1.)
            next_post = at(x, 4.12, 1.)
            self.beam(at(x, 1.95), post, .15, .16, ENAMEL)
            self.beam(at(x, 4.12), next_post, .15, .16, ENAMEL)
            self.beam(post, next_post, .125, .122, CHALK)
            self.beam(next_post, at(x * 1.14, reach, .28), .125, .122, OXIDE)
            self.cable(V((x, 1.78, -6.53)), at(x, reach, -.43), 3.6 if x < 0 else 2.48, .058)
        for x, length, color in ((-.65, 6.1, OXIDE), (.22, 4.6, IRON), (.86, 4., ENAMEL)):
            r = .32 if x < 0 else .21
            self.tube([at(x, -.65, -1.41), at(x, length, -1.41)], r, color, 12)
            for t in (.55, 2.95, length - .24):
                self.tube([at(x, t, -1.41), at(x, t+.17, -1.41)], r+.077, TRIM, 12)
            self.tube([at(x, length, -1.41), at(x, length+.017, -1.41)], .82*r, DARK, 12)
        self.cable(at(-1.5, 1., -.61), at(.86, 3.9, -1.4), 4.4, .042, ENAMEL)

    def anchor(self):
        # A buried tie behind each shoe. Only the worn cover plates and
        # painted ends break the sand. The terrain supplies the final slope.
        self.beam(-Y * 3.48 - Z * .39, Y * 3.48 - Z * .39, 1.46, .83, IRON, bevel=.08)
        for x in (-.51, .51):
            c = X * x + Z * .048
            self.beam(c - Y * 3.44, c + Y * 3.44, .24, .07, ENAMEL, bevel=.027)
            for t in (-2.95, -1.02, 1.02, 2.95):
                self.tube([c + Y*t, c + Y*t + Z*.05], .067, DARK, 6)
        for i in range(5):
            p = Y * ((i - 2) * 1.35) + Z * .043
            self.beam(p - Y * .644, p + Y * .644, .72, .058, WEB, bevel=.02)
            for x in (-.34, .34):
                self.beam(p + X*x - Y*.09, p + Y*.15, .025, .15, CHALK, Z)
        for s in (-1, 1):
            c = Y * (3.32*s)
            self.beam(c - X * .73, c + X * .73, .29, .205, TRIM, Y, .04)

    def export(self, folder):
        mesh = bpy.data.meshes.new(self.name)
        mesh.from_pydata(self.vertices, [], self.faces)
        mesh.update()
        obj = bpy.data.objects.new(self.name, mesh)
        bpy.context.collection.objects.link(obj)
        palette = list(dict.fromkeys(self.paint))
        for color in palette:
            mat = bpy.data.materials.new("Coating")
            mat.diffuse_color = (*color[:3], 1)
            mat.metallic = color[3]
            mesh.materials.append(mat)
        points, normals, colors, finish, indices = [], [], [], [], []
        for face, color in zip(mesh.polygons, self.paint):
            face.material_index = palette.index(color)
            base = len(points)
            n = face.normal
            assert n.length > .99
            for index in face.vertices:
                x, y, z = mesh.vertices[index].co
                points.append((x, z, -y))
                normals.append((n.x, n.z, -n.y))
                colors.append((*color[:3], 1.))
                finish.append((color[3], 1.))
            # Clockwise front faces in Godot. Every end cap is convex.
            for i in range(2, len(face.vertices)):
                indices.extend((base, base+i, base+i-1))
        if self.name in ("anchor", "broken_span", "fallen_span"):
            assert max(p[1] for p in points) < (.11 if self.name == "anchor" else 0.)
        with (folder / (self.name + ".bin")).open("wb") as stream:
            stream.write(b"Service\n" + struct.pack("<II", len(points), len(indices)))
            for channel in (points, normals, colors, finish):
                np.asarray(channel, "<f4").tofile(stream)
            np.asarray(indices, "<i4").tofile(stream)
        print(self.name, len(indices) // 3, "triangles", flush=True)
        return obj


def fault_light(origin, direction):
    # The cavity behind the shoe faces an open cut. The receiving shelf
    # is lower than the takeoff. Falloff darkens rock well below either rim.
    if abs(direction.z) > .00001:
        near = direction.z > 0.
        z, lip = (0., 0.) if near else (-11., -15.)
        distance = max(0., (z - origin.z) / direction.z)
        depth = lip - origin.y - direction.y * distance
        if depth >= 0.:
            return (1 if near else 2), math.exp(-.145 * depth - .026 * distance)
    if direction.y > 0.:
        return 0, 1.
    return 3, max(0., 1. + origin.y * .07) * .18


if __name__ == "__main__":
    folder = Path(sys.argv[sys.argv.index("--") + 1])
    folder.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for i, name in enumerate(("broken_span", "fallen_span")):
        model = Span(name)
        model.broken_span(bool(i))
        mesh_object = model.export(folder)
        mesh_object.location.x = i * 15.
        solve(folder, [name], False, 144, boundary=fault_light)
    anchor = Span("anchor")
    anchor.anchor()
    anchor.export(folder).location.y = -8.
    solve(folder, ["anchor"], False, 144)
    bpy.context.preferences.filepaths.file_preview_type = 'NONE'
    bpy.ops.wm.save_as_mainfile(filepath=str(folder / "fractured_spans.blend"))
