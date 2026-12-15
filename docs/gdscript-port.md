# Edgar.Godot 的 GDScript 网格生成内核

[纯算法源码](../addons/edgar.godot/kernel/edgar.gdscript/edgar/)使用带类型的 GDScript 和 Godot 内置数据类型。它接收房间连接图、轮廓、门和约束，返回 `LayoutGrid2D`。算法无需主场景、渲染器、编辑器插件或 .NET。

使用 `.edgar-graph`、Godot 场景或 Tiled 时，走插件的 [EdgarGodotGenerator](../addons/edgar.godot/kernel/edgar_godot_generator.gd) 公共接口。下文介绍直接在游戏中使用算法对象的方式。默认 GD 包已包含算法，**同一工程只保留一份 `edgar/`**，以免重复注册全局类。仅提取算法时，保留完整 `edgar/` 和同级 [MIT 许可](../addons/edgar.godot/kernel/edgar.gdscript/LICENSE)，让 Godot 先扫描 `class_name`。

## 生成两个相连的房间

```gdscript
func make_pair() -> LayoutGrid2D:
	var template := RoomTemplateGrid2D.new(
		PolygonGrid2D.get_square(8), SimpleDoorModeGrid2D.new(1, 1))
	var room := RoomDescriptionGrid2D.new(false, [template])
	var level := LevelDescriptionGrid2D.new()
	level.room_template_repeat_mode_default = RoomTemplateRepeatMode.ALLOW_REPEAT
	if not level.add_room("A", room) or not level.add_room("B", room) or not level.add_connection("A", "B"):
		push_error(level.error)
		return null
	var generator := GraphBasedGeneratorGrid2D.new(level)
	generator.configuration.early_stop_if_iterations_exceeded = 3000
	var layout := generator.generate_layout()
	if layout == null:
		push_error(generator.error)
	return layout
```

成功后可用 `layout.get_room("A").position` 读位置，或遍历 `layout.rooms`。建图失败返回 `false`，原因见 `level.error`；生成失败返回 `null`，原因见 `generator.error`，可能是输入无效、取消或搜索未得到结果。

**直接调用 `generate_layout()` 同步执行，默认不设重试上限。** 对不确定有解的输入，设置迭代上限或 `early_stop_if_time_exceeded`（毫秒）。时间检查不包含预处理，也不保证在一帧内返回。当前没有按帧暂停和恢复搜索的接口。

用 `generator.inject_random_generator(rng)` 注入调用者持有的 `RandomNumberGenerator`。连续生成会推进随机序列。重放时保持环境、初始种子、输入顺序、配置和信号订阅一致。

## 建模约定

- 使用笛卡尔坐标，`TOP` 为 `(0, 1)`，正角度顺时针。轮廓是无孔、无自交、顺时针的正交多边形，不重复起点。`room.outline` 已变换但仍是局部坐标；世界轮廓为 `room.outline.translated(room.position)`，世界门线为 `door.door_line.translated(room.position)`。`room.position` 是变换后的平移量，未必是包围盒左下角。
- `SimpleDoorModeGrid2D.new(length, corner_distance, socket)` 沿各边计算连续门起点。`ManualDoorModeGrid2D.new(entries)` 接受整组 `DoorGrid2D` 门段或整组 `DoorLineGrid2D` 起点闭区间。单点起点配非零门长时需提供方向，零长度门也保留方向。
- 配对门等长、朝向相反，世界端点顺序相反。继承 `DoorSocket` 实现 `is_compatible_with(other)`，非空双方判断必须一致。存在 `DoorType.ENTRANCE` 或 `EXIT` 时，`add_connection(from, to)` 决定方向，`UNDIRECTED` 可用于两端。
- 走廊是度数为 2 的独立房间，两端必须是普通房间。有向连接按 `A → 走廊 → B` 添加。同一对普通房间不能同时直连和通过走廊连接，也不能有平行走廊。`minimum_room_distance` 约束未直接相连的普通房间，包括走廊两端。按矩形分区计算，两轴中至少一轴达到要求即可。
- 重复策略依次取 `level.room_template_repeat_mode_override`、模板 `repeat_mode`、`level.room_template_repeat_mode_default`。默认 `NO_REPEAT`，无可用模板时依次放宽到 `NO_IMMEDIATE`、`ALLOW_REPEAT`。`NO_IMMEDIATE` 使用折叠走廊后的邻接关系。设 `config.throw_if_repeat_mode_not_satisfied = true` 禁止放宽。模板按对象身份区分，共享同一模板才能共享重复限制。
- 用 `level.constraints.append(FixedConfigurationConstraint.new(id, template, position, transformation))` 固定房间，传入 `null` 位置只锁形状。固定走廊要求两个邻居均锁定位置和形状。生成期间输入定义应视为只读。

## 参考基线

| 参考版本 | 提交 | 用途 |
| --- | --- | --- |
| [OndrejNepozitek/Edgar-DotNet](https://github.com/OndrejNepozitek/Edgar-DotNet) | `258c83a88656bd6095255a1b749232ade2b87589` | Grid2D 公共 API、几何和图算法、核心用例及示例 |
| [RickyYCheng/Edgar.Aot](https://github.com/RickyYCheng/Edgar.Aot) | `b67c5047eef255a331ad8ef447a4a37e701e20db` | 生成管线、固定配置、有向门、手工门区间、递归分簇 |

算法与测试按这两个版本的 MIT 源码移植。上游 Edgar-DotNet © 2018 Ondřej Nepožitek，分发时请保留[许可全文和署名](../addons/edgar.godot/kernel/edgar.gdscript/LICENSE)。平面嵌入与区间处理使用 GDScript 实现，纯算法目录不包含上游 `Vendor/`、资源、二进制文件或运行时。

## API 对照

| 上游 | GDScript |
| --- | --- |
| `Vector2Int`, `TransformationGrid2DHelper` | `Vector2i`；`TransformationGrid2D.transform/rotate/get_all/get_rotations` |
| `PolygonGrid2D`, `PolygonGrid2DBuilder`, `RectangleGrid2D`, `OrthogonalLineGrid2D` | 同名类；`+ offset` → `translated(offset)`；值比较用 `equals()`；`GridPolygonUtils.NormalizePolygon` → `polygon.normalized()` |
| `GridPolygonPartitioning`, `PolygonOverlap`, `OrthogonalLineIntersection` | 同名类静态方法；单段求交 `line.intersection(other)`；`overlap_along_line` 返回 `[Vector2i, bool]` 事件序列 |
| `UndirectedAdjacencyListGraph<T>`, `BagOfEdgesGraph<T>`, `IntGraph<T>`, `GraphAlgorithms` | 同名去泛型；`Edge` → `EdgarEdge`；`GraphUtils.IsConnected` → `is_graph_connected`，避开 `Object.is_connected` |
| `LevelDescriptionGrid2D<TRoom>`, `RoomDescriptionGrid2D`, `RoomTemplateGrid2D` | 同名类；`TRoom` 用稳定的非空 `Variant` 键，建议统一使用 `int`、`String` 或对象引用；不使用可变集合做 ID |
| `IDoorModeGrid2D`, `IDoorSocket` | `DoorModeGrid2D`、`DoorSocket` 抽象类；简单门、手工门、门段、门线和默认插槽解析器沿用上游类名 |
| `ConfigurationSpacesGenerator`, `DirectedConfigurationSpacesGenerator` | 合用 `ConfigurationSpacesGenerator`，`get_configuration_space` 接收原始多边形和门模式，`get_space` 接收归一化模板实例。方向为 `ConfigurationSpaceDirection`，默认从固定房间到移动房间。`get_configuration_space_over_corridor(s)` 对应单走廊与实例集合 |
| `ConfigurationSpacesGrid2D.GetMaximumIntersection` | `get_maximum_intersection` 返回 `ConfigurationSpaceGrid2D` 或 `null`，原 `out` 计数在 `configurations_satisfied` |
| `GraphBasedGeneratorGrid2D`, `RecursiveGraphBasedGeneratorGrid2D` | `new(level, config)`、`inject_random_generator(rng)`、`set_cancellation_token(callable)`、`generate_layout()`；`time_total` 为毫秒，`iterations_count` 统计扰动通知 |
| `GraphBasedGeneratorConfiguration`, `Chain<T>`, `SimulatedAnnealingConfigurationProvider` | `GraphBasedGeneratorConfiguration`、`EdgarChain`、`SimulatedAnnealingConfigurationProvider`。可提供一个全局配置或按链编号索引的配置数组；空 `chains` 自动分解 |
| `OnPerturbed`, `OnPartialValid`, `OnValid`, `OnSimulatedAnnealingEvent` | 信号 `on_perturbed`、`on_partial_valid`、`on_valid`、`on_simulated_annealing_event`；扰动快照不生成门；退火事件携带 `SimulatedAnnealingEventArgs` |
| `LayoutGrid2D<TRoom>`, `LayoutRoomGrid2D<TRoom>`, `LayoutDoorGrid2D<TRoom>` | 同名去泛型，字段用 `snake_case`，`layout.get_room(id)` 按原 ID 查找 |

## 求解语义与差异

- `GraphAlgorithms.order_nodes_by_dfs_distance` 省略筛选或传 `null` 时允许全部顶点，传 `[]` 时只返回起点。`GraphUtils.get_planar_faces` 在割点拼接两个包含该点的边界，再按每个面的首次访问顺序返回不同顶点；结果长度不是半边数。两版 `GraphUtils.cs:78–102` 均规定逐面 `Distinct()`。本实现把一个最大面放在末尾供链分解使用，不保证与上游选取同一个嵌入或面序。
- `line.shrink(n)` 对两端使用同一个值，`line.shrink(a, b)` 的负值向外延伸，缩至一点时保留方向。超过线段长度返回 `null`。`PolygonOverlap.do_touch` 的最小长度为负时返回 `false`，包括原本有公共边的情况；上游对非法长度抛出参数异常。
- 对任意 `Vector2i` 正交端点，线段方向、段内索引、闭区间切分与去重不要求跨度能装入有符号 32 位整数。平移或向外延伸后的端点仍须可表示；此范围不适用于整套生成运算或枚举超长线段的所有格点。
- `add_chain()` 对派生控制器逐候选调用 `node_energy()`；`get_intersections()` 对第一组中的派生线段调用一次 `translated()`，再用返回对象的 `intersection()` 逐对求交。标准对象保留包围盒筛选和内联求交。
- `on_valid` 与 `generate_layout()` 分别转换同一个有效配置。两者各自拥有布局、房间、轮廓、门和门线；等价变换与可用门位可能分别抽样。输入 ID、模板、房间描述和插槽保持原引用，应视为只读。同一次信号的订阅者接收同一个事件对象。
- 递归生成器在外层尝试开始时发 `on_perturbed`，回溯恢复时也可能再次发出；成功只发一次 `on_valid`，不把簇内求解的部分成功或退火事件转发到外层。已验证成功、回溯、扰动时取消和取消后复用。
- 先去除走廊并分解平面图，优先循环和固定锚点，再扩展树链。按模板轮廓与门区间共同去除等价变换。通过相反门线的平移范围计算配置空间，裁掉重叠区，按已放邻居寻找最大可满足子集。跨走廊的空间是第一阶段候选；第二阶段必须实际放入走廊并检查两端和所有已放房间。
- 树链默认贪心，循环链采用模拟退火和深度优先分支回溯。保留上游的采样上限、形状扰动概率、温度比、平均能量增量、不同布局筛选、重启及分支限制。重叠面积、直接连接距离、走廊连接距离和最小间距违规数增量更新，最终重新计算。`optimize_corridor_constraints` 只省去已由双端完整交集证明的重复门检查。
- GDScript 没有 C# 异常、重载和泛型容器体系。无效输入用 `false`、`null`、空集合或所属对象的 `error` 表达；例如 `PolygonGrid2D.new(points)` 检查 `error`，构建器失败返回 `null`。模板重复规则的空值为 `INHERIT`。提前停止参数 `-1` 表示禁用，时间以毫秒计，迭代次数严格大于阈值才停止。普通生成器每 100 次扰动检查时间；时间限制不包含预处理，也不是硬实时保证。取消回调返回 `true` 表示停止，与提前停止互斥。
- 不复刻 .NET 的引用别名、泛型接口层、旧版 DungeonGenerator、序列化和日志设施。旧配置中未参与 Grid2D 计算的 `RoomsCanTouch`、配置级 `RepeatModeOverride` 不作为开关；使用关卡上的距离和重复规则。拒绝自交轮廓、自环、重复通道和不完整的自定义链。明显无兼容门或固定位置冲突可在搜索前直接失败。
- 生成器用 Godot `RandomNumberGenerator`，平面图采用双连通分块与逐路径嵌入，区别于上游 Boyer–Myrvold。链顺序、等价解选择、浮点精度、事件时机和随机消耗可能不同。订阅布局信号还可能消耗变换与门选择的随机数。只验证相同环境和调用条件下的重放，不保证与 C# 逐种子、逐步或逐事件一致。
- 递归入口按 `level.clusters` 顺序生成，内部以 140×140 临时房间预留边界，下一簇替换占位并固定已完成房间。各房间应恰属一簇，后续簇须接到已生成区域，走廊与两端须同簇。已验证线性三簇及无效分簇；未覆盖任意复杂的跨簇图。坐标及其变换须在 `Vector2i` 范围内；超大图的递归深度、搜索时间及跨平台性能未经验证。

## 测试对应

[开发测试入口](../tests/README.md)使用 Windows 标准版 Godot `4.8.stable.steam.6b1d9928d` headless 验证纯算法。脚本清单指纹 `3CA6C3C3A9E48FE9AA0BCDCC5B9FF4E8CC6476D21E6F8FA4D0F04F76E69A1E1E` 对应 **52 个用例、316 次检查**。超长线段和派生类覆写有回归用例；[OPT1 独立基准](../benchmarks/README.md)的 A、B 版性能数据不适用于推断修正版的性能。

[run.gd](../tests/gdscript/run.gd) 为每个 `test_*` 方法新建实例（45 个），另对 7 个示例输入分别生成和验证。参数循环、连续调用和复合断言不拆成独立用例。检查数按 `check()` 调用统计，不代表上游 NUnit 方法数。

| [tests/gdscript/](../tests/gdscript/) 下的脚本 | 用例 | 检查 | 主要依据 |
| --- | ---: | ---: | --- |
| `test_geometry.gd` | 9 | 118 | `Edgar.GeneralAlgorithmsTests` 的 `IntVector2Tests`、`OrthogonalLineTests`、`OrthogonalLineIntersectionTests`、`GridPolygonTests`、`GridPolygonUtilsTests`、`GridPolygonPartitioningTests`、`GridPolygonOverlapTests`；补充批量求交顺序、平移与求交覆写、最大跨度和闭区间切分 |
| `test_graphs.gd` | 5 | 37 | 原版图、二分匹配、平面面集、`MapDescriptionTests`；fork 的 `ShortestPathTests` |
| `test_spaces.gd` | 6 | 41 | `Core/Doors`、`ConfigurationSpacesGeneratorTests` 的变换及走廊完整格点集合；fork 的 `ManualDoorModeGrid2DTests`、`DirectedConfigurationSpacesGeneratorTests` |
| `test_generation.gd` | 11 | 61 | `Edgar.IntegrationTests/Core/LayoutGenerators/DungeonGeneratorTests` 的双房间、无解图与两种提前停止；补充种子重放、能量重算、候选评分覆写、凹形与大坐标候选评分对照、约束、方向、插槽、阻塞走廊、取消、链和递归入口 |
| `test_contracts.gd` | 14 | 52 | 节点筛选、桥和割点的面边界、线段伸缩与接触长度、事件对象所有权、递归事件顺序、回溯、取消和复用 |
| `fixtures.gd` + `run.gd` | 7 | 7 | `Edgar.Examples` 的 Simple、Basics、Corridors / MinimumRoomDistance（0、1、2、4）及 ComplexDungeon（15 个普通房间、16 个走廊） |

[布局校验器](../tests/gdscript/layout_oracle.gd)以独立的格心射线法检查占用冲突和间距，从输入模板枚举门起点，检查世界端点、朝向、插槽、连接集合、变换及固定约束。校验复用库的门和变换方法，不用求解器的能量或配置空间判定通过。只验证内存中的生成结果。
