"""从原始 Unity 工程导出战斗模型使用的变换曲线，生成标准 RimUnity 动画目录。"""
import argparse
import gzip
import json
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

import yaml


def field(name, value, prop=False):
    return {"name": name, "property": prop, "value": value}


def number(value):
    return {"kind": "number", "number": value}


def keyframes(keys, axis):
    """保留曲线的切线、权重和加权模式。"""
    entries = []
    for key in keys:
        values = [field("time", number(key["time"]), True)]
        for target, source in (("value", "value"), ("inTangent", "inSlope"), ("outTangent", "outSlope"),
                               ("inWeight", "inWeight"), ("outWeight", "outWeight")):
            values.append(field(target, number(key[source][axis]), True))
        values.append(field("weightedMode", {"kind": "integer", "text": str(key.get("weightedMode", 0))}, True))
        entries.append({"kind": "data", "fields": values})
    return {"kind": "data", "fields": [field("keys", {"kind": "array", "items": entries}, True)]}


def clip_record(path):
    """仅读取实际绑定的位移、四元数和缩放，无运行时编辑器依赖。"""
    content = path.read_text(encoding="utf-8").split("AnimationClip:", 1)[1]
    clip = yaml.safe_load(content)
    tracks = []
    for key, prop, axes in (("m_PositionCurves", "m_LocalPosition", "xyz"),
                            ("m_RotationCurves", "m_LocalRotation", "xyzw"),
                            ("m_ScaleCurves", "m_LocalScale", "xyz")):
        for binding in clip[key]:
            keys = binding["curve"]["m_Curve"]
            for axis in axes:
                tracks.append({"kind": "data", "fields": [
                    field("path", {"kind": "string", "text": binding["path"] or ""}),
                    field("type", {"kind": "string", "text": "RimUnity.Transform"}),
                    field("property", {"kind": "string", "text": prop + "." + axis}),
                    field("curve", keyframes(keys, axis))]})
    duration = clip["m_AnimationClipSettings"]["m_StopTime"]
    return {"formatVersion": 1, "name": clip["m_Name"], "type": "AnimationClip", "colorSpace": "Gamma",
            "members": [field("length", number(duration)), field("frameRate", number(clip["m_SampleRate"])),
                        field("tracks", {"kind": "array", "items": tracks})]}


def encode(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"), allow_nan=False).encode("utf-8")


def export(project, output):
    """按实际炮塔控制器绑定的源片段生成可复现的资源包。"""
    names = ("EMSentryRecoil", "PortableEMSentryRecoil", "EMAutocannonRecoil",
             "Railgun145RigidRecoil", "Railgun300RigidRecoil", "Railgun500RigidRecoil")
    files = [project / "Assets/SSR/Turrets/T1/Animations" / (name + ".anim") for name in names]
    files += [project / f"Assets/SSR/Missiles/Game/SiloOpening{i:02}.anim" for i in range(1, 10)]
    records = []
    output.parent.mkdir(parents=True, exist_ok=True)
    with ZipFile(output, "w") as archive:
        for path in files:
            asset = clip_record(path)
            name = asset["name"]
            address = "Animations/" + name
            filename = address + ".json.gz"
            records.append({"id": name, "name": name, "description": name, "path": address, "file": filename,
                            "type": "AnimationClip", "sourcePath": path.relative_to(project).as_posix(), "dependencies": []})
            archive.writestr(ZipInfo(filename), gzip.compress(encode(asset), mtime=0))
        archive.writestr(ZipInfo("catalog.json"), encode({"formatVersion": 2, "owner": "SSR.Combat",
                         "assets": records, "sharedFiles": {}}), compress_type=ZIP_DEFLATED)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("project", type=Path)
    export(parser.parse_args().project.resolve(), Path(__file__).resolve().parents[2] / "1.7/Data/RimUnity/catalog.zip")
