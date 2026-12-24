"""将 1.7 战斗模型的分件网格写入原预制体使用的资源。"""
import base64
import json
import struct
from bisect import bisect_left, bisect_right
from pathlib import Path
from zlib import crc32

from UnityPy.classes.generated import AABB, MinMaxAABB, Vector3f
from UnityPy.helpers.MeshHelper import MeshHandler


def read_model_meshes(filename):
    """按名称读取 glTF 的网格分件，将图集坐标转换为 Unity UV。"""
    source = Path(__file__).with_name("Models") / filename
    doc = json.loads(source.read_text(encoding="utf-8"))
    buffer, = doc["buffers"]
    data = base64.b64decode(buffer["uri"].split(",", 1)[1])

    def attribute(index):
        """按访问器的偏移与步长读取模型属性。"""
        accessor = doc["accessors"][index]
        view = doc["bufferViews"][accessor["bufferView"]]
        width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[accessor["type"]]
        code = {5123: "H", 5125: "I", 5126: "f"}[accessor["componentType"]]
        item = struct.Struct(f"<{width}{code}")
        offset = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
        stride = view.get("byteStride", item.size)
        return [item.unpack_from(data, offset + i * stride) for i in range(accessor["count"])]

    meshes = {}
    for model in doc["meshes"]:
        primitive, = model["primitives"]
        fields = primitive["attributes"]
        positions = attribute(fields["POSITION"])
        normals = attribute(fields["NORMAL"])
        uvs = [(u, 1 - v) for u, v in attribute(fields["TEXCOORD_0"])]
        indices = [i for i, in attribute(primitive["indices"])]
        meshes[model["name"]] = positions, normals, uvs, indices
    return meshes


def mesh_bounds(positions):
    """求网格的轴向范围和 Unity 使用的中心半径包围盒。"""
    axes = list(zip(*positions))
    lo, hi = tuple(map(min, axes)), tuple(map(max, axes))
    center = Vector3f(*((low + high) / 2 for low, high in zip(lo, hi)))
    extent = Vector3f(*((high - low) / 2 for low, high in zip(lo, hi)))
    return AABB(center, extent), MinMaxAABB(m_Min=Vector3f(*lo), m_Max=Vector3f(*hi))


def write_mesh(mesh, positions, normals, uvs, indices, bones=None, colors=None):
    """按原网格的顶点流布局写回单材质三角面与可见范围。"""
    skinned = bones is not None
    layout = [(c.stream, c.offset, c.format, c.dimension)
              for c in mesh.m_VertexData.m_Channels if c.dimension]
    expected = [(0, 0, 0, 3), (0, 12, 0, 3)]
    if colors is not None:
        expected += [(1, 0, 2, 4), (1, 4, 0, 2), (2, 0, 10, 1)]
    else:
        expected += [(1, 0, 0, 2), (2, 0, 10, 1)] if skinned else [(0, 24, 0, 2)]
    submesh, = mesh.m_SubMeshes
    if layout != expected or mesh.m_IndexFormat != 0 or submesh.topology != 0:
        raise ValueError(f"{mesh.m_Name} 的顶点流或索引格式与模型写入布局不符")

    raw = bytearray()
    if skinned:
        for p, n in zip(positions, normals, strict=True):
            raw.extend(struct.pack("<6f", *p, *n))
        raw.extend(bytes(-len(raw) % 16))
        for i, uv in enumerate(uvs):
            if colors is not None:
                raw.extend(colors[i])
            raw.extend(struct.pack("<2f", *uv))
        raw.extend(bytes(-len(raw) % 16))
        for bone in bones:
            raw.extend(struct.pack("<I", bone))
    else:
        for p, n, uv in zip(positions, normals, uvs, strict=True):
            raw.extend(struct.pack("<8f", *p, *n, *uv))
    mesh.m_VertexData.m_VertexCount = submesh.vertexCount = len(positions)
    mesh.m_VertexData.m_DataSize = bytes(raw)
    mesh.m_IndexBuffer = list(struct.pack(f"<{len(indices)}H", *indices))
    submesh.indexCount = len(indices)
    mesh.m_LocalAABB, _ = mesh_bounds(positions)
    submesh.localAABB = mesh.m_LocalAABB
    mesh.save()


def model_skin(prefab, rig_id):
    """从预制体中找到使用指定网格的蒙皮，沿用它的骨骼顺序。"""
    pending = [prefab]
    while pending:
        game_object = pending.pop()
        for item in game_object.m_Component:
            component = item.component
            if component.type.name == "Transform":
                pending.extend(child.read().m_GameObject.read() for child in component.read().m_Children)
            elif component.type.name == "SkinnedMeshRenderer":
                renderer = component.read()
                if renderer.m_Mesh.path_id == rig_id:
                    return renderer
    raise ValueError(f"{prefab.m_Name} 中找不到指定网格的蒙皮")


def replace_rigid_parts(mesh, parts):
    """保留其他骨骼的几何，将替换分件从各自骨骼的局部空间写回网格。"""
    reader = MeshHandler(mesh)
    reader.process()
    positions, normals, uvs, bones, indices = [], [], [], [], []
    kept = {}
    for i, (bone, *_) in enumerate(reader.m_BoneIndices):
        if bone in parts:
            continue
        kept[i] = len(positions)
        positions.append(reader.m_Vertices[i])
        normals.append(reader.m_Normals[i])
        uvs.append(reader.m_UV0[i])
        bones.append(bone)
    for face in reader.get_triangles()[0]:
        if any(i in kept for i in face):
            indices.extend(kept[i] for i in face)

    for bone, (model_positions, model_normals, model_uvs, model_indices) in parts.items():
        bind = mesh.m_BindPose[bone]
        #刚性骨骼的反向旋转就是绑定矩阵旋转部分的转置。
        rotation = ((bind.e00, bind.e10, bind.e20), (bind.e01, bind.e11, bind.e21),
                    (bind.e02, bind.e12, bind.e22))
        offset = len(positions)
        for x, y, z in model_positions:
            x, y, z = x - bind.e03, y - bind.e13, z - bind.e23
            positions.append(tuple(a*x + b*y + c*z for a, b, c in rotation))
        for x, y, z in model_normals:
            normals.append(tuple(a*x + b*y + c*z for a, b, c in rotation))
        bones.extend([bone] * len(model_positions))
        uvs.extend(model_uvs)
        indices.extend(offset + i for i in model_indices)
        _, mesh.m_BonesAABB[bone] = mesh_bounds(model_positions)
    write_mesh(mesh, positions, normals, uvs, indices, bones)


def replace_box_payload(env):
    """共用原材质、预制体和发射挂点，只替换弹体的两处网格资源。"""
    root = "assets/ssr/turrets/t1/"
    rig = env.container[root + "models/missilebox_riggedruntime.asset"]
    prefab = env.container[root + "game/missilebox.prefab"].read()
    slots = []
    for index, ref in enumerate(model_skin(prefab, rig.path_id).m_Bones):
        bone = ref.read()
        if bone.m_GameObject.read().m_Name == "Missile":
            slots.append((bone.m_Father.read().m_GameObject.read().m_Name, index))
    slots.sort()
    if [name for name, _ in slots] != ["Slot01", "Slot02", "Slot03", "Slot04"]:
        raise ValueError(f"箱式发射架的备弹骨骼与四个槽位不符：{slots}")
    payload = read_model_meshes("MissileBoxPayload.gltf")["MissileBoxPayload"]
    write_mesh(env.container[root + "game/missileboxpayload.asset"].read(), *payload)
    replace_rigid_parts(rig.read(), {index: payload for _, index in slots})


def replace_autocannon_recoil(env):
    """让轴座跟随俯仰骨骼，滑动炮管跟随原炮口所在的制退骨骼。"""
    rig = env.container["assets/ssr/turrets/t1/models/emautocannon_riggedruntime.asset"]
    prefab = env.container["assets/ssr/prefab/turrett1_emg_2x.prefab"].read()
    skin = model_skin(prefab, rig.path_id)
    bones = [ref.read().m_GameObject.read().m_Name for ref in skin.m_Bones]
    meshes = read_model_meshes("EMAutocannonBarrel.gltf")
    mesh = rig.read()
    replace_rigid_parts(mesh, {bones.index(name): meshes[name] for name in ("Pitch", "Recoil")})
    return mesh, skin


def bind_sentry_rotor(env, model, prefab_name):
    """按电磁哨戒原模型的分件拆开枪管和机匣，保留独立的瞄准炮口。"""
    source = f"assets/ssr/turrets/t1/models/{model}"
    rig = env.container[source + "_riggedruntime.asset"]
    prefab = env.container[f"assets/ssr/prefab/{prefab_name}.prefab"].read()
    skin = model_skin(prefab, rig.path_id)
    bones = [ref.read().m_GameObject.read().m_Name for ref in skin.m_Bones]
    housing, rotor = bones.index("Recoil"), bones.index("FirePoint")
    parent = skin.m_Bones[housing].read()
    muzzle = skin.m_Bones[rotor].read()
    parts = {ref.read().m_GameObject.read().m_Name: ref for ref in parent.m_Children}

    #原 FBX 的枪管和三道箍圈一起转动。用原分件顶点识别烘焙网格中的对应顶点。
    barrel_parts = {"立方体.011", "柱体.002", "柱体.003", "柱体.004"}
    samples = []
    for path, ref in env.container.items():
        if path != source + ".fbx" or ref.type.name != "Mesh":
            continue
        part = ref.read()
        if part.m_Name in parts:
            reader = MeshHandler(part)
            reader.process()
            bone = rotor if part.m_Name in barrel_parts else housing
            #分件预制体的局部旋转将 FBX 顶点映射到蒙皮空间。
            samples.extend((-y, z, -x, bone) for x, y, z in reader.m_Vertices)
    samples.sort()
    xs = [point[0] for point in samples]

    mesh = rig.read()
    reader = MeshHandler(mesh)
    reader.process()
    vertices = mesh.m_VertexData
    channel = vertices.m_Channels[13]
    if (channel.format, channel.dimension) != (10, 1) or any(b[0] == rotor for b in reader.m_BoneIndices):
        raise ValueError(f"{model} 的刚性蒙皮或炮口骨骼与原模型不符")
    stream = reader.get_streams(vertices.m_Channels, vertices.m_VertexCount)[channel.stream]
    raw = bytearray(vertices.m_DataSize)
    groups = {housing: [], rotor: []}
    tolerance = 1e-5
    for i, ((x, y, z), weights) in enumerate(zip(reader.m_Vertices, reader.m_BoneIndices, strict=True)):
        if weights[0] != housing:
            continue
        nearby = samples[bisect_left(xs, x - tolerance):bisect_right(xs, x + tolerance)]
        matches = {bone for _, sy, sz, bone in nearby if abs(y - sy) <= tolerance and abs(z - sz) <= tolerance}
        if len(matches) != 1:
            raise ValueError(f"{model} 无法确定顶点 {i} 所属的枪管或机匣")
        bone, = matches
        groups[bone].append((x, y, z))
        if bone == rotor:
            struct.pack_into("<I", raw, stream.offset + i * stream.stride + channel.offset, bone)
    vertices.m_DataSize = bytes(raw)
    for bone, points in groups.items():
        bind = mesh.m_BindPose[bone]
        rows = ((bind.e00, bind.e01, bind.e02, bind.e03), (bind.e10, bind.e11, bind.e12, bind.e13),
                (bind.e20, bind.e21, bind.e22, bind.e23))
        local = [tuple(a*x + b*y + c*z + d for a, b, c, d in rows) for x, y, z in points]
        _, mesh.m_BonesAABB[bone] = mesh_bounds(local)

    #将枪管自身的空挂点对准炮口，复用同一绑定姿态的空骨骼槽。炮口仍单独跟随俯仰。
    barrel_ref = parts["立方体.011"]
    barrel = barrel_ref.read()
    barrel.m_LocalPosition, barrel.m_LocalRotation, barrel.m_LocalScale = (
        muzzle.m_LocalPosition, muzzle.m_LocalRotation, muzzle.m_LocalScale)
    barrel.save()
    node = barrel.m_GameObject.read()
    node.m_Name = "Rotor"
    node.save()
    skin.m_Bones[rotor] = barrel_ref
    skin.save()
    mesh.m_BoneNameHashes[rotor] = crc32(b"/Rotor", mesh.m_BoneNameHashes[housing])
    mesh.save()
