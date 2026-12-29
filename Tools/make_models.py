"""Fabrique les arbres et les objets de toit (modèles originaux). Les voitures : voir make_cars.py.

Blender --background --factory-startup --python Tools/make_models.py -- App/Resources
"""
import bpy, sys
from mathutils import Vector, noise

out = sys.argv[sys.argv.index("--") + 1]


def lin(h): return tuple(((c/255)/12.92 if c/255<=.04045 else ((c/255+.055)/1.055)**2.4) for c in (h>>16&255,h>>8&255,h&255))
def mat(n,h,rough=.95,glow=0):
    m=bpy.data.materials.get(n)
    if m: return m
    m=bpy.data.materials.new(n); m.use_nodes=True; b=next(x for x in m.node_tree.nodes if x.type=='BSDF_PRINCIPLED')
    b.inputs['Base Color'].default_value=(*lin(h),1); b.inputs['Roughness'].default_value=rough
    if glow: b.inputs['Emission Color'].default_value=(*lin(h),1); b.inputs['Emission Strength'].default_value=glow
    return m
def done(o,m,flat=True):
    o.data.materials.clear(); o.data.materials.append(m)
    for p in o.data.polygons: p.use_smooth=not flat
    return o
def blob(x,y,z,r,sz,m,seed,sub=2):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=sub,radius=r,location=(0,0,0)); o=bpy.context.object
    for v in o.data.vertices: v.co*=1+.16*noise.noise(v.co*1.1/r*1.3+Vector((seed*7.3,0,0)))
    o.scale=(1,1,sz); o.location=(x,y,z); return done(o,m)
def cyl(x,y,z,r,h,m,n=8,r2=None):
    bpy.ops.mesh.primitive_cone_add(vertices=n,radius1=r,radius2=r if r2 is None else r2,depth=h,location=(x,y,z+h/2)); return done(bpy.context.object,m)
def box(x,y,z,a,b,h,m):
    bpy.ops.mesh.primitive_cube_add(size=1,location=(x,y,z+h/2)); o=bpy.context.object; o.scale=(a,b,h); return done(o,m)
def save(name,parts):
    bpy.ops.object.select_all(action='DESELECT')
    for o in parts:o.select_set(True)
    bpy.context.view_layer.objects.active=parts[0]; bpy.ops.object.transform_apply(location=True,rotation=True,scale=True); bpy.ops.object.join()
    o=parts[0]; bpy.ops.export_scene.gltf(filepath=f'{out}/{name}.glb',export_format='GLB',use_selection=True,export_yup=True,export_texcoords=False); print(name,len(o.data.polygons)); bpy.ops.object.delete()
bpy.ops.object.select_all(action='SELECT'); bpy.ops.object.delete()
leaf=mat('Leaf',0x2F8F88); top=mat('LeafTop',0x5DB8A0); dark=mat('LeafDark',0x1F6E74); bark=mat('Bark',0x9A6A4C); pink=mat('Bloom',0xC58BB4); pinkt=mat('BloomTop',0xE3B3CF)
def leafy(a,b,c): return [cyl(0,0,0,.3,2.6,bark,6,.2),blob(0,0,4.5,2.7,.9,b,1),blob(-1.5,.5,3.8,1.7,.85,a,2),blob(1.4,-.6,4.0,1.8,.85,a,3),blob(.4,.4,6.0,1.7,.85,c,4)]
save('tree-leafy',leafy(dark,leaf,top)); save('tree-blossom',leafy(pink,pink,pinkt))
save('tree-pine',[cyl(0,0,0,.25,1.4,bark,6)]+[cyl(0,0,1.1+i*1.7,2.3-i*.5,2.7,[dark,leaf,leaf,top][i],8,0) for i in range(4)])
save('tree-poplar',[cyl(0,0,0,.25,1.8,bark,6),blob(0,0,5.2,1.5,2.4,leaf,5),blob(.2,.1,7.4,.95,1.8,top,6)])
u=mat('Unit',0x9AA6C8); ud=mat('UnitDark',0x55618C); wood=mat('Wood',0xA88A78); grass=mat('Grass',0x2F8F88)
save('roof-unit',[box(0,0,0,3.2,2.2,1.5,u),cyl(-.7,0,1.5,.65,.25,ud,10),cyl(.8,0,1.5,.65,.25,ud,10),box(3.4,1.2,0,1.6,1.6,1.0,ud)])
save('roof-garden',[box(0,0,0,7,5,.35,wood),box(-1.7,.9,.35,2.8,2.4,.3,grass),box(1.9,-1,.35,2.4,2.2,.3,grass),blob(-1.9,1,1.7,1.2,.95,leaf,1,1),blob(-.9,.6,1.3,.8,.95,top,2,1),blob(2.1,-1,1.5,1.0,.95,dark,3,1),blob(1.3,-.6,1.1,.6,.95,top,4,1)])
save('roof-tank',[cyl(a,b,0,.1,2.2,ud,5) for a in(-.9,.9) for b in(-.9,.9)]+[cyl(0,0,2.2,1.4,2.6,wood,12),cyl(0,0,4.8,1.6,1.1,ud,12,0)])

# Mobilier des parcs
glowp=mat('Petal',0xE3B3CF)
petal2=mat('Petal2',0xF0D9A0)
wood=mat('Wood',0xA88A78)
ud=mat('UnitDark',0x55618C)
stone=mat('Stone',0x9AA6C8)
water=mat('Water',0x58B8E0,.3)
save('park-bush',[blob(0,0,.55,.95,.8,leaf,7,2),blob(1.0,.3,.45,.7,.8,top,8,1),blob(-.9,.3,.42,.7,.8,dark,9,1)])
import random
random.seed(4)
save('park-flowers',[cyl(0,0,0,1.7,.22,dark,10,1.6)]+[blob(random.uniform(-1.1,1.1),random.uniform(-1.1,1.1),.4,.3,.9,[glowp,petal2,top][i%3],i,1) for i in range(12)])
save('park-bench',[box(0,0,.42,2.2,.6,.12,wood),box(0,-.3,.7,2.2,.1,.5,wood),box(-.8,0,0,.12,.5,.42,ud),box(.8,0,0,.12,.5,.42,ud)])
save('park-fountain',[cyl(0,0,0,3.2,.6,stone,20),cyl(0,0,.5,2.8,.16,water,20),cyl(0,0,.5,.35,1.4,stone,10),cyl(0,0,1.8,.5,.3,stone,14,1.3),cyl(0,0,2.05,1.15,.08,water,14)])
