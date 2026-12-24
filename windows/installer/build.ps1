# Publishes DocShot with .NET included, then makes dist\DocShotCs_<version>_x64-setup.exe.
# Needs the .NET 10 SDK and NSIS (https://nsis.sourceforge.io).
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$dist = Join-Path $root 'dist'
$app = Join-Path $dist 'app'
$lists = Join-Path $dist 'lists'
$places = @("${env:ProgramFiles(x86)}\NSIS\makensis.exe", "$env:ProgramFiles\NSIS\makensis.exe", "$env:LOCALAPPDATA\tauri\NSIS*\makensis.exe")
$makensis = Get-Item $places -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty FullName
if (-not $makensis) { throw 'NSIS is missing. Get it from https://nsis.sourceforge.io, then run this again.' }

if (Test-Path $app) { Remove-Item $app -Recurse -Force }
dotnet publish (Join-Path $root 'DocShot') -c Release --self-contained -p:PublishReadyToRun=true -p:DebugType=none -o $app -v q --nologo
if ($LASTEXITCODE) { throw 'The app did not build.' }

# The files to add and remove, so the uninstaller never touches anything else.
New-Item $lists -ItemType Directory -Force | Out-Null
$add = @(); $remove = @()
foreach ($file in Get-ChildItem $app -Recurse -File) {
    $path = $file.FullName.Substring($app.Length + 1)
    $folder = Split-Path $path
    $add += 'SetOutPath "$INSTDIR{0}"' -f $(if ($folder) { "\$folder" })
    $add += 'File "{0}"' -f $file.FullName
    $remove += 'Delete "$INSTDIR\{0}"' -f $path
}
$add += 'SetOutPath "$INSTDIR"'
foreach ($folder in Get-ChildItem $app -Recurse -Directory | Sort-Object { $_.FullName.Length } -Descending) { $remove += 'RMDir "$INSTDIR\{0}"' -f $folder.FullName.Substring($app.Length + 1) }
Set-Content (Join-Path $lists 'install.nsh') $add -Encoding ascii
Set-Content (Join-Path $lists 'uninstall.nsh') $remove -Encoding ascii

$version = ([xml](Get-Content (Join-Path $root 'DocShot\DocShot.csproj'))).Project.PropertyGroup.Version
$setup = Join-Path $dist "DocShotCs_${version}_x64-setup.exe"
& $makensis /V2 "/DVERSION=$version" "/DOUTFILE=$setup" "/DFILES=$lists" (Join-Path $PSScriptRoot 'DocShot.nsi')
if ($LASTEXITCODE) { throw 'The installer did not build.' }
Write-Output $setup
