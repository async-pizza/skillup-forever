param(
    [Parameter(Mandatory)][string]$Archive,
    [Parameter(Mandatory)][string]$AddOns
)

$ErrorActionPreference = 'Stop'
$package = (Resolve-Path -LiteralPath $Archive).Path
$addonsFolder = Get-Item -LiteralPath $AddOns
if (-not $addonsFolder.PSIsContainer -or $addonsFolder.Name -ne 'AddOns' -or
    $addonsFolder.Parent.Name -ne 'Interface') {
    throw 'Select the Forever client Interface/AddOns folder.'
}

$addon = 'SkillUpForever'
$destination = Join-Path $addonsFolder.FullName $addon
$backupRoot = Join-Path $addonsFolder.Parent.Parent.FullName 'SkillUpForever-backups'
$stamp = (Get-Date -Format 'yyyyMMdd-HHmmssfff') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 8)
$staging = Join-Path $backupRoot "staging-$stamp"
$backup = Join-Path $backupRoot "$addon-$stamp"
New-Item -ItemType Directory -Path $staging -Force | Out-Null
Expand-Archive -LiteralPath $package -DestinationPath $staging
$prepared = Join-Path $staging $addon
$toc = Join-Path $prepared "$addon.toc"
if (-not (Test-Path -LiteralPath $toc -PathType Leaf) -or
    -not (Test-Path -LiteralPath (Join-Path $prepared 'Libs/ForeverCore/bundle.json') -PathType Leaf)) {
    throw "Invalid package. Extracted files are at $staging."
}

if (Test-Path -LiteralPath $destination) {
    Move-Item -LiteralPath $destination -Destination $backup
}
try {
    Move-Item -LiteralPath $prepared -Destination $destination
} catch {
    if ((Test-Path -LiteralPath $backup) -and -not (Test-Path -LiteralPath $destination)) {
        Move-Item -LiteralPath $backup -Destination $destination
    }
    throw
}
if (-not (Get-ChildItem -LiteralPath $staging -Force)) {
    Remove-Item -LiteralPath $staging
}
if (Test-Path -LiteralPath $backup) {
    Write-Output "Backed up the previous addon to $backup"
}
Write-Output "Installed $addon at $destination. Restart the game to load the changed TOC."
