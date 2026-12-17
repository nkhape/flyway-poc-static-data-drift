<#
.SYNOPSIS
    Builds real release history in git: one commit and one tag per release.

.DESCRIPTION
    Replaces the old "one schema folder per version" layout with ONE schema model
    (flyway/schema-model/DEMO_INSURANCE). Each release is a commit that changes the static
    data, and gets a tag, exactly like a real release process. Checking out a tag then really gives
    that version's data.

    Steps:
      1. Safety checks: must be on a branch named poc/..., working tree clean.
      2. One commit removes the old per-version folders flyway/schema-model/TARGET_V*.
      3. For each release in order (v3.9.0, v4.0.0, v4.1.0, v4.2.0): copy release-data/<release>/*.json
         into flyway/schema-model/DEMO_INSURANCE/Data, commit, tag (<prefix><release>).

    Nothing is pushed. The commands to push are printed at the end.
    Re-running: delete the tags and reset the branch first, or use -Force to move the tags.

.PARAMETER TagPrefix
    Default 'poc-'. Keeps these tags separate from the older v3.9.0 / v4.0.0 / v4.1.0 tags.
#>
[CmdletBinding()]
param(
    [string] $RepoPath  = (Get-Location).Path,
    [string] $TagPrefix = 'poc-',
    [switch] $Force
)
$ErrorActionPreference = 'Continue'
function Fail($m) { Write-Host "ERROR: $m" -ForegroundColor Red; exit 2 }
function GitCmd { & git -C $RepoPath @args 2>&1 }

$branch = (& git -C $RepoPath rev-parse --abbrev-ref HEAD).Trim()
if ($branch -notlike 'poc/*') { Fail "You are on '$branch'. This script only runs on a branch named poc/... (never on main)." }
if (GitCmd status --porcelain --untracked-files=no) { Fail "Working tree is not clean. Commit or stash first." }

$releases = 'v3.9.0', 'v4.0.0', 'v4.1.0', 'v4.2.0'
foreach ($r in $releases) {
    if (-not (Test-Path (Join-Path $RepoPath "release-data\$r"))) { Fail "release-data\$r is missing." }
    $existing = (& git -C $RepoPath tag -l "$TagPrefix$r")
    if ($existing -and -not $Force) { Fail "Tag $TagPrefix$r already exists. Use -Force to move it." }
}

# 1) remove old per-version folders (the history now carries the versions)
$old = Get-ChildItem (Join-Path $RepoPath 'flyway\schema-model') -Directory | Where-Object Name -like 'TARGET_V*'
if ($old) {
    GitCmd rm -r -q ($old | ForEach-Object { "flyway/schema-model/$($_.Name)" }) | Out-Null
    GitCmd commit -q -m "Restructure: one schema model, versions live in git history (removes TARGET_V* folders)" | Out-Null
    Write-Host "Removed old per-version folders: $($old.Name -join ', ')"
}

# 2) one commit + tag per release
$dataDir = Join-Path $RepoPath 'flyway\schema-model\DEMO_INSURANCE\Data'
foreach ($r in $releases) {
    Copy-Item (Join-Path $RepoPath "release-data\$r\*.json") $dataDir -Force
    GitCmd add -A flyway/schema-model/DEMO_INSURANCE/Data | Out-Null
    $msg = "Release $r static data"
    if ($r -eq 'v4.2.0') { $msg += " (no static data changes since v4.1.0)" }
    GitCmd commit -q --allow-empty -m $msg | Out-Null
    if ($Force) { GitCmd tag -f "$TagPrefix$r" | Out-Null } else { GitCmd tag "$TagPrefix$r" | Out-Null }
    Write-Host ("  {0}{1} -> {2}" -f $TagPrefix, $r, (& git -C $RepoPath rev-parse --short HEAD))
}

Write-Host "`nDone. Tags point at DIFFERENT commits now:"
foreach ($r in $releases) { Write-Host ("  {0}{1} = {2}" -f $TagPrefix, $r, (& git -C $RepoPath rev-parse --short "$TagPrefix$r")) }
Write-Host "`nNothing was pushed. When told to, push with:"
Write-Host "  git push origin $branch"
Write-Host "  git push origin refs/tags/${TagPrefix}v3.9.0 refs/tags/${TagPrefix}v4.0.0 refs/tags/${TagPrefix}v4.1.0 refs/tags/${TagPrefix}v4.2.0"
exit 0
