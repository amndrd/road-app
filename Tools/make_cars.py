"""Prépare les voitures du garage à partir de trois modèles Sketchfab (crédits : voir README).

Blender --background --factory-startup --python Tools/make_cars.py -- SOURCES App/Resources/Cars [Design/voitures.blend] [aperçu.png]

SOURCES contient les archives décompressées : a (Low Poly Car), c (Asset of low-poly cars Part 2, qui reprend la partie 1).
Chaque voiture : l'avant vers -Y, en mètres, posée au sol, avec un nœud « body » et quatre nœuds « wheel_.. »
et des matières nommées (Paint, Accent, Rim...) que l'app recolore.
"""
import bpy, collections, math, sys
from mathutils import Matrix, Vector

args = sys.argv[sys.argv.index("--") + 1:]
SRC, OUT = args[0], args[1]
BLEND = args[2] if len(args) > 2 else None
PREVIEW = args[3] if len(args) > 3 else None

LOOK = {  # couleur, rugosité, lumière
    "Paint": ((.87, .88, .90), .35, 0), "Accent": ((.05, .06, .08), .4, 0), "Glass": ((.03, .06, .12), .15, 0),
    "Trim": ((.03, .035, .045), .7, 0), "HeadLight": ((1, .95, .78), .3, .6), "TailLight": ((.8, .01, .01), .4, .4),
    "Rim": ((.5, .53, .58), .35, 0), "Tire": ((.02, .022, .028), .9, 0), "Brake": ((.7, .03, .02), .5, 0),
}
ROLES = list(LOOK)


def material(name):
    m = bpy.data.materials.get(name)
    if m: return m
    rgb, rough, glow = LOOK[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.diffuse_color = (*rgb, 1)
    n = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    n.inputs["Base Color"].default_value = (*rgb, 1)
    n.inputs["Roughness"].default_value = rough
    if glow:
        n.inputs["Emission Color"].default_value = (*rgb, 1)
        n.inputs["Emission Strength"].default_value = glow
    return m


class Shape:
    """Voiture en cours de travail : sommets, faces (indices, rôle) et numéro de roue de chaque sommet."""
    def __init__(self, verts, faces, wheel, island):
        self.verts, self.faces, self.wheel, self.island = verts, faces, wheel, island

    def copy(self):
        return Shape([v.copy() for v in self.verts], list(self.faces), list(self.wheel), list(self.island))

    def hub(self, w):
        p = [v for v, k in zip(self.verts, self.wheel) if k == w]
        return Vector([(min(q[i] for q in p) + max(q[i] for q in p)) / 2 for i in range(3)])

    def body(self): return [i for i, w in enumerate(self.wheel) if w is None]

    def bend(self, f):
        """Déforme la carrosserie ; les roues suivent leur moyeu sans se déformer."""
        hubs = {w: self.hub(w) for w in range(4)}
        moved = {w: Vector((f(h).x, f(h).y, h.z)) - h for w, h in hubs.items()}
        self.verts = [f(v) if w is None else v + moved[w] for v, w in zip(self.verts, self.wheel)]
        return self

    def scale_wheels(self, k):
        hubs = {w: self.hub(w) for w in range(4)}
        self.verts = [v if w is None else Vector((hubs[w].x + (v.x - hubs[w].x), hubs[w].y + (v.y - hubs[w].y) * k,
                                                  hubs[w].z * k + (v.z - hubs[w].z) * k)) for v, w in zip(self.verts, self.wheel)]
        return self

    def without(self, islands):
        self.faces = [f for f in self.faces if self.island[f[0][0]] not in islands]
        return self

    def tops(self):
        """Hauteur du dessus de la carrosserie, près de l'axe, tous les 10 cm."""
        t = {}
        for (idx, _) in self.faces:
            p = [self.verts[i] for i in idx]
            if self.wheel[idx[0]] is not None or min(abs(q.x) for q in p) > .3: continue
            a, b = min(q.y for q in p), max(q.y for q in p)
            for k in range(math.floor(a * 10), math.ceil(b * 10) + 1): t[k] = max(t.get(k, 0), max(q.z for q in p))
        return t

    def extent(self): return min(v.y for v in self.verts), max(v.y for v in self.verts)


def ramp(points):
    def f(x):
        if x <= points[0][0]: return points[0][1] + x - points[0][0]
        for (a, b), (c, d) in zip(points, points[1:]):
            if x <= c: return b + (d - b) * (x - a) / (c - a)
        return points[-1][1] + x - points[-1][0]
    return f


# MARK: Lecture des modèles

def islands(mesh):
    parent = list(range(len(mesh.vertices)))
    def find(a):
        while parent[a] != a: parent[a] = parent[parent[a]]; a = parent[a]
        return a
    for e in mesh.edges: parent[find(e.vertices[0])] = find(e.vertices[1])
    return [find(i) for i in range(len(parent))]


def role(kind, c, p, n, island):
    """Rôle d'une face d'après sa couleur d'origine et sa place. p : centre (avant vers -Y), n : normale."""
    r, g, b = c
    x = abs(p.x)
    dark = max(c) < 60
    if r > 140 and g < 70 and b < 40:
        if island == 16: return "Brake"
        if kind == "berline" and r > 200: return "Accent"
        return "TailLight"
    if r > 220 and g > 200 and b < 215 and g - b > 15: return "HeadLight"
    if b > r + 8: return "Glass"
    if kind == "muscle":
        if island == 61 and p.z > .5: return "HeadLight"
        if dark and x < .36 and n.z > .88: return "Accent"
    if kind == "gt":
        if r == g == b and r > 160: return "Accent"
        if r > 100 and g < 100: return "Paint"
    if kind == "legende":
        if r > 200: return "Accent"
        if 18 <= r < 60: return "Paint"
    if dark:
        belt = {"berline": .78, "muscle": .80, "supercar": .74, "gt": .86, "legende": .62, "familiale": .90}[kind]
        if kind == "supercar" and p.y > .55: return "Trim"
        if kind == "gt" and (p.y > 1.75 or p.y < -1.0): return "Trim"
        return "Glass" if p.z > belt else "Trim"
    return "Paint"


def read_pack():
    bpy.ops.import_scene.fbx(filepath=f"{SRC}/c/source/car assets part2.fbx")
    image = bpy.data.images.load(f"{SRC}/c/textures/Albedo.png")
    (w, h), pixels = image.size, list(image.pixels)
    bpy.context.view_layer.update()
    names = {"audi": "berline", "mustang_2": "muscle", "lambo_2": "supercar", "Bmw": "gt", "Ford": "legende", "Mazda": "familiale"}
    shapes = {}
    for source, kind in names.items():
        o = bpy.data.objects[source]
        world = [o.matrix_world @ v.co for v in o.data.vertices]
        lo, hi = [min(p[i] for p in world) for i in range(3)], [max(p[i] for p in world) for i in range(3)]
        # Quart de tour : l'avant passe de -X à -Y.
        verts = [Vector((-(p.y - (lo[1] + hi[1]) / 2), p.x - (lo[0] + hi[0]) / 2, p.z - lo[2])) for p in world]
        isl = islands(o.data)
        groups = collections.defaultdict(list)
        for i, k in enumerate(isl): groups[k].append(i)
        size = {k: len(v) for k, v in groups.items()}
        wheel, tires = [None] * len(verts), {}
        for k, ids in groups.items():
            ys, zs = [verts[i].y for i in ids], [verts[i].z for i in ids]
            if len(ids) >= 70 and max(zs) < .75 and .3 < max(ys) - min(ys) < .75:
                y, x = (max(ys) + min(ys)) / 2, sum(verts[i].x for i in ids)
                n = (0 if y < 0 else 2) + (0 if x < 0 else 1)
                for i in ids: wheel[i] = n
                if max(ys) - min(ys) > tires.get(n, (0, 0))[0]: tires[n] = (max(ys) - min(ys), k)
        uv, faces = o.data.uv_layers.active.data, []
        flip = o.matrix_world.determinant() < 0
        for f in o.data.polygons:
            ids = tuple(f.vertices)
            u = sum((uv[l].uv for l in f.loop_indices), Vector((0, 0))) / f.loop_total
            at = (int(u.y % 1 * h) % h * w + int(u.x % 1 * w) % w) * 4
            colour = tuple(round(v * 255) for v in pixels[at:at + 3])
            if wheel[ids[0]] is not None:
                name = "Tire" if isl[ids[0]] == tires[wheel[ids[0]]][1] else "Rim"
            else:
                centre = sum((verts[i] for i in ids), Vector()) / len(ids)
                a, b, c = (verts[i] for i in ids[:3])
                normal = (b - a).cross(c - a).normalized() * (-1 if flip else 1)
                name = role(kind, colour, centre, normal, size[isl[ids[0]]])
            faces.append((tuple(reversed(ids)) if flip else ids, name))
        shapes[kind] = Shape(verts, faces, wheel, isl)
    return shapes


def read_classic():
    before = set(bpy.data.objects)
    bpy.ops.import_scene.fbx(filepath=f"{SRC}/a/source/car3.fbx")
    bpy.context.view_layer.update()
    parts = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    roles = {"Carcamero_ma": "Paint", "Material.029": "Glass", "Material.028": "Trim", "Material.026": "HeadLight",
             "Material.032": "Rim", "Material.025": "HeadLight", "Material.030": "TailLight", "Material.027": "Tire", "Material.031": "Rim"}
    numbers = {"WFR": 0, "WFL": 1, "WRR": 2, "WRL": 3}
    verts, faces, wheel, isl = [], [], [], []
    for o in parts:
        start, n = len(verts), numbers.get(o.name.split(".")[0])
        own = islands(o.data)
        flip = o.matrix_world.determinant() < 0
        verts += [o.matrix_world @ v.co for v in o.data.vertices]
        wheel += [n] * len(o.data.vertices)
        isl += [start + k for k in own]
        for f in o.data.polygons:
            ids = tuple(start + i for i in f.vertices)
            name = next(v for k, v in roles.items() if o.data.materials[f.material_index].name.startswith(k))
            faces.append((tuple(reversed(ids)) if flip else ids, name))
    k = 4.75 / (max(v.y for v in verts) - min(v.y for v in verts))
    cy, z = (max(v.y for v in verts) + min(v.y for v in verts)) / 2, min(v.z for v in verts)
    return Shape([Vector((v.x * k, (v.y - cy) * k, (v.z - z) * k)) for v in verts], faces, wheel, isl)


# MARK: Nouveaux modèles

def new_roof(shape, belt, start, heights):
    """Change la ligne de toit derrière `start`, au-dessus de la ceinture de caisse."""
    tops, target = shape.tops(), ramp(heights)
    def f(v):
        if v.z <= belt or v.y <= start: return v.copy()
        a = v.y * 10
        k = math.floor(a)
        top = tops.get(k, 0) + (tops.get(k + 1, tops.get(k, 0)) - tops.get(k, 0)) * (a - k)
        gain = (min(max(target(v.y), 0), heights[0][1]) - belt) / max(top - belt, .08)
        return Vector((v.x, v.y, belt + (v.z - belt) * gain))
    return shape.bend(f)


def stretch(shape, points):
    f = ramp(points)
    return shape.bend(lambda v: Vector((v.x, f(v.y), v.z)))


def repaint(shape, pick):
    def centre(ids): return sum((shape.verts[i] for i in ids), Vector()) / len(ids)
    shape.faces = [(f, r if shape.wheel[f[0]] is not None or r == "TailLight" else pick(centre(f)) or r) for f, r in shape.faces]
    return shape


def recentre(shape):
    a, b = shape.extent()
    m = (a + b) / 2
    shape.verts = [Vector((v.x, v.y - m, v.z)) for v in shape.verts]
    return shape


def lift(shape, ground, cabin, belt, wide=1.0):
    """Garde au sol plus haute et habitacle plus haut, pour un SUV."""
    return shape.bend(lambda v: Vector((v.x * wide, v.y, v.z + ground + max(v.z - belt, 0) * cabin)))


def wing_islands(shape):
    """Aileron : pièces isolées, à l'arrière et en hauteur."""
    found = collections.defaultdict(list)
    for v, k in zip(shape.verts, shape.island): found[k].append(v)
    a, b = shape.extent()
    return {k for k, p in found.items() if min(q.y for q in p) > b - .75 and min(q.z for q in p) > .62 and len(p) < 100
            and max(q.z for q in p) > .95}


def add_wing(shape, donor, dy, dz, scale=1.0):
    keep = wing_islands(donor)
    ids = [i for i, k in enumerate(donor.island) if k in keep]
    base, index = len(shape.verts), {}
    for i in ids:
        index[i] = base + len(index)
        v = donor.verts[i]
        shape.verts.append(Vector((v.x * scale, v.y + dy, v.z + dz)))
        shape.wheel.append(None)
        shape.island.append(base + donor.island[i])
    shape.faces += [(tuple(index[i] for i in f), r) for f, r in donor.faces if f[0] in index]
    return shape


def lineup():
    p = read_pack()
    p["classique"] = read_classic()
    for k, s in p.items(): print("BASE", k, [round(v, 2) for v in s.extent()], [tuple(round(c, 2) for c in s.hub(w)) for w in (0, 2)],
                                 "ailerons", len(wing_islands(s)), {k: round(v, 2) for k, v in sorted(s.tops().items()) if k % 3 == 0})
    b = {k: (lambda k=k: p[k].copy()) for k in p}
    cars = {}
    cars["berline"] = b["berline"]()
    cars["grande-berline"] = recentre(stretch(b["berline"](), [(-.85, -.85), (.75, 1.30)]))
    cars["break"] = new_roof(b["berline"](), .72, -.1, [(-.1, 1.20), (.8, 1.20), (1.7, 1.18), (2.0, 1.12), (2.1, 1.05)])
    cars["break"] = recentre(stretch(cars["break"], [(-.6, -.6), (.75, .93)]))
    cars["familiale"] = b["familiale"]()
    suv = new_roof(b["familiale"](), .84, .1, [(.1, 1.43), (1.2, 1.43), (2.0, 1.40), (2.25, 1.32), (2.4, 1.22)])
    cars["suv"] = lift(suv, .17, .22, .95, 1.03).scale_wheels(1.16)
    city = new_roof(b["familiale"](), .84, .1, [(.1, 1.43), (1.2, 1.42), (2.0, 1.38), (2.25, 1.28), (2.4, 1.18)])
    city = stretch(city, [(-2.4, -1.98), (-1.85, -1.70), (-1.0, -.85), (.85, .55), (1.72, 1.42), (2.4, 1.68)])
    cars["citadine"] = recentre(lift(city, .02, .16, .95, .95))
    pick = new_roof(b["familiale"](), .84, .1, [(.1, 1.43), (.62, 1.42), (.9, 1.02), (2.4, 1.02)])
    pick = stretch(pick, [(-.95, -.95), (.62, .35), (.85, .75), (1.7, 1.6), (2.4, 2.75)])
    pick = repaint(pick, lambda c: "Glass" if .42 < c.y < .8 and abs(c.x) < .56 and c.z > 1.06
                   else "Trim" if c.y > .8 and abs(c.x) < .66 and c.z > .97 else None)
    cars["pick-up"] = recentre(lift(pick, .24, .25, .95, 1.04).scale_wheels(1.24))
    cars["muscle"] = b["muscle"]()
    cars["classique"] = b["classique"]()
    cars["coupe-sport"] = b["gt"]().without(wing_islands(p["gt"]))
    cars["supercar"] = b["supercar"]().without(wing_islands(p["supercar"]))
    hyper = stretch(b["supercar"]().without(wing_islands(p["supercar"])), [(-2.15, -2.35), (-1.5, -1.5), (1.8, 1.8), (2.15, 2.4)])
    cars["hypercar"] = recentre(hyper.bend(lambda v: Vector((v.x * 1.04, v.y, v.z if v.z < .55 else .55 + (v.z - .55) * .88))))
    cars["legende"] = b["legende"]()
    cars["gt-circuit"] = b["gt"]()
    cars["supercar-circuit"] = add_wing(b["supercar"]().without(wing_islands(p["supercar"])), p["gt"], -.12, -.02, 1.02)
    cars["muscle-circuit"] = add_wing(b["muscle"](), p["gt"], -.22, .04, .92).bend(lambda v: Vector((v.x * 1.06, v.y, v.z)))
    proto = stretch(b["legende"](), [(-2.15, -2.35), (-1.55, -1.55), (1.8, 1.8), (2.15, 2.45)])
    cars["prototype-circuit"] = recentre(add_wing(proto, p["gt"], .08, -.22, 1.0))
    return cars


# MARK: Écriture

WHEELS = ["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"]


def build(name, shape):
    """Objets Blender : la carrosserie et quatre roues, chacune centrée sur son moyeu."""
    objects = []
    for w in [None, 0, 1, 2, 3]:
        faces = [f for f in shape.faces if shape.wheel[f[0][0]] == w]
        origin = shape.hub(w) if w is not None else Vector()
        used = {i: k for k, i in enumerate(sorted({i for f, _ in faces for i in f}))}
        node = "body" if w is None else WHEELS[w]
        mesh = bpy.data.meshes.new(node)
        mesh.from_pydata([shape.verts[i] - origin for i in used], [], [[used[i] for i in f] for f, _ in faces])
        present = [r for r in ROLES if any(r == q for _, q in faces)]
        for r in present: mesh.materials.append(material(r))
        for poly, (_, r) in zip(mesh.polygons, faces): poly.material_index = present.index(r)
        mesh.validate()
        o = bpy.data.objects.new(node, mesh)
        o.location = origin
        objects.append(o)
    group = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(group)
    for o in objects: group.objects.link(o)
    bpy.context.view_layer.update()
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects: o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=f"{OUT}/{name}.glb", export_format="GLB", use_selection=True, export_yup=True,
                              export_texcoords=False, export_animations=False)
    for o in objects: o.name = f"{name} · {o.name.split('.')[0]}"
    root = bpy.data.objects.new(name, None)
    group.objects.link(root)
    for o in objects: o.parent = root
    a, b = shape.extent()
    print("CAR", name, len(shape.faces), "faces, longueur %.2f, hauteur %.2f, roue %.3f" % (b - a, max(v.z for v in shape.verts), shape.hub(0).z))
    return root


bpy.ops.object.select_all(action="SELECT"); bpy.ops.object.delete()
cars = lineup()
for o in list(bpy.data.objects): bpy.data.objects.remove(o)
bpy.ops.outliner.orphans_purge(do_recursive=True)
roots = [build(n, s) for n, s in cars.items()]

COLUMNS = 5
for i, r in enumerate(roots): r.location = (i % COLUMNS * 3.4, i // COLUMNS * 6.6, 0)
for i, r in enumerate(roots):
    curve = bpy.data.curves.new("nom", "FONT"); curve.body = r.name; curve.size = .42; curve.align_x = "CENTER"
    t = bpy.data.objects.new("nom " + r.name, curve); t.location = r.location + Vector((0, 2.95, .02)); t.rotation_euler.z = math.pi
    bpy.context.scene.collection.objects.link(t)
s = bpy.context.scene
world = bpy.data.worlds.new("Ciel"); s.world = world; world.use_nodes = True
next(n for n in world.node_tree.nodes if n.type == "BACKGROUND").inputs[0].default_value = (.35, .42, .6, 1)
bpy.ops.object.light_add(type="SUN", rotation=(.7, .35, .5)); bpy.context.object.data.energy = 3
for screen in bpy.data.screens:
    for area in screen.areas:
        if area.type == "VIEW_3D":
            area.spaces[0].shading.type = "MATERIAL"
if PREVIEW:
    s.render.engine = "CYCLES"; s.cycles.samples = 6; s.cycles.use_denoising = True
    s.render.resolution_x, s.render.resolution_y = 1500, 1500
    s.view_settings.view_transform = "Standard"
    centre = Vector((6.8, 9.9, .5))
    bpy.ops.object.camera_add(); cam = bpy.context.object; cam.data.type = "ORTHO"; cam.data.ortho_scale = 27; s.camera = cam
    for suffix, side in (("avant", -1), ("arriere", 1)):
        cam.location = centre + Vector((-14 * side * -1, 18 * side, 19))
        cam.rotation_euler = (centre - cam.location).to_track_quat("-Z", "Y").to_euler()
        s.render.filepath = PREVIEW.replace(".png", f"-{suffix}.png"); bpy.ops.render.render(write_still=True)
if BLEND: bpy.ops.wm.save_as_mainfile(filepath=BLEND, compress=True)
