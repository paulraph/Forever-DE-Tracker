# Installs the newest version of Forever Paulraph DE into World of Warcraft: Forever.
# Double-click install.cmd, or run: powershell -ExecutionPolicy Bypass -File install.ps1
#   -Local          install the files in this folder instead of the newest version on GitHub
#   -AddOns <path>  the game's AddOns folder, when it is not found by itself
#   -Find           only show where the game is found, install nothing
# Your git branch and unsaved work are not touched, and neither are the addon's saved settings.
param([switch]$Local, [string]$AddOns, [switch]$Find)
$ErrorActionPreference = 'Stop'
$name = 'ForeverPaulraphDE'
$branch = 'develop'
$repo = $PSScriptRoot
$temp = Join-Path ([IO.Path]::GetTempPath()) ($name + '-' + [guid]::NewGuid().ToString('N'))

# Whether a folder is the game's _forever_ folder, and not a copy of only some files.
function Test-Game([string]$path) {
    (Test-Path -LiteralPath (Join-Path $path 'Interface') -PathType Container) -or [bool](Get-ChildItem -LiteralPath $path -Filter 'Wow*.exe' -File -ErrorAction SilentlyContinue)
}

# The usual places, on every drive.
function Find-UsualGame([string[]]$roots) {
    foreach ($root in $roots) {
        foreach ($parent in '', 'Program Files (x86)', 'Program Files', 'Blizzard', 'Battle.net', 'Games', 'Games\Blizzard', 'Program Files (x86)\Blizzard', 'Program Files\Blizzard') {
            $path = [IO.Path]::Combine($root, $parent, 'World of Warcraft', '_forever_')
            if ((Test-Path -LiteralPath $path -PathType Container) -and (Test-Game $path)) { $path }
        }
    }
}

# Searches the drives level by level, so the nearest folders come first. Stops after the level where the game is
# found, after $depth levels, or when the time is up.
function Search-Game([string[]]$roots, [int]$seconds = 60, [int]$depth = 7) {
    $skip = 'Windows', '$Recycle.Bin', 'System Volume Information', 'Recovery', 'ProgramData', 'AppData', 'node_modules', '.git', 'WindowsApps'
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $level = $roots
    for ($i = 0; $i -lt $depth -and $level; $i++) {
        $found = @()
        $next = New-Object 'Collections.Generic.List[string]'
        foreach ($folder in $level) {
            if ($clock.Elapsed.TotalSeconds -gt $seconds) { return $found }
            try {
                foreach ($child in (New-Object IO.DirectoryInfo $folder).GetDirectories()) {
                    if ($child.Attributes -band [IO.FileAttributes]::ReparsePoint -or $skip -contains $child.Name) { continue }
                    if ($child.Name -eq '_forever_' -and (Test-Game $child.FullName)) { $found += $child.FullName }
                    else { $next.Add($child.FullName) }
                }
            } catch { } # A folder that may not be read.
        }
        if ($found) { return $found }
        $level = $next
    }
}

try {
    if (-not $AddOns) {
        $roots = [IO.DriveInfo]::GetDrives() | Where-Object { $_.IsReady -and ('Fixed', 'Removable') -contains $_.DriveType } | ForEach-Object { $_.RootDirectory.FullName }
        $games = @(Find-UsualGame $roots)
        if (-not $games) {
            Write-Host "The game is not in a usual folder. Searching your drives ($($roots -join ', ')), for up to a minute..."
            $games = @(Search-Game $roots)
        }
        if ($Find) {
            if ($games) { $games | ForEach-Object { Write-Host "Found: $_" } } else { Write-Host 'The game was not found.' }
            return
        }
        $game = $games | Select-Object -First 1
        if ($games.Count -gt 1) {
            Write-Host 'The game was found in more than one place:'
            for ($i = 0; $i -lt $games.Count; $i++) { Write-Host "  $($i + 1). $($games[$i])" }
            $answer = Read-Host 'Type the number to install to'
            $number = 0
            if (-not [int]::TryParse($answer, [ref]$number) -or $number -lt 1 -or $number -gt $games.Count) { throw 'That is not a number in the list. Nothing was installed.' }
            $game = $games[$number - 1]
        }
        if ($game) {
            $AddOns = Join-Path $game 'Interface\AddOns'
            # Missing until the first addon is installed.
            if (-not (Test-Path -LiteralPath $AddOns)) { New-Item -ItemType Directory -Path $AddOns -Force | Out-Null }
        }
    }
    if (-not $AddOns -or -not (Test-Path -LiteralPath $AddOns)) {
        throw 'The AddOns folder was not found. Run: install.cmd -AddOns "D:\your\path\_forever_\Interface\AddOns"'
    }

    New-Item -ItemType Directory -Path $temp | Out-Null
    if ($Local) {
        $source = $repo
        $what = 'the files in this folder'
    } else {
        Write-Host "Getting the newest version from GitHub ($branch)..."
        git -C $repo fetch --quiet origin "+refs/heads/${branch}:refs/remotes/origin/$branch"
        if ($LASTEXITCODE -ne 0) { throw 'Could not reach GitHub. Nothing was installed.' }
        $zip = Join-Path $temp 'addon.zip'
        git -C $repo archive --format=zip -o $zip "origin/$branch" $name LICENSE
        if ($LASTEXITCODE -ne 0) { throw 'Could not read the newest version. Nothing was installed.' }
        $source = Join-Path $temp 'files'
        Expand-Archive -LiteralPath $zip -DestinationPath $source
        $what = git -C $repo log -1 --format='%h, %s' "origin/$branch"
    }

    $from = Join-Path $source $name
    $toc = Join-Path $from "$name.toc"
    if (-not (Test-Path -LiteralPath $toc)) { throw "$toc is missing. Nothing was installed." }
    $target = Join-Path $AddOns $name
    if ((Test-Path -LiteralPath $target) -and ((Get-Item -LiteralPath $target -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "$target is a link to another folder. Nothing was installed."
    }

    New-Item -ItemType Directory -Path $target -Force | Out-Null
    Copy-Item -Path (Join-Path $from '*') -Destination $target -Recurse -Force
    Copy-Item -LiteralPath (Join-Path $source 'LICENSE') -Destination $target -Force
    # Remove addon files that the new version no longer has.
    Get-ChildItem -LiteralPath $target -Filter '*.lua' -File |
        Where-Object { -not (Test-Path -LiteralPath (Join-Path $from $_.Name)) } |
        Remove-Item -Force

    $version = (Select-String -LiteralPath $toc -Pattern '^## Version:\s*(.+?)\s*$').Matches[0].Groups[1].Value
    Write-Host "Installed $name $version ($what)" -ForegroundColor Green
    Write-Host "in $target"
    Write-Host 'Type /reload in the game.'
} catch [UnauthorizedAccessException] {
    Write-Host 'Windows did not allow writing to the AddOns folder. Right-click install.cmd and choose "Run as administrator".' -ForegroundColor Red
    exit 1
} catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    exit 1
} finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
}
