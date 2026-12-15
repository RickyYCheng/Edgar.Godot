#Requires -Version 7.0
param([Parameter(Mandatory)][string]$Godot)

$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot)
$kernel = Join-Path $root 'addons/edgar.godot/kernel/edgar.gdscript/edgar'
$sandbox = Join-Path ([IO.Path]::GetTempPath()) ('edgar-gdscript-' + [guid]::NewGuid().ToString('N'))
if ($sandbox.StartsWith("$root\", [StringComparison]::OrdinalIgnoreCase)) {
	throw 'The system temporary directory must be outside the repository.'
}
$project = Join-Path $sandbox 'project'
$engine = (Get-Item -LiteralPath $Godot -ErrorAction Stop).FullName
Write-Output "Sandbox: $sandbox"
Write-Output "Kernel: $kernel"
New-Item -ItemType Directory -Path $sandbox | Out-Null
New-Item -ItemType Directory -Path $project | Out-Null
Copy-Item -LiteralPath "$PSScriptRoot\project.godot.in" -Destination "$project\project.godot"

# Preserve script-relative preloads and existing UIDs, without importing .gdignore or caches.
function Copy-Script([IO.FileInfo]$file, [string]$relative) {
	$target = Join-Path $project $relative
	[void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
	[IO.File]::Copy($file.FullName, $target)
	if (Test-Path -LiteralPath "$($file.FullName).uid") {
		[IO.File]::Copy("$($file.FullName).uid", "$target.uid")
	}
}

$manifest = foreach ($file in (Get-ChildItem -LiteralPath $kernel -File -Recurse -Filter '*.gd' | Sort-Object FullName)) {
	$relative = Join-Path 'edgar' ([IO.Path]::GetRelativePath($kernel, $file.FullName))
	Copy-Script $file $relative
	"$relative`t$((Get-FileHash -LiteralPath (Join-Path $project $relative)).Hash)"
}
if (!$manifest) { throw 'No GDScript kernel sources found.' }
$manifest | Set-Content -LiteralPath "$sandbox\kernel.sha256" -Encoding utf8NoBOM
Write-Output "Kernel SHA-256 ($($manifest.Count) scripts): $((Get-FileHash -LiteralPath "$sandbox\kernel.sha256").Hash)"
foreach ($file in (Get-ChildItem -LiteralPath $PSScriptRoot -File -Filter '*.gd')) {
	Copy-Script $file "tests\$($file.Name)"
}

function Invoke-Check([string]$phase, [string[]]$options) {
	$arguments = @('--headless', '--path', 'project', '--log-file', "`"$sandbox\$phase.log`"") + $options
	$process = Start-Process -FilePath $engine -WorkingDirectory $sandbox -ArgumentList $arguments `
		-Wait -PassThru -WindowStyle Hidden -RedirectStandardOutput "$sandbox\$phase.out" `
		-RedirectStandardError "$sandbox\$phase.err"
	$code = $process.ExitCode
	$lines = Get-Content -LiteralPath "$sandbox\$phase.out", "$sandbox\$phase.err"
	$lines | Where-Object { $_ -notmatch '^\[|^$' }
	Write-Output "$phase exit code: $code"
	if ($code) { exit $code }
	if ($lines -match 'ERROR:|WARNING:|SCRIPT ERROR|leaked') { throw "$phase reported diagnostics." }
	if ($phase -eq 'tests' -and !($lines -match '^[1-9]\d* cases passed, [1-9]\d* checks$')) {
		throw 'Missing positive case and check counts.'
	}
}

$env:TEMP = $env:TMP = $env:APPDATA = $env:LOCALAPPDATA = $sandbox
Invoke-Check 'import' @('--import')
Invoke-Check 'tests' @('--quit-after', '1', '--script', 'res://tests/run.gd')
