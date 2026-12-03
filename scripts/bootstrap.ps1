# ==================================================================================================
# CoralCore dependency bootstrap
# ==================================================================================================
# Clone or update every repository declared in .gitmodules.
#
# CoralCore declares two: `libs/minilog`, the logging library the framework compiles into
# `coral-core`, and `third_party/libgtest`, which carries `update = none`. That attribute is on
# purpose: a parent project supplies the one GoogleTest target in its tree, so a recursive update must
# not download a second copy. This tool therefore fetches Minilog and leaves an `update = none`
# checkout exactly as it is -- which also means a GoogleTest copy placed there by hand (or by the
# application's own bootstrap) is never touched.
#
# A standalone checkout that builds the tests (`-DCORAL_BUILD_TESTS=ON`) needs GoogleTest. Either pass
# -All to fetch it through this tool, run the command .gitmodules documents:
#
#   git -c submodule.third_party/libgtest.update=checkout submodule update --init third_party/libgtest
#
# or point `CORAL_GTEST_DIR` at a checkout. As a subproject the application's own GoogleTest is used.
#
# The repositories are idempotent: rerunning the tool updates what is already there and stops instead
# of discarding local changes.
#
# Usage:
#   .\scripts\bootstrap.ps1          # Minilog only; `update = none` checkouts are left alone
#   .\scripts\bootstrap.ps1 -All     # also fetch the `update = none` checkouts (GoogleTest)
# ==================================================================================================

[CmdletBinding()]
param(
    [switch]$All
)

$ErrorActionPreference = 'Stop'

# PS 7.3+ can turn a native command's non-zero exit into a terminating error. The helpers below
# inspect $LASTEXITCODE themselves, so keep native failures as data.
if (Get-Variable -Name PSNativeCommandUseErrorActionPreference -ErrorAction SilentlyContinue) {
    $PSNativeCommandUseErrorActionPreference = $false
}

$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$GitModules = Join-Path $Root '.gitmodules'

function Write-Step([string]$Message) {
    Write-Host $Message
}

function Fail([string]$Message) {
    throw "error: $Message"
}

# Run git and fail the script when it returns non-zero. Use Get-GitOutput when the output matters.
function Invoke-Git {
    param([string[]]$Arguments)

    & git @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "error: git $($Arguments -join ' ') failed with exit code $LASTEXITCODE"
    }
}

function Get-GitOutput {
    param([string[]]$Arguments)

    $output = & git @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "error: git $($Arguments -join ' ') failed with exit code $LASTEXITCODE"
    }
    return $output
}

# A failed clone (or an interrupted one) must not be mistaken for a usable checkout on the next run,
# so the partial directory is removed instead of being left behind.
function Clone-Into {
    param(
        [string]$FullPath,
        [string]$Url
    )

    try {
        Invoke-Git -Arguments @('clone', $Url, $FullPath)
    }
    catch {
        if (Test-Path $FullPath) {
            Remove-Item -LiteralPath $FullPath -Recurse -Force
        }
        Fail "cloning $Url failed; check the network and rerun"
    }
}

function Sync-Repo {
    param(
        [string]$Path,
        [string]$Url
    )

    $fullPath = Join-Path $Root $Path
    $nestedGit = Join-Path $fullPath '.git'

    if (Test-Path $nestedGit) {
        Write-Step "Updating $Path"
        Invoke-Git -Arguments @('-C', $fullPath, 'fetch', '--prune', 'origin')

        $branch = & git -C $fullPath symbolic-ref --quiet --short HEAD 2>$null
        if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($branch)) {
            # A plain `git submodule update` leaves the submodule on a detached commit. Follow the
            # remote default branch instead, which is what this tool is for.
            & git -C $fullPath remote set-head origin --auto > $null 2>&1
            $defaultRef = & git -C $fullPath symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>$null
            if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($defaultRef)) {
                Fail "cannot determine the default branch of $Url for $Path"
            }
            $branch = ($defaultRef.Trim() -replace '^origin/', '')
            Write-Step "  detached HEAD; switching to the remote default branch $branch"
            Invoke-Git -Arguments @('-C', $fullPath, 'checkout', $branch)
        }
        else {
            $branch = $branch.Trim()
        }

        Invoke-Git -Arguments @('-C', $fullPath, 'pull', '--ff-only', 'origin', $branch)
    }
    elseif (Test-Path $fullPath) {
        $hasFiles = Get-ChildItem -Force -LiteralPath $fullPath | Select-Object -First 1
        if ($hasFiles) {
            Fail "$Path exists but is not a Git checkout; move it away and rerun"
        }
        Write-Step "Cloning $Url"
        Write-Step "     -> $Path"
        Clone-Into -FullPath $fullPath -Url $Url
    }
    else {
        Write-Step "Cloning $Url"
        Write-Step "     -> $Path"
        $parent = Split-Path -Parent $fullPath
        if ($parent -and -not (Test-Path $parent)) {
            New-Item -ItemType Directory -Path $parent -Force | Out-Null
        }
        Clone-Into -FullPath $fullPath -Url $Url
    }

    # Nested repositories (Minilog carries none today, but a dependency may declare its own).
    Invoke-Git -Arguments @('-C', $fullPath, 'submodule', 'update', '--init', '--recursive')
}

if (-not (Test-Path $GitModules)) {
    Fail "no .gitmodules in $Root"
}

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Fail 'git is required'
}

Push-Location $Root
try {
    $entries = Get-GitOutput -Arguments @('config', '-f', $GitModules, '--get-regexp', '^submodule\..*\.path$')
    $skipped = 0

    foreach ($entry in @($entries)) {
        if ([string]::IsNullOrWhiteSpace($entry)) {
            continue
        }

        # entry is `submodule.<name>.path <relative path>`; split only at the first space.
        $parts = $entry -split ' ', 2
        if ($parts.Count -lt 2) {
            Fail "cannot parse .gitmodules entry: $entry"
        }

        $key = $parts[0]
        $path = $parts[1]
        $name = $key.Substring('submodule.'.Length)
        $name = $name.Substring(0, $name.Length - '.path'.Length)
        $url = Get-GitOutput -Arguments @('config', '-f', $GitModules, '--get', "submodule.$name.url")
        if ([string]::IsNullOrWhiteSpace($url)) {
            Fail "no URL for submodule $name"
        }

        $update = $null
        # `git config --get` exits 1 when the key is absent; that is not an error here.
        $update = & git config -f $GitModules --get "submodule.$name.update" 2>$null
        $isSkipped = ($update -eq 'none')

        if ($isSkipped -and -not $All) {
            Write-Step "Skipping $path (update = none; pass -All to fetch it)"
            $skipped++
            continue
        }

        Sync-Repo -Path $path -Url $url.Trim()
    }

    if ($skipped -gt 0) {
        Write-Step ''
        Write-Step "$skipped checkout(s) with 'update = none' were left alone. A standalone build with"
        Write-Step '-DCORAL_BUILD_TESTS=ON needs GoogleTest: rerun with -All, or point CORAL_GTEST_DIR at one.'
    }
}
finally {
    Pop-Location
}

Write-Step ''
Write-Step 'Dependencies are ready.'
Write-Step '  cmake -S . -B build -DCMAKE_BUILD_TYPE=Release'
Write-Step '  cmake --build build'
Write-Step '  ctest --test-dir build --output-on-failure'
