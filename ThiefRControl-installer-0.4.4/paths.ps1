# Installation-path discovery. No account names or library drive letters are stored.
function Get-RControlProfilePath {
    $savedGames = $null
    try {
        $savedGames = Get-ItemPropertyValue -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -Name '{4C5C32FF-BB9D-43b0-B5B4-2D72E54EAAA4}' -ErrorAction Stop
    } catch {}
    if ([string]::IsNullOrWhiteSpace($savedGames)) {
        $userRoot = [Environment]::GetFolderPath([Environment+SpecialFolder]::UserProfile)
        if ([string]::IsNullOrWhiteSpace($userRoot)) { $userRoot = $env:USERPROFILE }
        if ([string]::IsNullOrWhiteSpace($userRoot)) { throw 'Cannot find the current Windows profile. Specify -ProfilePath.' }
        $savedGames = Join-Path $userRoot 'Saved Games'
    }
    return [IO.Path]::GetFullPath((Join-Path ([Environment]::ExpandEnvironmentVariables($savedGames)) 'Nightdive Studios\Thief Remastered'))
}

function Get-RControlSteamRoots {
    $roots = @()
    foreach ($key in @('HKCU:\Software\Valve\Steam', 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam', 'HKLM:\SOFTWARE\Valve\Steam')) {
        $entry = Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue
        if ($null -eq $entry) { continue }
        foreach ($name in @('SteamPath', 'InstallPath')) {
            if ($entry.PSObject.Properties.Name -contains $name) {
                if (-not [string]::IsNullOrWhiteSpace($entry.$name)) { $roots += [string]$entry.$name }
            }
        }
    }
    foreach ($process in @(Get-Process -Name steam -ErrorAction SilentlyContinue)) {
        try {
            if (-not [string]::IsNullOrWhiteSpace($process.Path)) { $roots += Split-Path -Parent $process.Path }
        } catch {}
    }
    $programFilesRoot = [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFilesX86)
    if (-not [string]::IsNullOrWhiteSpace($programFilesRoot)) { $roots += Join-Path $programFilesRoot 'Steam' }
    return @($roots | ForEach-Object { [IO.Path]::GetFullPath($_) } | Sort-Object -Unique)
}

function Test-RControlGameFolder([string]$Path, [string]$Action = 'Install') {
    if ((Test-Path -LiteralPath (Join-Path $Path 'base.kpf') -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $Path 'Thief1Remastered.exe') -PathType Leaf)) { return $true }
    return ($Action -eq 'Remove' -and (Test-Path -LiteralPath (Join-Path $Path '.thief-rcontrol-ui-v0.2\manifest.json') -PathType Leaf))
}

function Get-RControlSteamGames([string[]]$SteamRoots, [string]$Action = 'Install', [switch]$ManifestOnly) {
    $libraries = @($SteamRoots)
    foreach ($steamRoot in $SteamRoots) {
        $vdf = Join-Path $steamRoot 'steamapps\libraryfolders.vdf'
        if (-not (Test-Path -LiteralPath $vdf -PathType Leaf)) { continue }
        try { $source = [IO.File]::ReadAllText($vdf) } catch { continue }
        foreach ($match in [regex]::Matches($source, '(?m)^\s*(?:"path"|"\d+")\s*"((?:\\.|[^"\\])*)"')) {
            $path = $match.Groups[1].Value.Replace('\\', '\').Replace('\"', '"')
            if ([IO.Path]::IsPathRooted($path)) { $libraries += $path }
        }
    }
    $games = @()
    foreach ($library in @($libraries | Sort-Object -Unique)) {
        $common = Join-Path $library 'steamapps\common'
        $manifest = Join-Path $library 'steamapps\appmanifest_4200960.acf'
        $directory = 'Thief The Dark Project Remastered'
        $registered = $false
        if (Test-Path -LiteralPath $manifest -PathType Leaf) {
            try {
                $match = [regex]::Match([IO.File]::ReadAllText($manifest), '"installdir"\s*"([^"\\/]+)"')
                if ($match.Success) {
                    $directory = $match.Groups[1].Value
                    $registered = $true
                }
            } catch {}
        }
        if ($ManifestOnly -and -not $registered) { continue }
        $candidate = [IO.Path]::GetFullPath((Join-Path $common $directory))
        if (Test-RControlGameFolder $candidate $Action) { $games += $candidate }
    }
    return @($games | Sort-Object -Unique)
}

function Resolve-RControlGamePath([string]$RequestedPath, [string]$InstallerRoot, [string]$Action = 'Install') {
    if (-not [string]::IsNullOrWhiteSpace($RequestedPath)) {
        return [IO.Path]::GetFullPath([Environment]::ExpandEnvironmentVariables($RequestedPath.Trim().Trim('"')))
    }
    # As in the localization installer, Steam's app manifest takes precedence
    # over loose copies of base.kpf/the EXE beside the installer.
    $steamRoots = @(Get-RControlSteamRoots)
    $registered = @(Get-RControlSteamGames -SteamRoots $steamRoots -Action $Action -ManifestOnly)
    $steamGames = @(Get-RControlSteamGames -SteamRoots $steamRoots -Action $Action)
    $nearbyGames = @()
    foreach ($nearby in @($InstallerRoot, (Split-Path -Parent $InstallerRoot))) {
        if (-not [string]::IsNullOrWhiteSpace($nearby) -and (Test-RControlGameFolder $nearby $Action)) { $nearbyGames += $nearby }
    }
    $games = @((@($registered) + @($steamGames) + @($nearbyGames)) |
        ForEach-Object { [IO.Path]::GetFullPath($_) } | Select-Object -Unique)
    if ($Action -eq 'Remove') {
        # Remove from a detected installation of this mod, rather than choosing
        # another clean copy of the game. The manifest is validated before edits.
        $installed = @($games | Where-Object {
            Test-Path -LiteralPath (Join-Path $_ '.thief-rcontrol-ui-v0.2\manifest.json') -PathType Leaf
        })
        if ($installed.Count -gt 0) { return $installed[0] }
    }
    if ($games.Count -gt 0) { return $games[0] }
    Write-Host 'Thief was not found automatically. Specify its game folder.'
    $chosen = Read-Host 'Game folder (or restart with -GamePath)'
    if ([string]::IsNullOrWhiteSpace($chosen)) { throw 'A game folder is required. No files were changed.' }
    return [IO.Path]::GetFullPath([Environment]::ExpandEnvironmentVariables($chosen.Trim().Trim('"')))
}
