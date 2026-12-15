#Requires -Version 7.0
param([Parameter(Mandatory)][string]$Directory)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
$plugin = "$root/addons/edgar.godot"
$sources = Get-ChildItem -LiteralPath $plugin -File -Recurse
foreach ($id in 'gdscript','managed') {
	$stem = "edgar.godot-$id"
	$prefix = "$stem/addons/edgar.godot/"
	$archive = [IO.Compression.ZipFile]::OpenRead((Resolve-Path "$Directory/$stem.zip").Path)
	try {
		$expected = @{}
		foreach ($file in $sources) {
			$path = [IO.Path]::GetRelativePath($plugin, $file.FullName).Replace('\','/')
			if ($path -eq 'fog_of_war/fog_of_war_subviewport_container.gd.uid') { continue } # Orphan in checkout.
			if ($id -eq 'gdscript' -and $path -match '(^kernel/edgar\.aot/|\.cs(\.uid)?$)') { continue }
			if ($id -eq 'managed' -and $path -match '^kernel/(edgar\.gdscript/|edgar_gdscript_generator\.)') { continue }
			$expected[$path] = $file.FullName
		}
		if ($id -eq 'managed') { $expected['kernel/edgar_binding.gd'] = "$root/packaging/managed.gd.in" }
		$uids = @{}
		foreach ($entry in $archive.Entries) {
			if (!$entry.FullName.StartsWith($prefix, [StringComparison]::Ordinal)) { throw $entry.FullName }
			$path = $entry.FullName.Substring($prefix.Length)
			if (!$expected.ContainsKey($path) -or $path -match '(^|/)(\.|tests/|benchmarks/)|\.(dll|so|dylib|gdextension|exe|zip)$') {
				throw "Unexpected or duplicate path: $path"
			}
			$bytes = [IO.File]::ReadAllBytes($expected[$path])
			$buffer = [IO.MemoryStream]::new()
			$stream = $entry.Open()
			try {
				$stream.CopyTo($buffer)
				if (![Linq.Enumerable]::SequenceEqual[byte]($bytes, $buffer.ToArray())) { throw "Content mismatch: $path" }
			} finally {
				$stream.Dispose()
				$buffer.Dispose()
			}
			if ($path.EndsWith('.uid')) {
				$uid = [Text.Encoding]::UTF8.GetString($bytes).Trim()
				if ($uid -notmatch '^uid://[a-z0-9]+$' -or $uids.ContainsKey($uid)) { throw "Invalid or duplicate UID: $path" }
				$uids[$uid] = $path
			}
			$expected.Remove($path)
		}
		if ($expected.Count) { throw "Missing: $($expected.Keys -join ', ')" }
		"$id verified: $($archive.Entries.Count) files, $($uids.Count) UIDs"
	} finally {
		$archive.Dispose()
	}
}
