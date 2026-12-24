<#
.SYNOPSIS
Overwrites the installed Sane Recipe Tracker addon with the copy in this repo, so it can be tested in game.

.DESCRIPTION
Makes <AddOnsDir>\SaneRecipeTracker match the repo's SaneRecipeTracker folder: copies new and changed files,
deletes files the repo no longer has, then checks every file by hash. It touches nothing outside that
one folder. Saved settings live in WTF and are not affected. No admin rights needed.

The last line says what to do in game: /reload, or restart the game if files were added or removed
or the .toc changed in more than its version or notes. Exits with an error, before changing anything, if the repo copy is incomplete.

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File tools\deploy.ps1 -DryRun
powershell -NoProfile -ExecutionPolicy Bypass -File tools\deploy.ps1
#>
param(
    [string]$AddOnsDir = 'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns',
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

$name = 'SaneRecipeTracker'
$source = Join-Path (Split-Path -Parent $PSScriptRoot) $name
$target = Join-Path $AddOnsDir $name
$toc = Join-Path $source "$name.toc"

function Get-FileTable([string]$Root) {
    # Relative path -> SHA256
    $table = @{}
    if (Test-Path -LiteralPath $Root) {
        $base = (Get-Item -LiteralPath $Root).FullName.TrimEnd('\')
        foreach ($file in Get-ChildItem -LiteralPath $base -Recurse -File -Force) {
            $table[$file.FullName.Substring($base.Length + 1)] = (Get-FileHash -LiteralPath $file.FullName).Hash
        }
    }
    return $table
}

function Get-Version([string]$TocPath) {
    if (Test-Path -LiteralPath $TocPath) {
        foreach ($line in Get-Content -LiteralPath $TocPath) {
            if ($line -match '^## Version:\s*(.+?)\s*$') { return $Matches[1] }
        }
    }
    return 'none'
}

function Get-LoadLines([string]$TocPath) {
    # The .toc without the lines that don't affect loading, as one string.
    if (-not (Test-Path -LiteralPath $TocPath)) { return '' }
    return (@(Get-Content -LiteralPath $TocPath | Where-Object { $_.Trim() -and $_ -notmatch '^## (Version|Notes):' }) -join "`n")
}

# Check both ends before changing anything.
if (-not (Test-Path -LiteralPath $toc)) { throw "No addon at $source." }
foreach ($line in Get-Content -LiteralPath $toc) {
    $entry = $line.Trim()
    if ($entry -and -not $entry.StartsWith('#')) {
        $path = Join-Path $source $entry
        if (-not (Test-Path -LiteralPath $path) -or (Get-Item -LiteralPath $path).Length -eq 0) {
            throw "$name.toc lists $entry, but it is missing or empty in the repo."
        }
    }
}
if (-not (Test-Path -LiteralPath $AddOnsDir -PathType Container)) {
    throw "AddOns folder not found: $AddOnsDir. Pass the right one with -AddOnsDir."
}
if (Test-Path -LiteralPath $target) {
    if ((Get-Item -LiteralPath $target -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "$target is a link, not a normal folder. Not touching it."
    }
}

$loadChanged = (Get-LoadLines $toc) -ne (Get-LoadLines (Join-Path $target "$name.toc"))
$new = Get-FileTable $source
$old = Get-FileTable $target
$added = @($new.Keys | Where-Object { -not $old.ContainsKey($_) } | Sort-Object)
$changed = @($new.Keys | Where-Object { $old.ContainsKey($_) -and $old[$_] -ne $new[$_] } | Sort-Object)
$removed = @($old.Keys | Where-Object { -not $new.ContainsKey($_) } | Sort-Object)

Write-Output "From:    $source (version $(Get-Version $toc))"
Write-Output "To:      $target (version $(Get-Version (Join-Path $target "$name.toc")))"
# The addon was called RecipeTracker before. Both folders would load together, so say so,
# but leave the old one alone: this script only writes to its own folder.
$oldFolder = Join-Path $AddOnsDir 'RecipeTracker'
if (Test-Path -LiteralPath (Join-Path $oldFolder 'RecipeTracker.toc')) {
    Write-Output "WARNING: the old $oldFolder is still installed. Delete it with the game closed, or both addons load."
}
foreach ($file in $added) { Write-Output "  add     $file" }
foreach ($file in $changed) { Write-Output "  update  $file" }
foreach ($file in $removed) { Write-Output "  delete  $file" }

if ($added.Count + $changed.Count + $removed.Count -eq 0) {
    Write-Output 'Already up to date. Nothing to do.'
    exit 0
}
if ($DryRun) {
    Write-Output 'Dry run: nothing was changed.'
    exit 0
}

foreach ($file in $added + $changed) {
    $destination = Join-Path $target $file
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $destination) | Out-Null
    Copy-Item -LiteralPath (Join-Path $source $file) -Destination $destination -Force
}
foreach ($file in $removed) {
    Remove-Item -LiteralPath (Join-Path $target $file) -Force -Confirm:$false
}

# Compare again from disk.
$now = Get-FileTable $target
$wrong = @($new.Keys | Where-Object { $now[$_] -ne $new[$_] }) + @($now.Keys | Where-Object { -not $new.ContainsKey($_) })
if ($wrong.Count -gt 0) {
    throw "Deploy is incomplete. These files don't match the repo: $($wrong -join ', ')"
}

Write-Output "Deployed and verified $($new.Count) files."
if ($added.Count + $removed.Count -gt 0 -or $loadChanged) {
    Write-Output 'In game: restart the game if it is running. The file list or .toc changed, which /reload may not pick up.'
} else {
    Write-Output 'In game: /reload'
}
