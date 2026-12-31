# Sync skills/ with sources/ using NTFS junctions (no symlink privilege needed).
#
# Windows counterpart of sync-skill-links.sh for machines where creating
# symlinks is not allowed. It follows the same rules:
#   - every directory under sources/ that holds a SKILL.md is a skill; dot
#     directories, node_modules and in-progress/ are skipped
#   - the skill is linked as skills/<dir name>; when that name is already used
#     by a skill from another source, skills/<source>-<dir name> is used
#   - when the SKILL.md frontmatter name differs from the directory name, the
#     skill is linked by the frontmatter name and the old directory-name link
#     is removed (agent_reach/skill -> skills/agent-reach; gstack's ship ->
#     skills/gstack-ship)
#   - names Claude Code uses for built-in commands (ship, steward) are linked
#     as skills/<source>-<name> instead, and the old link is removed
#   - directories matching a glob in .skillignore (relative to sources/) are
#     skipped; only registered submodules and sources/local are scanned
#   - links whose target disappeared are removed
#   - skills/graphify is a real directory: skill-codex.md is copied in as
#     SKILL.md with scripts/graphify-adapter.patch applied (upstream text is
#     kept, with a notice, when the patch no longer fits) and references/ is
#     linked to the Codex references
# It also turns text placeholders left by a core.symlinks=false checkout
# (a file holding ../sources/...) and symlinks created from WSL (which Windows
# cannot follow) into junctions.
#
# Usage:
#   .\scripts\sync-junctions.ps1 -WhatIf   # preview only, nothing is changed
#   .\scripts\sync-junctions.ps1           # apply
#
# Do not `git add skills/` on a machine where this was applied: the working
# tree then holds junctions instead of the symlink entries recorded by Git.
# Junction targets are absolute, so rerun this script if the repo is moved.
[CmdletBinding(SupportsShouldProcess)]
param()

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$skillsDir = Join-Path $root 'skills'
$sourcesDir = [IO.Path]::GetFullPath((Join-Path $root 'sources'))
$sep = [string][IO.Path]::DirectorySeparatorChar
$ignoreCase = [StringComparison]::OrdinalIgnoreCase
$reparse = [IO.FileAttributes]::ReparsePoint

if (-not [IO.Directory]::Exists($sourcesDir)) { throw "sources directory not found: $sourcesDir" }
if (-not [IO.Directory]::Exists($skillsDir)) { throw "skills directory not found: $skillsDir" }

function Get-NormalPath([string]$Path) { [IO.Path]::GetFullPath($Path).TrimEnd('\', '/') }
function Test-UnderSources([string]$Path) { $Path.StartsWith($sourcesDir + $sep, $ignoreCase) }
function Get-SourceName([string]$Path) { ($Path.Substring($sourcesDir.Length + 1) -split '[\\/]')[0] }
function Test-Reparse($Item) { ($Item.Attributes -band $reparse) -eq $reparse }
function Get-LinkTarget($Item) {
  $raw = $Item.Target | Select-Object -First 1
  if ($raw) { Get-NormalPath (([string]$raw) -replace '^\\\?\?\\', '') }
}
# A symlink created from WSL on this drive is an LX symlink (reparse tag
# 0xA000001D). Windows cannot follow it and PowerShell reports no Target, so
# read the target from the reparse data: a 4-byte version (2) then the UTF-8 path.
function Get-LxLinkTarget([string]$Path) {
  $out = @(fsutil reparsepoint query $Path 2>$null)
  if ($LASTEXITCODE -ne 0 -or -not ($out -match '0xa000001d')) { return }
  $bytes = @(foreach ($l in $out) {
      if ($l -match '^[0-9a-f]{4}:\s') {
        $hex = $l.Substring(7, [Math]::Min(48, $l.Length - 7))
        foreach ($m in [regex]::Matches($hex, '[0-9a-f]{2}')) { [Convert]::ToByte($m.Value, 16) }
      }
    })
  if ($bytes.Count -le 4 -or $bytes[0] -ne 2) { return }
  $text = [Text.Encoding]::UTF8.GetString([byte[]]$bytes[4..($bytes.Count - 1)])
  if ($text -match '^/mnt/([a-z])/(.*)$') { return Get-NormalPath ("$($Matches[1]):\" + $Matches[2]) }
  if ($text.StartsWith('/')) { return }
  Get-NormalPath (Join-Path $skillsDir $text)
}
# Directory.Delete(path, $false) removes the reparse point only, never the target.
function Remove-LinkOnly([string]$Path) { [IO.Directory]::Delete($Path, $false) }
function New-DirJunction([string]$Path, [string]$Target) {
  New-Item -ItemType Junction -Path $Path -Target $Target | Out-Null
}

# Graphify's skill-codex.md with scripts/graphify-adapter.patch applied, as LF text.
# Both inputs are normalized first: core.autocrlf may have checked them out as CRLF.
# Uses .NET file calls so it also works under -WhatIf.
function Get-GraphifyManifest([string]$Source) {
  $ErrorActionPreference = 'Continue'   # PowerShell 5.1 turns native stderr into errors
  $utf8 = New-Object Text.UTF8Encoding($false)
  $text = [IO.File]::ReadAllText($Source).Replace("`r`n", "`n")
  $patch = Join-Path $root 'scripts\graphify-adapter.patch'
  if (-not [IO.File]::Exists($patch)) { return $text }

  $tmp = Join-Path ([IO.Path]::GetTempPath()) ('graphify-' + [Guid]::NewGuid().ToString('N'))
  [IO.Directory]::CreateDirectory($tmp) | Out-Null
  try {
    $file = Join-Path $tmp 'SKILL.md'
    [IO.File]::WriteAllText($file, $text, $utf8)
    [IO.File]::WriteAllText((Join-Path $tmp 'a.patch'), [IO.File]::ReadAllText($patch).Replace("`r`n", "`n"), $utf8)
    & git -C $tmp -c core.autocrlf=false apply a.patch *> $null
    $patched = [IO.File]::ReadAllText($file)
    if ($LASTEXITCODE -eq 0 -and $patched -cne $text) { return $patched }
    Write-Host 'NOTE      graphify-adapter.patch does not fit this Graphify version; upstream text kept, update the patch'
    $text
  } finally {
    $global:LASTEXITCODE = 0
    [IO.Directory]::Delete($tmp, $true)
  }
}

# Every registered source must be checked out, otherwise its links would look dead.
# Only registered submodules (plus the in-repo sources/local) are scanned, so
# leftover folders of removed sources never turn into skills.
$registered = @{ 'local' = $true }
foreach ($line in @(git -C $root config -f .gitmodules --get-regexp '^submodule\..*\.path$')) {
  if (-not $line) { continue }
  $rel = ($line -split ' ', 2)[1]
  if (-not (Test-Path -LiteralPath (Join-Path $root "$rel\.git"))) {
    throw "source not initialized: $rel (run git submodule update --init first)"
  }
  $registered[($rel -split '[\\/]')[-1]] = $true
}

# .skillignore: one glob per line, relative to sources/, '#' starts a comment.
$ignoreGlobs = @()
$ignoreFile = Join-Path $root '.skillignore'
if ([IO.File]::Exists($ignoreFile)) {
  $ignoreGlobs = @([IO.File]::ReadAllLines($ignoreFile) | ForEach-Object { ($_ -replace '#.*$', '').Trim() } | Where-Object { $_ })
}
function Test-Ignored([string]$Dir) {
  $rel = $Dir.Substring($sourcesDir.Length + 1) -replace '\\', '/'
  foreach ($g in $ignoreGlobs) { if ($rel -like $g) { return $true } }
  $false
}
# Use the SKILL.md frontmatter name when it is valid (same rule as sync-skill-links.sh):
# Claude Code names the command after the link name.
function Get-SkillLinkName([string]$Dir) {
  $leaf = [IO.Path]::GetFileName($Dir)
  $lines = [IO.File]::ReadAllLines((Join-Path $Dir 'SKILL.md'))
  if ($lines.Count -gt 1 -and $lines[0] -eq '---') {
    foreach ($l in $lines[1..($lines.Count - 1)]) {
      if ($l -eq '---') { break }
      if ($l -match '^name:\s*(.+?)\s*$') {
        $fm = $Matches[1]   # copy first: the next -match overwrites $Matches
        if ($fm -match '^[A-Za-z0-9][A-Za-z0-9._-]*$') { return $fm }
      }
    }
  }
  $leaf
}

$reservedNames = @('ship', 'steward')   # Claude Code built-in commands

$counts = [ordered]@{ Created = 0; Repointed = 0; Converted = 0; Removed = 0; Unchanged = 0; Warnings = 0 }
$links = @{}   # name -> target of managed junctions, as they are or will be after this run
$taken = @{}   # name -> why an existing entry blocks that name

function Write-Warn([string]$Message) {
  $counts.Warnings++
  Write-Host "WARN      $Message"
}

# Pass 1: inspect skills/, drop dead links, convert text placeholders.
foreach ($item in Get-ChildItem -LiteralPath $skillsDir -Force) {
  $name = $item.Name
  $path = $item.FullName

  if (Test-Reparse $item) {
    $target = Get-LinkTarget $item
    if (-not $target) {
      $lxTarget = Get-LxLinkTarget $path
      if ($lxTarget -and (Test-UnderSources $lxTarget) -and [IO.Directory]::Exists($lxTarget)) {
        if ($PSCmdlet.ShouldProcess($path, "Replace WSL symlink with junction -> $lxTarget")) {
          Remove-LinkOnly $path
          New-DirJunction $path $lxTarget
          Write-Host "CONVERTED $name -> $lxTarget (was WSL symlink)"
        }
        $links[$name] = $lxTarget
        $counts.Converted++
        continue
      }
    }
    if ($target -and [IO.Directory]::Exists($target)) {
      if (Test-UnderSources $target) { $links[$name] = $target }
      else { $taken[$name] = "link outside sources: $target" }
      continue
    }
    if ($name -match '\.repair\.' -or ($target -and (Test-UnderSources $target))) {
      if ($PSCmdlet.ShouldProcess($path, 'Remove dangling link')) {
        Remove-LinkOnly $path
        Write-Host "REMOVED   $name (dangling link)"
      }
      $counts.Removed++
    } else {
      $taken[$name] = 'dangling link not managed here'
      Write-Warn "$name is a dangling link that is not managed here; left alone"
    }
    continue
  }

  if ($item.PSIsContainer) { $taken[$name] = 'real directory'; continue }

  $text = [IO.File]::ReadAllText($path).Trim()
  if ($text -match '^\.\./sources/[^\r\n]+$') {
    $target = Get-NormalPath (Join-Path $skillsDir $text)
    if ((Test-UnderSources $target) -and [IO.Directory]::Exists($target)) {
      if ($PSCmdlet.ShouldProcess($path, "Replace text placeholder with junction -> $target")) {
        Remove-Item -LiteralPath $path -Force
        try { New-DirJunction $path $target }
        catch { [IO.File]::WriteAllText($path, $text); throw }   # never lose the placeholder
        Write-Host "CONVERTED $name -> $target"
      }
      $links[$name] = $target
      $counts.Converted++
      continue
    }
    Write-Warn "$name placeholder target is missing: $text"
  }
  $taken[$name] = 'regular file'
}

# Pass 2: discover skills in sources/ and add or fix their links.
function Find-SkillDirs([string]$Dir) {
  # Windows file names are case-insensitive; sync-skill-links.sh matches SKILL.md
  # exactly, so a lowercase skill.md (as Graphify ships) must not count.
  $hasManifest = [IO.Directory]::EnumerateFiles($Dir, 'SKILL.md') |
    Where-Object { [IO.Path]::GetFileName($_) -ceq 'SKILL.md' } | Select-Object -First 1
  if ($hasManifest) { $Dir }
  foreach ($sub in [IO.Directory]::EnumerateDirectories($Dir)) {
    $leaf = [IO.Path]::GetFileName($sub)
    if ($leaf.StartsWith('.') -or $leaf -eq 'node_modules') { continue }
    if (([IO.File]::GetAttributes($sub) -band $reparse) -eq $reparse) { continue }
    Find-SkillDirs $sub
  }
}

$skillDirs = @(Find-SkillDirs $sourcesDir | Where-Object {
    $_ -ne $sourcesDir -and
    ($_.Substring($sourcesDir.Length + 1) -split '[\\/]') -notcontains 'in-progress' -and
    $registered.ContainsKey((Get-SourceName $_)) -and
    -not (Test-Ignored $_)
  } | Sort-Object)
$skillSet = @{}
foreach ($d in $skillDirs) { $skillSet[$d] = $true }

foreach ($dir in $skillDirs) {
  $name = Get-SkillLinkName $dir
  $srcName = Get-SourceName $dir

  # Renamed by frontmatter: drop the old directory-name link to the same skill.
  $leaf = [IO.Path]::GetFileName($dir)
  if ($name -ne $leaf -and $links.ContainsKey($leaf) -and $links[$leaf] -ieq $dir) {
    $old = Join-Path $skillsDir $leaf
    if ($PSCmdlet.ShouldProcess($old, "Remove old-name junction (now $name)")) {
      Remove-LinkOnly $old
      Write-Host "REMOVED   $leaf (renamed to $name)"
    }
    $links.Remove($leaf)
    $counts.Removed++
  }

  if ($reservedNames -contains $name) {
    # Claude Code does not load a skill named like a built-in command.
    if ($links.ContainsKey($name) -and $links[$name] -ieq $dir) {
      $lp = Join-Path $skillsDir $name
      if ($PSCmdlet.ShouldProcess($lp, 'Remove link named like a built-in command')) {
        Remove-LinkOnly $lp
        Write-Host "REMOVED   $name (built-in command name)"
      }
      $links.Remove($name)
      $counts.Removed++
    }
    $name = "$srcName-$name"
  }
  $linkName = $name

  if ($links.ContainsKey($name)) {
    $existing = $links[$name]
    if ($existing -ieq $dir) { $counts.Unchanged++; continue }

    $stale = -not $skillSet.ContainsKey($existing)
    if ($stale -and (Get-SourceName $existing) -ieq $srcName) {
      # Same source, skill moved: re-point the existing link.
      $lp = Join-Path $skillsDir $name
      if ($PSCmdlet.ShouldProcess($lp, "Re-point junction $existing -> $dir")) {
        Remove-LinkOnly $lp
        try { New-DirJunction $lp $dir }
        catch { New-DirJunction $lp $existing; throw }
        Write-Host "REPOINTED $name -> $dir"
      }
      $links[$name] = $dir
      $counts.Repointed++
      continue
    }

    # Name belongs to another skill: fall back to <source>-<name>.
    $linkName = "$srcName-$name"
    if ($links.ContainsKey($linkName)) {
      if ($links[$linkName] -ieq $dir) { $counts.Unchanged++ }
      else { Write-Warn "alias $linkName already points elsewhere; skipped $dir" }
      continue
    }
  }

  if ($taken.ContainsKey($linkName)) {
    Write-Warn "cannot link $linkName -> $dir ($linkName is a $($taken[$linkName]))"
    continue
  }

  $lp = Join-Path $skillsDir $linkName
  if ($PSCmdlet.ShouldProcess($lp, "Create junction -> $dir")) {
    New-DirJunction $lp $dir
    Write-Host "CREATED   $linkName -> $dir"
  }
  $links[$linkName] = $dir
  $counts.Created++
}

# Pass 3: Graphify publishes per-platform files instead of SKILL.md.
$gSrc = Join-Path $sourcesDir 'graphify\graphify'
$gCodex = Join-Path $gSrc 'skill-codex.md'
$gRefTarget = Get-NormalPath (Join-Path $gSrc 'skills\codex\references')
$gDir = Join-Path $skillsDir 'graphify'

if ([IO.File]::Exists($gCodex)) {
  $gItem = Get-Item -LiteralPath $gDir -Force -ErrorAction SilentlyContinue
  if ($gItem -and (Test-Reparse $gItem)) {
    Write-Warn "$gDir must be a real directory, not a link; Graphify adapter skipped"
  } elseif ($gItem -and -not $gItem.PSIsContainer) {
    Write-Warn "$gDir is a file; Graphify adapter skipped"
  } else {
    if (-not $gItem -and $PSCmdlet.ShouldProcess($gDir, 'Create directory')) {
      New-Item -ItemType Directory -Path $gDir | Out-Null
    }

    $gManifest = Join-Path $gDir 'SKILL.md'
    if (Test-Path -LiteralPath $gManifest -PathType Container) {
      Write-Warn "$gManifest is not a regular file; skipped"
    } else {
      $gText = Get-GraphifyManifest $gCodex
      if ((-not [IO.File]::Exists($gManifest)) -or
          ([IO.File]::ReadAllText($gManifest).Replace("`r`n", "`n") -cne $gText)) {
        if ($PSCmdlet.ShouldProcess($gManifest, 'Write patched skill-codex.md')) {
          [IO.File]::WriteAllText($gManifest, $gText, (New-Object Text.UTF8Encoding($false)))
          Write-Host "COPIED    graphify\SKILL.md"
        }
        $counts.Created++
      } else {
        $counts.Unchanged++
      }
    }

    $gRef = Join-Path $gDir 'references'
    $refItem = Get-Item -LiteralPath $gRef -Force -ErrorAction SilentlyContinue
    $replace = $false
    $create = $false
    if (-not [IO.Directory]::Exists($gRefTarget)) {
      Write-Warn "Graphify references target is missing: $gRefTarget"
    } elseif (-not $refItem) {
      $create = $true
    } elseif (Test-Reparse $refItem) {
      if ((Get-LinkTarget $refItem) -ieq $gRefTarget) { $counts.Unchanged++ } else { $replace = $true }
    } elseif ((-not $refItem.PSIsContainer) -and
              ([IO.File]::ReadAllText($refItem.FullName).Trim() -match '^\.\./\.\./sources/[^\r\n]+$')) {
      $replace = $true   # text placeholder from a core.symlinks=false checkout
    } else {
      Write-Warn "$gRef exists and is not a link; left alone"
    }

    if ($create -or $replace) {
      if ($PSCmdlet.ShouldProcess($gRef, "Link junction -> $gRefTarget")) {
        if ($replace) {
          if ($refItem.PSIsContainer) { Remove-LinkOnly $gRef } else { Remove-Item -LiteralPath $gRef -Force }
        }
        New-DirJunction $gRef $gRefTarget
        Write-Host "LINKED    graphify\references -> $gRefTarget"
      }
      if ($replace) { $counts.Converted++ } else { $counts.Created++ }
    }
  }
}

Write-Host ''
Write-Host ('Summary: ' + (($counts.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ', '))
if ($counts.Warnings -gt 0) { exit 1 }
