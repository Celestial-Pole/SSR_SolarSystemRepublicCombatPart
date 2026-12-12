"""为 1.7 实际使用的炮塔网格烘焙四档精简索引。需要 UnityPy、Node 22 和 meshoptimizer 1.0.1。"""
import io
import json
from pathlib import Path
import struct
import subprocess
import xml.etree.ElementTree as ET

import UnityPy
from UnityPy.helpers.MeshHelper import MeshHandler


ROOT = Path(__file__).resolve().parents[2]
LOD_COUNT = 5


def prefab_meshes(root):
    """只读启用的绘制器，包括火箭架上独立的库存模型。"""
    pending = [root]
    while pending:
        node = pending.pop()
        components = {item.component.type.name: item.component for item in node.m_Component}
        pending.extend(item.read().m_GameObject.read() for item in components["Transform"].read().m_Children)
        if "SkinnedMeshRenderer" in components:
            skin = components["SkinnedMeshRenderer"].read()
            if skin.m_Enabled:
                yield skin.m_Mesh
        if "MeshRenderer" in components and components["MeshRenderer"].read().m_Enabled:
            yield components["MeshFilter"].read().m_Mesh


def rigid_parts(mesh, reader):
    """与 RigidModelMesh 保持相同的材质顺序和骨骼首次出现顺序。"""
    groups = {}
    data = bytes(mesh.m_IndexBuffer)
    weights = reader.m_BoneIndices
    for slot, part in enumerate(mesh.m_SubMeshes):
        if part.topology or part.baseVertex or mesh.m_IndexFormat or part.indexCount % 3:
            raise ValueError(f"{mesh.m_Name} 需要零基址的 16 位三角面")
        faces = struct.iter_unpack("<3H", data[part.firstByte:part.firstByte + part.indexCount * 2])
        for face in faces:
            bone = weights[face[0]][0] if weights else 0
            if weights and any(weights[v][0] != bone for v in face):
                raise ValueError(f"{mesh.m_Name} 有跨骨骼三角面")
            groups.setdefault((slot, bone), []).extend(face)
    return list(groups.values())


def bake_mesh(mesh, stream):
    """保持原顶点编号，运行时按原网格索引签名核对每一块刚体。"""
    reader = MeshHandler(mesh)
    reader.process()
    parts = rigid_parts(mesh, reader)
    vertices = [(*v, *n, *uv) for v, n, uv in
                zip(reader.m_Vertices, reader.m_Normals, reader.m_UV0, strict=True)]
    result = subprocess.run(["node", str(Path(__file__).with_name("SimplifyTurret.cjs"))],
                            input=json.dumps([mesh.m_Name, vertices, parts], allow_nan=False).encode(),
                            stdout=subprocess.PIPE, check=True)
    reduced = json.loads(result.stdout)
    name = mesh.m_Name.encode("utf-8")
    stream.write(struct.pack("<B", len(name)) + name + struct.pack("<II", len(vertices), len(parts)))
    totals = [0] * LOD_COUNT
    for original, levels in zip(parts, reduced, strict=True):
        if len(levels) != LOD_COUNT - 1:
            raise ValueError(f"{mesh.m_Name} 的精简档数与资源布局不符")
        signature = 2166136261
        for index in original:
            signature = ((signature ^ index) * 16777619) & 0xffffffff
        stream.write(struct.pack("<I", signature))
        totals[0] += len(original) // 3
        allowed = set(original)
        for lod, indices in enumerate(levels, 1):
            if not indices or len(indices) % 3 or not allowed.issuperset(indices):
                raise ValueError(f"{mesh.m_Name} 的 LOD{lod} 丢失部件或越过绑定边界")
            stream.write(struct.pack(f"<I{len(indices)}H", len(indices), *indices))
            totals[lod] += len(indices) // 3
    print(mesh.m_Name, *totals, flush=True)
    if any(a <= b for a, b in zip(totals, totals[1:])):
        raise ValueError(f"{mesh.m_Name} 未生成五档递减的网格")
    return totals


def bake():
    """按建筑定义遍历运行资源，同一网格只写一次。"""
    env = UnityPy.load(str(ROOT / "Asset/Windows/ssr_combat_waylith"))
    defs = ET.parse(ROOT / "1.7/Defs/ThingDefs/Bulidings/Buildings_Security_Turrets.xml")
    meshes = {}
    for building in defs.findall("ThingDef"):
        if not building.findtext("defName").startswith("SSR_Turret_"):
            continue
        paths = building.findall(".//leveledPrefabPaths/li") or building.findall(".//prefabPath")
        for path in paths:
            prefab = env.container[path.text.lower()].read()
            for ref in prefab_meshes(prefab):
                meshes[ref.path_id] = ref
    stream = io.BytesIO()
    stream.write(struct.pack("<II", LOD_COUNT, len(meshes)))
    counts = [bake_mesh(ref.read(), stream) for ref in meshes.values()]
    print("合计", *map(sum, zip(*counts)))
    (ROOT / "1.7/Data/TurretLods.bin").write_bytes(stream.getvalue())


if __name__ == "__main__":
    bake()
