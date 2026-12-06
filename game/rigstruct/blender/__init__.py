"""rigstruct.blender -- the Blender side of rigstruct.

The neutral part of rigstruct (`skeleton.json`, `clips.json`, `emotes.json`
and `validate.py`) is stdlib-only and imports nothing from here. This package
builds; the law lives one directory up, so a consumer that only wants to
validate never needs Blender installed.

`build` imports bpy, so it is NOT imported here -- import it explicitly:

    import rigstruct.blender.build as build
"""

__all__ = ["build"]
