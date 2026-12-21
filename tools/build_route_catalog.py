"""Build the runtime lookup from an installed MDT without executing its Lua."""
from pathlib import Path
import json
import re

repo = Path(__file__).resolve().parents[1]
root = (repo / "deploy-path.local.txt").read_text(encoding="utf-8-sig").strip()
mdt = Path(root).parent / "MythicDungeonTools"
version = re.search(r"## Version: (\S+)", (mdt / "MythicDungeonTools.toc").read_text(encoding='utf-8-sig')).group(1)
locale = (mdt / "Locales/zhCN.lua").read_text(encoding="utf-8-sig")
names = dict(re.findall(r'^L\["([^"]+)"\] = "([^"]+)"', locale, re.M))
lines = [
    "-- Generated from Mythic Dungeon Tools Midnight dungeon data and zhCN names.",
    "-- groups[cloneID] = groupID (0 means ungrouped); overrides use the same clone IDs.",
    "local _, addon = ...",
    f'addon.RouteCatalogVersion = "{version}"',
    "addon.RouteCatalog = {",
]

def number(text, pattern):
    return int(re.search(pattern, text).group(1))

def mapping(values):
    return "{" + ",".join(f"[{k}]={v}" for k, v in sorted(values.items())) + "}"

for path in sorted((mdt / "Midnight").glob("*.lua")):
    source = path.read_text(encoding="utf-8-sig")
    idx = number(source, r"local dungeonIndex = (\d+)")
    map_id = number(source, r"\bmapID = (\d+)")
    total = number(source, r"normal = (\d+)")
    entrance = re.search(r'^  \[(\d+)\] = \{\s+\[\d+\] = \{\s+\["type"\] = "dungeonEntrance",([^}]+)', source, re.M)
    assert entrance and source.count('"dungeonEntrance"') == 1, path
    poi = dict(re.findall(r'\["(\w+)"\] = (-?[\d.]+)', entrance[2]))
    # MDT draws an entrance 32 units wide before applying the size multiplier.
    bounds = f'{{{float(poi["x"]):.1f},{float(poi["y"]):.1f},{entrance[1]},{16 * float(poi.get("sizeMult", 1)):g}}}'
    lines.append(f"    [{idx}] = {{ mapID={map_id}, total={total}, entrance={bounds}, enemies={{ -- {path.stem}")
    data = source.split("MDT.dungeonEnemies[dungeonIndex] = {")[1]
    enemies = re.findall(r"^  \[(\d+)\] = \{\n(.*?)^  \},", data, re.M | re.S)
    assert len(enemies) == data.count('["clones"]') > 0, path
    for key, block in enemies:
        fields = dict(re.findall(r'^    \["(\w+)"\] = "?([^",\n]+)', block, re.M))
        name = json.dumps(names.get(fields["name"], fields["name"]), ensure_ascii=False)
        groups, overrides, positions = {}, {}, {}
        clones = block.split('["clones"] = {')[1]
        for clone, body in re.findall(r"^      \[(\d+)\] = \{\n(.*?)^      \},", clones, re.M | re.S):
            values = dict(re.findall(r'^        \["(\w+)"\] = (\d+)', body, re.M))
            groups[int(clone)] = int(values.get("g", 0))
            xy = dict(re.findall(r'^        \["([xy])"\] = (-?[\d.]+)', body, re.M))
            x, y = (round(float(xy[axis]), 1) for axis in "xy")
            positions[int(clone)] = f'{{{x:g},{y:g},{values.get("sublevel", 1)}}}'
            if "count" in values:
                overrides[int(clone)] = int(values["count"])
        assert len(groups) == len(re.findall(r"^      \[\d+\] = \{", clones, re.M)), (path, key)
        row = (f'        [{key}] = {{id={int(fields["id"])}, name={name}, level={int(fields["level"])}, '
               f'count={int(fields["count"])}, groups={mapping(groups)}')
        if fields.get("displayId", "").isdigit() and int(fields["displayId"]) > 0:
            row += f', displayId={int(fields["displayId"])}'
        if fields.get("isBoss") == "true":
            row += ", boss=true"
        if overrides:
            row += ", overrides=" + mapping(overrides)
        lines.append(row + ", positions=" + mapping(positions) + "},")
    lines.append("    }},")
lines.append("}")
(repo / "PersonalSetting/MDTRoute/Catalog.lua").write_text("\n".join(lines) + "\n", encoding="utf-8")
