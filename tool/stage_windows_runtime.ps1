param([Parameter(Mandatory=$true)][string]$Destination)
$ErrorActionPreference = 'Stop'
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
if (-not (Test-Path -LiteralPath $vswhere)) { throw 'Visual Studio locator is missing' }
$installation = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if ($LASTEXITCODE -or -not $installation) { throw 'Visual C++ build tools were not found' }
$redist = Join-Path $installation 'VC\Redist\MSVC'
$version = Get-ChildItem -LiteralPath $redist -Directory |
    Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' } |
    Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1
if (-not $version) { throw 'Visual C++ redistributable version is missing' }
$crt = Get-ChildItem -LiteralPath (Join-Path $version.FullName 'x64') -Directory -Filter 'Microsoft.VC*.CRT' |
    Sort-Object Name -Descending | Select-Object -First 1
if (-not $crt) { throw 'x64 redistributable CRT directory is missing' }
foreach ($name in @('msvcp140.dll','vcruntime140.dll','vcruntime140_1.dll')) {
    if (-not (Test-Path -LiteralPath (Join-Path $crt.FullName $name))) { throw "Missing redistributable: $name" }
}
$files = @(Get-ChildItem -LiteralPath $crt.FullName -File -Filter '*.dll')
$records = @()
foreach ($file in $files) {
    Copy-Item -LiteralPath $file.FullName -Destination $Destination
    $records += [ordered]@{
        name = $file.Name
        bytes = $file.Length
        sha256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        version = $file.VersionInfo.FileVersion
        copyright = $file.VersionInfo.LegalCopyright
    }
}
New-Item -ItemType Directory -Force -Path 'build/audit' | Out-Null
[ordered]@{source='Visual Studio x64 redistributable CRT'; version=$version.Name; files=$records} |
    ConvertTo-Json -Depth 6 | Set-Content -LiteralPath 'build/audit/windows-runtime.json' -Encoding utf8
$notice = @(
    'Microsoft Visual C++ Runtime (x64), application-local redistributable files.'
    'These Microsoft components are not licensed under the ZASKIA application license.'
    'Redistribution information: https://learn.microsoft.com/cpp/windows/redistributing-visual-cpp-files'
    'License directory: https://visualstudio.microsoft.com/license-terms/'
    ''
)
$notice += $records | ForEach-Object { "$($_.name) | $($_.version) | $($_.copyright)" }
$notice | Set-Content -LiteralPath (Join-Path $Destination 'MICROSOFT-VISUAL-CPP-NOTICE.txt') -Encoding utf8
Write-Output "Staged $($files.Count) x64 Visual C++ runtime DLLs"
