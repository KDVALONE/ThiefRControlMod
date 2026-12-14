[CmdletBinding()]
param(
    [string]$GamePath,
    [string]$ProfilePath,
    [ValidateSet('Install', 'Remove', 'Preview')][string]$Action = 'Install',
    [string]$OutputPath
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($Action -ne 'Preview' -and (Get-Process -Name 'Thief1Remastered' -ErrorAction SilentlyContinue)) {
    throw 'Close Thief Remastered before installing or removing the mod.'
}
Add-Type -AssemblyName System.IO.Compression.FileSystem
. (Join-Path $PSScriptRoot 'paths.ps1')
$utf8 = New-Object System.Text.UTF8Encoding($false)
$gameRoot = Resolve-RControlGamePath -RequestedPath $GamePath -InstallerRoot $PSScriptRoot -Action $Action
Write-Host "Game folder: $gameRoot"
if ([string]::IsNullOrWhiteSpace($ProfilePath)) { $ProfilePath = Get-RControlProfilePath }
$resource = 'menu/options_kbmbinds.rml'
$modTarget = Join-Path $gameRoot 'mods\thief_rcontrol.kpf'
$modPayload = Join-Path $PSScriptRoot 'mods\thief_rcontrol.kpf'
$luaTarget = Join-Path $gameRoot 'local\menu\lua\thief_rcontrol.lua'
$luaPayload = Join-Path $PSScriptRoot 'local\menu\lua\thief_rcontrol.lua'
$defaultsTarget = Join-Path $gameRoot 'local\defaults\dark.bnd'
$defaultsPayload = Join-Path $PSScriptRoot 'runtime\input-definitions.bnd'
$target = Join-Path $gameRoot 'local\menu\options_kbmbinds.rml'
$backupRoot = Join-Path $gameRoot '.thief-rcontrol-ui-v0.2'
$defaultsBackup = Join-Path $backupRoot 'original-dark.bnd'
$engineDefaultsTarget = Join-Path ([IO.Path]::GetFullPath($ProfilePath)) 'default.bnd'
$engineDefaultsBackup = Join-Path $backupRoot 'original-profile-default.bnd'
$manifestPath = Join-Path $backupRoot 'manifest.json'
$marker = '<!-- ThiefRControl mod-manager bridge 0.2 -->'

function Read-Utf8([string]$Path) {
    return [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
}

function Get-Hash([string]$Path) {
    $hash = [Security.Cryptography.SHA256]::Create()
    $stream = [IO.File]::OpenRead($Path)
    try {
        return [BitConverter]::ToString($hash.ComputeHash($stream)).Replace('-', '')
    } finally {
        $stream.Dispose()
        $hash.Dispose()
    }
}

function Assert-OwnedTarget($Manifest) {
    if ($Manifest.PSObject.Properties.Name -contains 'InstalledEngineDefaultsHash') {
        if ($engineDefaultsTarget -ne $Manifest.EngineDefaultsPath) { throw 'ProfilePath differs from the installed profile. Use the original profile path.' }
        if (-not (Test-Path -LiteralPath $engineDefaultsTarget -PathType Leaf)) { throw 'The installed profile default.bnd is missing.' }
        if ((Get-Hash $engineDefaultsTarget) -ne $Manifest.InstalledEngineDefaultsHash) { throw 'Profile default.bnd was changed. No files were overwritten.' }
        if ($Manifest.HadEngineDefaultsOverride -and (Get-Hash $engineDefaultsBackup) -ne $Manifest.OriginalEngineDefaultsHash) {
            throw 'The original profile default.bnd backup was changed. No files were overwritten.'
        }
    }
    if ($Manifest.HadLocalOverride -and (Get-Hash (Join-Path $backupRoot 'original-options_kbmbinds.rml')) -ne $Manifest.OriginalHash) {
        throw 'The original menu backup was changed. No files were overwritten.'
    }
    $legacyRetired = ($Manifest.PSObject.Properties.Name -contains 'RetiredLocalDefaults') -and $Manifest.RetiredLocalDefaults
    if (($Manifest.PSObject.Properties.Name -contains 'InstalledDefaultsHash') -and -not $legacyRetired) {
        if (-not (Test-Path -LiteralPath $defaultsTarget -PathType Leaf)) { throw 'The installed defaults file is missing.' }
        if ((Get-Hash $defaultsTarget) -ne $Manifest.InstalledDefaultsHash) { throw 'The local defaults file was changed. No files were overwritten.' }
        if ($Manifest.HadDefaultsOverride -and (Get-Hash $defaultsBackup) -ne $Manifest.OriginalDefaultsHash) {
            throw 'The original defaults backup was changed. No files were overwritten.'
        }
    }
    if (-not (Test-Path -LiteralPath $modTarget -PathType Leaf)) {
        throw 'The installed thief_rcontrol.kpf file is missing.'
    }
    if ((Get-Hash $modTarget) -ne $Manifest.InstalledModHash) {
        throw 'thief_rcontrol.kpf was changed. No files were overwritten.'
    }
    if ($Manifest.PSObject.Properties.Name -contains 'InstalledLuaHash') {
        if (-not (Test-Path -LiteralPath $luaTarget -PathType Leaf)) {
            throw 'The installed local UI script is missing.'
        }
        if ((Get-Hash $luaTarget) -ne $Manifest.InstalledLuaHash) {
            throw 'The local UI script was changed. No files were overwritten.'
        }
        if ($Manifest.HadLocalLuaOverride) {
            if ((Get-Hash (Join-Path $backupRoot 'original-thief_rcontrol.lua')) -ne $Manifest.OriginalLuaHash) {
                throw 'The original local UI script backup was changed.'
            }
        }
    }
    if (-not (Test-Path -LiteralPath $target -PathType Leaf)) {
        throw 'Installed menu file is missing. Restore it before removing or reinstalling the prototype.'
    }
    if ((Get-Hash $target) -ne $Manifest.InstalledHash) {
        throw 'Another change was made to local/menu/options_kbmbinds.rml. No files were overwritten. Merge or restore that change first.'
    }
}

if ($Action -eq 'Remove') {
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
        throw 'No installation manifest was found. Nothing was removed.'
    }
    $manifest = Read-Utf8 $manifestPath | ConvertFrom-Json
    Assert-OwnedTarget $manifest
    if ($manifest.HadLocalOverride) {
        $originalPath = Join-Path $backupRoot 'original-options_kbmbinds.rml'
        if ((Get-Hash $originalPath) -ne $manifest.OriginalHash) {
            throw 'The original menu backup was changed. Nothing was removed.'
        }
        Copy-Item -LiteralPath $originalPath -Destination $target -Force
    } else {
        Remove-Item -LiteralPath $target
    }
    Remove-Item -LiteralPath $modTarget
    if ($manifest.PSObject.Properties.Name -contains 'InstalledEngineDefaultsHash') {
        if ($manifest.HadEngineDefaultsOverride) {
            Copy-Item -LiteralPath $engineDefaultsBackup -Destination $engineDefaultsTarget -Force
        } else {
            Remove-Item -LiteralPath $engineDefaultsTarget
        }
    }
    $legacyRetired = ($manifest.PSObject.Properties.Name -contains 'RetiredLocalDefaults') -and $manifest.RetiredLocalDefaults
    if (($manifest.PSObject.Properties.Name -contains 'InstalledDefaultsHash') -and -not $legacyRetired) {
        if ($manifest.HadDefaultsOverride) {
            Copy-Item -LiteralPath $defaultsBackup -Destination $defaultsTarget -Force
        } else {
            Remove-Item -LiteralPath $defaultsTarget
        }
    }
    if ($manifest.PSObject.Properties.Name -contains 'InstalledLuaHash') {
        if ($manifest.HadLocalLuaOverride) {
            Copy-Item -LiteralPath (Join-Path $backupRoot 'original-thief_rcontrol.lua') -Destination $luaTarget -Force
        } else {
            Remove-Item -LiteralPath $luaTarget
        }
    }
    # Keep the small backup folder for inspection; only retire its manifest.
    Move-Item -LiteralPath $manifestPath -Destination (Join-Path $backupRoot 'removed-manifest.json') -Force
    Write-Host 'ThiefRControl menu prototype removed. Original menu restored.'
    exit 0
}

if (-not (Test-Path -LiteralPath (Join-Path $gameRoot 'base.kpf') -PathType Leaf)) {
    throw "base.kpf was not found in: $gameRoot"
}

$previous = $null
$hadOverride = Test-Path -LiteralPath $target -PathType Leaf
if (Test-Path -LiteralPath $manifestPath -PathType Leaf) {
    $previous = Read-Utf8 $manifestPath | ConvertFrom-Json
    Assert-OwnedTarget $previous
    $hadOverride = [bool]$previous.HadLocalOverride
    if ($hadOverride) {
        $originalPath = Join-Path $backupRoot 'original-options_kbmbinds.rml'
        if ((Get-Hash $originalPath) -ne $previous.OriginalHash) {
            throw 'The original menu backup was changed. Nothing was overwritten.'
        }
        $source = Read-Utf8 $originalPath
    }
} elseif ($hadOverride) {
    $source = Read-Utf8 $target
}

if (-not $hadOverride) {
    $archive = [IO.Compression.ZipFile]::OpenRead((Join-Path $gameRoot 'base.kpf'))
    try {
        $entry = $archive.GetEntry($resource)
        if ($null -eq $entry) { throw "Archive has no $resource" }
        $reader = New-Object IO.StreamReader($entry.Open(), [Text.Encoding]::UTF8)
        try { $source = $reader.ReadToEnd() } finally { $reader.Dispose() }
    } finally {
        $archive.Dispose()
    }
}
if ($source.Contains('ThiefRControl UI prototype 0.1')) {
    throw 'Remove prototype 0.1 with its Remove.cmd first, then install 0.2.'
}
if ($null -eq $previous -and (Test-Path -LiteralPath $modTarget)) {
    throw 'A thief_rcontrol.kpf file already exists without this installer manifest. Nothing was overwritten.'
}
if ($source.Contains('ThiefRControl mod-manager bridge')) {
    throw 'A prototype menu exists without its original manifest. No files were overwritten.'
}

# The native input loader searches user:/;kpf:/defaults/ for default.bnd.
# A local/defaults/dark.bnd override does not register controls for an existing
# profile. Restore and retire that legacy file when upgrading early versions.
$hadEngineDefaults = Test-Path -LiteralPath $engineDefaultsTarget -PathType Leaf
if ($null -ne $previous -and $previous.PSObject.Properties.Name -contains 'InstalledEngineDefaultsHash') {
    $hadEngineDefaults = [bool]$previous.HadEngineDefaultsOverride
    if ($hadEngineDefaults) { $engineDefaultsSource = Read-Utf8 $engineDefaultsBackup }
} elseif ($hadEngineDefaults) {
    $engineDefaultsSource = Read-Utf8 $engineDefaultsTarget
}
if (-not $hadEngineDefaults) {
    $archive = [IO.Compression.ZipFile]::OpenRead((Join-Path $gameRoot 'base.kpf'))
    try {
        $entry = $archive.GetEntry('defaults/default.bnd')
        if ($null -eq $entry) { throw 'Archive has no defaults/default.bnd' }
        $reader = New-Object IO.StreamReader($entry.Open(), [Text.Encoding]::UTF8)
        try { $engineDefaultsSource = $reader.ReadToEnd() } finally { $reader.Dispose() }
    } finally { $archive.Dispose() }
}
if ($engineDefaultsSource -match '(?im)^\s*(?:all\s+|game\s+|game2\s+|oumm\s+)?(?:ibset|alias)\s+trc_') {
    throw 'RControl input definitions already exist without their original backup. No files were overwritten.'
}
$patchedEngineDefaults = $engineDefaultsSource.TrimEnd("`r", "`n") + "`r`n`r`n" + (Read-Utf8 $defaultsPayload)
foreach ($payload in @($modPayload, $luaPayload)) {
    if (-not (Test-Path -LiteralPath $payload -PathType Leaf)) { throw "Missing installer payload: $payload" }
}

$fragment = @'

        <!-- ThiefRControl mod-manager bridge 0.4.4 -->
        <div id="thief_rcontrol_probe" style="display: none;" data-model="shock2_mods">
            <span data-for="installed_mods" data-attr-modname="it.name" data-class-enabled="it.enabled"></span>
        </div>
        <div id="thief_rcontrol_rows"></div>
'@
$anchor = [regex]::new('(?s)<options_link\b[^>]*onclick="binds\.reset_all\([^\"]*\)"[^>]*>.*?</options_link>')
$match = $anchor.Match($source)
if (-not $match.Success -or $anchor.Matches($source).Count -ne 1) {
    throw 'The menu layout is different from the supported layout. No files were overwritten.'
}
$patched = $source.Insert($match.Index + $match.Length, $fragment)
$patched = $patched.Replace($match.Value, $match.Value.Replace('binds.reset_all(', 'thief_rcontrol.reset_all('))
if ([regex]::Matches($patched, '</head>').Count -ne 1) { throw 'Unsupported menu head.' }
$patched = $patched.Replace('</head>', '    <script src="lua/thief_rcontrol.lua"></script>' + "`n    </head>")
$body = [regex]::Match($patched, '<body\b[^>]*>')
if (-not $body.Success) { throw 'Unsupported menu body.' }
$show = [regex]::Match($body.Value, 'onshowcapture="([^"]*)"')
$code = ''
if ($show.Success) { $code = $show.Groups[1].Value + '; ' }
elseif ($body.Value -match 'onshowcapture\s*=') { throw 'Unsupported onshowcapture attribute.' }
$code += 'if thief_rcontrol then thief_rcontrol.on_show(document) end'
if ($show.Success) {
    $newBody = $body.Value.Remove($show.Index, $show.Length).Insert($show.Index, 'onshowcapture="' + $code + '"')
} else {
    $newBody = $body.Value.Insert($body.Value.Length - 1, ' onshowcapture="' + $code + '"')
}
$patched = $patched.Remove($body.Index, $body.Length).Insert($body.Index, $newBody)

if ($Action -eq 'Preview') {
    if ([string]::IsNullOrWhiteSpace($OutputPath)) { throw 'Preview requires -OutputPath.' }
    $previewRoot = [IO.Path]::GetFullPath($OutputPath)
    $previewTarget = Join-Path $previewRoot 'local\menu\options_kbmbinds.rml'
    New-Item -ItemType Directory -Path (Split-Path -Parent $previewTarget) -Force | Out-Null
    [IO.File]::WriteAllText($previewTarget, $patched, $utf8)
    New-Item -ItemType Directory -Path (Join-Path $previewRoot 'mods') -Force | Out-Null
    Copy-Item -LiteralPath $modPayload -Destination (Join-Path $previewRoot 'mods\thief_rcontrol.kpf') -Force
    New-Item -ItemType Directory -Path (Join-Path $previewRoot 'local\menu\lua') -Force | Out-Null
    Copy-Item -LiteralPath $luaPayload -Destination (Join-Path $previewRoot 'local\menu\lua\thief_rcontrol.lua') -Force
    New-Item -ItemType Directory -Path (Join-Path $previewRoot 'profile') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $previewRoot 'profile\default.bnd'), $patchedEngineDefaults, $utf8)
    Write-Host "Preview generated: $previewRoot"
    exit 0
}

if ($null -eq $previous) {
    New-Item -ItemType Directory -Path $backupRoot -Force | Out-Null
    if ($hadOverride) {
        Copy-Item -LiteralPath $target -Destination (Join-Path $backupRoot 'original-options_kbmbinds.rml') -Force
    }
    $originalHash = $null
    if ($hadOverride) { $originalHash = Get-Hash $target }
    $previous = [pscustomobject]@{
        Version = '0.4.4'
        HadLocalOverride = [bool]$hadOverride
        OriginalHash = $originalHash
        InstalledHash = $null
        InstalledModHash = $null
    }
}
New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force | Out-Null
$oldTarget = $null
$oldManifest = $null
$oldLegacyDefaults = $null
$retireLegacyDefaults = ($previous.PSObject.Properties.Name -contains 'InstalledDefaultsHash') -and -not (($previous.PSObject.Properties.Name -contains 'RetiredLocalDefaults') -and $previous.RetiredLocalDefaults)
if ($retireLegacyDefaults) { $oldLegacyDefaults = [IO.File]::ReadAllBytes($defaultsTarget) }
$oldEngineDefaults = $null
if (Test-Path -LiteralPath $engineDefaultsTarget -PathType Leaf) { $oldEngineDefaults = [IO.File]::ReadAllBytes($engineDefaultsTarget) }
$oldLua = $null
if (Test-Path -LiteralPath $luaTarget -PathType Leaf) { $oldLua = [IO.File]::ReadAllBytes($luaTarget) }
$oldMod = $null
if (Test-Path -LiteralPath $modTarget -PathType Leaf) { $oldMod = [IO.File]::ReadAllBytes($modTarget) }
if (Test-Path -LiteralPath $target -PathType Leaf) { $oldTarget = [IO.File]::ReadAllBytes($target) }
if (Test-Path -LiteralPath $manifestPath -PathType Leaf) { $oldManifest = [IO.File]::ReadAllBytes($manifestPath) }
try {
    # Retire the unused local/defaults/dark.bnd from early test versions.
    # Its ownership and backup were checked before entering this transaction.
    if ($retireLegacyDefaults) {
        if ($previous.HadDefaultsOverride) {
            Copy-Item -LiteralPath $defaultsBackup -Destination $defaultsTarget -Force
        } else {
            Remove-Item -LiteralPath $defaultsTarget
        }
        $previous | Add-Member -NotePropertyName 'RetiredLocalDefaults' -NotePropertyValue $true -Force
    }
    if (-not ($previous.PSObject.Properties.Name -contains 'InstalledEngineDefaultsHash')) {
        $originalEngineDefaultsHash = $null
        if ($hadEngineDefaults) {
            $originalEngineDefaultsHash = Get-Hash $engineDefaultsTarget
            Copy-Item -LiteralPath $engineDefaultsTarget -Destination $engineDefaultsBackup -Force
        }
        $previous | Add-Member -NotePropertyName 'EngineDefaultsPath' -NotePropertyValue $engineDefaultsTarget
        $previous | Add-Member -NotePropertyName 'HadEngineDefaultsOverride' -NotePropertyValue ([bool]$hadEngineDefaults)
        $previous | Add-Member -NotePropertyName 'OriginalEngineDefaultsHash' -NotePropertyValue $originalEngineDefaultsHash
        $previous | Add-Member -NotePropertyName 'InstalledEngineDefaultsHash' -NotePropertyValue $null
    }
    New-Item -ItemType Directory -Path (Split-Path -Parent $engineDefaultsTarget) -Force | Out-Null
    [IO.File]::WriteAllText($engineDefaultsTarget, $patchedEngineDefaults, $utf8)
    $previous.InstalledEngineDefaultsHash = Get-Hash $engineDefaultsTarget
    if (-not ($previous.PSObject.Properties.Name -contains 'InstalledLuaHash')) {
        $hadLua = Test-Path -LiteralPath $luaTarget -PathType Leaf
        $originalLuaHash = $null
        if ($hadLua) {
            $originalLuaHash = Get-Hash $luaTarget
            Copy-Item -LiteralPath $luaTarget -Destination (Join-Path $backupRoot 'original-thief_rcontrol.lua') -Force
        }
        $previous | Add-Member -NotePropertyName 'HadLocalLuaOverride' -NotePropertyValue ([bool]$hadLua)
        $previous | Add-Member -NotePropertyName 'OriginalLuaHash' -NotePropertyValue $originalLuaHash
        $previous | Add-Member -NotePropertyName 'InstalledLuaHash' -NotePropertyValue $null
    }
    New-Item -ItemType Directory -Path (Split-Path -Parent $luaTarget) -Force | Out-Null
    Copy-Item -LiteralPath $luaPayload -Destination $luaTarget -Force
    $previous.InstalledLuaHash = Get-Hash $luaTarget
    $previous.Version = '0.4.4'
    New-Item -ItemType Directory -Path (Split-Path -Parent $modTarget) -Force | Out-Null
    Copy-Item -LiteralPath $modPayload -Destination $modTarget -Force
    [IO.File]::WriteAllText($target, $patched, $utf8)
    $previous.InstalledHash = Get-Hash $target
    $previous.InstalledModHash = Get-Hash $modTarget
    [IO.File]::WriteAllText($manifestPath, ($previous | ConvertTo-Json), $utf8)
} catch {
    if ($null -ne $oldLegacyDefaults) { [IO.File]::WriteAllBytes($defaultsTarget, $oldLegacyDefaults) }
    if ($null -ne $oldEngineDefaults) { [IO.File]::WriteAllBytes($engineDefaultsTarget, $oldEngineDefaults) }
    elseif (Test-Path -LiteralPath $engineDefaultsTarget) { Remove-Item -LiteralPath $engineDefaultsTarget }
    if ($null -ne $oldLua) { [IO.File]::WriteAllBytes($luaTarget, $oldLua) }
    elseif (Test-Path -LiteralPath $luaTarget) { Remove-Item -LiteralPath $luaTarget }
    if ($null -ne $oldMod) { [IO.File]::WriteAllBytes($modTarget, $oldMod) }
    elseif (Test-Path -LiteralPath $modTarget) { Remove-Item -LiteralPath $modTarget }
    if ($null -ne $oldTarget) { [IO.File]::WriteAllBytes($target, $oldTarget) }
    elseif (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target }
    if ($null -ne $oldManifest) { [IO.File]::WriteAllBytes($manifestPath, $oldManifest) }
    elseif (Test-Path -LiteralPath $manifestPath) { Remove-Item -LiteralPath $manifestPath }
    throw
}
Write-Host 'Installed RControl 0.4.4: independent speed runtime, input definitions and menu. Existing bindings were retained.'
Write-Host 'Enable -local in the Steam launch options, then start the game.'
Write-Host 'Open Extras > Mods, add/enable Thief RControl, then Apply.'
Write-Host 'Then open Settings > Controls > Keyboard bindings.'
