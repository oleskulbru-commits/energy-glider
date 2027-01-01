"""Bake the Fractures launch and landing markers in Blender."""
import sys
from pathlib import Path

import bpy

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from bake_fractured_spans import Span, solve, IRON, WEB, TRIM, DARK, ENAMEL, CHALK, X, Y, Z

# Alpha zero reserves only the inset glass for emission in fractured_span.
AMBER = (1., .38, .045, 0.)
ICE = (.15, .81, 1., 0.)


def gauge(m, launch):
    # A pair of raised amber bars on the way out. A single, broader blue
    # band marks the receiving side. The folded foot disappears into rock.
    m.beam(-Y*.63 - Z*.22, Y*.63 - Z*.22, .58, .61, IRON, bevel=.10)
    m.beam(-Y*.52 + Z*.10, Y*.52 + Z*.10, .41, .09, WEB, bevel=.03)
    for sign in (-1, 1):
        c = Y*.44*sign + Z*.15
        m.tube([c, c+Z*.032], .067, TRIM, 6)
    m.beam(-Z*.12, Z*.80 + Y*.17, .34, .29, DARK, bevel=.045)
    m.beam(Z*.19 + Y*.034, Z*.45 + Y*.096, .36, .315, ENAMEL if launch else CHALK, bevel=.05)
    for z in ((.55, .81) if launch else (.65,)):
        p = Z*z + Y*(.17*z)
        h = .154 if launch else .26
        w = .241 if launch else .338
        m.beam(p-X*w, p+X*w, .367, h+.08, IRON, Y, .04)
        m.beam(p-X*(w-.027), p+X*(w-.027), .39, h, AMBER if launch else ICE, Y, .03)
    m.beam(Z*.825+Y*.14, Z*.93+Y*.16, .43, .32, TRIM, bevel=.05)


if __name__ == "__main__":
    folder = Path(sys.argv[sys.argv.index("--") + 1])
    folder.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for i, name in enumerate(("launch", "landing")):
        model = Span(name)
        gauge(model, launch=name == "launch")
        model.export(folder).location.x = i * 12.
        solve(folder, [name], False, 144)
    bpy.context.preferences.filepaths.file_preview_type = 'NONE'
    bpy.ops.wm.save_as_mainfile(filepath=str(folder / "fractured_works.blend"))
