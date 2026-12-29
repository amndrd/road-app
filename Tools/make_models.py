"""Fabrique les arbres de l'app (modèles originaux). Les voitures : voir make_cars.py.

Blender --background --factory-startup --python Tools/make_models.py -- App/Resources [aperçu.png]
"""
import bpy, sys
from mathutils import Vector

args = sys.argv[sys.argv.index("--") + 1:]
out = args[0]
preview = args[1] if len(args) > 1 else None


def material(name, rgb, rough=0.6, metal=0.0, glow=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    n = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    n.inputs["Base Color"].default_value = (*rgb, 1)
    n.inputs["Roughness"].default_value = rough
    n.inputs["Metallic"].default_value = metal
    if glow:
        n.inputs["Emission Color"].default_value = (*rgb, 1)
        n.inputs["Emission Strength"].default_value = glow
    return m


def join(parts, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in parts: o.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    bpy.ops.object.join()
    parts[0].name = name
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return parts[0]


def make_tree(name, blobs, trunk_height):
    """Arbre stylisé : quelques boules douces sur un tronc court."""
    leaf = bpy.data.materials.get("Leaf") or material("Leaf", (0.012, 0.16, 0.165), 0.95)
    bark = bpy.data.materials.get("Bark") or material("Bark", (0.36, 0.17, 0.10), 0.95)
    bpy.ops.mesh.primitive_cylinder_add(vertices=8, radius=.28, depth=trunk_height, location=(0, 0, trunk_height / 2))
    trunk = bpy.context.object; trunk.data.materials.append(bark)
    parts = [trunk]
    for x, y, z, r, tall in blobs:
        bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=10, radius=r, location=(x, y, z))
        o = bpy.context.object; o.scale.z = tall; o.data.materials.append(leaf)
        for p in o.data.polygons: p.use_smooth = True
        parts.append(o)
    return join(parts, name)


def export(o, path):
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_texcoords=False)


bpy.ops.object.select_all(action="SELECT"); bpy.ops.object.delete()
trees = [make_tree("TreeRound", [(0, 0, 4.6, 2.9, 1.0)], 2.4),
         make_tree("TreeTall", [(0, 0, 5.4, 2.4, 1.45)], 2.4),
         make_tree("TreeDouble", [(-.7, 0, 4.2, 2.5, .95), (1.3, .5, 5.7, 2.0, .95)], 2.4)]
for t, n in zip(trees, ("tree-round", "tree-tall", "tree-double")): export(t, f"{out}/{n}.glb")
print("FACES", [len(t.data.polygons) for t in trees])

if preview:
    for i, t in enumerate(trees): t.location = (-9 + i * 9, 0, 0)
    s = bpy.context.scene
    s.render.engine = "CYCLES"; s.cycles.samples = 24; s.cycles.use_denoising = True
    s.render.resolution_x, s.render.resolution_y = 1100, 700
    world = bpy.data.worlds.new("w"); s.world = world; world.use_nodes = True
    next(n for n in world.node_tree.nodes if n.type == "BACKGROUND").inputs[0].default_value = (.25, .30, .45, 1)
    bpy.ops.mesh.primitive_plane_add(size=80); bpy.context.object.data.materials.append(material("g", (.12, .18, .4)))
    bpy.ops.object.light_add(type="SUN", rotation=(.7, .3, .4)); bpy.context.object.data.energy = 2.5
    bpy.ops.object.camera_add(location=(-3, 34, 14)); cam = bpy.context.object
    cam.rotation_euler = (Vector((0, 0, 3.5)) - cam.location).to_track_quat("-Z", "Y").to_euler(); cam.data.lens = 50; s.camera = cam
    s.render.filepath = preview; bpy.ops.render.render(write_still=True)
