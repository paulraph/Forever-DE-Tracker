# Installs the newest version of Forever Paulraph DE into World of Warcraft: Forever.
# Double-click install.cmd, or run: powershell -ExecutionPolicy Bypass -File install.ps1
#   -Local          install the files in this folder instead of the newest version on GitHub
#   -AddOns <path>  the game's AddOns folder, when it is not found by itself
# Your git branch and unsaved work are not touched, and neither are the addon's saved settings.
param([switch]$Local, [string]$AddOns)
$ErrorActionPreference = 'Stop'
$name = 'ForeverPaulraphDE'
$branch = 'develop'
$repo = $PSScriptRoot
$temp = Join-Path ([IO.Path]::GetTempPath()) ($name + '-' + [guid]::NewGuid().ToString('N'))

try {
    if (-not $AddOns) {
        $AddOns = @(
            'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns',
            'C:\Program Files\World of Warcraft\_forever_\Interface\AddOns'
        ) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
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
