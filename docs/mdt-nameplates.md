# 在敌方姓名板上提示 MDT 下一波怪物

状态为可行性研究，尚未在游戏内验证。基线为 Personal Setting 1.5.1、正式服接口 120107 和 Mythic Dungeon Tools（MDT）6.3.38。

## 目标

让坦克在两波战斗之间看清下一波要拉哪组怪。直接读取 MDT 选中的路线，不依赖 MDT Helper，不恢复地图扩展。

理想效果是在确认属于下一波的敌方姓名板上方显示金色箭头和波次编号。保留 Platynator 的血条、仇恨颜色和团队标记。进战隐藏提示，脱战后重新判断。姓名板移除时清理标记，避免复用时标到别的怪物上。

## 需要分别解决的两个问题

1. **路线走到了哪一波？** 从 `MythicDungeonToolsAPI:GetDB()` 读取当前副本预设的 `value.pulls`，按怪物种类和刷新点编号整理每波清单。MDT 的 `currentPull` 是编辑器选中项。实战可先手动切换波次，再尝试按累计敌方部队进度估算，保留跳怪、额外引怪后的手动纠正。
2. **眼前的怪属于哪一波？** 通过 `NAME_PLATE_UNIT_ADDED` 和 `C_NamePlate.GetNamePlateForUnit` 找到姓名板。要精确标记，还需把可见单位对应到 MDT 的具体刷新点。姓名板编号会复用，NPC ID 也只能识别怪物种类。

例如，本地 MDT 的通天峰数据里有 7 只飞天轮舞大师（NPC ID 76132），分布在第 1、10、26、27、32 组。它们和流亡战士、耀目太阳祭司都贡献 5 点进度。相邻两组同时可见时，只看种类或点数可能把计划跳过的怪也标出来。

## 第一步仅做姓名板诊断

优先验证开钥后、尚未接怪和两波之间的脱战时段。用野外、普通地下城、无钥石史诗作为对照，再记录大秘境战斗中的差异。每次记录客户端版本、场景和战斗状态。

| 检查项 | 验证内容 |
| --- | --- |
| 单位身份 | 检查 `C_Secrets.ShouldUnitIdentityBeSecret(unit)`，分别记录 `UnitCreatureID`、`UnitGUID`、`UnitName` 是否可读、为空或受限 |
| 单怪进度 | 检查 `C_ScenarioInfo.GetUnitCriteriaProgressValues` 返回的点数和百分比能否参与比较。能显示不代表能比较 |
| 怪群特征 | 测试等级、精英分类、法力资源和可见数量能否区分相邻两组怪。另测姓名板屏幕位置是否可读，以及转动镜头和姓名板堆叠的影响 |
| 标记生命周期 | 用测试图标检查进战隐藏、脱战重算、移出视野清理和姓名板复用，确认不干扰 Platynator |

先用 `issecretvalue` 判断返回值是否受限。受限时只记录状态，不对原值做比较、拼接或持久化。不能假设脱战就能恢复读取权限。

## 如何决定是否继续

- **能可靠区分怪群**，再做单副本原型。用相邻同种怪、巡逻怪、部分怪物不在视野内的场景检查误标。无法确定时隐藏箭头。
- **只能识别种类或粗略特征**，尝试按整组怪物构成筛选候选，明确区分候选提示和已确认目标。
- **无法可靠匹配**，在现有副本面板下展示下一波的怪名、数量和进度贡献，配合 Platynator 已有的单怪进度和手动团队标记，由玩家确认怪群。

## 参考

- 暴雪 12.1.7 接口文档镜像中的[姓名板](https://github.com/Gethe/wow-ui-source/blob/12.1.7/Interface/AddOns/Blizzard_APIDocumentationGenerated/NamePlateDocumentation.lua)、[单位身份](https://github.com/Gethe/wow-ui-source/blob/12.1.7/Interface/AddOns/Blizzard_APIDocumentationGenerated/UnitDocumentation.lua)和[场景进度](https://github.com/Gethe/wow-ui-source/blob/12.1.7/Interface/AddOns/Blizzard_APIDocumentationGenerated/ScenarioInfoDocumentation.lua)。
- [MDT](https://github.com/Nnoggie/MythicDungeonTools) 的 `Midnight/Skyreach.lua` 可用于复核重复怪群。[Platynator](https://www.curseforge.com/wow/addons/platynator) 的 `Display/MythicPlusForcesText.lua` 可用于参考单怪进度显示。
- [PullRoutes](https://www.curseforge.com/wow/addons/pullroutes) 说明了大秘境中将姓名板与具体波次关联的限制。
