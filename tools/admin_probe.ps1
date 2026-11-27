# Live integration probe for the editor Admin API client (create feature, set live value, read via SDK).
# Uses the Playtest environment so the Development experiment is never touched.
param([string]$Environment = "Playtest")
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$creds = Get-Content (Join-Path $root "stack\.liveforge\credentials.json") -Raw | ConvertFrom-Json
$godot = $env:GODOT
if (-not $godot) {
    $godot = Get-ChildItem -Path (Join-Path (Split-Path -Parent $root) ".tools\godot") -Recurse -Filter "*_console.exe" -ErrorAction SilentlyContinue |
        Sort-Object FullName -Descending | Select-Object -First 1 -ExpandProperty FullName
}
if (-not $godot) { Write-Error "Godot not found. Set `$env:GODOT." }
$env:LIVEFORGE_ADMIN_KEY = $creds.master_api_key
try {
    & $godot --headless --path $root --script res://tools/admin_probe.gd -- `
        $creds.project_id $creds.environments.$Environment.client_key
    $code = $LASTEXITCODE
} finally {
    Remove-Item Env:LIVEFORGE_ADMIN_KEY -ErrorAction SilentlyContinue
}
exit $code
