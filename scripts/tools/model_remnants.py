"""Blender source and exporter for the terraforming construction kit.

blender -b --factory-startup -P scripts/tools/model_remnants.py
blender -b .godot/remnant_bake/Remnants.blend -P scripts/tools/model_remnants.py -- export
godot --headless --script scripts/tools/pack_remnants.gd
See docs/biomes/remnants.md for the light bake and placement conventions.
"""
from math import cos, sin, pi, radians
from pathlib import Path
from random import Random
import struct
import sys

import bpy
import bmesh
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

TEMP = Path(__file__).resolve().parents[2] / ".godot" / "remnant_bake"
TAU = 2 * pi
# Paint / cast, exposed steel, local rock. Numeric IDs match the two batch shaders.
IVORY = "ded6bd"
OXIDE = "b34c2c"
GOLD = "ecab39"
SEA = "4d817f"
IRON = "88817b"
INK = "28262c"
DARK = "493f3c"
SAND = "ad9881"
SHALE = "74645a"
GLAZE = "24343c"
COPPER = "995035"


def to_blender(p):
    return (p[0], -p[2], p[1])


def from_blender(v):
    return (v.x, v.z, -v.y)


class Part:
    """Local sockets stay at the origin. Gallery offsets are never exported."""
    def __init__(self, name, x, z):
        self.name = name
        self.location = to_blender((x, 0, z))
        self.mesh = bmesh.new()
        self.swatches = []

    def solid(self, rings, color, bevel=0, *, loop=False, kind=0):
        bm = bmesh.new()
        rows = [[bm.verts.new(to_blender(p)) for p in ring] for ring in rings]
        if not loop:
            bm.faces.new(rows[0])
            bm.faces.new(rows[-1][::-1])
        for a, b in zip(rows, rows[1:] + (rows[:1] if loop else [])):
            for i in range(len(a)):
                bm.faces.new((a[i-1], a[i], b[i], b[i-1]))
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        if bevel:
            edges = [e for e in bm.edges if e.calc_face_angle() > radians(38)]
            if edges:
                bmesh.ops.bevel(bm, geom=edges, offset=bevel, segments=1, clamp_overlap=True)
        key = (color, kind)
        if key not in self.swatches:
            self.swatches.append(key)
        slot = self.swatches.index(key)
        vertices = {v: self.mesh.verts.new(v.co) for v in bm.verts}
        for f in bm.faces:
            self.mesh.faces.new([vertices[v] for v in f.verts]).material_index = slot
        bm.free()

    def plate(self, polygon, back, front, color, bevel=0, kind=0):
        self.solid([[(x, y, z) for x, y in polygon] for z in (back, front)],
                   color, bevel, kind=kind)

    def cross(self, polygon, left, right, color, bevel=0, kind=0):
        self.solid([[(x, y, z) for z, y in polygon] for x in (left, right)],
                   color, bevel, kind=kind)

    def hull(self, profile, color, bevel=0, kind=0):
        # Height, half width, half depth, corner clip, optional centre offsets.
        rings = []
        for y, x, z, c, *offsets in profile:
            dx, dz = offsets or (0, 0)
            outline = [(-x+c,-z),(x-c,-z),(x,-z+c),(x,z-c),
                       (x-c,z),(-x+c,z),(-x,z-c),(-x,-z+c)]
            rings.append([(a+dx, y, b+dz) for a, b in outline])
        self.solid(rings, color, bevel, kind=kind)

    def turn(self, center, profile, color, sides=16, axis="y", loop=False, kind=0):
        x, y, z = center
        def ring(t, r):
            for i in range(sides):
                a = TAU*(i+0.5)/sides
                u, v = r*cos(a), r*sin(a)
                if axis == "y":
                    yield x+u, y+t, z+v
                elif axis == "x":
                    yield x+t, y+u, z+v
                else:
                    yield x+u, y+v, z+t
        self.solid([list(ring(t, r)) for t,r in profile], color, loop=loop, kind=kind)

    def finish(self):
        bm = self.mesh
        bm.normal_update()
        for f in bm.faces:
            f.smooth = True
        for e in bm.edges:
            e.smooth = e.calc_face_angle(pi) < radians(30)
        # One metre per UV unit, including returns and bevels. Split non-planar quads.
        bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3])
        bm.normal_update()
        uv = bm.loops.layers.uv.new("Metres")
        for f in bm.faces:
            assert f.calc_area() > 1e-9, self.name
            n = f.normal
            u = Vector((1,0,0)) if abs(n.x) < 0.88 else Vector((0,1,0))
            v = n.cross(u).normalized()
            u = v.cross(n)
            for l in f.loops:
                l[uv].uv = (l.vert.co.dot(u), l.vert.co.dot(v))
        mesh = bpy.data.meshes.new(self.name)
        bm.to_mesh(mesh)
        bm.free()
        for col, kind in self.swatches:
            key = f"{col}.{kind}"
            mat = bpy.data.materials.get(key)
            if not mat:
                mat = bpy.data.materials.new(key)
                rgb = tuple((a/255.)**2.2 for a in bytes.fromhex(col))+(1.,)
                mat.diffuse_color = rgb
                if bpy.app.version < (5, 0, 0):
                    mat.use_nodes = True
                node = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
                node.inputs["Base Color"].default_value = rgb
                node.inputs["Roughness"].default_value = 0.65 if kind == 2 else 0.85
                mat["finish"] = kind
            mesh.materials.append(mat)
        obj = bpy.data.objects.new(self.name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        obj.location = self.location
        mesh.update()


def biospheres():
    # Recessed pressure lock. Sloping shoulders and side vents preserve the
    # flat face of the old shutter, the two panel decals and the utility ports.
    m = Part("lock", 0, 0)
    m.hull([(-1.6,4.64,3.7,0.85),(0.42,4.64,3.7,0.85),
            (3.57,4.22,3.58,0.56),(4.67,3.38,3.54,0.44)], IVORY, 0.08)
    m.hull([(4.35,4.4,3.96,0.82),(4.56,4.55,4.34,0.94),
            (4.79,4.55,4.34,0.94)], INK, 0.06)
    m.hull([(4.74,4.67,4.41,0.98),(4.91,4.67,4.41,0.98),
            (5.29,3.71,3.86,0.74)], IVORY, 0.045)
    m.hull([(5.23,3.24,1.45,0.5,0,0.75),(5.74,2.96,1.25,0.34,0,0.75)], SEA, 0.07)
    for s in [-1,1]:
        for z in [-2.65,-1.3,0.05,1.4,2.75]:
            m.plate([(s*x,y) for x,y in [(3.52,4.57),(4.37,3.46),(4.96,0.26),
                    (5.06,-1.15),(4.21,-1.15),(3.18,4.57)]],z-0.14,z+0.14,SEA,0.045)
        m.plate([(s*x,y) for x,y in [(3.35,4.54),(4.04,4.55),(5.89,-0.41),
                (5.83,-1.25),(5.1,-1.25)]], 2.9,3.71,DARK,0.1)
        m.plate([(s*x,y) for x,y in [(3.75,4.39),(4.13,4.42),(5.72,0.27),
                (5.18,0.12)]], 3.62,3.83,IVORY,0.05)
        m.plate([(s*x,y) for x,y in [(3.4,4.1),(3.93,4.1),(4.4,3.12),
                (4.22,2.8),(3.4,2.8)]],3.51,4.16,GOLD,0.06)
    m.finish()
    m = Part("cistern", 10, 0)
    m.turn((0,0,0),[(-1.8,1.07),(-0.1,1.22),(4.53,1.22),(4.79,1.19),
                    (5.04,1.02),(5.23,0.69),(5.29,0.38)],IVORY,24)
    for y in [0.56,3.22,4.57]:
        m.turn((0,y,0),[(-0.05,1.2),(0,1.3),(0.24,1.3),(0.3,1.2)],
               SEA if y==3.22 else DARK,24)
    for i in range(8):
        a = TAU*i/8
        p = (0.78*cos(a),5.16,0.78*sin(a))
        m.turn(p,[(-0.14,0.093),(0.09,0.093)],IRON,6,kind=2)
    m.turn((0,0,0),[(5.13,0.48),(5.34,0.48),(5.39,0.31),(5.62,0.31)],OXIDE)
    m.finish()
    # Air-exchange turbine. Different roof pitches and damage states for the three locks.
    for style, tilt in enumerate([0.06,0.44,-0.22]):
        m = Part(f"extractor_{style}", 15+style*4,0)
        m.turn((0,0,0),[(-0.25,1.21),(0.16,1.21),(0.22,1.12),(0.39,1.02)],DARK)
        m.turn((0,0,0),[(0.31,1.03),(0.48,1.06),(0.56,0.82),(1.28,0.82)],INK)
        for j in range([4,2,3][style]):
            y = 0.48+j*0.18
            m.turn((0,y,0),[(0,1.01),(0.056,1.01),(0.14,0.8)],IRON,kind=2)
        m.solid([[(r*cos(a),y+tilt*r*cos(a),r*sin(a)) for a in [i*TAU/16 for i in range(16)]]
                 for r,y in [(1.13,1.23),(1.15,1.34),(0.67,1.58),(0.53,1.61)]],OXIDE)
        m.finish()


def utilities():
    # Shored-up, chamfered opening. The rear shoulders embed in the plate.
    m = Part("portal",0,13)
    for s in [-1,1]:
        m.cross([(s*z,y) for z,y in [(2.19,1.69),(2.86,2.89),(4.27,2.89),
                (4.36,1.6),(4.26,-3.91),(3.29,-5.7),(2.47,-5.41),(2.19,-3.71)]],
                -2.3,0.53,"827264",0.115,3)
        m.cross([(s*z,y) for z,y in [(2.17,-4.07),(2.57,-4.36),(2.63,1.93),
                (2.26,2.73),(1.68,2.73),(2.17,1.64)]],0.36,0.77,SEA,0.04)
    m.cross([(-4.19,2.62),(-3.62,3.17),(3.62,3.17),(4.19,2.62),
             (3.81,2.29),(2.13,2.29),(1.73,2.04),(-1.73,2.04),
             (-2.13,2.29),(-3.81,2.29)],-1.2,0.86,DARK,0.065)
    for i in range(-3,4):
        m.cross([(i-0.41,2.44),(i+0.41,2.44),(i+0.49,2.86),(i-0.49,2.86)],
                0.81,0.955,IVORY if i%2 else GOLD,0.025)
    m.finish()
    m = Part("isolator",6,13)
    m.turn((0,0,0),[(-0.53,1.54),(-0.36,1.77),(-0.27,1.82),(0.27,1.82),
                    (0.36,1.77),(0.53,1.54),(0.53,1.47),(-0.53,1.47)],INK,32,"x",True)
    for i in range(12):
        if i == 8:
            continue
        a = TAU*i/12
        m.solid([[(t,r*cos(a+j*0.112),r*sin(a+j*0.112)) for t,r in
                  [(-0.29,1.74),(-0.26,1.89),(-0.13,1.94),(0.13,1.94),(0.26,1.89),(0.29,1.74)]]
                  for j in range(-2,3)], GOLD if i%3 else SEA)
        m.turn((0,1.85*cos(a),1.85*sin(a)),[(-0.37,0.077),(0.37,0.077)],IRON,6,"x",kind=2)
    m.finish()
    m = Part("radiator",12,13)
    m.turn((0,0,0),[(-0.67,0.63),(-0.62,0.79),(-0.53,0.82),(-0.41,0.71),
                    (0.41,0.71),(0.53,0.82),(0.62,0.79),(0.67,0.63)],DARK,16,"x")
    for k in range(6):
        x = (k-2.5)*0.154
        m.turn((x,0,0),[(-0.041,0.7),(-0.03,0.84),(0.03,0.84),(0.041,0.7)],
               IRON,16,"x",kind=2)
    for s in [-1,1]:
        m.cross([(s*z,y) for z,y in [(0.74,-0.19),(0.92,-0.12),(0.92,0.12),(0.74,0.19)]],
                -0.7,0.7,GOLD,0.024)
    m.finish()
    m = Part("conduit_hood",16,13)
    m.cross([(-2.14,-0.55),(-2.14,0.27),(-1.78,0.6),(1.78,0.6),
             (2.14,0.27),(2.14,-0.55)],-0.4,0.41,DARK,0.055)
    m.cross([(-2.29,0.12),(-1.79,0.68),(1.79,0.68),(2.29,0.12),
             (2.04,0.1),(1.7,0.45),(-1.7,0.45),(-2.04,0.1)],-0.31,0.91,SEA,0.035)
    for i in range(8):
        m.turn((0,-0.08,1.72-0.49*i),[(0.39,0.233),(0.59,0.233),(0.66,0.19)],
               IVORY if i%2 else GOLD,8,"x")
    m.finish()


def canyons():
    m = Part("control",0,32)
    m.hull([(-0.32,4.89,3.9,0.98),(0.32,4.89,3.9,0.98),(0.68,4.26,3.21,0.65),
            (2.38,4.26,3.21,0.65),(2.93,5.05,4.16,1.18)],SAND,0.07)
    m.hull([(2.84,5.08,4.21,1.22),(3.05,5.13,4.22,1.22),
            (4.81,5.57,4.59,1.3)],GLAZE,0.05,2)
    m.hull([(4.67,5.68,4.72,1.42),(5.14,5.98,5.03,1.54),
            (5.41,5.91,4.97,1.47)],OXIDE,0.065)
    m.hull([(5.37,5.88,4.96,1.45),(5.64,5.87,4.96,1.45),
            (5.94,4.72,3.85,1.0)],IVORY,0.045)
    for s in [-1,1]:
        for x in [-3.73,-1.9,0,1.9,3.73]:
            m.cross([(4.07*s,2.8),(4.32*s,2.8),(4.77*s,4.94),(4.43*s,4.94)],
                    x-0.1,x+0.1,IRON,0.025,2)
        for z in [-2.78,-0.96,0.96,2.78]:
            m.plate([(4.87*s,2.81),(5.21*s,2.81),(5.76*s,4.9),(5.45*s,4.9)],
                    z-0.11,z+0.11,IRON,0.03,2)
    m.finish()
    # Battered ribs terminate in a flared bearing under the service gallery.
    m = Part("haunch",15,32)
    m.cross([(13.91,-4),(19.2,-4),(18.87,1.2),(15.18,6.6),(12.41,14.09),
             (13.69,17.55),(8.97,17.55)],-1.4,1.4,SHALE,0.18)
    m.cross([(15,-3),(19.59,-3),(19.41,0.92),(15.46,6.67),
             (12.62,14.12),(13.85,17.48),(11.24,17.46)],-0.87,0.87,SAND,0.11)
    m.cross([(9.86,18.17),(12.41,18.17),(8.47,27.46),(5.6,43.5),
             (6.07,50.98),(2.37,50.98)],-0.86,0.86,SAND,0.13)
    m.finish()
    m = Part("headrace",32,32)
    m.turn((0,0,0),[(27.28,8.46),(28.42,10.27),(28.64,10.46),(28.97,10.46),
                   (29.19,10.23),(29.19,7.44),(27.28,7.44)],SHALE,36,loop=True)
    m.turn((0,0,0),[(33.19,7.39),(33.82,10.33),(34.04,10.45),
                   (34.41,10.04),(34.6,8.63)],SAND,36)
    m.turn((0,0,0),[(34.15,7.76),(35.1,6.44),(35.84,4.87),
                   (36.08,3.22)],OXIDE,24)
    m.turn((0,0,0),[(35.93,3.24),(36.36,3.24),(36.72,2.78)],DARK,24)
    for i in range(12):
        a = TAU*i/12
        m.turn((5.36*cos(a),0,5.36*sin(a)),[(34.47,0.54),(36.04,0.54),
                 (36.21,0.73),(36.43,0.73),(36.47,0.49)],IRON,10,kind=2)
    m.finish()
    m = Part("well_rib",47,32)
    m.cross([(7.48,2.87),(11.64,2.89),(11.37,4.67),(9.19,13.56),
             (8.56,16.48),(8.54,25.64),(9.97,28.91),(7.53,28.72)],-0.41,0.41,SAND,0.075)
    m.cross([(8.2,13.96),(9.09,14.01),(8.76,16.11),(8.73,24.67),
             (9.22,26.94),(8.03,27.04)],-0.21,0.21,SHALE,0.045)
    m.finish()
    m = Part("outfall_fin",67,32)
    # Wing walls carry the end of the gallery. Expose the upstream face too.
    m.cross([(-15.93,-5.12),(16.42,-5.12),(16.42,3.58),(14.19,12.73),
             (14.19,21.8),(13.57,25.09),(14.35,28.88),(-15.74,28.88)],
            -0.92,0.92,SAND,0.21)
    for i in [-11.74,-5.37,1.0,7.37,12.1]:
        m.solid([[(x,y,i+z) for x,z in [(-r,-d),(r,-d),(r,d),(-r,d)]]
                for y,r,d in [(-4.93,2.97,1.37),(2.04,2.97,1.37),(11.43,1.86,0.94),
                              (21.61,1.39,0.75),(26.22,2.82,1.27)]],SHALE,0.17)
    m.hull([(25.94,3.03,15.92,0.69),(27.07,3.29,15.97,0.86),
            (28.33,3.29,15.97,0.86),(28.98,2.89,15.91,0.65)],SAND,0.12)
    m.finish()
    m = Part("arch",93,32)
    for i in range(17):
        a = (i-0.48)*pi/17
        b = (i+0.48)*pi/17
        r = 13.16 if i==8 else 12.57
        m.plate([(cos(t)*u,sin(t)*u) for t,u in [(a,11.18),(a,r),(b,r),(b,11.18)]],
                -0.55,1.52 if i==8 else 0.94, SHALE if i%4 else SAND,0.09)
    m.finish()


def salt():
    # Pressed, tapered A-frames with an open web between the two screw drives.
    for style, scale in enumerate([0.73, 1.09]):
        w = 5.82*scale
        m = Part(f"gantry_{style}", style*22,72)
        span = w+1.09
        length = w-0.88
        top = 2.19 if style else 1.61
        m.hull([(-0.38,span,1.0,0.48),(-0.1,span+0.12,1.37,0.5),
                (0.31,span+0.12,1.37,0.5)],DARK,0.067)
        for s in [-1,1]:
            foot = s*w
            m.plate([(foot+s*x,y) for x,y in [(-0.45,0.27),(-0.56,top-0.57),
                    (-0.24,top-0.15),(0.46,top-0.15),(0.79,0.27)]],-0.76,0.76,OXIDE,0.063)
            for z in [-0.83,0.83]:
                m.plate([(x*s,y) for x,y in [(w-0.24,top-0.65),(w+0.46,top-0.57),
                         (length,top+0.22),(-0.03,top+0.22),(-0.03,top-0.06),(length,top-0.06)]],
                        z-0.1,z+0.1,IVORY,0.026)
                for i in range(3):
                    a = length*i/3
                    b = length*(i+1)/3
                    lo,hi = (0.19,top) if i%2 else (top,0.19)
                    m.plate([(s*x,y) for x,y in [(a-0.13,lo),(a+0.13,lo),(b+0.13,hi),(b-0.13,hi)]],
                            z-0.08,z+0.08,OXIDE,0.018)
        if style:
            m.hull([(top+0.02,length+0.14,1.26,0.36),(top+0.35,length,1.22,0.49),
                    (top+0.57,length-0.3,0.78,0.38)],SEA,0.04)
        m.finish()
    m = Part("sluice_foot",34,72)
    m.hull([(-1.4,1.37,3.15,0.47),(0.69,1.37,3.15,0.47),
            (1.53,1.23,2.61,0.43),(2.79,0.94,1.63,0.21)],SAND,0.082)
    m.hull([(2.73,0.93,1.61,0.23),(3.02,1.16,1.96,0.34),
            (3.34,1.16,1.96,0.34)],SHALE,0.07)
    m.finish()
    m = Part("scupper",42,72)
    m.plate([(-0.91,-0.52),(-0.9,0.29),(-0.56,0.75),(0.56,0.75),
             (0.9,0.29),(0.91,-0.52),(0.52,-0.91),(-0.52,-0.91)],-0.1,0.17,SHALE,0.047)
    m.turn((0,0,0),[(0.13,0.69),(0.29,0.69),(0.39,0.48),(0.73,0.43),
               (0.76,0.51),(0.89,0.51),(0.89,0.34),(0.13,0.34)],OXIDE,16,"z",True)
    m.turn((0,0,0),[(0.13,0.36),(0.23,0.36)],INK,16,"z")
    for s in [-1,1]:
        for y in [-0.52,0.35]:
            m.turn((0.61*s,y,0),[(0.13,0.081),(0.24,0.081)],IRON,6,"z",kind=2)
    m.finish()
    m = Part("coping",51,72)
    m.hull([(-0.83,1.87,4.41,0.21),(-0.31,2.37,4.58,0.19),
            (0.11,2.37,4.58,0.19),(0.29,2.11,4.58,0.13)],SHALE,0.071)
    m.hull([(0.27,2.1,4.59,0.15),(0.4,1.84,4.59,0.15)],SAND,0.031)
    m.finish()
    # Shear blocks and bedded scree. Separate dimensions keep UVs metric at every scale.
    rng = Random(28563)
    for j,(r,h) in enumerate([(0.35,0.23),(0.68,0.34),(1.08,0.45),
                              (1.51,0.78),(1.98,0.99),(2.37,1.53)]):
        m = Part("scree_"+str(j), j*7,88)
        corners = [(r*cos(a)*rng.uniform(0.86,1.16),r*sin(a)*rng.uniform(0.6,0.89))
                   for a in [TAU*i/8 + rng.uniform(-0.14,0.14) for i in range(8)]]
        tint = ["86533d","a16544","8a5643","865343","a0765a","82614c"][j]
        # Planar top with a tilted bedding plane, broken shoulder and a long buried foot.
        m.solid([[(x*k+d*r,h*(y+0.13*x/r),z*k) for x,z in corners] for k,y,d in
                 [(0.82,-1.3,0.02),(1,0.11,0),(0.97,0.46,-0.06),(0.74,0.73,-0.16),
                  (0.63,0.81,-0.13),(0.45,1.,-0.09)]],tint,0.03*r,kind=1)
        m.finish()


def eden():
    """Painted enamel badges. Build each at its final size so the stencil,
    rolled lip and peeled paint all use the same metre UVs as the host."""
    letters = {
        "E": [(0,0),(0,1),(.79,1),(.79,.8),(.22,.8),(.22,.6),(.68,.6),
              (.68,.4),(.22,.4),(.22,.2),(.79,.2),(.79,0)],
        "N": [(0,0),(0,1),(.22,1),(.67,.37),(.67,1),(.89,1),(.89,0),
              (.67,0),(.22,.63),(.22,0)],
    }
    for i,(name,width) in enumerate([("eden_lock",5.74),("eden_civil",4.36),
                                      ("eden_plate",2.8),("eden_seal",1.82)]):
        m = Part(name, i*9, -17)
        # The hero sign leaves an extra line for the live type below the logo.
        h = 0.73 if not i else 0.126*width
        dx = width/2
        c = h*0.39
        for depth, border, col in [(0.095,0,INK),(0.125,0.066*h,IRON),(0.15,0.13*h,"25454a")]:
            x,y = dx-border,h-border
            outline = [(-x+c,-y),(x-c,-y),(x,-y+c),(x,y-c),(x-c,y),
                       (-x+c,y),(-x,y-c),(-x,-y+c)]
            m.plate(outline,depth-0.14,depth,col,0.012)
        scale = width*0.148
        baseline = 0.146 if not i else 0.0
        def face(poly, color=IVORY):
            m.plate([(x*scale, baseline+y*scale) for x,y in poly],0.144,0.174,color)
        # Sun rising over a split leaf and two terraces.
        u = -2.31
        face([(u+0.56*cos(j*pi/12),0.02+0.56*sin(j*pi/12)) for j in range(13)],GOLD)
        face([(u-0.67,-0.08),(u-0.11,-0.08),(u+0.19,-0.41),(u-0.36,-0.41)])
        face([(u+0.06,-0.08),(u+0.67,-0.08),(u+0.36,-0.41)])
        for j,letter in enumerate("EDEN"):
            x = -1.34+1.124*j
            if letter=="D":
                # Cut an actual counter through the D.
                outer=[(0,0),(0,1),(.65,1),(.89,.76),(.89,.24),(.65,0)]
                inner=[(.22,.2),(.22,.8),(.54,.8),(.67,.67),(.67,.33),(.54,.2)]
                m.solid([[(scale*(x+row[k][0]),baseline+scale*(row[k][1]-.5),z)
                          for row,z in ((outer,.144),(outer,.174),(inner,.174),(inner,.144))]
                         for k in range(6)],IVORY,loop=True)
            else:
                face([(x+a,b-.5) for a,b in letters[letter]])
        for side in [-1,1]:
            m.turn((side*(dx-c*0.59),0,0),[(0.13,0.087*h),(0.185,0.087*h)],IRON,6,"z",kind=2)
        m.finish()


def pressure_shell():
    # Two radiused side rails continue across the shutter to form a gasket
    # and a proud, swept-back weather hood. Anchor to the shutter centre.
    m = Part("airlock_arch", 36,-17)
    def rim(radius, depth, foot):
        path=[(-3.36-radius,foot,depth)]
        for i in range(9):
            a=pi*(1-i/16)
            path.append((-3.36+radius*cos(a),3.36+radius*sin(a),depth))
        for i in range(9):
            a=pi*(0.5-i/16)
            path.append((3.36+radius*cos(a),3.36+radius*sin(a),depth))
        path.append((3.36+radius,foot,depth))
        return path
    for r1,r2,z1,z2,color in [(0.69,1.58,-0.67,0.74,DARK),
                               (0.77,1.49,0.61,0.99,IVORY),
                               (0.93,1.05,0.92,1.048,SEA)]:
        m.solid(list(zip(rim(r1,z1,-1.2),rim(r1,z2,-1.2),rim(r2,z2,-1.2),
                         rim(r2,z1,-1.2))),color,0.029)
    m.hull([(4.96,3.45,1.2,0.49,0,0.29),(5.13,3.68,1.28,0.62,0,0.29),
            (5.31,3.67,1.21,0.61,0,0.29),(5.54,2.81,0.73,0.28,0,0.29)],SEA,0.047)
    for s in [-1,1]:
        m.hull([(-1.35,0.86,1.6,0.39,s*4.71,0.33),(0.42,0.86,1.6,0.39,s*4.71,0.33),
                (1.61,0.59,1.09,0.29,s*4.53,0.19)],DARK,0.07)
        for y in [1.64,3.04]:
            m.plate([(s*x,y+d) for x,d in [(4.06,-.13),(4.82,-.13),(4.9,.13),(4.06,.13)]],
                    0.49,1.11,GOLD,0.028)
        for i in range(4):
            a = (i+0.5)*pi/8
            m.turn((s*(3.36+1.27*cos(a)),3.36+1.27*sin(a),0),
                   [(0.96,0.105),(1.08,0.105)],DARK,6,"z")
    m.finish()
    m = Part("ring_anchor",47,-17)
    m.hull([(-1.49,0.91,1.52,0.23),(0.16,0.91,1.46,0.23),
            (0.68,0.74,1.27,0.17),(1.93,0.45,0.68,0.16,0,-0.46)],"91806c",0.067,3)
    for s in [-1,1]:
        m.cross([(0.04,1.83),(0.19,1.65),(1.15,0.67),(1.26,0.77),(0.35,1.99)],
                s*0.46-0.075,s*0.46+0.075,IRON,0.018,2)
    m.plate([(-0.59,0.68),(0.59,0.68),(0.4,1.48),(-0.4,1.48)],0.1,0.68,SEA,0.044)
    m.finish()


def torn_utilities():
    # The collar is still held by the inside bead. Outer lips flare and
    # separate into individual strips where the laminate lost its support.
    for j,(name,radius,length) in enumerate([("torn_jacket",1.56,1.62),("torn_wrap",0.677,0.93)]):
        m=Part(name,55+j*6,-17)
        rng=Random(768+j)
        for i in range(14):
            if i in [3,4,9] or (j and i==12):
                continue
            extent=length*rng.uniform(0.49,1.16)
            flare=rng.uniform(0.11,0.43)
            yaw=rng.uniform(-0.087,0.097)
            for liner in [True,False]:
                rings=[]
                for k in range(5):
                    a=TAU*(i+0.03+0.235*k)/14
                    l=extent*(1+0.08*sin(7*a)+0.09*cos(23*a))
                    t=radius*(0.039 if liner else 0.092)
                    path=[]
                    for x,lift,turn in [(0,0,0),(l*0.66,0.06,0.3),(l,flare,1),
                                       (l,flare-0.044,1),(l*0.66,0.016,0.3),(0,-0.044,0)]:
                        r=radius*(1+lift)+t
                        angle=a+yaw*turn
                        path.append((x*(1.05 if liner else 1),r*cos(angle),r*sin(angle)))
                    rings.append(path)
                m.solid(rings, "c69960" if liner else (IVORY if not j else IRON),kind=0 if liner else 2)
        m.finish()
    # A dented, ovalised flange with one missing ear.
    m=Part("flange",66,-17)
    rings=[]
    for i in range(30):
        a=i*TAU/32
        dent=1-0.12*max(0,cos(a*2+1.2))**3
        rings.append([(x+0.12*cos(3*a),r*cos(a)*dent,r*sin(a)) for x,r in
                      [(-0.22,0.71),(-0.19,0.92),(0.09,0.92),(0.17,0.86),(0.17,0.65),(-0.22,0.65)]])
    m.solid(rings,IRON,kind=2)
    m.finish()
    # Sheared concrete cheek, exposing a recess and two projecting rock teeth.
    m=Part("vault_cheek",74,-17)
    for layer in range(5):
        y=1.97-layer*1.53
        r=0.92 if layer in (0,3) else 0.65
        m.solid([[(x,y+d,z) for x,z in [(-3.3,0),(-2.8,0.78),(-0.95,0.85),
                  (reach,0.39),(reach+0.13,-0.27),(-0.42,-0.76),(-3.3,-0.66)]]
                 for d,reach in [(-0.9,0.17),(-0.32,r),(0.51,r-0.24),(0.85,-0.11)]],
                 "997668" if layer%2 else "876958",0.071,kind=3)
    m.finish()


def reclamation():
    # Service lift, standing clear of the main pour. A recessed track and a
    # cage at the lower landing interrupt the tall uninterrupted wall planes.
    m=Part("lift",0,111)
    m.hull([(-0.44,2.11,2.28,0.26),(1.14,2.11,2.28,0.26),
            (2.37,1.64,1.82,0.19),(28.34,1.64,1.82,0.19),
            (29.62,2.17,2.28,0.49),(32.87,2.17,2.28,0.49)],SHALE,0.074)
    m.plate([(-1.39,1.1),(1.39,1.1),(1.39,28.8),(-1.39,28.8)],1.72,1.94,INK,0.055)
    for s in [-1,1]:
        m.plate([(1.22*s,1.53),(1.49*s,1.53),(1.49*s,28.99),(1.22*s,28.99)],1.73,2.23,OXIDE,0.037)
        m.turn((s*0.61,0,2.06),[(1.33,0.099),(29.46,0.099)],IRON,8,kind=2)
    for k in range(6):
        y=3.25+k*4.51
        m.plate([(-1.57,y),(1.57,y),(1.57,y+0.22),(-1.57,y+0.22)],2.12,2.32,IRON,0.028,2)
    m.hull([(5.1,1.67,1.03,0.36,0,2.68),(5.5,1.77,1.16,0.37,0,2.68),
            (8.23,1.77,1.16,0.37,0,2.68),(8.64,1.59,1.03,0.32,0,2.68)],OXIDE,0.056)
    m.plate([(-1.16,6.23),(1.16,6.23),(1.16,7.91),(-1.16,7.91)],3.79,3.92,GLAZE)
    for i in range(-3,4):
        x=i*0.34
        m.plate([(x-0.04,6.16),(x+0.04,6.16),(x+0.04,8.03),(x-0.04,8.03)],3.86,4,IRON,kind=2)
    m.hull([(32.81,2.39,2.49,0.63),(33.27,2.39,2.49,0.63),
            (33.94,1.73,1.96,0.43)],OXIDE,0.071)
    m.finish()
    # Prefabricated, shadowed access arcade and tapered outer ribs.
    m=Part("gallery",13,111)
    m.plate([(-6.8,0),(6.8,0),(6.8,4.61),(-6.8,4.61)],-1.05,0.14,INK)
    for i in [-1,0,1]:
        x=4.42*i
        for s in [-1,1]:
            m.plate([(x+s*w,y) for w,y in [(1.97,0),(2.2,0),(2.2,4.38),(0.01,4.38),
                         (0.01,3.71),(1.21,3.71),(1.97,2.67)]],-0.09,1.19,SAND,0.049)
        for h in [0.69,1.08,1.47,1.86]:
            m.plate([(x-1.52,h),(x+1.52,h),(x+1.52,h+0.16),(x-1.52,h+0.16)],0,0.43,SHALE)
    m.hull([(4.28,6.96,1.12,0.2,0,0.59),(4.55,6.96,1.33,0.2,0,0.59),
            (4.91,6.96,1.12,0.2,0,0.59)],SHALE,0.043)
    m.finish()
    # Recessed discharge throat. Both lips stay inside the existing barrel.
    m=Part("throat",37,111)
    for index in range(10):
        a=TAU*index/10
        b=a+0.955*TAU/10
        rings=[]
        for t in [a+(b-a)*j/5 for j in range(6)]:
            rings.append([(r*cos(t),r*sin(t),z) for r,z in [(11.32,0),(11.32,-3.49),
                  (10.78,-3.49),(10.72,-3.16),(11.06,-2.65),(11.06,-0.63),(10.57,0)]])
        m.solid(rings, SHALE if index%3 else COPPER)
    m.finish()


def brine_pumps():
    # Gear reduction housing with cast cooling fins, eccentric hub, shaft
    # couplings and a raised manifold. Sized to clear the screw travel.
    m=Part("pump",61,111)
    m.hull([(-0.12,1.59,0.91,0.2),(0.23,1.59,0.91,0.2),
            (0.43,1.31,0.67,0.18)],DARK,0.051)
    m.turn((0,0.94,0),[(-1.47,0.38),(-1.31,0.69),(0.59,0.69),
                        (0.8,0.77),(1.24,0.77),(1.4,0.41)],SEA,14,"x")
    for i in range(7):
        x=-1.12+0.216*i
        m.turn((x,0.94,0),[(0,0.67),(0.014,0.78),(0.082,0.78),(0.099,0.67)],
               IRON,12,"x",kind=2)
    m.turn((0.93,0.92,0),[(0.32,0.51),(0.69,0.58),(0.81,0.54),
                          (0.86,0.37),(0.9,0.32)],OXIDE,14,"z")
    m.turn((0.93,0.92,0),[(0.88,0.26),(1.01,0.26),(1.08,0.18)],DARK,8,"z")
    for i in range(6):
        a=TAU*i/6
        m.turn((0.93+0.43*cos(a),0.92+0.43*sin(a),0),[(0.8,0.061),(0.91,0.061)],GOLD,6,"z")
    for s in [-1,1]:
        m.turn((s*1.43,0.94,0),[(-0.25,0.29),(0.23,0.29)],OXIDE,12,"x")
    m.finish()
    # One wall shoe has lost its cover, leaving an open drain and
    # exposed inner aggregate. Foot extends into the berm.
    m=Part("wall_shoe",69,111)
    m.plate([(-1.73,-1.23),(1.73,-1.23),(1.31,0.73),(0.61,1.86),
             (-0.52,1.76),(-1.49,1.21)],-1.12,1.47,SHALE,0.11)
    m.plate([(-0.82,0.12),(0.77,0.12),(0.53,0.94),(-0.54,0.94)],1.32,1.58,INK,0.07)
    for j in range(-1,2):
        x=j*0.37
        m.plate([(x-0.06,0),(x+0.06,0),(x+0.06,1.06),(x-0.06,1.06)],1.52,1.64,OXIDE)
    m.finish()


def contact_ao(mesh):
    # The site probes cannot resolve a bolt or a folded jacket. Bake one
    # short-range diffuse visibility per split corner in the same UV2 channel
    # as the kit's hand-authored shelter. Sun and ground bounce stay live.
    tree=BVHTree.FromPolygons([v.co for v in mesh.vertices],
                              [list(t.vertices) for t in mesh.loop_triangles],all_triangles=True)
    directions=[]
    for j in range(20):
        z=((j+0.5)/20)**0.5
        a=2.399963*j
        r=(1-z*z)**0.5
        directions.append(Vector((r*cos(a),r*sin(a),z)))
    cache={}
    def visibility(index,n):
        key=(index,tuple(n))
        if key not in cache:
            start=mesh.vertices[index].co+n*0.009
            transform=n.to_track_quat("Z","Y")
            total=0.0
            for d in directions:
                t=tree.ray_cast(start,transform@d,0.87)[3]
                if t is not None:
                    total+=1-t/0.87
            cache[key]=round(1.0-0.59*total/len(directions),4)
        return cache[key]
    return visibility


def export_parts():
    # Interleaved UV, colour and finish are corner attributes. Weld only identical
    # corners, preserving hard seams and metric bevel projections.
    with (TEMP / "fittings.bin").open("wb") as dst:
        kit = bpy.data.scenes.get("00  Fabrication   /   Blender modules") or bpy.context.scene
        for obj in sorted(kit.objects, key=lambda o: o.name):
            if obj.type != "MESH":
                continue
            if obj.scale != Vector((1,1,1)) or obj.rotation_euler.to_matrix() != Matrix.Identity(3):
                raise ValueError(f"Apply scale and rotation before export on {obj.name}")
            mesh = obj.data
            mesh.calc_loop_triangles()
            shelter = contact_ao(mesh)
            uv = mesh.uv_layers["Metres"].data
            vertices = {}
            ids = []
            for tri in mesh.loop_triangles:
                mat = mesh.materials[tri.material_index]
                color = tuple(v**(1/2.2) for v in mat.diffuse_color[:3])+(1.,)
                for i in reversed(tri.loops):
                    pos = mesh.vertices[mesh.loops[i].vertex_index].co
                    normal = mesh.corner_normals[i].vector
                    key = (from_blender(pos),from_blender(normal),tuple(uv[i].uv),
                           color,(mat["finish"],shelter(mesh.loops[i].vertex_index,normal)))
                    ids.append(vertices.setdefault(key,len(vertices)))
            name = obj.name.encode("utf8")
            dst.write(struct.pack("<III",len(name),len(vertices),len(ids)))
            dst.write(name)
            for attribute in zip(*vertices):
                for value in attribute:
                    dst.write(struct.pack("<%df" % len(value),*value))
            dst.write(struct.pack("<%di" % len(ids), *ids))
            print(f"{obj.name:16s}  {len(ids)//3:5d} triangles")


if __name__ == "__main__":
    TEMP.mkdir(exist_ok=True)
    if "--" not in sys.argv or "export" not in sys.argv[sys.argv.index("--")+1:]:
        if bpy.data.filepath:
            raise RuntimeError("Use a blank --factory-startup scene to generate the kit")
        bpy.ops.wm.read_factory_settings(use_empty=True)
        biospheres()
        utilities()
        canyons()
        salt()
        eden()
        pressure_shell()
        torn_utilities()
        reclamation()
        brine_pumps()
        bpy.context.preferences.filepaths.save_version = 0
        bpy.context.preferences.filepaths.file_preview_type = "NONE"
        bpy.ops.wm.save_as_mainfile(filepath=str(TEMP / "Remnants.blend"))
    export_parts()
