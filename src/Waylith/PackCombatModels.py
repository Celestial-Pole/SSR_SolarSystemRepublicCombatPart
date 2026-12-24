"""为 1.7 装入战斗模型分件，并将地图直绘用的颜色图集按原有 mip 编码为 BC1。"""
from io import BytesIO
from pathlib import Path

import etcpak
from PIL import Image
import UnityPy
from UnityPy.enums import TextureFormat
from UnityPy.streams import EndianBinaryReader

from ActiveDefenseMeshes import bind_defenses
from CombatModelMeshes import bind_sentry_rotor, replace_box_payload


def encode_atlas(texture, source):
    """逐级编码原有的不透明颜色贴图，末两级用同一组像素填满压缩块。"""
    result = BytesIO()
    offset = 0
    width, height = texture.m_Width, texture.m_Height
    for _ in range(texture.m_MipCount):
        size = width * height * 3
        image = Image.frombytes("RGB", (width, height), source[offset:offset + size]).convert("RGBA")
        if width < 4 or height < 4:
            block = Image.new("RGBA", (max(width, 4), max(height, 4)))
            for y in range(0, block.height, height):
                for x in range(0, block.width, width):
                    block.paste(image, (x, y))
            image = block
        result.write(etcpak.compress_bc1(image.tobytes(), image.width, image.height))
        offset += size
        width, height = max(1, width // 2), max(1, height // 2)
    if offset != len(source):
        raise ValueError(f"{texture.m_Name} 的 mip 长度与原始数据不符")
    return result.getvalue()


def pack(source, target):
    """更新模型分件，按原对象的资源地址重排共享数据流。"""
    env = UnityPy.load(str(source))
    replace_box_payload(env)
    bind_defenses(env)
    bind_sentry_rotor(env, "emsentry", "turrett1_estg_1x")
    bind_sentry_rotor(env, "portableemsentry", "turrett1_estgp_1x")
    bundle = env.file
    stream_name, = (name for name in bundle.files if name.endswith(".resS"))
    original = bundle.files[stream_name]
    packed = BytesIO()
    for entry in bundle.get_objects():
        if entry.type.name not in ("Texture2D", "Mesh"):
            continue
        asset = entry.read()
        stream = asset.m_StreamData
        if not stream or not stream.size:
            continue
        if stream.path.rsplit("/", 1)[-1] != stream_name:
            raise ValueError(f"{asset.m_Name} 引用了外部数据流 {stream.path}")
        original.Position = stream.offset
        data = original.read_bytes(stream.size)
        if (entry.type.name == "Texture2D" and asset.m_Name.endswith("_BaseColor")
                and asset.m_TextureFormat == TextureFormat.RGB24):
            data = encode_atlas(asset, data)
            asset.m_TextureFormat = TextureFormat.DXT1
            asset.m_CompleteImageSize = len(data)
        packed.write(bytes(-packed.tell() % 16))
        stream.offset = packed.tell()
        stream.size = packed.write(data)
        asset.save()
    replacement = EndianBinaryReader(packed.getvalue())
    replacement.flags = original.flags
    bundle.files[stream_name] = replacement
    target.write_bytes(bundle.save(packer="lz4"))


if __name__ == "__main__":
    bundles = Path(__file__).resolve().parents[2] / "Asset/Windows"
    pack(bundles / "ssr_combat_windows", bundles / "ssr_combat_waylith")
