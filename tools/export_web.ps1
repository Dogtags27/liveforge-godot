# Exports the Web build (Godot 4.7, no threads, so it runs on itch.io / GitHub Pages without special
# headers) to build/web/ and zips it for upload. Baked in at export time (res://liveforge_build.json):
#   -ApiUrl https://…/api/v1/    or the public edge from tools/public_edge.ps1 (default)
#   -Environment Development     whose CLIENT key to use, from stack/.liveforge/credentials.json, when
#                                Project Settings has none. Development hosts the Track 1 experiment.
# Only the client key is read; client keys are public by design. The admin key is never touched.
#   -Out <folder>                where to write (default build\web)
param([string]$ApiUrl = "", [string]$Environment = "Development", [string]$Out = "", [switch]$Debug)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
if (-not $ApiUrl) {
    $state = Join-Path $root "stack\.liveforge\public_edge.json"
    if (Test-Path $state) { $ApiUrl = (Get-Content $state -Raw | ConvertFrom-Json).api_url }
}
if (-not $ApiUrl) { Write-Warning "No -ApiUrl and no public edge running: the build will use web_api_url from Project Settings." }
$envKey = ""
$creds = Join-Path $root "stack\.liveforge\credentials.json"
if (Test-Path $creds) {
    $envs = (Get-Content $creds -Raw | ConvertFrom-Json).environments
    if ($envs.$Environment) { $envKey = $envs.$Environment.client_key }
    else { Write-Error "No environment '$Environment' in credentials.json" }
}
if (-not $envKey) { Write-Warning "No client key found: the build will use environment_key from Project Settings." }

$godot = $env:GODOT
if (-not $godot) {
    $godot = Get-ChildItem -Path (Join-Path (Split-Path -Parent $root) ".tools\godot") -Recurse -Filter "*_console.exe" -ErrorAction SilentlyContinue |
        Sort-Object FullName -Descending | Select-Object -First 1 -ExpandProperty FullName
}
if (-not $godot) { Write-Error "Godot not found. Set `$env:GODOT." }

$out = if ($Out) { $Out } else { Join-Path $root "build\web" }
if (Test-Path $out) { Remove-Item -Recurse -Force $out }
New-Item -ItemType Directory -Force $out | Out-Null
$env:LIVEFORGE_WEB_API_URL = $ApiUrl
$env:LIVEFORGE_ENVIRONMENT_KEY = $envKey
try {
    $mode = if ($Debug) { "--export-debug" } else { "--export-release" }
    & $godot --headless --path $root $mode "Web" (Join-Path $out "index.html")
    $code = $LASTEXITCODE
} finally {
    Remove-Item Env:LIVEFORGE_WEB_API_URL -ErrorAction SilentlyContinue
    Remove-Item Env:LIVEFORGE_ENVIRONMENT_KEY -ErrorAction SilentlyContinue
}
if ($code -ne 0 -or -not (Test-Path (Join-Path $out "index.html"))) { Write-Error "Web export failed (exit $code)" }

# Name and icons for players: the installed web app, the tab title and the iPhone home-screen icon say
# "Patch Day" with the game's icon (the Godot project itself is called Liveforge).
$art = Join-Path $root "demo\patch_day\art"
Copy-Item (Join-Path $art "icon_180.png") (Join-Path $out "index.apple-touch-icon.png") -Force
Copy-Item (Join-Path $art "icon_144.png") (Join-Path $out "index.icon.png") -Force
$manifestPath = Join-Path $out "index.manifest.json"
if (Test-Path $manifestPath) {
    $manifest = Get-Content $manifestPath -Raw | ConvertFrom-Json
    $manifest.name = "Patch Day"
    $manifest | Add-Member -NotePropertyName short_name -NotePropertyValue "Patch Day" -Force
    $manifest | Add-Member -NotePropertyName theme_color -NotePropertyValue "#262b44" -Force
    [System.IO.File]::WriteAllText($manifestPath, ($manifest | ConvertTo-Json -Depth 5 -Compress))
}
$htmlPath = Join-Path $out "index.html"
$html = [System.IO.File]::ReadAllText($htmlPath)
[System.IO.File]::WriteAllText($htmlPath, ($html -replace "<title>[^<]*</title>", "<title>Patch Day</title>"))
$zip = Join-Path $root "build\liveforge-web.zip"
if (Test-Path $zip) { Remove-Item $zip }
Compress-Archive -Path (Join-Path $out "*") -DestinationPath $zip
Write-Host "Web build: $out"
Write-Host "Upload zip: $zip"
if ($ApiUrl) { Write-Host "Web API URL baked in: $ApiUrl" }
if ($envKey) { Write-Host "Client key baked in: the $Environment environment's" }
