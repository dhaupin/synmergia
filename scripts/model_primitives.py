# The ONE box primitive for every generated body.
#
# Why this file exists: `box()` had been retyped into ten generators, and every
# copy that retyped it kept a `/ 2.0` scale. `primitive_cube_add(size=1.0)`
# ALREADY builds a 1 m cube, so dividing by two drew every box at HALF its
# authored size while `sph()` / `cone()` / `cyl()` stayed honest. The visible
# result was a body of shrunken cuboids floating off its own bones: each box
# collapsed toward its own centre while the skeleton kept the authored spacing.
#
# The same line has now been found and fixed three times by three lanes (the
# hero in round 59, the nine NPC bodies in round 93, the enemy roster in round
# 94). That is the signature of a second copy, not of a hard bug: the fix is to
# have ONE body for the primitive and alias it everywhere else.
#
# The `/ 2.0` belongs only to the engine's default `size=2.0` cube, which no
# generator here uses.
#
# Deterministic: no rng anywhere.

import bpy
from mathutils import Euler


def box(name, size, loc, material, rot=(0, 0, 0)):
    """A box of the authored metric size, at `loc`, optional XYZ rotation.

    `size` is the full extent per axis in metres -- a helm authored
    (0.23, 0.25, 0.22) measures 0.23 x 0.25 x 0.22 m in the file and in the
    game. Callers pass metric numbers; this function must not rescale them.
    """
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc)
    o = bpy.context.active_object
    o.name = name
    o.scale = (size[0], size[1], size[2])
    if rot != (0, 0, 0):
        o.rotation_euler = Euler(rot, "XYZ")
    o.data.materials.append(material)
    return o
