"""blender -b --factory-startup --python-exit-code 1 -P art/model.py"""
import bpy
import json
import math
from mathutils import Matrix, Vector
from pathlib import Path

root = Path(__file__).resolve().parent
assets = root.parent / 'godot/assets'
out = assets/'desk'
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.scale_length = .1  # 1 BU = 10 cm
scene.render.engine = 'CYCLES'
scene.cycles.samples = 8
scene.cycles.use_denoising = True
scene.render.resolution_x, scene.render.resolution_y = 1920,1080
scene.view_settings.view_transform = 'AgX'
scene.view_settings.look = 'AgX - Medium High Contrast'
scene.world = bpy.data.worlds.new('Blue hour')
scene.world.color = (.24,.28,.34)
scene.name = 'Qingjiang'
objects = scene.collection.objects


def material(name, rgb, rough=.56, metal=0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    node = m.node_tree.nodes.get('Principled BSDF')
    node.inputs['Base Color'].default_value = (*rgb,1)
    node.inputs['Metallic'].default_value = metal
    node.inputs['Roughness'].default_value = rough
    m.diffuse_color = (*rgb,1)
    return m


def texture(m, path, amount):
    nodes, links = m.node_tree.nodes, m.node_tree.links
    surface = nodes.get('Principled BSDF')
    tex = nodes.new('ShaderNodeTexImage')
    tex.location = (-630,350)
    tex.image = bpy.data.images.load(str(path),check_existing=True)
    links.new(tex.outputs['Color'],surface.inputs['Base Color'])
    grain = nodes.new('ShaderNodeTexNoise')
    grain.location = (-610,-80)
    grain.inputs['Scale'].default_value = 265
    bump = nodes.new('ShaderNodeBump')
    bump.location = (-290,-60)
    bump.inputs['Strength'].default_value = amount
    bump.inputs['Distance'].default_value = .002
    links.new(grain.outputs['Fac'],bump.inputs['Height'])
    links.new(bump.outputs['Normal'],surface.inputs['Normal'])
    return tex


def outline(w,h,r):
    for k in range(4):
        a = math.pi*k/2
        x = (w/2-r)*(1 if k in (0,3) else -1)
        y = (h/2-r)*(1 if k<2 else -1)
        for j in range(9):
            yield (x+r*math.cos(a+j*math.pi/16),y+r*math.sin(a+j*math.pi/16))


def profile(name,w,h,r,levels,mats,loc=(0,0,0),ring=False):
    """Closed millwork or stock. Horizontal sections are (inset, height, finish)."""
    verts,faces,ids = [],[],[]
    for inset,z,_ in levels:
        verts.extend((x,y,z) for x,y in outline(w-2*inset,h-2*inset,r-inset))
    n = len(verts)//len(levels)
    for i in range(len(levels) if ring else len(levels)-1):
        for j in range(n):
            k = (j+1)%n
            a,b = i*n,((i+1)*n)%len(verts)
            faces.append((a+j,a+k,b+k,b+j))
            ids.append(levels[i][2])
    if not ring:
        faces.extend([tuple(reversed(range(n))),tuple(range(len(verts)-n,len(verts)))])
        ids.extend([levels[0][2],levels[-1][2]])
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts,[],faces)
    for m in mats:
        mesh.materials.append(m)
    uv = mesh.uv_layers.new()
    for poly,index in zip(mesh.polygons,ids):
        poly.material_index = index
        for loop in poly.loop_indices:
            x,y,z = verts[mesh.loops[loop].vertex_index]
            uv.data[loop].uv = (x/w+.5,y/h+.5)
    ob = bpy.data.objects.new(name,mesh)
    ob.location = loc
    objects.link(ob)
    return ob


def export(name,selection):
    bpy.ops.object.select_all(action='DESELECT')
    for ob in selection:
        ob.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(out/(name+'.glb')),use_selection=True,
                              export_format='GLB',export_cameras=False,export_lights=False)


wood = material('Walnut',(.17,.062,.026),.34)
brass = material('Brass',(.75,.43,.13),.30,.67)
dark = material('Lacquer',(.042,.014,.009),.24)
cloth = material('Baize',(.015,.11,.09),.96)
edge = material('Stock',(.68,.52,.30))
front = material('Print',(.96,.89,.75),.63)
back = material('Vermilion',(.30,.025,.01))
table = (0,-.6,0)
profile('Apron',11.28,7.48,.65,[(.08,-.58,2),(.03,-.53,0),(0,-.48,1),(0,-.46,0),
        (0,-.15,0),(.025,-.125,2)], [wood,brass,dark],table)
profile('Cushion',10.61,6.81,.31,[(0,-.14,0),(0,-.04,0),(.012,-.012,0),(.042,0,0)],[cloth],table)
profile('Rail',11.42,7.62,.73,[(.05,-.16,2),(0,-.105,0),(0,.045,0),(.015,.079,0),
        (.05,.101,1),(.067,.103,0),(.25,.105,1),(.262,.103,0),(.31,.091,0),(.353,.066,2),
        (.36,.044,1),(.37,.031,2),(.39,.025,2),(.406,0,2),(.41,-.16,2)], [wood,brass,dark],table,True)
for x in [-4.94,4.94]:
    for y in [-3.65,2.45]:
        profile('Foot',.58,.58,.10,[(.06,-7.38,2),(.02,-7.34,1),(.02,-7.25,0),(.06,-7.2,0),
                (.052,-1.25,1),(.052,-1.20,2),(0,-1.12,0),(0,-.5,0)],[wood,brass,dark],(x,y,0))
for x in [-4.82,-3.52,-1.9,0,1.9,3.52,4.82]:
    for y in [3.045,-4.245]:
        profile('Pin',.086,.086,.043,[(0,.102,0),(0,.111,0),(.01,.122,0),(.03,.129,0)],[brass],(x,y,0))
export('desk',list(objects))
# Thin buff stock with a rolled rim, red backing and a separate printed face.
card = profile('LongCard',.29,1.18,.019,
    [(.002,-.004,2),(0,-.002,1),(0,.002,1),(.001,.0035,1),(.002,.004,0)],[front,edge,back])
export('card',[card])
texture(cloth,out/'baize.webp',.35)
texture(wood,out/'walnut.webp',.15)
texture(back,out/'reverse.webp',.2)
tex = texture(front,out/'faces.webp',.21)
nodes,links = front.node_tree.nodes,front.node_tree.links
uv = nodes.new('ShaderNodeTexCoord')
uv.location = (-1190,320)
mapping = nodes.new('ShaderNodeMapping')
mapping.location = (-970,350)
mapping.inputs['Scale'].default_value = (1/6,1/4,1)
ao = nodes.new('ShaderNodeAmbientOcclusion')
ao.samples = 5
ao.location = (-325,390)
ao.inputs['Distance'].default_value = .062
links.new(tex.outputs['Color'],ao.inputs['Color'])
links.new(ao.outputs['Color'],nodes.get('Principled BSDF').inputs['Base Color'])
links.new(uv.outputs['UV'],mapping.inputs['Vector'])
links.new(mapping.outputs['Vector'],tex.inputs['Vector'])
card.data.materials[0] = front
card.material_slots[0].link = 'OBJECT'
prints = []
for n,ch in enumerate('上大人孔乙己化三千七十士尔小生八九子佳作仁福禄寿'):
    m = front.copy()
    m.name = ch
    m.use_fake_user = True
    m.node_tree.nodes[mapping.name].inputs['Location'].default_value = (n%6/6,(3-n//6)/4,0)
    prints.append(m)
card.material_slots[0].material = prints[0]
card.location.z = .004

def convert(values):
    # Godot: X right, Y up, Z near. Blender: X right, Z up, -Y near.
    swap = Matrix.Rotation(math.pi/2,4,'X')
    return swap @ Matrix(values).transposed() @ swap.inverted()


camera = bpy.data.cameras.new('Player')
camera.lens = 1215*36/1280
eye = bpy.data.objects.new('Player',camera)
objects.link(eye)
scene.camera = eye
eye.rotation_euler.x = math.radians(35)
eye.location = eye.rotation_euler.to_matrix() @ Vector((0,0,9.6))
layout = root/'layout.json'
if layout.exists():
    data = json.loads(layout.read_text())
    eye.matrix_world = convert(data['camera']) @ Matrix.Rotation(math.pi/2,4,'X')
    for i,item in enumerate(data['cards']):
        obj = card if i==0 else card.copy()
        if i:
            objects.link(obj)
        obj.name = item['name']
        obj.material_slots[0].material = prints[item['tile']]
        obj.matrix_world = convert(item['transform'])
        obj.visible_shadow = not item['name'].startswith('Hand')

# The existing painted panorama sits behind the far rail.
bg = material('River',(.1,.1,.1))
img = texture(bg,assets/'table/qingjiang_night.png',0)
emit = bg.node_tree.nodes.new('ShaderNodeEmission')
bg.node_tree.links.new(img.outputs[0],emit.inputs[0])
bg.node_tree.links.new(emit.outputs[0],bg.node_tree.nodes.get('Material Output').inputs[0])
bpy.ops.mesh.primitive_plane_add(size=2)
sky = bpy.context.object
sky.name = 'River'
sky.data.materials.append(bg)
sky.parent = eye
sky.location = (0,230*15/1215,-15)
sky.scale = (640*15/1215,640/3*15/1215,1)
sky.visible_shadow = False
for name,loc,power,color,size in [('Window',(-4,1,8),910,(1,.88,.69),4.5),
                                 ('Sky',(4,-3,7),550,(.69,.83,1),5.5),
                                 ('Lantern',(4,3,2.4),180,(1,.49,.17),1.6)]:
    lamp = bpy.data.lights.new(name,'AREA')
    lamp.energy,lamp.size,lamp.color = power,size,color
    ob = bpy.data.objects.new(name,lamp)
    objects.link(ob)
    ob.location = loc
    ob.rotation_euler = (-Vector(loc)).to_track_quat('-Z','Y').to_euler()
for area in bpy.context.screen.areas:
    if area.type=='VIEW_3D':
        area.spaces.active.region_3d.view_perspective = 'CAMERA'
        area.spaces.active.overlay.show_overlays = False
        area.spaces.active.shading.color_type = 'TEXTURE'
bpy.ops.object.select_all(action='DESELECT')
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.file.pack_all()
scene.render.filepath = '//render.png'
bpy.ops.wm.save_as_mainfile(filepath=str(root/'Qingjiang.blend'),compress=True)
