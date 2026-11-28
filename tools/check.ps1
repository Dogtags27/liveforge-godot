#Requires -Version 5.1
<#
.SYNOPSIS
    Local CI check: Godot import, GUT tests (headless), Python syntax check.

.DESCRIPTION
    Godot is located in this order:
      1. $env:GODOT (path to a Godot 4.7.x executable; prefer the *_console.exe on Windows)
      2. the newest Godot_v*_console.exe under <repo>\.tools\godot or <repo>\..\.tools\godot
      3. godot / godot4 on PATH
    Exits non-zero if any step fails.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools\check.ps1
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

function Find-Godot {
    if ($env:GODOT) {
        if (Test-Path -LiteralPath $env:GODOT -PathType Leaf) { return (Resolve-Path -LiteralPath $env:GODOT).Path }
        throw "GODOT is set to '$env:GODOT' but that file does not exist."
    }
    $roots = @((Join-Path $repo '.tools\godot'), (Join-Path $repo '..\.tools\godot'))
    foreach ($root in $roots) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        $exe = Get-ChildItem -LiteralPath $root -Recurse -File -Filter 'Godot_v*_console.exe' -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending | Select-Object -First 1
        if ($exe) { return $exe.FullName }
    }
    foreach ($name in @('godot', 'godot4')) {
        $cmd = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($cmd) { return $cmd.Source }
    }
    throw 'Godot not found. Set $env:GODOT, or unzip Godot 4.7.2 into ..\.tools\godot\.'
}

function Find-Python {
    foreach ($name in @('python', 'python3')) {
        $cmd = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($cmd) { return [pscustomobject]@{ Exe = $cmd.Source; Args = @() } }
    }
    $py = Get-Command 'py' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($py) { return [pscustomobject]@{ Exe = $py.Source; Args = @('-3') } }
    return $null
}

$failures = New-Object System.Collections.Generic.List[string]

function Invoke-Step([string]$Name, [scriptblock]$Body) {
    Write-Host ''
    Write-Host "==> $Name" -ForegroundColor Cyan
    # Send tool output to the console so the function returns only the bool.
    & $Body | Out-Host
    if ($LASTEXITCODE -ne 0) {
        Write-Host "FAIL: $Name (exit $LASTEXITCODE)" -ForegroundColor Red
        $failures.Add($Name)
        return $false
    }
    Write-Host "ok: $Name" -ForegroundColor Green
    return $true
}

Push-Location -LiteralPath $repo
try {
    if (-not (Test-Path -LiteralPath (Join-Path $repo 'project.godot'))) {
        throw "No project.godot in $repo"
    }

    $godot = Find-Godot
    Write-Host "Godot: $godot"
    & $godot --version
    if ($LASTEXITCODE -ne 0) { throw "Could not run '$godot --version'" }

    $imported = Invoke-Step 'Godot import' { & $godot --headless --path $repo --import }

    if ($imported) {
        # --import exits 0 even with broken scripts, and --check-only can't see autoloads, so a
        # headless project scene compiles every project script (see test/parse_check/).
        [void](Invoke-Step 'GDScript parse check' {
            $ErrorActionPreference = 'Continue'
            & $godot --headless --path $repo res://test/parse_check/parse_check.tscn 2>&1 |
                ForEach-Object { "$_" } | Where-Object { $_ -match '\[parse_check\]' }
        })
        [void](Invoke-Step 'GUT tests' {
            & $godot --headless --path $repo -s addons/gut/gut_cmdln.gd -gdir=res://test -ginclude_subdirs -gexit
        })
    } else {
        Write-Host 'Skipping GUT tests because import failed.' -ForegroundColor Yellow
        $failures.Add('GUT tests (skipped)')
    }

    # Python syntax check (bytecode goes to a temp dir, not __pycache__ in the repo).
    $pyDirs = @('stack', 'tools', 'bots', 'skills', 'experiments', 'liveops') | ForEach-Object { Join-Path $repo $_ } | Where-Object { Test-Path -LiteralPath $_ }
    $pyFiles = @()
    if ($pyDirs) {
        $pyFiles = @(Get-ChildItem -LiteralPath $pyDirs -Recurse -File -Filter '*.py' |
            Where-Object { $_.FullName -notmatch '[\\/]__pycache__[\\/]' } | ForEach-Object { $_.FullName })
    }
    if ($pyFiles.Count -gt 0) {
        $python = Find-Python
        if (-not $python) {
            Write-Host 'FAIL: Python files found but no python interpreter on PATH.' -ForegroundColor Red
            $failures.Add('Python syntax')
        } else {
            $prefix = Join-Path ([System.IO.Path]::GetTempPath()) 'liveforge-pycache'
            $pyExe = $python.Exe
            $pyArgs = @($python.Args) + @('-I', '-X', "pycache_prefix=$prefix", '-m', 'py_compile') + $pyFiles
            [void](Invoke-Step "Python syntax ($($pyFiles.Count) files)" { & $pyExe @pyArgs })
            $testArgs = @($python.Args) + @('-X', "pycache_prefix=$prefix", '-m', 'unittest', 'discover', '-s', (Join-Path $repo 'test/skills'))
            [void](Invoke-Step 'Agent Skill tests' { & $pyExe @testArgs })
        }
    } else {
        Write-Host ''
        Write-Host '==> Python syntax: no .py files under stack/, tools/, bots/, skills/, experiments/ (skipped)'
    }
} finally {
    Pop-Location
}

Write-Host ''
if ($failures.Count -gt 0) {
    Write-Host ("CHECK FAILED: " + ($failures -join ', ')) -ForegroundColor Red
    exit 1
}
Write-Host 'CHECK PASSED' -ForegroundColor Green
exit 0
