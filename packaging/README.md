# Single-kernel source packages

From the **checkout**, with PowerShell 7, choose a new directory outside the project:

```powershell
$out = Join-Path ([IO.Path]::GetTempPath()) ("edgar-" + [guid]::NewGuid().ToString("N"))
./packaging/build.ps1 -OutputDirectory $out
./tests/integration/kernel_backends/check_packages.ps1 -Directory $out
```

`build.ps1` reads the current files, including uncommitted edits. For release, use one reviewed revision with a clean working tree. Omit `-Edition` for both ZIPs or specify `gdscript` or `managed` for one. Existing archives are not overwritten. Entries are sorted with a fixed timestamp. Neither Godot nor a build toolchain is required for packaging.

| ZIP | Contents under `<archive-stem>/addons/edgar.godot/kernel/` |
| --- | --- |
| `edgar.godot-gdscript.zip` | Default `edgar_binding.gd`, `edgar_gdscript_generator.gd`, `edgar.gdscript/` |
| `edgar.godot-managed.zip` | [`managed.gd.in`](managed.gd.in) **as** `edgar_binding.gd`, `EdgarManagedKernel.cs`, `EdgarManagedGenerator.cs`, `edgar.aot/` |

Both include `edgar_godot.gd`, `edgar_godot_generator.gd`, required UIDs, licenses, editor UI, renderers and proxy. The binding keeps the same UID. `.gd.in` templates are outside the plugin and never register classes. The development checkout binds GD even in a built .NET host. To install manually, take only the inner `addons/edgar.godot/`. Close Godot and replace that directory as a unit, including when migrating from #3770. Never merge installations or remove a user's graphs, scenes or other addons. Rebuild an affected .NET project after removing old C# classes.

## Distribution

One Asset Library entry has **one download**. The intended path is two assets on the same GitHub Release and one **Custom** download URL per independently reviewed Asset Library listing, for example:

```text
https://github.com/<owner>/<repo>/releases/download/<tag>/edgar.godot-gdscript.zip
https://github.com/<owner>/<repo>/releases/download/<tag>/edgar.godot-managed.zip
```

These are URL templates, not published files. The [121](https://godotengine.org/asset-library/api/asset/121) and [535](https://godotengine.org/asset-library/api/asset/535) examples illustrate separate ZIPs on one release, not guaranteed approval of language variants. [#3770](https://godotengine.org/asset-library/asset/3770) is the old C# release. Decide separately whether to update that listing or submit a new one. No upload, listing change, branch or second repository is part of this build.

The GitHub repository archive for one commit cannot select between two package contents. [`.gitattributes`](../.gitattributes) filters the default Git archive to GD. It cannot substitute the Managed binding. `git archive` reads a committed tree, not pending source edits. Before release, check the actual tagged archive and both downloaded ZIPs against their manifests and verify the installer maps the single outer directory to `res://addons/edgar.godot/`. For separate runtime checks see [integration tests](../tests/integration/kernel_backends/README.md).

## Native

Local source integration only. Build [Edgar.GDExtension](https://github.com/RickyYCheng/Edgar.GDExtension) yourself for your Godot version, OS, CPU and target configurations. Install its `.gdextension` descriptor and matching libraries as instructed there. The extension must register `EdgarNativeKernel` and `EdgarNativeGenerator` before use, including in the editor. The latter must be a `RefCounted` with static six-argument `cons` and instance `inject_seed`, `generate_layout`, `generate_layout_with_seed_injection`. Names must not collide with the public GDScript wrappers.

With Godot closed, in a **local consumer only**, take the GD edition's plugin, omit `kernel/edgar.gdscript/` and `kernel/edgar_gdscript_generator.gd` with its `.uid`, and replace the contents of `kernel/edgar_binding.gd` with [`native.gd.in`](native.gd.in). Keep `edgar_binding.gd.uid` and all shared files. Do not perform these removals in the source checkout. Reimport and verify `get_backend() == &"native"` and a valid generated layout. A missing or incompatible registration fails construction. Installing the extension alone never changes either package. No Native ZIP, download, binary or store entry is produced.
