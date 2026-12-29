"""Fabrique la voiture et les arbres de l'app (modèles originaux).

Blender --background --factory-startup --python Tools/make_models.py -- App/Resources [aperçu.png]
"""
import bpy, math, sys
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


def smooth_table(table, t):
    """Interpolation douce (Catmull-Rom) d'une table dont la 1re colonne est la position."""
    i = max(0, min(len(table) - 2, next((k for k in range(len(table) - 1) if t <= table[k + 1][0]), len(table) - 2)))
    a, b, c, d = table[max(i - 1, 0)], table[i], table[i + 1], table[min(i + 2, len(table) - 1)]
    h = c[0] - b[0]
    u = (t - b[0]) / h
    r = []
    for k in range(1, len(b)):
        m1 = (c[k] - a[k]) / (c[0] - a[0]) * h
        m2 = (d[k] - b[k]) / (d[0] - b[0]) * h
        r.append((2*u**3 - 3*u**2 + 1)*b[k] + (u**3 - 2*u**2 + u)*m1 + (-2*u**3 + 3*u**2)*c[k] + (u**3 - u**2)*m2)
    return r


def loft(name, ring_at, stations, closed, materials, pick):
    rings = [ring_at(y) for y in stations]
    n = len(rings[0])
    verts = [v for ring in rings for v in ring]
    faces = []
    for i in range(len(rings) - 1):
        for j in range(n if closed else n - 1):
            k = (j + 1) % n
            faces.append((i*n + j, i*n + k, (i+1)*n + k, (i+1)*n + j))
    if closed:
        faces += [tuple(reversed(range(n))), tuple(range((len(rings)-1)*n, len(rings)*n))]
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    for m in materials:
        mesh.materials.append(m)
    span = n if closed else n - 1
    for p in mesh.polygons:
        p.use_smooth = True
        p.material_index = pick(p.center, p.index % span if p.index < (len(rings) - 1) * span else -1)
    o = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(o)
    bpy.context.view_layer.objects.active = o
    o.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    o.select_set(False)
    return o


def steps(a, b, n):
    return [a + (b - a) * i / n for i in range(n + 1)]


def signed_power(v, p):
    return math.copysign(abs(v) ** p, v)


def make_car():
    paint = material("Paint", (0.87, 0.88, 0.90), 0.35)
    glass = material("Glass", (0.035, 0.10, 0.24), 0.15)
    dark = material("Trim", (0.03, 0.035, 0.05), 0.7)
    red = material("TailLight", (0.75, 0.005, 0.012), 0.4, glow=0.35)
    lamp = material("HeadLight", (0.95, 0.97, 1.0), 0.3, glow=0.6)
    rim = material("Rim", (0.55, 0.58, 0.63), 0.35, 0.4)
    # position, demi-largeur, bas, haut. L'avant est vers -Y.
    body_table = [(-2.32, .60, .34, .52), (-2.22, .80, .25, .61), (-1.9, .92, .20, .71), (-1.35, .965, .18, .80),
                  (-.6, .94, .17, .86), (.2, .93, .17, .89), (.9, .965, .17, .93), (1.45, .99, .18, .96),
                  (1.95, .95, .22, .95), (2.2, .87, .29, .92), (2.32, .76, .36, .86)]

    def body_ring(y):
        w, lo, hi = smooth_table(body_table, y)
        mid, half = (lo + hi) / 2, (hi - lo) / 2
        ring = []
        for k in range(72):
            a = 2 * math.pi * k / 72
            c, s = math.cos(a), math.sin(a)
            # Flancs légèrement rentrés vers le haut.
            taper = 1 - 0.07 * max(s, 0) ** 2
            ring.append((w * taper * signed_power(c, .42), y, mid + half * signed_power(s, .62)))
        return ring

    def body_pick(c, j):
        # Les limites suivent les lignes du maillage, pour des découpes nettes.
        a = min(j, (35 - j) % 72) if j >= 0 else None      # 0 = milieu du flanc, 17 = dessus
        side = a is not None and a <= 17
        if side and c.y > 2.08 and 1 <= a <= 9: return 2   # feux arrière, enroulés sur l'angle
        if side and c.y < -2.0 and 2 <= a <= 7: return 3   # phares
        if a is None: return 0
        if not side and (abs(c.y) > 2.05 or c.z < .27): return 1
        return 0

    ys = steps(-2.32, -1.9, 14) + steps(-1.9, 1.9, 60)[1:] + steps(1.9, 2.32, 20)[1:]
    body = loft("Body", body_ring, ys, True, [paint, dark, red, lamp], body_pick)
    axles = [(-1.38, "F"), (1.36, "R")]
    for y, _ in axles:
        bpy.ops.mesh.primitive_cylinder_add(vertices=48, radius=.395, depth=3, location=(0, y, .36), rotation=(0, math.pi/2, 0))
        cutter = bpy.context.object
        cutter.data.materials.append(dark)
        # On ne creuse que les côtés : le centre reste plein.
        for side in (-1, 1):
            c = cutter.copy(); c.data = cutter.data.copy(); bpy.context.collection.objects.link(c)
            c.scale.z = .12; c.location.x = side * .90
            bpy.context.view_layer.update()
            b = body.modifiers.new("arch", "BOOLEAN"); b.operation = "DIFFERENCE"; b.object = c
            bpy.context.view_layer.objects.active = body
            bpy.ops.object.modifier_apply(modifier=b.name)
            bpy.data.objects.remove(c)
        bpy.data.objects.remove(cutter)

    # Habitacle : vitres sombres, montants et toit peints.
    cabin_table = [(-.95, .74, .84), (-.55, .76, 1.05), (-.1, .755, 1.24), (.3, .75, 1.315), (.75, .735, 1.30),
                   (1.2, .71, 1.17), (1.6, .68, 1.02), (1.95, .64, .92)]

    def cabin_ring(y):
        w, hi = smooth_table(cabin_table, y)
        ring = []
        for k in range(49):
            a = math.pi * k / 48
            c, s = math.cos(a), math.sin(a)
            ring.append((w * (1 - .20 * s) * signed_power(c, .55), y, .80 + (hi - .80) * signed_power(s, .60)))
        return ring

    def cabin_pick(c, j):
        edge = min(j, 47 - j)
        if 9 <= edge <= 12: return 0                       # montants et arches de toit
        if edge > 12 and -.12 < c.y < .92: return 0        # toit
        if edge < 9 and .42 < c.y < .50: return 0          # montant central
        if edge < 9 and c.y > 1.12: return 0               # custode
        return 1

    cabin = loft("Cabin", cabin_ring, steps(-.95, 1.95, 72), False, [paint, glass], cabin_pick)
    parts = [body, cabin]

    def add(o, m, smooth=True):
        o.data.materials.append(m)
        for p in o.data.polygons: p.use_smooth = smooth
        parts.append(o)

    for y, _ in axles:
        for side in (-1, 1):
            x = side * .81
            bpy.ops.mesh.primitive_torus_add(major_segments=40, minor_segments=12, major_radius=.265, minor_radius=.095,
                                             location=(x, y, .36), rotation=(0, math.pi/2, 0))
            t = bpy.context.object; t.scale.z = 1.25; add(t, dark)
            bpy.ops.mesh.primitive_cylinder_add(vertices=32, radius=.23, depth=.10, location=(x, y, .36), rotation=(0, math.pi/2, 0))
            add(bpy.context.object, dark, False)
            for k in range(5):
                a = 2 * math.pi * k / 5
                bpy.ops.mesh.primitive_cube_add(size=1, location=(x + side*.055, y + math.sin(a)*.12, .36 + math.cos(a)*.12), rotation=(-a, 0, 0))
                o = bpy.context.object; o.scale = (.03, .065, .24); add(o, rim, False)
    for side in (-1, 1):
        bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=10, location=(side * .90, -.48, .95))
        o = bpy.context.object; o.scale = (.12, .07, .065); add(o, paint)
    bpy.ops.mesh.primitive_cube_add(size=1, location=(0, 2.325, .52))
    o = bpy.context.object; o.scale = (.42, .02, .09); add(o, rim, False)  # plaque sans numéro
    return join(parts, "Car")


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
car = make_car()
trees = [make_tree("TreeRound", [(0, 0, 4.6, 2.9, 1.0)], 2.4),
         make_tree("TreeTall", [(0, 0, 5.4, 2.4, 1.45)], 2.4),
         make_tree("TreeDouble", [(-.7, 0, 4.2, 2.5, .95), (1.3, .5, 5.7, 2.0, .95)], 2.4)]
export(car, f"{out}/car.glb")
for t, n in zip(trees, ("tree-round", "tree-tall", "tree-double")): export(t, f"{out}/{n}.glb")
print("FACES", len(car.data.polygons), [len(t.data.polygons) for t in trees], [round(v, 2) for v in car.dimensions])

if preview:
    for i, t in enumerate(trees): t.location = (-9 + i * 9, -14, 0)
    front = car.copy(); front.location = (3.4, 0, 0); front.rotation_euler.z = math.radians(215); bpy.context.collection.objects.link(front)
    s = bpy.context.scene
    s.render.engine = "CYCLES"; s.cycles.samples = 24; s.cycles.use_denoising = True
    s.render.resolution_x, s.render.resolution_y = 1100, 700
    world = bpy.data.worlds.new("w"); s.world = world; world.use_nodes = True
    next(n for n in world.node_tree.nodes if n.type == "BACKGROUND").inputs[0].default_value = (.25, .30, .45, 1)
    bpy.ops.mesh.primitive_plane_add(size=80); bpy.context.object.data.materials.append(material("g", (.12, .18, .4)))
    bpy.ops.object.light_add(type="SUN", rotation=(.7, .3, .4)); bpy.context.object.data.energy = 2.5
    bpy.ops.object.camera_add(location=(-1.5, 9.5, 6.5)); cam = bpy.context.object
    cam.rotation_euler = (Vector((1.6, -.5, .5)) - cam.location).to_track_quat("-Z", "Y").to_euler(); cam.data.lens = 50; s.camera = cam
    s.render.filepath = preview; bpy.ops.render.render(write_still=True)
