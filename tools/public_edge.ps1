# Publishes the stack's SDK-ONLY edge (127.0.0.1:8090: identities, flags, events, health; no admin,
# no dashboard) on a public HTTPS URL with a Cloudflare quick tunnel (no account needed), so web builds
# on itch.io / GitHub Pages can reach your self-hosted Flagsmith. The URL changes on every start and
# lives as long as this machine and the tunnel process run. For a durable URL, deploy the stack to a
# server and set LIVEFORGE_DOMAIN (see stack/README.md).
#   powershell -ExecutionPolicy Bypass -File tools\public_edge.ps1          # start (or reuse)
#   powershell -ExecutionPolicy Bypass -File tools\public_edge.ps1 -Stop    # stop
param([switch]$Stop, [int]$EdgePort = 8090)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$toolsDir = Join-Path (Split-Path -Parent $root) ".tools\cloudflared"
$exe = Join-Path $toolsDir "cloudflared.exe"
$state = Join-Path $root "stack\.liveforge\public_edge.json"
$log = Join-Path $toolsDir "tunnel.log"

if ($Stop) {
    if (Test-Path $state) {
        $s = Get-Content $state -Raw | ConvertFrom-Json
        Stop-Process -Id $s.pid -ErrorAction SilentlyContinue
        Remove-Item $state
    }
    Write-Host "Public edge stopped."
    exit 0
}

if (Test-Path $state) {
    $s = Get-Content $state -Raw | ConvertFrom-Json
    if (Get-Process -Id $s.pid -ErrorAction SilentlyContinue) {
        Write-Host "Public edge already running: $($s.url)"
        exit 0
    }
}

# The edge must answer locally before we tunnel it.
try { Invoke-WebRequest "http://127.0.0.1:$EdgePort/health" -UseBasicParsing -TimeoutSec 5 | Out-Null }
catch { Write-Error "SDK edge not reachable on 127.0.0.1:$EdgePort. Start the stack: cd stack; docker compose up -d" }

if (-not (Test-Path $exe)) {
    New-Item -ItemType Directory -Force $toolsDir | Out-Null
    gh release download --repo cloudflare/cloudflared --pattern "cloudflared-windows-amd64.exe" --dir $toolsDir --clobber
    Move-Item (Join-Path $toolsDir "cloudflared-windows-amd64.exe") $exe -Force
}

if (Test-Path $log) { Remove-Item $log }
$proc = Start-Process -FilePath $exe -ArgumentList @("tunnel", "--no-autoupdate", "--url", "http://127.0.0.1:$EdgePort", "--logfile", $log) `
    -WindowStyle Hidden -PassThru
$url = $null
for ($i = 0; $i -lt 60 -and -not $url; $i++) {
    Start-Sleep -Milliseconds 500
    if (Test-Path $log) {
        $m = Select-String -Path $log -Pattern "https://[a-z0-9-]+\.trycloudflare\.com" | Select-Object -First 1
        if ($m) { $url = $m.Matches[0].Value }
    }
}
if (-not $url) { Stop-Process -Id $proc.Id -ErrorAction SilentlyContinue; Write-Error "Tunnel did not report a URL; see $log" }

@{ url = $url; api_url = "$url/api/v1/"; pid = $proc.Id; started = (Get-Date).ToString("o") } |
    ConvertTo-Json | Set-Content -Path $state -Encoding utf8
Write-Host "Public SDK edge: $url  (api: $url/api/v1/)"
