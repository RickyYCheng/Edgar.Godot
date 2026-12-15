# Edgar.Godot：选择内核与调用生成器

## 安装与选择

本文对应仓库中的开发版，尚未上架。[Asset Library #3770](https://godotengine.org/asset-library/asset/3770) 目前列出的是 0.5.9，标注的引擎版本为 Godot 4.5。

从同一份检出源码执行 `pwsh -File ./packaging/build.ps1 -OutputDirectory ../edgar-packages`，输出目录须在工程外，使用新目录。只把选中 ZIP 内层的 `addons/edgar.godot/` 放到 `res://addons/edgar.godot/`。更换版本或从 #3770 迁移时先关闭 Godot，**只替换插件目录，不合并旧文件**。保留用户的场景、图和其他插件；移除旧 C# 类后清理并重建受影响的 .NET 项目。等待导入完成，再到「项目设置 → 插件」启用 **Edgar.Godot**。

| 固定 ID | 安装方式 |
| --- | --- |
| `gdscript` | 默认 `edgar.godot-gdscript.zip`，只含 GD 算法，标准版与 .NET 均无需构建。开发工程也固定绑定 GD。 |
| `managed` | `edgar.godot-managed.zip`，只含 C# 算法。使用 Godot .NET 和匹配的 SDK 构建项目。[示例宿主](../edgar.godot.csproj) 使用 `Godot.NET.Sdk/4.6.3`，目标框架为 `net10.0`。 |
| `native` | 只供用户自编 [Edgar.GDExtension](https://github.com/RickyYCheng/Edgar.GDExtension) 后按[本地源码替换步骤](../packaging/README.md#native)接入。不另发包。 |

### 生成布局

选中 `EdgarRenderer2D` 或 `LoadableEdgarRenderer2D`，给 **Level** 指定房间图。点击 **Generate Layout** 生成布局，再点 **Rerender Layout** 绘制。两种节点均不保存内核选项。

`kernel/edgar_binding.gd` 在装配时确定。工厂只调用这一种实现，缺失或不兼容时报告错误并返回 `null`。只改种子会复用实例；图资源变化时按当前种子重建。项目设置 `Edgar/kernel/edgar_kernel_proxy` 只指定[房间模板加载脚本](../addons/edgar.godot/reference.md#proxy-system)。各实现用[同一套质量检查](../tests/integration/kernel_backends/)在独立安装中验证。

## 确认绑定与生成结果

已有导入的图资源时，见 [README 示例](../readme.md#check-which-kernel-ran)。下面直接传入两个房间和已解析的模板，在游戏中调用 `make_pair()` 即可检查当前安装。

```gdscript
func make_pair() -> Dictionary:
	var nodes := {
		"A": {"edgar_layer": 0, "is_corridor_room": false},
		"B": {"edgar_layer": 0, "is_corridor_room": false},
	}
	var edges := [{"from_node": "A", "to_node": "B"}]
	var layers := [{"room": {
		"boundary": [Vector2i.ZERO, Vector2i(6, 0), Vector2i(6, 4), Vector2i(0, 4)],
		"doors": [[Vector2i(0, 1), Vector2i(0, 2)], [Vector2i(6, 1), Vector2i(6, 2)]],
	}}]
	var generator := EdgarGodotGenerator.cons(nodes, edges, layers, 0, 0, -1)
	if generator == null:
		push_error("无法创建生成器，请检查图、模板和后端。")
		return {}
	print("绑定后端：", generator.get_backend())
	var layout := generator.generate_layout_with_seed_injection(42)
	if layout.is_empty():
		push_error("未生成完整布局。")
		return {}
	print("已生成房间数：", layout.rooms.size())
	return layout
```

`get_backend() -> StringName` 查询的是**该实例的绑定**。直接 `EdgarGodotGenerator.new()` 得到的是未初始化对象，查询结果为 `&""`。工厂返回非空实例不代表图有解。生成返回非空 `Dictionary` 才表示本次获得了通过公共校验的布局；`{}` 表示失败，不能据此断定无解。场景里已有的布局也不能证明刚执行过生成。

两种渲染器都可在 `renderer.generator` 非空时用 `renderer.generator.get_backend()` 查询实际绑定。`renderer.generate_layout()` 无返回值，成功时替换 `renderer.layout` 字典，失败时保留旧布局、锚点偏移和已绘制的图块。即使种子相同、内容相等，也能用 `is_same()` 区分新旧字典，见[渲染器脚本示例](../addons/edgar.godot/reference.md#renderer-backend)。

## 同步 API

- `EdgarGodotGenerator.cons(nodes, edges, layers)` 的每层是「模板名 → 模板字典」。六参形式依次追加 `minimum_room_distance`、`room_template_repeat_mode_default`、`room_template_repeat_mode_override`，省略值为 `0, -1, -1`。示例将默认重复模式设为 `0`，允许两间房共用一个模板。`cons` 第七参或 `from_resource` 第二参非空时仅校验安装 ID，不匹配即拒绝。
- `EdgarGodotGenerator.from_resource(level, backend = &"")` 的每层是模板名列表。`EdgarGodot.get_proxy()` 返回可用的代理脚本或 `null`；无代理时从场景根节点读取 `metadata/lnk`。`resource_valid(level)` 只检查图标记。两个工厂失败均返回 `null`。
- `inject_seed(seed)` 只设置随机种子，无返回值；随后可调用 `generate_layout()`。`generate_layout_with_seed_injection(seed)` 在同一实例上设置种子并生成。接受有符号 32 位整数及 `randi()` 的无符号 32 位值，按相同位模式传入，例如 `0xffffffff` 与 `-1` 等价。不同内核使用的随机源及搜索顺序可能不同，同种子不保证同布局。
- `layout.rooms` 包含房间 ID、模板、位置、变换、轮廓、走廊标记和门。`EdgarRenderer2D` 另行补齐层和枢轴标记，并计算锚点偏移。

**公共校验在 `EdgarGodotGenerator`。** 例如 `cons` 会将 `is_corridor_room` 的合法数值 `0/1` 规范为 `bool`，生成后检查房间是否齐全、模板是否属于对应层、门是否对应邻居。直接调用内部类没有同等保证。

### 内核源码与适配器

- [纯 GDScript 算法源码](../addons/edgar.godot/kernel/edgar.gdscript/edgar/) 在本仓库 `addons/edgar.godot/kernel/edgar.gdscript/edgar/`。分发时保留上一级的 [LICENSE](../addons/edgar.godot/kernel/edgar.gdscript/LICENSE)。同一工程只保留一套同名全局类。C# 算法在 [kernel/edgar.aot/](../addons/edgar.godot/kernel/edgar.aot/)。
- 直接使用纯算法时，`GraphBasedGeneratorGrid2D.generate_layout()` 返回 `LayoutGrid2D` 或 `null`，失败原因见 `generator.error`。无需主场景或渲染器。算法默认不设重试上限，GD 适配器设置了迭代停止阈值；两者都不保证在一帧内返回。
- [GD 适配器](../addons/edgar.godot/kernel/edgar_gdscript_generator.gd) 使用 `@tool` 接入编辑器，纯算法脚本无需添加该注解。各适配器提供静态六参 `cons`、实例方法 `inject_seed`、`generate_layout` 和 `generate_layout_with_seed_injection`。`get_backend()` 由公共层提供。

[纯算法用法与移植差异](gdscript-port.md) · [开发测试](../tests/README.md) · [编辑器与游戏验证](../tests/kernel_contract/README.md#editor-and-game-parity) · [纯算法基准及受测版本](../benchmarks/README.md)

## 候选能力：单线程分帧（尚未实现）

当前两个生成方法都同步执行。**让出一帧再调用同步生成，只会推迟阻塞。** 即使 C# 的 `IEnumerable` 在成功时 `yield`，一次 `MoveNext()` 仍可能包含多次失败搜索。单线程分帧要求搜索能在工作途中保存状态、交还控制权并继续推进。

### 跨语言等待的边界

Godot 4 的 GDScript 可等待信号或协程，但不公开可传递的协程状态句柄。C# 程序集内部可使用 `Task<T>`，它不属于 Godot Variant 兼容类型；C++ 内部的协程句柄也不会自动成为 Godot 可调用接口。跨语言可共享的是已绑定的方法、信号和 Variant 兼容数据，例如持有状态与布局的 `RefCounted` 对象。GD 可等待其信号，C# 可用 `ToSignal` 或 `Connect`，C++ 可用 `connect`。

Godot `4.8.stable.steam.6b1d9928d` 标准版的隔离 GDScript 小例表明：函数内即使只有条件式 `await` 且本次条件为假，静态类型调用方取返回值仍须 `await`。入口不取协程返回值、改读独立状态时，只有同步分支绝不挂起才能保留同步调用；取消时还须唤醒等待点，让协程退出。

### 设计约束

保留同步入口和默认顺序，单独查询当前实例的分帧能力。可先仅由具备真实推进能力的 GD 适配器提供，managed 和 native 立即报告“不支持”，不重选后端，也不隐式执行同步生成。“不支持”表示无法启动这种操作；“无解”须由已运行的后端明确判定，不能由 `{}` 推断。

若需跨语言等待，先写入终态及结果，再发出一次完成信号。调用者在同一主线程、不插入让出的情况下先查状态，已结束直接取结果，仍在运行才订阅或等待。这样立即拒绝和同步完成都不会漏接。成功布局仍须通过公共校验，再交给 Renderer 补齐层、枢轴和锚点信息。

Game 由场景树宿主逐帧驱动；生成器是 `RefCounted`，不自带节点的 `get_tree()`。模板加载、最终校验和渲染仍可能同步占帧。Editor 可保留同步按钮；若另接分帧，须处理 `@tool`、重复触发、资源更换及节点退出，避免旧结果覆盖新场景。

**验证范围**：[内核测试](../tests/kernel_contract/README.md) 分别检查公共层分派、真实 GDScript 生成和宿主集成。记录型替身只验证调用和传参。等待语义示例不代表已实现分帧，也不能证明编辑器、游戏或导出版本的支持范围。

**宿主源码**：[默认绑定](../addons/edgar.godot/kernel/edgar_binding.gd) · [公共生成器与校验](../addons/edgar.godot/kernel/edgar_godot_generator.gd) · [托管绑定](../addons/edgar.godot/kernel/EdgarManagedGenerator.cs) · [GD 适配器](../addons/edgar.godot/kernel/edgar_gdscript_generator.gd) · [Renderer 调用顺序](../addons/edgar.godot/edgar_renderer_2d.gd)

**Godot 4.6 官方资料**：[GDScript 等待语义](https://docs.godotengine.org/en/4.6/tutorials/scripting/gdscript/gdscript_basics.html#awaiting-signals-or-coroutines) · [C# Variant](https://docs.godotengine.org/en/4.6/tutorials/scripting/c_sharp/c_sharp_variant.html#variant-compatible-types) · [C# 信号](https://docs.godotengine.org/en/4.6/tutorials/scripting/c_sharp/c_sharp_signals.html) · [GDExtension 信号](https://docs.godotengine.org/en/4.6/tutorials/scripting/cpp/gdextension_cpp_example.html#signals)
