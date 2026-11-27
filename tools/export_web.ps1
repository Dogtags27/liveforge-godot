# Exports the Web build (Godot 4.7, no threads, so it runs on itch.io / GitHub Pages without special
# headers) to build/web/ and zips it for upload. The runtime's web API URL is baked in at export time:
#   -ApiUrl https://…/api/v1/   or the public edge from tools/public_edge.ps1 (default).
param([string]$ApiUrl = "", [switch]$Debug)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
if (-not $ApiUrl) {
    $state = Join-Path $root "stack\.liveforge\public_edge.json"
    if (Test-Path $state) { $ApiUrl = (Get-Content $state -Raw | ConvertFrom-Json).api_url }
}
if (-not $ApiUrl) { Write-Warning "No -ApiUrl and no public edge running: the build will use web_api_url from Project Settings." }

$godot = $env:GODOT
if (-not $godot) {
    $godot = Get-ChildItem -Path (Join-Path (Split-Path -Parent $root) ".tools\godot") -Recurse -Filter "*_console.exe" -ErrorAction SilentlyContinue |
        Sort-Object FullName -Descending | Select-Object -First 1 -ExpandProperty FullName
}
if (-not $godot) { Write-Error "Godot not found. Set `$env:GODOT." }

$out = Join-Path $root "build\web"
if (Test-Path $out) { Remove-Item -Recurse -Force $out }
New-Item -ItemType Directory -Force $out | Out-Null
$env:LIVEFORGE_WEB_API_URL = $ApiUrl
try {
    $mode = if ($Debug) { "--export-debug" } else { "--export-release" }
    & $godot --headless --path $root $mode "Web" (Join-Path $out "index.html")
    $code = $LASTEXITCODE
} finally {
    Remove-Item Env:LIVEFORGE_WEB_API_URL -ErrorAction SilentlyContinue
}
if ($code -ne 0 -or -not (Test-Path (Join-Path $out "index.html"))) { Write-Error "Web export failed (exit $code)" }
$zip = Join-Path $root "build\liveforge-web.zip"
if (Test-Path $zip) { Remove-Item $zip }
Compress-Archive -Path (Join-Path $out "*") -DestinationPath $zip
Write-Host "Web build: $out"
Write-Host "Upload zip: $zip"
if ($ApiUrl) { Write-Host "Web API URL baked in: $ApiUrl" }
