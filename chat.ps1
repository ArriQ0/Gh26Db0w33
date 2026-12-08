# ==============================================================================
# Offline Code AI - Console Client & Background Server Manager
# 100% Offline | PowerShell 5.1 & 7+ | Persistent Background Mode (VS Code ready)
# ==============================================================================
param(
    [switch]$Start,
    [switch]$Stop,
    [switch]$Status,
    [switch]$CpuOnly,
    [switch]$Copy,
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$Query
)

$ErrorActionPreference = "Stop"

try {
    [Console]::InputEncoding  = New-Object System.Text.UTF8Encoding($false)
    [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
    $OutputEncoding           = New-Object System.Text.UTF8Encoding($false)
} catch {}

$BaseDir    = $PSScriptRoot
$BinDir     = Join-Path $BaseDir "bin"
$ModelsDir  = Join-Path $BaseDir "models"
$ConfigPath = Join-Path $BaseDir "config.json"
$ServerExe  = Join-Path $BinDir  "llama-server.exe"
$ServerLog  = Join-Path $BaseDir "server.log"
$PidFile    = Join-Path $BaseDir "server.pid"

# --- Konfiguracja domyslna ---
$DefaultSystemPrompt = 'Jestes precyzyjnym asystentem programistycznym dzialajacym lokalnie w konsoli. Odpowiadaj po polsku (chyba ze uzytkownik pisze w innym jezyku). Dawaj poprawne, dzialajace i zwiezle rozwiazania bez lania wody. Kazdy fragment kodu umieszczaj w poprawnych blokach Markdown (```jezyk ... ```).'

$Cfg = [ordered]@{
    model         = "qwen2.5-coder-7b-instruct-q4_k_m.gguf"
    port          = 18434
    ctx_size      = 8192
    gpu_layers    = "auto"
    threads       = 0
    temperature   = 0.2
    max_tokens    = 2048
    system_prompt = $DefaultSystemPrompt
}

if (Test-Path -LiteralPath $ConfigPath) {
    try {
        $rawCfg = [System.IO.File]::ReadAllText($ConfigPath, [System.Text.Encoding]::UTF8)
        $parsed = $rawCfg | ConvertFrom-Json
        foreach ($key in @("model", "port", "ctx_size", "gpu_layers", "threads", "temperature", "max_tokens", "system_prompt")) {
            if ($null -ne $parsed.$key) {
                $Cfg[$key] = $parsed.$key
            }
        }
    } catch {
        Write-Host "[!] Blad odczytu config.json, uzywam ustawien domyslnych." -ForegroundColor Yellow
    }
}

if ($CpuOnly) {
    $Cfg["gpu_layers"] = "0"
}

$ModelPath = Join-Path $ModelsDir $Cfg["model"]

# --- Obsluga aliasow typu --stop / --start / --status / --copy ---
if ($Query -and $Query.Count -gt 0) {
    $filtered = New-Object System.Collections.Generic.List[string]
    foreach ($arg in $Query) {
        switch -Regex ($arg) {
            '^(--stop|/stop)$'       { $Stop    = $true }
            '^(--start|/start)$'     { $Start   = $true }
            '^(--status|/status)$'   { $Status  = $true }
            '^(--cpu|--cpuonly)$'    { $CpuOnly = $true; $Cfg["gpu_layers"] = "0" }
            '^(--copy|-c)$'          { $Copy    = $true }
            default                  { $filtered.Add($arg) }
        }
    }
    $Query = $filtered.ToArray()
}

# --- Zarzadzanie serwerem w tle ---
$script:LastReply      = ""
$script:LastCodeBlocks = [string[]]@()

function Get-ServerState {
    if (Test-Path -LiteralPath $PidFile) {
        try {
            $raw = [System.IO.File]::ReadAllText($PidFile, [System.Text.Encoding]::UTF8)
            return ($raw | ConvertFrom-Json)
        } catch {}
    }
    return $null
}

function Save-ServerState {
    param(
        [int]$ProcessId,
        [int]$Port,
        [string]$Mode
    )
    $obj = @{
        pid   = $ProcessId
        port  = $Port
        mode  = $Mode
        model = [string]$Cfg["model"]
    }
    $json = $obj | ConvertTo-Json -Compress
    [System.IO.File]::WriteAllText($PidFile, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Test-ServerHealth {
    param([int]$Port)
    try {
        $resp = Invoke-WebRequest -Uri "http://127.0.0.1:$Port/health" -TimeoutSec 2 -UseBasicParsing -ErrorAction Stop
        return ($resp.StatusCode -eq 200)
    } catch {
        return $false
    }
}

function Get-RunningServerProcess {
    # 1. Sprawdz zapisany PID (upewnij sie, ze to nadal llama-server)
    $state = Get-ServerState
    if ($state -and $state.pid) {
        $p = Get-Process -Id ([int]$state.pid) -ErrorAction SilentlyContinue
        if ($p -and $p.ProcessName -ieq "llama-server") {
            return $p
        }
    }

    # 2. Fallback: szukaj llama-server uruchomionego dokladnie z naszego bin\
    try {
        $normExe = $ServerExe.ToLowerInvariant()
        $cimProcs = Get-CimInstance -ClassName Win32_Process -Filter "Name = 'llama-server.exe'" -ErrorAction SilentlyContinue
        foreach ($cp in $cimProcs) {
            if ($cp.ExecutablePath -and $cp.ExecutablePath.ToLowerInvariant() -eq $normExe) {
                return (Get-Process -Id ([int]$cp.ProcessId) -ErrorAction SilentlyContinue)
            }
        }
    } catch {}

    return $null
}

function Stop-BackgroundServer {
    $stopped = $false
    $proc = Get-RunningServerProcess
    if ($proc) {
        try {
            Stop-Process -Id $proc.Id -Force -ErrorAction Stop
            $stopped = $true
        } catch {}
    }

    if (Test-Path -LiteralPath $PidFile) {
        Remove-Item -LiteralPath $PidFile -Force -ErrorAction SilentlyContinue
    }
    return $stopped
}

function Get-FreePort {
    param([int]$PreferredPort = 18434)
    foreach ($p in @($PreferredPort, 0)) {
        try {
            $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $p)
            $listener.Start()
            $assigned = $listener.LocalEndpoint.Port
            $listener.Stop()
            return $assigned
        } catch {}
    }
    return $PreferredPort
}

function Start-DetachedLlamaProcess {
    param(
        [int]$Port,
        [string]$GpuLayers
    )

    $argsParts = @(
        "-m", "`"$ModelPath`"",
        "--host", "127.0.0.1",
        "--port", "$Port",
        "-c", "$($Cfg['ctx_size'])",
        "-ngl", "$GpuLayers",
        "--log-file", "`"$ServerLog`""
    )
    if ([int]$Cfg["threads"] -gt 0) {
        $argsParts += @("-t", "$($Cfg['threads'])")
    }

    $cmdLine = "`"$ServerExe`" " + ($argsParts -join " ")

    # Preferuj Win32_Process.Create: proces przezywa zamkniecie terminala VS Code / PowerShella
    try {
        $startup = New-CimInstance -ClassName Win32_ProcessStartup -ClientOnly -Property @{ ShowWindow = [uint16]0 }
        $res = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{
            CommandLine               = $cmdLine
            CurrentDirectory          = $BinDir
            ProcessStartupInformation = $startup
        }
        if ($res.ReturnValue -eq 0 -and $res.ProcessId) {
            return [int]$res.ProcessId
        }
    } catch {}

    # Fallback: Start-Process (UseShellExecute = true, bez przekierowan potokow)
    $p = Start-Process -FilePath $ServerExe `
        -ArgumentList $argsParts `
        -WorkingDirectory $BinDir `
        -WindowStyle Hidden `
        -PassThru
    return [int]$p.Id
}

function Wait-ServerReady {
    param(
        [int]$ProcessId,
        [int]$Port,
        [int]$TimeoutSec = 180
    )

    $deadline  = (Get-Date).AddSeconds($TimeoutSec)
    $spinChars = @("|", "/", "-", "\")
    $spinIdx   = 0

    while ((Get-Date) -lt $deadline) {
        $proc = Get-Process -Id $ProcessId -ErrorAction SilentlyContinue
        if (-not $proc -or $proc.HasExited) {
            Write-Host "`r                                                        `r" -NoNewline
            return $false
        }

        if (Test-ServerHealth -Port $Port) {
            Write-Host "`r                                                        `r" -NoNewline
            return $true
        }

        $ch = $spinChars[$spinIdx % $spinChars.Length]
        $spinIdx++
        Write-Host "`r[$ch] Uruchamiam model 7B w tle (ladowanie do pamieci)..." -NoNewline -ForegroundColor DarkGray
        Start-Sleep -Milliseconds 350
    }

    Write-Host ""
    return $false
}

function Ensure-BackgroundServer {
    # 1. Jesli serwer juz dziala w tle, podlacz sie natychmiast
    $state = Get-ServerState
    $existingProc = Get-RunningServerProcess
    if ($existingProc) {
        $existingPort = if ($state -and $state.port) { [int]$state.port } else { [int]$Cfg["port"] }
        if (Test-ServerHealth -Port $existingPort) {
            return @{
                Port    = $existingPort
                Mode    = if ($state -and $state.mode) { [string]$state.mode } else { "Tlo" }
                Reused  = $true
                Pid     = $existingProc.Id
            }
        }
        # Moze nadal sie laduje w tle - poczekaj chwilke
        if (Wait-ServerReady -ProcessId $existingProc.Id -Port $existingPort -TimeoutSec 60) {
            return @{
                Port    = $existingPort
                Mode    = if ($state -and $state.mode) { [string]$state.mode } else { "Tlo" }
                Reused  = $true
                Pid     = $existingProc.Id
            }
        }
        Stop-BackgroundServer | Out-Null
    } elseif (Test-ServerHealth -Port ([int]$Cfg["port"])) {
        return @{
            Port   = [int]$Cfg["port"]
            Mode   = "Tlo"
            Reused = $true
            Pid    = 0
        }
    }

    # 2. Uruchom nowy serwer w tle
    if (-not (Test-Path -LiteralPath $ServerExe)) {
        throw "Nie znaleziono silnika: $ServerExe. Uruchom najpierw install.ps1."
    }
    if (-not (Test-Path -LiteralPath $ModelPath)) {
        throw "Nie znaleziono modelu: $ModelPath. Uruchom najpierw install.ps1."
    }

    $port = Get-FreePort -PreferredPort ([int]$Cfg["port"])
    $gpuMode = [string]$Cfg["gpu_layers"]

    if (Test-Path -LiteralPath $ServerLog) {
        Remove-Item -LiteralPath $ServerLog -Force -ErrorAction SilentlyContinue
    }

    $serverPid = Start-DetachedLlamaProcess -Port $port -GpuLayers $gpuMode
    $ready = Wait-ServerReady -ProcessId $serverPid -Port $port -TimeoutSec 180

    if (-not $ready -and $gpuMode -ne "0") {
        Write-Host "[!] Tryb GPU niedostepny lub brak VRAM - przelaczam automatycznie na CPU..." -ForegroundColor Yellow
        try { Stop-Process -Id $serverPid -Force -ErrorAction SilentlyContinue } catch {}
        $gpuMode = "0"
        $serverPid = Start-DetachedLlamaProcess -Port $port -GpuLayers "0"
        $ready = Wait-ServerReady -ProcessId $serverPid -Port $port -TimeoutSec 180
    }

    if (-not $ready) {
        try { Stop-Process -Id $serverPid -Force -ErrorAction SilentlyContinue } catch {}
        if (Test-Path -LiteralPath $ServerLog) {
            Write-Host "--- Ostatnie linie logu (server.log) ---" -ForegroundColor DarkYellow
            Get-Content -LiteralPath $ServerLog -Tail 20 | ForEach-Object { Write-Host $_ -ForegroundColor DarkGray }
        }
        throw "Nie udalo sie uruchomic llama-server.exe."
    }

    $modeLabel = if ($gpuMode -eq "0") { "CPU" } else { "GPU/Auto" }
    Save-ServerState -ProcessId $serverPid -Port $port -Mode $modeLabel

    return @{
        Port   = $port
        Mode   = $modeLabel
        Reused = $false
        Pid    = $serverPid
    }
}

# --- Obsluga szybkich trybow: -Stop, -Status, -Start ---
if ($Stop) {
    if (Stop-BackgroundServer) {
        Write-Host "[OK] Zatrzymano lokalny serwer AI w tle i zwolniono pamiec." -ForegroundColor Green
    } else {
        Write-Host "[i] Serwer AI nie byl uruchomiony." -ForegroundColor DarkGray
    }
    exit 0
}

if ($Status) {
    $proc  = Get-RunningServerProcess
    $state = Get-ServerState
    if ($proc) {
        $port  = if ($state -and $state.port) { [int]$state.port } else { [int]$Cfg["port"] }
        $mode  = if ($state -and $state.mode) { [string]$state.mode } else { "?" }
        $ramGB = [math]::Round($proc.WorkingSet64 / 1GB, 2)
        $ok    = Test-ServerHealth -Port $port
        $hp    = if ($ok) { "GOTOWY" } else { "LADOWANIE..." }
        Write-Host "[OK] Serwer AI dziala w tle ($hp)" -ForegroundColor Green
        Write-Host "     PID: $($proc.Id) | Port: 127.0.0.1:$port | Tryb: $mode | RAM: $ramGB GB" -ForegroundColor Gray
    } else {
        Write-Host "[i] Serwer AI nie dziala w tle. Uruchom go przez: ai lub ai -Start" -ForegroundColor Yellow
    }
    exit 0
}

# --- Funkcje formatowania, wycinania kodu i streamingu ---
function Extract-CodeBlocks {
    param([string]$Markdown)

    $blocks = New-Object System.Collections.Generic.List[string]
    if ([string]::IsNullOrEmpty($Markdown)) {
        return ,([string[]]@())
    }

    $normalized = $Markdown -replace "`r`n", "`n"
    $lines = $normalized -split "`n"

    $inCode = $false
    $fenceLen = 3
    $current = New-Object System.Collections.Generic.List[string]

    foreach ($line in $lines) {
        if (-not $inCode) {
            if ($line -match '^[ \t]*(`{3,})') {
                $inCode = $true
                $fenceLen = $Matches[1].Length
                $current.Clear()
            }
        } else {
            if ($line -match "^[ \t]*``{$fenceLen,}[ \t]*$") {
                $blocks.Add(($current -join "`r`n"))
                $inCode = $false
                $current.Clear()
            } else {
                $current.Add($line)
            }
        }
    }

    if ($inCode -and $current.Count -gt 0) {
        $blocks.Add(($current -join "`r`n"))
    }

    return ,([string[]]$blocks.ToArray())
}

function Copy-ToClipboardSafe {
    param([string]$Text)

    if ([string]::IsNullOrEmpty($Text)) {
        return $false
    }

    try {
        Set-Clipboard -Value $Text
        return $true
    } catch {
        try {
            $Text | clip.exe
            return $true
        } catch {
            return $false
        }
    }
}

function Get-LanguageFromExtension {
    param([string]$Path)
    $ext = [System.IO.Path]::GetExtension($Path).ToLowerInvariant()
    switch ($ext) {
        ".py"   { return "python" }
        ".js"   { return "javascript" }
        ".mjs"  { return "javascript" }
        ".ts"   { return "typescript" }
        ".tsx"  { return "tsx" }
        ".jsx"  { return "jsx" }
        ".cs"   { return "csharp" }
        ".cpp"  { return "cpp" }
        ".cc"   { return "cpp" }
        ".cxx"  { return "cpp" }
        ".c"    { return "c" }
        ".h"    { return "cpp" }
        ".hpp"  { return "cpp" }
        ".java" { return "java" }
        ".go"   { return "go" }
        ".rs"   { return "rust" }
        ".php"  { return "php" }
        ".rb"   { return "ruby" }
        ".ps1"  { return "powershell" }
        ".sh"   { return "bash" }
        ".bat"  { return "bat" }
        ".cmd"  { return "bat" }
        ".sql"  { return "sql" }
        ".html" { return "html" }
        ".css"  { return "css" }
        ".json" { return "json" }
        ".xml"  { return "xml" }
        ".yaml" { return "yaml" }
        ".yml"  { return "yaml" }
        default { return "" }
    }
}

function Write-StreamToken {
    param(
        [string]$Token,
        [hashtable]$State
    )

    $runText = New-Object System.Text.StringBuilder
    $runColor = if ($State.InFenceHeader) { "DarkGray" } elseif ($State.InCode) { "Cyan" } else { "White" }

    foreach ($ch in $Token.ToCharArray()) {
        if ($State.InFenceHeader) {
            if ($runColor -ne "DarkGray") {
                if ($runText.Length -gt 0) {
                    Write-Host $runText.ToString() -NoNewline -ForegroundColor $runColor
                    $runText.Clear() | Out-Null
                }
                $runColor = "DarkGray"
            }
            $runText.Append($ch) | Out-Null
            if ($ch -eq "`n") {
                $State.InFenceHeader = $false
                $State.AtLineStart = $true
            }
            continue
        }

        if ($State.AtLineStart -and ($ch -eq '`')) {
            $State.PrefixBuf += $ch
            if ($State.PrefixBuf.Length -eq 3) {
                if ($runText.Length -gt 0) {
                    Write-Host $runText.ToString() -NoNewline -ForegroundColor $runColor
                    $runText.Clear() | Out-Null
                }
                $State.InCode = -not $State.InCode
                $State.InFenceHeader = $true
                $State.AtLineStart = $false
                Write-Host $State.PrefixBuf -NoNewline -ForegroundColor DarkGray
                $State.PrefixBuf = ""
                $runColor = "DarkGray"
            }
            continue
        }

        $targetColor = if ($State.InCode) { "Cyan" } else { "White" }
        if ($State.PrefixBuf.Length -gt 0) {
            if ($runColor -ne $targetColor) {
                if ($runText.Length -gt 0) {
                    Write-Host $runText.ToString() -NoNewline -ForegroundColor $runColor
                    $runText.Clear() | Out-Null
                }
                $runColor = $targetColor
            }
            $runText.Append($State.PrefixBuf) | Out-Null
            $State.PrefixBuf = ""
        }

        if ($runColor -ne $targetColor) {
            if ($runText.Length -gt 0) {
                Write-Host $runText.ToString() -NoNewline -ForegroundColor $runColor
                $runText.Clear() | Out-Null
            }
            $runColor = $targetColor
        }

        $runText.Append($ch) | Out-Null
        if ($ch -eq "`n") {
            $State.AtLineStart = $true
        } else {
            $State.AtLineStart = $false
        }
    }

    if ($runText.Length -gt 0) {
        Write-Host $runText.ToString() -NoNewline -ForegroundColor $runColor
    }
}

function Invoke-ChatStream {
    param(
        [int]$Port,
        [System.Collections.Generic.List[object]]$Messages
    )

    $url = "http://127.0.0.1:$Port/v1/chat/completions"

    $payloadObj = @{
        model       = $Cfg["model"]
        messages    = $Messages.ToArray()
        temperature = [double]$Cfg["temperature"]
        max_tokens  = [int]$Cfg["max_tokens"]
        stream      = $true
    }

    $json  = $payloadObj | ConvertTo-Json -Depth 10 -Compress
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)

    $req = [System.Net.HttpWebRequest]::Create($url)
    $req.Method           = "POST"
    $req.ContentType      = "application/json; charset=utf-8"
    $req.ContentLength    = $bytes.Length
    $req.Timeout          = 300000
    $req.ReadWriteTimeout = 300000

    $reqStream = $req.GetRequestStream()
    try {
        $reqStream.Write($bytes, 0, $bytes.Length)
    } finally {
        $reqStream.Dispose()
    }

    $fullReply = New-Object System.Text.StringBuilder
    $renderState = @{
        AtLineStart   = $true
        InCode        = $false
        InFenceHeader = $false
        PrefixBuf     = ""
    }

    $resp = $req.GetResponse()
    try {
        $respStream = $resp.GetResponseStream()
        $reader = New-Object System.IO.StreamReader($respStream, [System.Text.Encoding]::UTF8)
        try {
            while (-not $reader.EndOfStream) {
                $line = $reader.ReadLine()
                if ([string]::IsNullOrWhiteSpace($line)) { continue }
                if (-not $line.StartsWith("data: ")) { continue }

                $data = $line.Substring(6).Trim()
                if ($data -eq "[DONE]") { break }

                try {
                    $chunk = $data | ConvertFrom-Json
                    if ($chunk.choices -and $chunk.choices.Count -gt 0) {
                        $delta = $chunk.choices[0].delta.content
                        if ($null -ne $delta -and $delta.Length -gt 0) {
                            $fullReply.Append($delta) | Out-Null
                            Write-StreamToken -Token $delta -State $renderState
                        }
                    }
                } catch {}
            }
            if ($renderState.PrefixBuf.Length -gt 0) {
                Write-Host $renderState.PrefixBuf -NoNewline -ForegroundColor White
            }
        } finally {
            $reader.Dispose()
            $respStream.Dispose()
        }
    } finally {
        $resp.Close()
    }

    Write-Host ""
    return $fullReply.ToString()
}

function Show-Help {
    Write-Host ""
    Write-Host "Dostepne komendy:" -ForegroundColor Cyan
    Write-Host "  /copy (lub /c)          - kopiuje ostatni blok kodu do schowka" -ForegroundColor Gray
    Write-Host "  /copy <N>               - kopiuje N-ty blok kodu z ostatniej odpowiedzi" -ForegroundColor Gray
    Write-Host "  /copy all (lub /ca)     - kopiuje cala ostatnia odpowiedz do schowka" -ForegroundColor Gray
    Write-Host "  /paste [pytanie] (/p)   - wysyla kod ze schowka razem z pytaniem" -ForegroundColor Gray
    Write-Host "  /file <plik> [pyt] (/f) - wysyla zawartosc pliku z kodem + pytanie" -ForegroundColor Gray
    Write-Host "  /m                      - tryb wieloliniowy (zakoncz linia: /end)" -ForegroundColor Gray
    Write-Host "  /clear                  - czysci historie rozmowy" -ForegroundColor Gray
    Write-Host "  /help                   - wyswietla ta pomoc" -ForegroundColor Gray
    Write-Host "  /exit (lub /q)          - zamyka czat (model ZOSTAJACY w tle!)" -ForegroundColor Gray
    Write-Host "  /stop                   - zamyka czat I zatrzymuje model w tle (zwalnia RAM)" -ForegroundColor Gray
    Write-Host ""
}

# --- Upewnij sie, ze serwer dziala w tle ---
$srv = Ensure-BackgroundServer
$Port = [int]$srv.Port

# Tryb tylko startu w tle (ai -Start lub start-bg.bat)
if ($Start) {
    if ($srv.Reused) {
        Write-Host "[OK] Model 7B juz dziala w tle (127.0.0.1:$Port, $($srv.Mode))." -ForegroundColor Green
    } else {
        Write-Host "[OK] Model 7B uruchomiony w tle (127.0.0.1:$Port, $($srv.Mode))." -ForegroundColor Green
    }
    Write-Host "     W dowolnej konsoli (np. VS Code) wpisz: ai" -ForegroundColor Gray
    Write-Host "     Aby zatrzymac i zwolnic pamiec:        ai -Stop" -ForegroundColor DarkGray
    exit 0
}

# Tryb szybkiego pojedynczego pytania z terminala: ai "jak zrobic X w pythonie?"
if ($Query -and $Query.Count -gt 0) {
    $singleQuestion = ($Query -join " ").Trim()
    if (-not [string]::IsNullOrEmpty($singleQuestion)) {
        $Messages = New-Object System.Collections.Generic.List[object]
        $Messages.Add(@{ role = "system"; content = [string]$Cfg["system_prompt"] })
        $Messages.Add(@{ role = "user";   content = $singleQuestion })

        $reply = Invoke-ChatStream -Port $Port -Messages $Messages
        if ($Copy -and -not [string]::IsNullOrEmpty($reply)) {
            $blocks = Extract-CodeBlocks -Markdown $reply
            $toCopy = if ($blocks.Count -gt 0) { $blocks[-1] } else { $reply }
            if (Copy-ToClipboardSafe -Text $toCopy) {
                $what = if ($blocks.Count -gt 0) { "ostatni blok kodu" } else { "odpowiedz" }
                Write-Host "[OK] Skopiowano $what do schowka." -ForegroundColor Green
            }
        }
        exit 0
    }
}

# --- Tryb pelnego czatu interaktywnego ---
$statusMsg = if ($srv.Reused) {
    "[OK] Polaczono natychmiast z serwerem w tle ($($srv.Mode), localhost:$Port)."
} else {
    "[OK] Model 7B uruchomiony w tle ($($srv.Mode), localhost:$Port)."
}

Write-Host "==========================================================" -ForegroundColor DarkCyan
Write-Host "  Offline Code AI  |  Model: $($Cfg['model'])" -ForegroundColor White
Write-Host "  $statusMsg" -ForegroundColor Green
Write-Host "==========================================================" -ForegroundColor DarkCyan
Write-Host "  /copy (kod) | /paste (schowek) | /file | /exit (zostaje w tle) | /stop (wylacza)" -ForegroundColor DarkGray
Write-Host ""

$Messages = New-Object System.Collections.Generic.List[object]
$Messages.Add(@{ role = "system"; content = [string]$Cfg["system_prompt"] })

$stopOnExit = $false

while ($true) {
    Write-Host "Ty> " -NoNewline -ForegroundColor Green
    $userInput = Read-Host

    if ($null -eq $userInput) { break }
    $trimmed = $userInput.Trim()
    if ([string]::IsNullOrEmpty($trimmed)) { continue }

    if ($trimmed -ieq "/exit" -or $trimmed -ieq "/q" -or $trimmed -ieq "exit") {
        break
    }

    if ($trimmed -ieq "/stop") {
        $stopOnExit = $true
        break
    }

    if ($trimmed -ieq "/help" -or $trimmed -ieq "/?") {
        Show-Help
        continue
    }

    if ($trimmed -ieq "/clear") {
        $Messages.Clear()
        $Messages.Add(@{ role = "system"; content = [string]$Cfg["system_prompt"] })
        $script:LastReply = ""
        $script:LastCodeBlocks = [string[]]@()
        Write-Host "[OK] Historia rozmowy wyczyszczona." -ForegroundColor Yellow
        continue
    }

    if ($trimmed -ieq "/copy all" -or $trimmed -ieq "/ca") {
        if ([string]::IsNullOrEmpty($script:LastReply)) {
            Write-Host "[!] Brak odpowiedzi do skopiowania." -ForegroundColor Yellow
        } elseif (Copy-ToClipboardSafe -Text $script:LastReply) {
            Write-Host "[OK] Skopiowano cala ostatnia odpowiedz do schowka." -ForegroundColor Green
        } else {
            Write-Host "[!] Nie udalo sie zapisac do schowka." -ForegroundColor Red
        }
        continue
    }

    if ($trimmed -match '^/(copy|c)(?:\s+(\d+))?$') {
        if ([string]::IsNullOrEmpty($script:LastReply)) {
            Write-Host "[!] Brak odpowiedzi do skopiowania." -ForegroundColor Yellow
            continue
        }

        if ($script:LastCodeBlocks.Count -eq 0) {
            if (Copy-ToClipboardSafe -Text $script:LastReply) {
                Write-Host "[OK] Brak wydzielonego bloku kodu - skopiowano cala odpowiedz do schowka." -ForegroundColor Green
            }
            continue
        }

        $idx = $script:LastCodeBlocks.Count
        if ($Matches[2]) {
            $idx = [int]$Matches[2]
        }

        if ($idx -lt 1 -or $idx -gt $script:LastCodeBlocks.Count) {
            Write-Host "[!] Podaj numer od 1 do $($script:LastCodeBlocks.Count)." -ForegroundColor Yellow
            continue
        }

        $codeText = $script:LastCodeBlocks[$idx - 1]
        if (Copy-ToClipboardSafe -Text $codeText) {
            $lineCount = ($codeText -split "`r?`n").Count
            Write-Host "[OK] Skopiowano blok kodu #$idx do schowka ($lineCount linii)." -ForegroundColor Green
        } else {
            Write-Host "[!] Nie udalo sie zapisac do schowka." -ForegroundColor Red
        }
        continue
    }

    $promptToSend = $trimmed

    if ($trimmed -match '^/(paste|p)(?:\s+(.*))?$') {
        $clip = ""
        try { $clip = Get-Clipboard -Raw } catch {}
        if ([string]::IsNullOrWhiteSpace($clip)) {
            Write-Host "[!] Schowek jest pusty." -ForegroundColor Yellow
            continue
        }
        $question = if ($Matches[2]) { $Matches[2].Trim() } else { "Przeanalizuj ten kod, wskaz ewentualne bledy i zaproponuj poprawke:" }
        $clipLines = ($clip -split "`r?`n").Count
        Write-Host "[i] Dolaczono tekst ze schowka ($clipLines linii)." -ForegroundColor DarkGray
        $fence = '```'
        $promptToSend = "$question`n`n$fence`n$clip`n$fence"
    }
    elseif ($trimmed -match '^/(file|f)\s+(?:"([^"]+)"|(\S+))(?:\s+(.*))?$') {
        $filePath = if ($Matches[2]) { $Matches[2] } else { $Matches[3] }
        $question = if ($Matches[4]) { $Matches[4].Trim() } else { "Przeanalizuj ten plik z kodem, wyjasnij jak dziala i wskaz ewentualne bledy:" }

        if (-not (Test-Path -LiteralPath $filePath)) {
            Write-Host "[!] Nie znaleziono pliku: $filePath" -ForegroundColor Yellow
            continue
        }

        $fileInfo = Get-Item -LiteralPath $filePath
        if ($fileInfo.Length -gt 40000) {
            Write-Host "[!] Plik jest duzy ($([math]::Round($fileInfo.Length / 1KB, 1)) KB) - moze przekroczyc okno kontekstu." -ForegroundColor Yellow
        }

        $fileContent = [System.IO.File]::ReadAllText($fileInfo.FullName, [System.Text.Encoding]::UTF8)
        $lang = Get-LanguageFromExtension -Path $fileInfo.FullName
        Write-Host "[i] Dolaczono plik: $($fileInfo.Name) ($([math]::Round($fileInfo.Length / 1KB, 1)) KB)" -ForegroundColor DarkGray
        $fence = '```'
        $promptToSend = "$question`n`nPlik: $($fileInfo.Name)`n$fence$lang`n$fileContent`n$fence"
    }
    elseif ($trimmed -ieq "/m") {
        Write-Host "Tryb wieloliniowy - wklej kod/pytanie, a na koncu wpisz w nowej linii /end (lub /cancel):" -ForegroundColor DarkGray
        $mlLines = New-Object System.Collections.Generic.List[string]
        $cancelled = $false
        while ($true) {
            $ml = Read-Host
            if ($null -eq $ml -or $ml.Trim() -ieq "/cancel") {
                $cancelled = $true
                break
            }
            if ($ml.Trim() -ieq "/end") {
                break
            }
            $mlLines.Add($ml)
        }
        if ($cancelled -or $mlLines.Count -eq 0) {
            Write-Host "[i] Anulowano." -ForegroundColor DarkGray
            continue
        }
        $promptToSend = ($mlLines -join "`n")
    }

    $Messages.Add(@{ role = "user"; content = $promptToSend })

    while ($Messages.Count -gt 25) {
        $Messages.RemoveAt(1)
    }

    Write-Host ""
    Write-Host "AI>" -ForegroundColor Cyan
    try {
        $reply = Invoke-ChatStream -Port $Port -Messages $Messages
        if (-not [string]::IsNullOrEmpty($reply)) {
            $Messages.Add(@{ role = "assistant"; content = $reply })
            $script:LastReply = $reply
            $script:LastCodeBlocks = Extract-CodeBlocks -Markdown $reply

            Write-Host ""
            if ($script:LastCodeBlocks.Count -eq 1) {
                Write-Host "  [Kod #1 gotowy -> wpisz /copy aby skopiowac do schowka]" -ForegroundColor DarkGray
            } elseif ($script:LastCodeBlocks.Count -gt 1) {
                Write-Host "  [Znaleziono $($script:LastCodeBlocks.Count) bloki kodu -> /copy (ostatni), /copy 1..$($script:LastCodeBlocks.Count), /copy all]" -ForegroundColor DarkGray
            }
        }
    } catch {
        if ($Messages.Count -gt 1) {
            $Messages.RemoveAt($Messages.Count - 1)
        }
        Write-Host ""
        Write-Host "[BLAD] Nie udalo sie uzyskac odpowiedzi: $($_.Exception.Message)" -ForegroundColor Red
        Write-Host "       Jesli serwer w tle przestal odpowiadac, wpisz /stop i uruchom ponownie." -ForegroundColor Yellow
    }
    Write-Host ""
}

if ($stopOnExit) {
    Stop-BackgroundServer | Out-Null
    Write-Host "[OK] Czat zamkniety i serwer AI w tle zostal zatrzymany." -ForegroundColor Yellow
} else {
    Write-Host "[i] Czat zamkniety. Model nadal dziala w tle (otworz ponownie: ai | wylacz: ai -Stop)." -ForegroundColor DarkGray
}
