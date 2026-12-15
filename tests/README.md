# Edgar.Godot 开发测试

安装插件时只取[所选 ZIP](../packaging/README.md) 内的 `addons/edgar.godot/`。测试目录中的 `.gdignore` 用于隔离开发脚本，不复制到临时工程。

## GDScript 纯算法

在仓库根目录用 Windows PowerShell 7 运行，最后一个参数是本机 Godot 4.8 **标准版**可执行文件的完整路径：

```powershell
pwsh -NoProfile -File .\tests\gdscript\run.ps1 'C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe'
```

[入口](gdscript/run.ps1) 每次在系统临时目录新建 `edgar-gdscript-<标识>/`，打印实际路径、算法来源和脚本清单指纹。它直接调用指定的已安装引擎，临时 `project/` 只装配以下输入：

| 仓库来源 | 临时工程路径 |
| --- | --- |
| [生产算法](../addons/edgar.godot/kernel/edgar.gdscript/edgar/) 下的 `.gd` 和对应的已有 `.gd.uid` | `res://edgar/`，保留子目录 |
| [测试入口、套件、夹具和布局校验器](gdscript/) 的 `.gd` 和对应的已有 `.gd.uid` | `res://tests/` |
| [最小工程模板](gdscript/project.godot.in) | `res://project.godot` |

先 `--headless --import` 建立全局类型索引，再 `--headless --quit-after 1 --script res://tests/run.gd`。`test_geometry.gd` 通过 `../edgar/geometry/` 预载脚本，其余夹具与套件按同目录相对路径加载。不要在宿主里另放一份算法。

使用 Godot 4.6.3 Mono 验证兼容性时，将最后一个参数换成带配套 `GodotSharp/` 的已安装主程序完整路径，保留模板的 `4.8` 声明。

两次退出码须为 0，标准输出和错误输出不得出现错误、警告或泄漏，且必须有正数用例和检查汇总。当前预期为 `52 cases passed, 316 checks`，分组计数由 [run.gd](gdscript/run.gd) 核对。详见[算法与覆盖范围](../docs/gdscript-port.md#测试对应)。

`kernel.sha256` 记录装配的算法脚本；`import.*`、`tests.*` 保存各阶段日志和输出。检查结束后可删除本次打印的临时目录，包括生成的 UID 和缓存。

## 插件层

- [分包检查与独立 Game 回归](integration/kernel_backends/README.md)：GD、Managed 分别安装；自编 Native 本地接入后沿用同一布局判据。
- [公共 API 契约](kernel_contract/README.md) 使用独立的消费者工程验证错误处理和分派。`run.gd` 还支持 `absent`：在 `empty` 配置上增加真实的 `addons/edgar.godot/kernel/edgar_gdscript_generator.gd` 及其 UID，省略算法目录。负例会有预期错误，不适用纯算法入口的日志规则。
- [game.gd](kernel_contract/game.gd) 验证标准版的真实 GD 后端，需在临时工程根部放置 `room.tscn`；完整插件配置传入 `-- plugin`。[host.gd](kernel_contract/host.gd) 另依赖真实导入器、`examples/shared/` 和 Renderer。

纯算法测试只验证内存中的生成结果。插件安装、编辑器、其他后端和导出验证各自独立；[性能基准](../benchmarks/README.md)也不计入上述用例。
