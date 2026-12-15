#Requires -Version 7.0
param(
	[Parameter(Mandatory)][string]$OutputDirectory,
	[ValidateSet('gdscript', 'managed')][string[]]$Edition = @('gdscript', 'managed')
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$plugin = Join-Path $root 'addons/edgar.godot'
$out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
if ($out -eq $root -or $out.StartsWith($root + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
	throw 'Choose an output directory outside the Godot project.'
}
[IO.Directory]::CreateDirectory($out) | Out-Null

# Only ship plugin sources, resources and their sidecars. Never merge an old staging tree.
$shared = @{}
$gdscript = @{}
$managed = @{}
foreach ($file in Get-ChildItem -LiteralPath $plugin -File -Recurse) {
	$name = [IO.Path]::GetRelativePath($plugin, $file.FullName).Replace('\', '/')
	if ($name -match '(^|/)(\.|bin/|obj/|tests/|benchmarks/)' -or $file.LinkType) { continue }
	if ($name -match '\.uid$' -and !(Test-Path -LiteralPath $file.FullName.Substring(0, $file.FullName.Length - 4))) {
		continue
	}
	if ($name -match '^kernel/(edgar\.aot/(.+\.cs(\.uid)?|(.+/)?LICENSE)|EdgarManaged(Kernel|Generator)\.cs(\.uid)?)$') {
		$managed[$name] = $file.FullName
	} elseif ($name -match '^kernel/(edgar\.gdscript/(edgar/.+\.gd(\.uid)?|LICENSE)|edgar_gdscript_generator\.gd(\.uid)?)$') {
		$gdscript[$name] = $file.FullName
	} elseif ($name -match '^kernel/(edgar_binding|edgar_godot(_generator)?)\.gd(\.uid)?$' -or
			$name -match '^(LICENSE|plugin\.cfg|reference\.md|[^/]+\.gd(\.uid)?|proxy/yati/runtime/LICENSE)$' -or
			$name -match '^(icons|views|fog_of_war|proxy|renderers|scene_room_designers)/.+\.(gd(shader)?(\.uid)?|svg(\.import)?|tscn|tres)$') {
		$shared[$name] = $file.FullName
	}
}

foreach ($id in $Edition) {
	$id = $id.ToLowerInvariant()
	$required = @('LICENSE', 'proxy/yati/runtime/LICENSE', 'plugin.cfg', 'edgar.godot.gd', 'edgar_renderer_2d.gd',
		'kernel/edgar_godot.gd', 'kernel/edgar_godot_generator.gd', 'kernel/edgar_binding.gd')
	if ($id -eq 'managed') {
		$files = $shared + $managed
		if (!($files.Keys -match '^kernel/edgar\.aot/.+\.cs$')) { throw 'Missing C# algorithm' }
		$files['kernel/edgar_binding.gd'] = "$PSScriptRoot/managed.gd.in"
		$required += 'kernel/EdgarManagedGenerator.cs', 'kernel/EdgarManagedKernel.cs', 'kernel/edgar.aot/LICENSE',
			'kernel/edgar.aot/3rd packages/GraphPlanarityTesting/LICENSE', 'kernel/edgar.aot/3rd packages/RangeTree/LICENSE'
	} else {
		$files = $shared + $gdscript
		$required += 'kernel/edgar.gdscript/LICENSE', 'kernel/edgar_gdscript_generator.gd',
			'kernel/edgar.gdscript/edgar/grid/graph_based_generator_grid_2d.gd'
	}
	foreach ($name in $required) {
		if (!$files.ContainsKey($name)) { throw "Missing $name" }
	}
	foreach ($name in $files.Keys -match '\.(gd|cs|gdshader)$') {
		if (!$files.ContainsKey("$name.uid")) { throw "Missing $name.uid" }
	}
	if (!(Select-String -LiteralPath $files['kernel/edgar_binding.gd'] -SimpleMatch "const ID := &`"$id`"" -Quiet)) {
		throw "Wrong binding for $id"
	}
	$stem = "edgar.godot-$id"
	$zip = Join-Path $out "$stem.zip"
	$partial = "$zip.partial"
	$archive = [IO.Compression.ZipFile]::Open($partial, 'Create')
	try {
		$names = [string[]]$files.Keys
		[Array]::Sort($names, [StringComparer]::Ordinal)
		foreach ($name in $names) {
			$entry = $archive.CreateEntry("$stem/addons/edgar.godot/$name")
			$entry.LastWriteTime = [DateTimeOffset]::UnixEpoch.AddYears(10)
			$stream = $entry.Open()
			try {
				$bytes = [IO.File]::ReadAllBytes($files[$name])
				$stream.Write($bytes, 0, $bytes.Length)
			} finally {
				$stream.Dispose()
			}
		}
	} finally {
		$archive.Dispose()
	}
	[IO.File]::Move($partial, $zip)
	Write-Output "$zip ($($files.Count) files)"
}
