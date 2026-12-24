"""为三种炮塔绑定左右防御转轴、固定发射筒和独立翻盖。"""
from collections import defaultdict
from copy import copy
from math import cos, hypot, sin, tau
from zlib import crc32

from UnityPy.classes import PPtr
from UnityPy.classes.generated import ComponentPair, GameObject, Quaternionf, Transform, Vector3f
from UnityPy.helpers.MeshHelper import MeshHandler

from CombatModelMeshes import mesh_bounds, model_skin, replace_autocannon_recoil, write_mesh


def components(points, faces):
    """把同位置的 UV 接缝焊接到同一组，区分筒身、端环和转轴。"""
    parent = {}

    def root(v):
        while parent[v] != v:
            parent[v] = parent[parent[v]]
            v = parent[v]
        return v

    welded = {}
    for face in faces:
        for v in face:
            parent.setdefault(v, v)
            same = welded.setdefault(tuple(round(x, 5) for x in points[v]), v)
            parent[root(v)] = root(same)
            parent[root(v)] = root(face[0])
    groups = defaultdict(list)
    for i in parent:
        groups[root(i)].append(i)
    for group in groups.values():
        bounds, _ = mesh_bounds([points[i] for i in group])
        yield bounds.m_Center, group


def append_node(template, value):
    """沿用包内类型表，分配不与原资源冲突的本地对象编号。"""
    entry = copy(template)
    file = entry.assets_file
    entry.path_id = max(file.objects) + 1
    file.objects[entry.path_id] = entry
    entry.save_typetree(value)
    return PPtr(m_FileID=0, m_PathID=entry.path_id, assetsfile=file)


def bind_rack(mesh, skin, scale, bore_uv):
    """按模型的原始轴座定位四个筒口。机关炮沿用上排网格补齐下排。"""
    reader = MeshHandler(mesh)
    reader.process()
    points = list(reader.m_Vertices)
    normals = list(reader.m_Normals)
    uvs = list(reader.m_UV0)
    colors = list(reader.m_Colors) if reader.m_Colors else None
    bones = [b[0] for b in reader.m_BoneIndices]
    faces = reader.get_triangles()[0]
    indices = [i for face in faces for i in face]
    nodes = [ref.read() for ref in skin.m_Bones]
    names = [node.m_GameObject.read().m_Name for node in nodes]
    main = names.index("Yaw")
    emg = "DefenceLYaw" not in names
    changed = set()

    def origin(i):
        """所有防御转轴的静止姿态均与模型轴向一致。"""
        b = mesh.m_BindPose[i]
        return -b.e03, -b.e13, -b.e23

    def attach(parent, name, center):
        """同步写入节点层级、蒙皮索引和绑定矩阵。"""
        holder = nodes[parent]
        local = Vector3f(*(a - b for a, b in zip(center, origin(parent))))
        node = Transform([], skin.m_Bones[parent], holder.m_GameObject, local,
                         Quaternionf(0, 0, 0, 1), Vector3f(1, 1, 1))
        ref = append_node(holder.object_reader, node)
        go = GameObject([ComponentPair(ref)], True, 0, name, 0)
        node.m_GameObject = append_node(nodes[main].m_GameObject.read().object_reader, go)
        node.set_object_reader(ref.deref())
        holder.m_Children.append(ref)
        matrix = copy(mesh.m_BindPose[main])
        matrix.e03, matrix.e13, matrix.e23 = (-v for v in center)
        mesh.m_BindPose.append(matrix)
        mesh.m_BoneNameHashes.append(crc32(("/" + name).encode(), mesh.m_BoneNameHashes[parent]))
        mesh.m_BonesAABB.append(mesh_bounds([(0, 0, 0)])[1])
        skin.m_Bones.append(ref)
        nodes.append(node)
        changed.update((parent, len(nodes) - 1))
        return len(nodes) - 1

    def fit_lid(verts, pitch, slot):
        """保留原端盖的凹面，筒身前封板改作内膛底面，铰轴分向上下两侧。"""
        bounds, _ = mesh_bounds([points[v] for v in verts])
        x, y = bounds.m_Center.x, bounds.m_Center.y
        front = max(points[v][2] for v in verts)
        z = front - .0032 * scale
        sign = 1 if slot < 2 else -1
        tube = attach(pitch, "Tube" + str(slot + 1), (x, y, z))
        cap = attach(tube, "Cap", (x, y + sign * .012 * scale, z))
        rim = []
        for v in verts:
            px, py, pz = points[v]
            depth = (front - pz) / scale
            #筒身的前端与原端盖相嵌，依半径分开两者。
            if depth < .01 and abs(hypot(px - x, py - y) / scale - .00952) > .0001:
                bones[v] = cap
                points[v] = (px, py, front - depth * scale * .0032 / .009784)
                continue
            bones[v] = tube
            if depth < .01 and normals[v][2] > .9:
                rim.append(v)
        if len(rim) != 32:
            raise ValueError(f"{mesh.m_Name} 的发射筒端面顶点数不符")
        metal = uvs[rim[0]]
        edge = next(uvs[v] for v in verts if bones[v] == cap)
        for v in rim:
            px, py, _ = points[v]
            points[v] = (px, py, z - .072 * scale)
            uvs[v] = bore_uv

        def vertex(pos, normal, uv):
            """各分件沿用当前炮塔的图集和顶点布局。"""
            points.append(tuple(a + b * scale for a, b in zip((x, y, z), pos)))
            normals.append(normal)
            uvs.append(uv)
            bones.append(tube)
            if colors is not None:
                colors.append(colors[rim[0]])

        #沿截面旋转生成固定端环和连续内壁，各道折边保留独立法线。
        profile = ((.0095, -.0065), (.0118, -.0065), (.0118, 0), (.0086, 0), (.0086, -.072))
        for (r0, h0), (r1, h1), uv in zip(profile, profile[1:], (edge, edge, metal, bore_uv)):
            start = len(points)
            length = hypot(h1 - h0, r1 - r0)
            for j in range(32):
                u, v = cos(tau * j / 32), sin(tau * j / 32)
                normal = (u * (h1-h0) / length, v * (h1-h0) / length, (r0-r1) / length)
                for r, h in ((r0, h0), (r1, h1)):
                    vertex((u*r, v*r, h), normal, uv)
                a, b = start + j*2, start + (j+1) % 32*2
                indices.extend((a, b, a+1, b, b+1, a+1))

        #横销贯穿盖板边缘，与固定筒环共用同一根铰轴。
        start = len(points)
        for j in range(8):
            u, v = cos(tau * j / 8), sin(tau * j / 8)
            for dx in (-.005, .005):
                vertex((dx, sign * .012 + .0016*u, .0016*v), (0, u, v), edge)
            a, b = start + j*2, start + (j+1) % 8*2
            indices.extend((a, b, a+1, b, b+1, a+1))
        for j in range(1, 7):
            a = start + 2*j
            indices.extend((start, a+2, a, start+1, a+1, a+3))

    if emg:
        groups = list(components(points, [f for f in faces if bones[f[0]] == main]))
    for side in ("L", "R"):
        if emg:
            x = -.29374 if side == "L" else .28523
            yaw = attach(main, f"Defence{side}Yaw", (x, .42444, -.06791))
            pitch = attach(yaw, f"Defence{side}Pitch", (x, .49293, -.06791))
            attach(pitch, f"Defence{side}FirePoint", (x, .49293, .001318))
            #筒座的三层圆柱只跟随偏航，中心轮盘随筒组俯仰。
            for c, vertices in groups:
                if abs(c.x - x) < .001 and abs(c.z + .0678) < .001 and c.y > .42:
                    for v in vertices:
                        bones[v] = yaw if c.y < .46 else pitch
        else:
            pitch = names.index(f"Defence{side}Pitch")
            groups = list(components(points, [f for f in faces if bones[f[0]] == pitch]))
        x, y, z = origin(pitch)
        tubes = defaultdict(list)
        for c, vertices in groups:
            if abs(abs(c.x - x) - .0178*scale) < .0001 and abs(c.y-y) < .014*scale:
                tubes[int(c.x > x) + (2 if c.y < y else 0)].extend(vertices)
        if emg:
            for i in range(2):
                upper = tubes[i]
                lower = {}
                for v in upper:
                    px, _, pz = points[v]
                    points[v] = (px, points[v][1] + .01264*scale + y - .49420, pz)
                    lower[v] = len(points)
                    points.append((px, points[v][1] - .02548*scale, pz))
                    normals.append(normals[v])
                    uvs.append(uvs[v])
                    bones.append(main)
                indices.extend(lower[v] for face in faces if face[0] in lower for v in face)
                tubes[i+2] = list(lower.values())
        for i in range(4):
            verts = tubes[i]
            if len(verts) != 680:
                raise ValueError(f"{mesh.m_Name} {side} 筒位 {i+1} 缺少筒身或端环")
            fit_lid(verts, pitch, i)
    local = defaultdict(list)
    for bone, pt in zip(bones, points, strict=True):
        if bone in changed:
            local[bone].append(tuple(a-b for a, b in zip(pt, origin(bone))))
    for i in changed:
        nodes[i].save()
        if local[i]:
            _, mesh.m_BonesAABB[i] = mesh_bounds(local[i])
    skin.save()
    write_mesh(mesh, points, normals, uvs, indices, bones, colors)


def bind_defenses(env):
    """机关炮主炮管与防御筒使用同一份修改后的网格。"""
    bind_rack(*replace_autocannon_recoil(env), 1.5, (.0078125, .8203125))
    for model, prefab, scale, bore_y in (("railgun145", "3x", 1, .6484375), ("railgun300", "5x", .8, .2265625)):
        rig = env.container[f"assets/ssr/turrets/t1/models/{model}_riggedruntime.asset"]
        obj = env.container[f"assets/ssr/prefab/turrett1_{prefab}.prefab"].read()
        bind_rack(rig.read(), model_skin(obj, rig.path_id), scale, (.0078125, bore_y))
