# 单内核安装回归

从仓库根目录用 Windows PowerShell 7 执行。先按[装配说明](../../../packaging/README.md)生成双 ZIP，再用 `check_packages.ps1 -Directory $out` 对照正本逐项检查路径、内容和 UID。以下运行时入口每次从当前源码单独打一个 ZIP 并解到新的临时消费者目录。两条命令分别执行；`$Standard` 和 `$Mono` 为已安装主程序的完整路径。

```powershell
pwsh -NoProfile -File ./tests/integration/kernel_backends/run.ps1 -Godot $Standard -Edition gdscript
pwsh -NoProfile -File ./tests/integration/kernel_backends/run.ps1 -Godot $Mono -Edition managed
```

GD 包直接导入；只有 Managed 包复用根 `.csproj`，要求 .NET 10 SDK 和 Godot 4.6.3 .NET 自带 `GodotSharp/Tools/nupkgs`，只用本地源构建。按顺序 `--headless --import` 后运行 Game，日志见 `Sandbox` 内 `.out` 和 `.err`。

用户自编 Native 时，按[本地接入步骤](../../../packaging/README.md#native)准备一个单独消费者，放入[工程模板和 game.gd](../../kernel_contract/)（将 `project.godot.in` 复制为 `project.godot`）、本目录的 `run.gd` 和 `layout_check.gd`。先导入，再用 `--headless --path <消费者> --script res://run.gd -- native`。最后一个参数只声明预期结果，不能选择内核。此入口不制作或下载扩展。

三种独立安装使用同一份输入，逐个检查实际实现路径或扩展类名、三个独立实例、22 份布局、种子重放、连续请求和重复策略。独立校验器检查本夹具的矩形、单位门、双向连接、世界门线相合、外法线相反及无重叠。另用真实结果副本删房、丢门、破坏门端点和平移房间作为负控。要求每阶段退出 0、`Kernel: <id> layouts=22 checks=... failures=0`，Game 只允许显式请求另外两个 ID 的预期错误。
