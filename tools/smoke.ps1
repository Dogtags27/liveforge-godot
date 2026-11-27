# End-to-end smoke test: the Liveforge runtime (headless Godot) against the local self-hosted stack.
# Fetches flags for a fresh identity, sends one event, waits for a 202, exits non-zero on failure.
# Usage:  powershell -ExecutionPolicy Bypass -File tools\smoke.ps1 [-Environment Development]
param([string]$Environment = "Development")
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot

$credsPath = Join-Path $root "stack\.liveforge\credentials.json"
if (-not (Test-Path $credsPath)) {
    Write-Error "No $credsPath. Start the stack first: cd stack; docker compose up -d"
}
$creds = Get-Content $credsPath -Raw | ConvertFrom-Json
$key = $creds.environments.$Environment.client_key
if (-not $key) { Write-Error "No client key for environment '$Environment' in credentials.json" }
$api = $creds.api_url_internal

$godot = $env:GODOT
if (-not $godot) {
    $tools = Join-Path (Split-Path -Parent $root) ".tools\godot"
    $godot = Get-ChildItem -Path $tools -Recurse -Filter "*_console.exe" -ErrorAction SilentlyContinue |
        Sort-Object FullName -Descending | Select-Object -First 1 -ExpandProperty FullName
}
if (-not $godot) { $godot = (Get-Command godot -ErrorAction SilentlyContinue).Source }
if (-not $godot) { Write-Error "Godot not found. Set `$env:GODOT to a Godot 4.7 executable." }

$identity = "smoke-" + [guid]::NewGuid().ToString("N").Substring(0, 12)
& $godot --headless --path $root res://demo/smoke/smoke.tscn -- `
    "--liveforge-api-url=$api" "--liveforge-env-key=$key" "--liveforge-identity=$identity" `
    "--liveforge-trait=cohort=smoke" --liveforge-no-cache
exit $LASTEXITCODE
