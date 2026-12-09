# start-all.ps1 - ONE command: MCP server + Cloudflare tunnel, connector URL copied to clipboard
#
#   powershell -ExecutionPolicy Bypass -File <path-to-folder>\start-all.ps1
#
# Ctrl+C stops both server and tunnel.
# Passphrase and API key are typed hidden (never echoed, never written to disk or history).
# Logs: server.log (MCP server), tunnel.log (cloudflared) - they contain IP addresses, never commit them.

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

# Not secret, but redact them in screenshots
$env:TENANT_ID = "<Directory (tenant) ID>"
$env:CLIENT_ID = "<Application (client) ID>"
$env:CERT_PFX_PATH = "$env:USERPROFILE\.entra-mcp\LAB-Claude-MCP-Reader.pfx"

$Port = 8000
$Python = Join-Path $PSScriptRoot "venv\Scripts\python.exe"

function Read-Secret([string]$Prompt) {
    $secure = Read-Host $Prompt -AsSecureString
    return [System.Net.NetworkCredential]::new("", $secure).Password
}

function Test-Port {
    $client = [System.Net.Sockets.TcpClient]::new()
    try { return ($client.ConnectAsync("127.0.0.1", $Port).Wait(500) -and $client.Connected) }
    catch { return $false }
    finally { $client.Dispose() }
}

if (Test-Port) {
    Write-Host "Port $Port is already in use - is an old server still running? Close it first." -ForegroundColor Red
    exit 1
}

# 1) Secrets - the passphrase is checked right away, so a typo fails here and not later in Claude
$env:CERT_PASSPHRASE = Read-Secret "Certificate passphrase (.pfx)"
try {
    $flags = [System.Security.Cryptography.X509Certificates.X509KeyStorageFlags]::EphemeralKeySet
    $check = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($env:CERT_PFX_PATH, $env:CERT_PASSPHRASE, $flags)
    $check.Dispose()
}
catch {
    Write-Host "Wrong passphrase, or .pfx not found at $env:CERT_PFX_PATH" -ForegroundColor Red
    Remove-Item Env:CERT_PASSPHRASE -ErrorAction SilentlyContinue
    exit 1
}
$env:MCP_API_KEY = Read-Secret "MCP_API_KEY (same key as in the Claude connector)"
$env:PYTHONUNBUFFERED = "1"

$server = $null
$tunnel = $null
try {
    # 2) MCP server
    Write-Host "Starting MCP server..."
    $server = Start-Process -FilePath $Python -ArgumentList "server.py" -WorkingDirectory $PSScriptRoot `
        -NoNewWindow -PassThru -RedirectStandardOutput "server.out.log" -RedirectStandardError "server.log"
    $deadline = (Get-Date).AddSeconds(20)
    while (-not (Test-Port)) {
        if ($server.HasExited) { throw "Server exited during startup - see server.log" }
        if ((Get-Date) -gt $deadline) { throw "Server did not start within 20 s - see server.log" }
        Start-Sleep -Milliseconds 500
    }
    Write-Host "Server running on http://127.0.0.1:$Port" -ForegroundColor Green

    # 3) Cloudflare Quick Tunnel - the URL is read from its own log file.
    #    Cloudflare rate-limits quick tunnel creation (HTTP 429): retry with a pause.
    $url = $null
    $maxAttempts = 4
    for ($attempt = 1; $attempt -le $maxAttempts -and -not $url; $attempt++) {
        Write-Host "Starting Cloudflare tunnel (attempt $attempt of $maxAttempts)..."
        Remove-Item "tunnel.log", "tunnel.err.log" -ErrorAction SilentlyContinue
        $tunnel = Start-Process -FilePath "cloudflared" `
            -ArgumentList "tunnel --url http://localhost:$Port --http-host-header localhost:$Port --logfile tunnel.log" `
            -WorkingDirectory $PSScriptRoot -NoNewWindow -PassThru `
            -RedirectStandardOutput "tunnel.out.log" -RedirectStandardError "tunnel.err.log"
        $deadline = (Get-Date).AddSeconds(45)
        while ($true) {
            if (Test-Path "tunnel.log") {
                $match = Select-String -Path "tunnel.log" -Pattern "https://[a-z0-9-]+\.trycloudflare\.com" | Select-Object -First 1
                if ($match) { $url = $match.Matches[0].Value; break }
            }
            if ($tunnel.HasExited) {
                Start-Sleep -Milliseconds 300
                $rateLimited = (Test-Path "tunnel.err.log") -and (Select-String -Path "tunnel.err.log" -Pattern "status 429" -Quiet)
                if ($rateLimited -and $attempt -lt $maxAttempts) {
                    $wait = 60 * $attempt
                    Write-Host "Cloudflare is rate-limiting new quick tunnels (HTTP 429) - retrying in $wait s..." -ForegroundColor Yellow
                    Start-Sleep -Seconds $wait
                    break
                }
                if ($rateLimited) { throw "Cloudflare still returns HTTP 429 after $maxAttempts attempts - wait a few minutes and start again" }
                throw "Tunnel exited during startup - see tunnel.log / tunnel.err.log"
            }
            if ((Get-Date) -gt $deadline) { throw "No tunnel URL within 45 s - see tunnel.log / tunnel.err.log" }
            Start-Sleep -Milliseconds 500
        }
    }
    if (-not $url) { throw "No tunnel URL - see tunnel.log / tunnel.err.log" }

    # 4) Connector URL to clipboard
    $connectorUrl = "$url/mcp"
    Set-Clipboard -Value $connectorUrl
    Write-Host ""
    Write-Host "Connector URL (copied to clipboard):" -ForegroundColor Cyan
    Write-Host "  $connectorUrl" -ForegroundColor Cyan
    Write-Host "In Claude: remove the old connector (... > Remove), then Add custom connector:"
    Write-Host "  URL = clipboard, Name = entra-lab, Sign-in = API key, Send as = Authorization: Bearer"
    Write-Host ""
    Write-Host "Running. Press Ctrl+C to stop server and tunnel."

    while (-not $server.HasExited -and -not $tunnel.HasExited) { Start-Sleep -Seconds 2 }
    if ($server.HasExited) { Write-Host "Server stopped unexpectedly - see server.log" -ForegroundColor Yellow }
    if ($tunnel.HasExited) { Write-Host "Tunnel stopped unexpectedly - see tunnel.log" -ForegroundColor Yellow }
}
catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
}
finally {
    # Runs on normal exit, on error and on Ctrl+C
    foreach ($p in @($tunnel, $server)) {
        if ($p -and -not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
    }
    Remove-Item Env:CERT_PASSPHRASE, Env:MCP_API_KEY -ErrorAction SilentlyContinue
    Write-Host "Server and tunnel stopped."
}
