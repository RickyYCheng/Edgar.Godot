#Requires -Version 7.0
param([Parameter(Mandatory)][string]$Godot,
	[ValidateSet('gdscript','managed')][string]$Edition = 'gdscript')

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
$contract = "$root/tests/kernel_contract"
$sandbox = Join-Path ([IO.Path]::GetTempPath()) ('edgar-backends-' + [guid]::NewGuid().ToString('N'))
if ($sandbox.StartsWith("$root\", [StringComparison]::OrdinalIgnoreCase)) {
	throw 'Use a temporary directory outside the repository.'
}
$Edition = $Edition.ToLowerInvariant()
$project = Join-Path $sandbox "edgar.godot-$Edition"
Write-Output "Sandbox: $sandbox"
& "$root/packaging/build.ps1" -OutputDirectory $sandbox -Edition $Edition
[IO.Compression.ZipFile]::ExtractToDirectory("$project.zip", $sandbox)
Copy-Item -LiteralPath "$contract/project.godot.in" -Destination "$project/project.godot"
Copy-Item -LiteralPath "$contract/game.gd",
		"$PSScriptRoot/run.gd", "$PSScriptRoot/layout_check.gd" -Destination $project
$env:DOTNET_CLI_TELEMETRY_OPTOUT = $env:DOTNET_CLI_WORKLOAD_UPDATE_NOTIFY_DISABLE = '1'
$env:DOTNET_GENERATE_ASPNET_CERTIFICATE = 'false'
$env:DOTNET_CLI_HOME = $env:APPDATA = $env:LOCALAPPDATA = $env:TEMP = $env:TMP = $sandbox
$env:NUGET_PACKAGES = "$sandbox/packages"

function Invoke-Phase([string]$phase, [string]$exe, [string[]]$options) {
	$log = "$sandbox/$phase"
	$process = Start-Process -FilePath $exe -WorkingDirectory $project -ArgumentList $options `
		-Wait -PassThru -WindowStyle Hidden -RedirectStandardOutput "$log.out" -RedirectStandardError "$log.err"
	Write-Output "$phase exit code: $($process.ExitCode)"
	$lines = Get-Content -LiteralPath "$log.out", "$log.err"
	$diagnostics = $lines -match 'ERROR:|WARNING:|leaked at exit|Scan thread aborted|Unhandled exception'
	if ($process.ExitCode) { throw "See $log.out and $log.err" }
	if ($phase -eq 'game') {
		$summary = $lines -match "^Kernel: $Edition layouts=22 checks=[1-9]\d* failures=0$"
		if (!$summary -or @($diagnostics).Count -ne 2) { throw "Unexpected Game results. See $log.out and $log.err" }
		foreach ($other in 'gdscript','managed','native') {
			if ($other -ne $Edition -and !($diagnostics -match "^ERROR: Edgar: installed kernel '$Edition' cannot serve '$other'\.$")) {
				throw "Missing rejection: $other"
			}
		}
		$summary
	} elseif ($diagnostics) {
		throw "$phase diagnostics: $diagnostics"
	}
}

if ($Edition -eq 'managed') {
	Copy-Item -LiteralPath "$root/edgar.godot.csproj" -Destination $project
	Add-Content "$project/project.godot" "`n[dotnet]`nproject/assembly_name=`"edgar.godot`""
	$packages = (Resolve-Path "$(Split-Path $Godot)/GodotSharp/Tools/nupkgs").Path
	$feed = [Security.SecurityElement]::Escape($packages)
	"<configuration><packageSources><clear/><add key=`"Godot`" value=`"$feed`"/></packageSources></configuration>" |
		Set-Content "$sandbox/NuGet.Config"
	Invoke-Phase build (Get-Command dotnet -CommandType Application).Source @(
		'build', 'edgar.godot.csproj', '--disable-build-servers', '-p:UseSharedCompilation=false', '-p:NuGetAudit=false')
}
Invoke-Phase import $Godot @('--headless', '--import')
Invoke-Phase game $Godot @('--headless', '--quit-after', '1', '--script', 'res://run.gd', '--', $Edition)
