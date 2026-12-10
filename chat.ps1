# ==============================================================================
# Offline Code AI - Console Client for Official Ollama (100% Offline)
# PowerShell 5.1 & 7+ | VS Code / PyCharm / PowerShell / CMD Ready
# ==============================================================================
param(
    [switch]$Start,
    [switch]$Stop,
    [switch]$Status,
    [switch]$CpuOnly,
    [switch]$Copy,
    [switch]$Paste,
    [Alias("Img")]
    [string[]]$Image,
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
$ConfigPath = Join-Path $BaseDir "config.json"

# --- Konfiguracja domyslna ---
$DefaultSystemPrompt = 'Jestes precyzyjnym asystentem programistycznym i multimodalnym dzialajacym lokalnie w konsoli. Odpowiadaj po polsku (chyba ze uzytkownik pisze w innym jezyku). Dokladnie analizuj tekst, kod oraz zalaczone zdjecia i zrzuty ekranu. ZASADA OBOWIAZKOWA: NIGDY nie pisz zadnych komentarzy w kodzie - zadnych #, //, /* */, <!-- -->, docstringow ani wyjasnien wewnatrz kodu. Zawsze generuj wylacznie czysty, poprawny, dzialajacy kod bez ani jednego komentarza. Kazdy fragment kodu umieszczaj w poprawnym bloku Markdown (```jezyk ... ```). Odpowiadaj krotko i konkretnie.'

$Cfg = [ordered]@{
    model         = "qwen3-vl:8b"
    host          = "http://127.0.0.1:11434"
    ctx_size      = 8192
    temperature   = 0.2
    max_tokens    = 2048
    max_image_dim = 1600
    keep_alive    = "30m"
    system_prompt = $DefaultSystemPrompt
}

if (Test-Path -LiteralPath $ConfigPath) {
    try {
        $rawCfg = [System.IO.File]::ReadAllText($ConfigPath, [System.Text.Encoding]::UTF8)
        $parsed = $rawCfg | ConvertFrom-Json
        foreach ($key in @("model", "host", "ctx_size", "temperature", "max_tokens", "max_image_dim", "keep_alive", "system_prompt")) {
            if ($null -ne $parsed.$key) {
                $Cfg[$key] = $parsed.$key
            }
        }
    } catch {
        Write-Host "[!] Blad odczytu config.json, uzywam ustawien domyslnych." -ForegroundColor Yellow
    }
}

$OllamaHost  = ([string]$Cfg["host"]).TrimEnd("/")
$ModelName   = [string]$Cfg["model"]
$MaxImageDim = [int]$Cfg["max_image_dim"]
if ($MaxImageDim -lt 256) { $MaxImageDim = 1600 }

# --- Obsluga aliasow typu --stop / --start / --status / --copy / --paste / --image ---
$ImageList = New-Object System.Collections.Generic.List[string]
if ($Image) {
    foreach ($imgArg in $Image) {
        if (-not [string]::IsNullOrWhiteSpace($imgArg)) { $ImageList.Add($imgArg) }
    }
}
if ($Query -and $Query.Count -gt 0) {
    $filtered = New-Object System.Collections.Generic.List[string]
    for ($qi = 0; $qi -lt $Query.Count; $qi++) {
        $arg = $Query[$qi]
        if ($arg -match '^(--image|--img)$' -and ($qi + 1) -lt $Query.Count) {
            $qi++
            $ImageList.Add($Query[$qi])
            continue
        }
        switch -Regex ($arg) {
            '^(--stop|/stop)$'          { $Stop    = $true }
            '^(--start|/start)$'        { $Start   = $true }
            '^(--status|/status)$'      { $Status  = $true }
            '^(--cpu|--cpuonly)$'       { $CpuOnly = $true }
            '^(--copy|-c)$'             { $Copy    = $true }
            '^(--paste|--imgclip|-p)$'  { $Paste   = $true }
            default                     { $filtered.Add($arg) }
        }
    }
    $Query = $filtered.ToArray()
}
$Image = $ImageList.ToArray()

# --- Funkcje polaczenia z oficjalna usluga Ollama ---
$script:LastReply      = ""
$script:LastCodeBlocks = [string[]]@()

function Find-OllamaExe {
    $cmd = Get-Command "ollama.exe" -ErrorAction SilentlyContinue
    if ($cmd -and (Test-Path -LiteralPath $cmd.Source)) {
        return $cmd.Source
    }
    $candidates = @(
        (Join-Path $env:LOCALAPPDATA "Programs\Ollama\ollama.exe"),
        (Join-Path $env:ProgramFiles "Ollama\ollama.exe")
    )
    foreach ($c in $candidates) {
        if (Test-Path -LiteralPath $c) {
            return $c
        }
    }
    return $null
}

function Invoke-OllamaJsonGet {
    param(
        [string]$Endpoint,
        [int]$TimeoutSec = 3
    )
    $req = [System.Net.HttpWebRequest]::Create("$OllamaHost$Endpoint")
    $req.Method  = "GET"
    $req.Proxy   = $null
    $req.Timeout = $TimeoutSec * 1000
    $resp = $req.GetResponse()
    try {
        $reader = New-Object System.IO.StreamReader($resp.GetResponseStream(), [System.Text.Encoding]::UTF8)
        try {
            return ($reader.ReadToEnd() | ConvertFrom-Json)
        } finally {
            $reader.Dispose()
        }
    } finally {
        $resp.Close()
    }
}

function Get-OllamaVersion {
    try {
        $resp = Invoke-OllamaJsonGet -Endpoint "/api/version" -TimeoutSec 2
        return [string]$resp.version
    } catch {
        return $null
    }
}

function Ensure-OllamaRunning {
    $ver = Get-OllamaVersion
    if ($ver) {
        return $ver
    }

    $ollamaExe = Find-OllamaExe
    if (-not $ollamaExe) {
        throw "Nie znaleziono oficjalnej aplikacji Ollama. Uruchom najpierw install.ps1."
    }

    Write-Host "[i] Uruchamiam oficjalny serwer Ollama w tle..." -ForegroundColor DarkGray
    Start-Process -FilePath $ollamaExe -ArgumentList "serve" -WindowStyle Hidden

    $deadline = (Get-Date).AddSeconds(35)
    while ((Get-Date) -lt $deadline) {
        $ver = Get-OllamaVersion
        if ($ver) {
            return $ver
        }
        Start-Sleep -Milliseconds 400
    }

    throw "Usluga Ollama nie odpowiada na $OllamaHost. Uruchom aplikacje Ollama z menu Start."
}

function Invoke-OllamaJsonPost {
    param(
        [string]$Endpoint,
        [hashtable]$BodyObj,
        [int]$TimeoutSec = 180
    )

    $url   = "$OllamaHost$Endpoint"
    $json  = $BodyObj | ConvertTo-Json -Depth 10 -Compress
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)

    $req = [System.Net.HttpWebRequest]::Create($url)
    $req.Method           = "POST"
    $req.Proxy            = $null
    $req.ContentType      = "application/json; charset=utf-8"
    $req.ContentLength    = $bytes.Length
    $req.Timeout          = $TimeoutSec * 1000
    $req.ReadWriteTimeout = $TimeoutSec * 1000

    $reqStream = $req.GetRequestStream()
    try {
        $reqStream.Write($bytes, 0, $bytes.Length)
    } finally {
        $reqStream.Dispose()
    }

    $resp = $req.GetResponse()
    try {
        $reader = New-Object System.IO.StreamReader($resp.GetResponseStream(), [System.Text.Encoding]::UTF8)
        try {
            return $reader.ReadToEnd()
        } finally {
            $reader.Dispose()
        }
    } finally {
        $resp.Close()
    }
}

function Stop-LoadedModel {
    if (-not (Get-OllamaVersion)) {
        return $false
    }
    try {
        Invoke-OllamaJsonPost -Endpoint "/api/chat" -BodyObj @{
            model      = $ModelName
            messages   = @()
            stream     = $false
            keep_alive = 0
        } -TimeoutSec 30 | Out-Null
        return $true
    } catch {
        return $false
    }
}

function Start-PreloadModel {
    Ensure-OllamaRunning | Out-Null
    Write-Host "[i] Ladowanie modelu $ModelName do pamieci..." -ForegroundColor DarkGray
    $opts = @{
        num_ctx = [int]$Cfg["ctx_size"]
    }
    if ($CpuOnly) {
        $opts["num_gpu"] = 0
    }
    Invoke-OllamaJsonPost -Endpoint "/api/chat" -BodyObj @{
        model      = $ModelName
        messages   = @()
        stream     = $false
        keep_alive = $Cfg["keep_alive"]
        options    = $opts
    } -TimeoutSec 180 | Out-Null
}

# --- Obsluga szybkich trybow: -Stop, -Status, -Start ---
if ($Stop) {
    if (Stop-LoadedModel) {
        Write-Host "[OK] Wyladowano model $ModelName z pamieci RAM/VRAM." -ForegroundColor Green
    } else {
        Write-Host "[i] Usluga Ollama nie dziala lub model nie byl zaladowany." -ForegroundColor DarkGray
    }
    exit 0
}

if ($Status) {
    $ver = Get-OllamaVersion
    if (-not $ver) {
        Write-Host "[i] Usluga Ollama nie jest uruchomiona. Wpisz: ai lub ai -Start" -ForegroundColor Yellow
        exit 0
    }

    Write-Host "[OK] Oficjalna Ollama v$ver dziala w tle ($OllamaHost)" -ForegroundColor Green
    try {
        $ps = Invoke-OllamaJsonGet -Endpoint "/api/ps" -TimeoutSec 5
        if ($ps.models -and $ps.models.Count -gt 0) {
            foreach ($m in $ps.models) {
                $totalGB = [math]::Round(($m.size / 1GB), 2)
                $vramGB  = [math]::Round(($m.size_vram / 1GB), 2)
                Write-Host "     Zaladowany model: $($m.name) | Razem: $totalGB GB (GPU VRAM: $vramGB GB)" -ForegroundColor Cyan
            }
        } else {
            Write-Host "     Brak aktywnie zaladowanego modelu w pamieci (zaladuje sie przy pierwszym 'ai')." -ForegroundColor Gray
        }
    } catch {
        Write-Host "     Nie udalo sie odczytac listy zaladowanych modeli." -ForegroundColor DarkGray
    }
    exit 0
}

# --- Funkcje formatowania, wycinania kodu i streamingu ---
$script:DrawingLoaded = $false
$script:SupportedImageExts = @(".png", ".jpg", ".jpeg", ".bmp", ".gif", ".webp")

function Initialize-DrawingAssemblies {
    if (-not $script:DrawingLoaded) {
        Add-Type -AssemblyName System.Drawing
        Add-Type -AssemblyName System.Windows.Forms
        $script:DrawingLoaded = $true
    }
}

function Convert-BitmapToBase64 {
    param(
        [Parameter(Mandatory = $true)][System.Drawing.Image]$ImageObj,
        [int]$MaxDim = 1600
    )

    $srcW = $ImageObj.Width
    $srcH = $ImageObj.Height
    $outW = $srcW
    $outH = $srcH
    $targetBmp = $null
    $ms = New-Object System.IO.MemoryStream

    try {
        if ($MaxDim -gt 0 -and ($srcW -gt $MaxDim -or $srcH -gt $MaxDim)) {
            $scale = [Math]::Min(($MaxDim / [double]$srcW), ($MaxDim / [double]$srcH))
            $outW  = [Math]::Max(1, [int][Math]::Round($srcW * $scale))
            $outH  = [Math]::Max(1, [int][Math]::Round($srcH * $scale))
            $targetBmp = New-Object System.Drawing.Bitmap($outW, $outH)
            $gfx = [System.Drawing.Graphics]::FromImage($targetBmp)
            try {
                $gfx.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                $gfx.SmoothingMode     = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
                $gfx.PixelOffsetMode   = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
                $gfx.DrawImage($ImageObj, 0, 0, $outW, $outH)
            } finally {
                $gfx.Dispose()
            }
            $targetBmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
        } else {
            $ImageObj.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
        }

        $bytes = $ms.ToArray()
        return @{
            Base64  = [Convert]::ToBase64String($bytes)
            Width   = $outW
            Height  = $outH
            SizeKB  = [math]::Round($bytes.Length / 1KB, 1)
            Resized = ($outW -ne $srcW -or $outH -ne $srcH)
            OrigDim = "${srcW}x${srcH}"
        }
    } finally {
        if ($null -ne $targetBmp) { $targetBmp.Dispose() }
        $ms.Dispose()
    }
}

function Convert-ImageFileToBase64 {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [int]$MaxDim = 1600
    )

    if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) {
        throw "Nie znaleziono pliku obrazu: $FilePath"
    }

    $fileInfo = Get-Item -LiteralPath $FilePath
    $ext = $fileInfo.Extension.ToLowerInvariant()
    if ($script:SupportedImageExts -notcontains $ext) {
        throw "Nieobslugiwany format obrazu '$ext'. Obslugiwane: $($script:SupportedImageExts -join ', ')"
    }

    $rawBytes = [System.IO.File]::ReadAllBytes($fileInfo.FullName)
    if ($rawBytes.Length -eq 0) {
        throw "Plik obrazu jest pusty: $FilePath"
    }

    # WebP przekazujemy bezposrednio do Ollamy (System.Drawing w PS 5.1 nie dekoduje WebP)
    if ($ext -eq ".webp") {
        return @{
            Base64  = [Convert]::ToBase64String($rawBytes)
            Width   = 0
            Height  = 0
            SizeKB  = [math]::Round($rawBytes.Length / 1KB, 1)
            Resized = $false
            Label   = $fileInfo.Name
        }
    }

    Initialize-DrawingAssemblies
    $inMs = New-Object System.IO.MemoryStream(,$rawBytes)
    $imgObj = $null
    try {
        $imgObj = [System.Drawing.Image]::FromStream($inMs)
        $res = Convert-BitmapToBase64 -ImageObj $imgObj -MaxDim $MaxDim
        $res["Label"] = $fileInfo.Name
        return $res
    } finally {
        if ($null -ne $imgObj) { $imgObj.Dispose() }
        $inMs.Dispose()
    }
}

function Get-ClipboardImages {
    param([int]$MaxDim = 1600)

    $results = New-Object System.Collections.Generic.List[object]
    try {
        Initialize-DrawingAssemblies

        # 1. Zrzut ekranu (Win+Shift+S, PrintScreen, Kopiuj obraz)
        if ([System.Windows.Forms.Clipboard]::ContainsImage()) {
            $clipImg = [System.Windows.Forms.Clipboard]::GetImage()
            if ($null -ne $clipImg) {
                try {
                    $encoded = Convert-BitmapToBase64 -ImageObj $clipImg -MaxDim $MaxDim
                    $encoded["Label"] = "schowek (zrzut ekranu)"
                    $results.Add($encoded)
                    return ,($results.ToArray())
                } finally {
                    $clipImg.Dispose()
                }
            }
        }

        # 2. Pliki obrazow skopiowane przez Ctrl+C w Eksploratorze Windows
        if ([System.Windows.Forms.Clipboard]::ContainsFileDropList()) {
            $dropFiles = [System.Windows.Forms.Clipboard]::GetFileDropList()
            foreach ($df in $dropFiles) {
                if (Test-Path -LiteralPath $df -PathType Leaf) {
                    $ext = [System.IO.Path]::GetExtension($df).ToLowerInvariant()
                    if ($script:SupportedImageExts -contains $ext) {
                        $encoded = Convert-ImageFileToBase64 -FilePath $df -MaxDim $MaxDim
                        $results.Add($encoded)
                    }
                }
            }
        }
    } catch {}

    return ,($results.ToArray())
}

function Format-ImageInfo {
    param([hashtable]$ImgInfo)
    $dimPart = if ($ImgInfo.Width -gt 0 -and $ImgInfo.Height -gt 0) {
        if ($ImgInfo.Resized) { "$($ImgInfo.OrigDim)->$($ImgInfo.Width)x$($ImgInfo.Height), " } else { "$($ImgInfo.Width)x$($ImgInfo.Height), " }
    } else { "" }
    return "$($ImgInfo.Label) (${dimPart}$($ImgInfo.SizeKB) KB)"
}

function Prune-OldImagesFromHistory {
    param(
        [System.Collections.Generic.List[object]]$Messages,
        [int]$KeepRecentImageTurns = 2
    )
    $seen = 0
    for ($i = $Messages.Count - 1; $i -ge 1; $i--) {
        $msg = $Messages[$i]
        if ($msg.ContainsKey("images")) {
            $seen++
            if ($seen -gt $KeepRecentImageTurns) {
                $msg.Remove("images")
            }
        }
    }
}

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

function Invoke-OllamaChatStream {
    param(
        [System.Collections.Generic.List[object]]$Messages
    )

    $url = "$OllamaHost/api/chat"
    $options = @{
        num_ctx     = [int]$Cfg["ctx_size"]
        temperature = [double]$Cfg["temperature"]
        num_predict = [int]$Cfg["max_tokens"]
    }
    if ($CpuOnly) {
        $options["num_gpu"] = 0
    }

    $payloadObj = @{
        model      = $ModelName
        messages   = $Messages.ToArray()
        stream     = $true
        keep_alive = $Cfg["keep_alive"]
        options    = $options
    }

    $json  = $payloadObj | ConvertTo-Json -Depth 10 -Compress
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)

    $req = [System.Net.HttpWebRequest]::Create($url)
    $req.Method           = "POST"
    $req.Proxy            = $null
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

                try {
                    $chunk = $line | ConvertFrom-Json
                } catch {
                    continue
                }

                if ($chunk.error) {
                    throw [string]$chunk.error
                }

                if ($chunk.message -and $null -ne $chunk.message.content -and $chunk.message.content.Length -gt 0) {
                    $delta = [string]$chunk.message.content
                    $fullReply.Append($delta) | Out-Null
                    Write-StreamToken -Token $delta -State $renderState
                }

                if ($chunk.done -eq $true) {
                    break
                }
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

function Read-UserPrompt {
    $lines = New-Object System.Collections.Generic.List[string]
    $first = Read-Host
    if ($null -eq $first) { return $null }
    $lines.Add($first)

    if (-not [Console]::IsInputRedirected) {
        try {
            while ($true) {
                $gotMore = $false
                for ($i = 0; $i -lt 8; $i++) {
                    if ([Console]::KeyAvailable) {
                        $gotMore = $true
                        break
                    }
                    Start-Sleep -Milliseconds 15
                }
                if (-not $gotMore) {
                    break
                }
                $next = Read-Host
                if ($null -eq $next) { break }
                $lines.Add($next)
            }
        } catch {}
    }

    if ($lines.Count -gt 1) {
        Write-Host "[i] Polaczono $($lines.Count) wklejonych linii w jedno zapytanie." -ForegroundColor DarkGray
    }
    return ($lines -join "`n")
}

function Get-EditDistance {
    param(
        [string]$A,
        [string]$B
    )

    $lenA = $A.Length
    $lenB = $B.Length
    if ($lenA -eq 0) { return $lenB }
    if ($lenB -eq 0) { return $lenA }

    $d = New-Object 'int[,]' ($lenA + 1), ($lenB + 1)
    for ($i = 0; $i -le $lenA; $i++) { $d[$i, 0] = $i }
    for ($j = 0; $j -le $lenB; $j++) { $d[0, $j] = $j }

    for ($i = 1; $i -le $lenA; $i++) {
        for ($j = 1; $j -le $lenB; $j++) {
            $cost = if ($A[$i - 1] -eq $B[$j - 1]) { 0 } else { 1 }
            $del  = $d[($i - 1), $j] + 1
            $ins  = $d[$i, ($j - 1)] + 1
            $sub  = $d[($i - 1), ($j - 1)] + $cost
            $best = [Math]::Min($del, [Math]::Min($ins, $sub))

            if ($i -gt 1 -and $j -gt 1 -and $A[$i - 1] -eq $B[$j - 2] -and $A[$i - 2] -eq $B[$j - 1]) {
                $trans = $d[($i - 2), ($j - 2)] + 1
                if ($trans -lt $best) { $best = $trans }
            }
            $d[$i, $j] = $best
        }
    }

    return $d[$lenA, $lenB]
}

function Resolve-SlashCommand {
    param([string]$InputText)

    if ([string]::IsNullOrEmpty($InputText)) { return $null }
    if ($InputText.Contains("`n") -or $InputText.Contains("`r")) { return $null }
    if (-not $InputText.StartsWith("/")) { return $null }
    if ($InputText.StartsWith("//") -or $InputText.StartsWith("/*")) { return $null }

    $rawToken = ""
    $restArgs = ""
    if ($InputText -match '^/(\S+)(?:\s+(.*))?$') {
        $rawToken = $Matches[1].ToLowerInvariant()
        if ($Matches[2]) { $restArgs = $Matches[2].Trim() }
    } else {
        return @{ Action = "unknown"; Raw = $InputText; Suggestion = "" }
    }

    $exactMap = @{
        "copy"      = "copy"
        "c"         = "copy"
        "copyall"   = "copyall"
        "ca"        = "copyall"
        "paste"     = "paste"
        "p"         = "paste"
        "file"      = "file"
        "f"         = "file"
        "img"       = "img"
        "i"         = "img"
        "image"     = "img"
        "m"         = "multiline"
        "multi"     = "multiline"
        "multiline" = "multiline"
        "help"      = "help"
        "?"         = "help"
        "clear"     = "clear"
        "exit"      = "exit"
        "q"         = "exit"
        "stop"      = "stop"
    }

    if ($exactMap.ContainsKey($rawToken)) {
        return @{
            Action    = "execute"
            Command   = $exactMap[$rawToken]
            Args      = $restArgs
            Raw       = "/$rawToken"
            Corrected = $false
        }
    }

    $candidates = @(
        @{ Name = "copy";      Command = "copy";      Auto = $true }
        @{ Name = "copyall";   Command = "copyall";   Auto = $true }
        @{ Name = "paste";     Command = "paste";     Auto = $true }
        @{ Name = "file";      Command = "file";      Auto = $true }
        @{ Name = "img";       Command = "img";       Auto = $true }
        @{ Name = "image";     Command = "img";       Auto = $true }
        @{ Name = "help";      Command = "help";      Auto = $true }
        @{ Name = "multiline"; Command = "multiline"; Auto = $true }
        @{ Name = "clear";     Command = "clear";     Auto = $false }
        @{ Name = "exit";      Command = "exit";      Auto = $false }
        @{ Name = "stop";      Command = "stop";      Auto = $false }
    )

    $scored = @()
    foreach ($cand in $candidates) {
        $dist = Get-EditDistance -A $rawToken -B $cand.Name
        $scored += [PSCustomObject]@{
            Name    = $cand.Name
            Command = $cand.Command
            Auto    = $cand.Auto
            Dist    = $dist
        }
    }
    $scored = $scored | Sort-Object Dist, Name

    $best   = $scored[0]
    $second = $scored[1]
    $isUnique = ($best.Dist -lt $second.Dist) -or ($best.Command -eq $second.Command)
    $autoMaxDist = if ($best.Name.Length -ge 5 -and $rawToken.Length -ge 4) { 2 } else { 1 }

    if ($rawToken.Length -ge 2 -and $best.Auto -and $isUnique -and $best.Dist -le $autoMaxDist) {
        return @{
            Action    = "execute"
            Command   = $best.Command
            Args      = $restArgs
            Raw       = "/$rawToken"
            Corrected = $true
            Canonical = "/$($best.Name)"
        }
    }

    if ($rawToken.Length -ge 2 -and $best.Dist -le 2) {
        return @{
            Action     = "suggest"
            Raw        = "/$rawToken"
            Suggestion = "/$($best.Name)"
        }
    }

    return @{
        Action     = "unknown"
        Raw        = "/$rawToken"
        Suggestion = ""
    }
}

function Show-Help {
    Write-Host ""
    Write-Host "Dostepne komendy:" -ForegroundColor Cyan
    Write-Host "  /copy (lub /c)            - kopiuje ostatni blok kodu do schowka" -ForegroundColor Gray
    Write-Host "  /copy <N>                 - kopiuje N-ty blok kodu z ostatniej odpowiedzi" -ForegroundColor Gray
    Write-Host "  /copy all (lub /ca)       - kopiuje cala ostatnia odpowiedz do schowka" -ForegroundColor Gray
    Write-Host "  /img [plik] [pyt] (/i)    - wysyla zdjecie z dysku lub screen ze schowka (Win+Shift+S)" -ForegroundColor Gray
    Write-Host "  /paste [pytanie] (/p)     - wysyla screen/obraz LUB kod ze schowka razem z pytaniem" -ForegroundColor Gray
    Write-Host "  /file <plik> [pyt] (/f)   - wysyla zawartosc pliku z kodem + pytanie" -ForegroundColor Gray
    Write-Host "  /m                        - tryb wieloliniowy (zakoncz linia: /end)" -ForegroundColor Gray
    Write-Host "  /clear                    - czysci historie rozmowy" -ForegroundColor Gray
    Write-Host "  /help                     - wyswietla ta pomoc" -ForegroundColor Gray
    Write-Host "  /exit (lub /q)            - zamyka czat (model ZOSTAJACY w pamieci przez $($Cfg['keep_alive']))" -ForegroundColor Gray
    Write-Host "  /stop                     - zamyka czat I wyladowuje model z pamieci RAM/VRAM" -ForegroundColor Gray
    Write-Host ""
}

# --- Upewnij sie, ze oficjalna Ollama dziala ---
$ollamaVer = Ensure-OllamaRunning

# Tryb wstepnego zaladowania modelu w tle (ai -Start lub start-bg.bat)
if ($Start) {
    Start-PreloadModel
    Write-Host "[OK] Model $ModelName zaladowany w tle (Ollama v$ollamaVer, keep_alive=$($Cfg['keep_alive']))." -ForegroundColor Green
    Write-Host "     W dowolnym terminalu (VS Code / PyCharm) wpisz: ai" -ForegroundColor Gray
    Write-Host "     Aby zwolnic RAM/VRAM od razu:                  ai -Stop" -ForegroundColor DarkGray
    exit 0
}

# Tryb szybkiego pojedynczego pytania z terminala: ai "pytanie", ai -Image plik.png "pytanie", ai -Paste "pytanie"
$hasOneShotImages = ($Image -and $Image.Count -gt 0)
$hasOneShotQuery  = ($Query -and $Query.Count -gt 0)
if ($hasOneShotQuery -or $hasOneShotImages -or $Paste) {
    $singleQuestion = if ($hasOneShotQuery) { ($Query -join " ").Trim() } else { "" }
    $oneShotB64 = New-Object System.Collections.Generic.List[string]

    if ($hasOneShotImages) {
        foreach ($imgPath in $Image) {
            $enc = Convert-ImageFileToBase64 -FilePath $imgPath -MaxDim $MaxImageDim
            $oneShotB64.Add($enc.Base64)
            Write-Host "[i] Dolaczono obraz: $(Format-ImageInfo -ImgInfo $enc)" -ForegroundColor DarkGray
        }
    }

    if ($Paste) {
        $clipImgs = Get-ClipboardImages -MaxDim $MaxImageDim
        if ($clipImgs.Count -gt 0) {
            foreach ($ci in $clipImgs) {
                $oneShotB64.Add($ci.Base64)
                Write-Host "[i] Dolaczono obraz ze schowka: $(Format-ImageInfo -ImgInfo $ci)" -ForegroundColor DarkGray
            }
        } else {
            $clipTxt = ""
            try { $clipTxt = Get-Clipboard -Raw } catch {}
            if ([string]::IsNullOrWhiteSpace($clipTxt)) {
                Write-Host "[!] Schowek jest pusty (brak obrazu ani tekstu)." -ForegroundColor Yellow
                exit 1
            }
            $clipLines = ($clipTxt -split "`r?`n").Count
            Write-Host "[i] Dolaczono tekst ze schowka ($clipLines linii)." -ForegroundColor DarkGray
            $qPrefix = if (-not [string]::IsNullOrEmpty($singleQuestion)) { $singleQuestion } else { "Przeanalizuj ten kod, wskaz ewentualne bledy i zaproponuj poprawke:" }
            $fence = '```'
            $singleQuestion = "$qPrefix`n`n$fence`n$clipTxt`n$fence"
        }
    }

    if ([string]::IsNullOrEmpty($singleQuestion) -and $oneShotB64.Count -gt 0) {
        $singleQuestion = "Przeanalizuj ten obraz. Jesli zawiera kod, zadanie lub blad, podaj poprawne rozwiazanie bez komentarzy w kodzie."
    }

    if (-not [string]::IsNullOrEmpty($singleQuestion)) {
        $Messages = New-Object System.Collections.Generic.List[object]
        $Messages.Add(@{ role = "system"; content = [string]$Cfg["system_prompt"] })
        $uMsg = @{ role = "user"; content = $singleQuestion }
        if ($oneShotB64.Count -gt 0) {
            $uMsg["images"] = [string[]]$oneShotB64.ToArray()
        }
        $Messages.Add($uMsg)

        $reply = Invoke-OllamaChatStream -Messages $Messages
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
$cpuNote = if ($CpuOnly) { " | Tryb: CPU" } else { "" }
Write-Host "==========================================================" -ForegroundColor DarkCyan
Write-Host "  Offline Code AI  |  Model: $ModelName$cpuNote" -ForegroundColor White
Write-Host "  Silnik: oficjalna Ollama v$ollamaVer (100% OFFLINE | Kod + Zdjecia)" -ForegroundColor Green
Write-Host "==========================================================" -ForegroundColor DarkCyan
Write-Host "  /img (zdjecie/screen) | /paste (screen lub tekst) | /copy (kod) | /file | /exit | /stop" -ForegroundColor DarkGray
Write-Host ""

$Messages = New-Object System.Collections.Generic.List[object]
$Messages.Add(@{ role = "system"; content = [string]$Cfg["system_prompt"] })

$stopOnExit = $false

while ($true) {
    Write-Host "Ty> " -NoNewline -ForegroundColor Green
    $userInput = Read-UserPrompt

    if ($null -eq $userInput) { break }
    $trimmed = $userInput.Trim()
    if ([string]::IsNullOrEmpty($trimmed)) { continue }

    if ($trimmed -ieq "exit") {
        break
    }

    $promptToSend = $trimmed
    $imagesToSend = New-Object System.Collections.Generic.List[string]
    if ($trimmed.StartsWith("\/")) {
        $promptToSend = $trimmed.Substring(1)
    } else {
        $cmdRes = Resolve-SlashCommand -InputText $trimmed
        if ($null -ne $cmdRes) {
            if ($cmdRes.Action -eq "suggest") {
                Write-Host "[!] Nieznana komenda '$($cmdRes.Raw)'. Czy chodzilo o '$($cmdRes.Suggestion)'? (nie wyslano do AI)" -ForegroundColor Yellow
                continue
            }
            if ($cmdRes.Action -eq "unknown") {
                Write-Host "[!] Nieznana komenda '$($cmdRes.Raw)' (nie wyslano do AI). Wpisz /help aby zobaczyc liste komend." -ForegroundColor Yellow
                continue
            }

            if ($cmdRes.Corrected) {
                Write-Host "[i] Poprawiono literowke: '$($cmdRes.Raw)' -> '$($cmdRes.Canonical)'" -ForegroundColor DarkGray
            }

            $cmdName = $cmdRes.Command
            $cmdArgs = $cmdRes.Args

            if ($cmdName -eq "exit") {
                break
            }
            if ($cmdName -eq "stop") {
                $stopOnExit = $true
                break
            }
            if ($cmdName -eq "help") {
                Show-Help
                continue
            }
            if ($cmdName -eq "clear") {
                $Messages.Clear()
                $Messages.Add(@{ role = "system"; content = [string]$Cfg["system_prompt"] })
                $script:LastReply = ""
                $script:LastCodeBlocks = [string[]]@()
                Write-Host "[OK] Historia rozmowy wyczyszczona." -ForegroundColor Yellow
                continue
            }
            if ($cmdName -eq "copyall" -or ($cmdName -eq "copy" -and $cmdArgs -ieq "all")) {
                if ([string]::IsNullOrEmpty($script:LastReply)) {
                    Write-Host "[!] Brak odpowiedzi do skopiowania." -ForegroundColor Yellow
                } elseif (Copy-ToClipboardSafe -Text $script:LastReply) {
                    Write-Host "[OK] Skopiowano cala ostatnia odpowiedz do schowka." -ForegroundColor Green
                } else {
                    Write-Host "[!] Nie udalo sie zapisac do schowka." -ForegroundColor Red
                }
                continue
            }
            if ($cmdName -eq "copy") {
                if (-not [string]::IsNullOrEmpty($cmdArgs) -and $cmdArgs -notmatch '^\d+$') {
                    Write-Host "[!] Nieprawidlowy argument dla /copy: '$cmdArgs'. Uzyj: /copy, /copy <numer> lub /copy all." -ForegroundColor Yellow
                    continue
                }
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
                if ($cmdArgs -match '^\d+$') {
                    $idx = [int]$cmdArgs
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
            if ($cmdName -eq "img") {
                $imgFilePath = ""
                $imgQuestion = ""

                if (-not [string]::IsNullOrEmpty($cmdArgs)) {
                    if ($cmdArgs -match '^(?:"([^"]+)"|''([^'']+)''|(\S+))(?:\s+(.*))?$') {
                        $candPath = if ($Matches[1]) { $Matches[1] } elseif ($Matches[2]) { $Matches[2] } else { $Matches[3] }
                        $candRest = if ($Matches[4]) { $Matches[4].Trim() } else { "" }
                        if (Test-Path -LiteralPath $candPath -PathType Leaf) {
                            $imgFilePath = $candPath
                            $imgQuestion = $candRest
                        } else {
                            $imgQuestion = $cmdArgs
                        }
                    } else {
                        $imgQuestion = $cmdArgs
                    }
                }

                if (-not [string]::IsNullOrEmpty($imgFilePath)) {
                    try {
                        $enc = Convert-ImageFileToBase64 -FilePath $imgFilePath -MaxDim $MaxImageDim
                        $imagesToSend.Add($enc.Base64)
                        Write-Host "[i] Dolaczono obraz: $(Format-ImageInfo -ImgInfo $enc)" -ForegroundColor DarkGray
                    } catch {
                        Write-Host "[!] $($_.Exception.Message)" -ForegroundColor Yellow
                        continue
                    }
                } else {
                    $clipImgs = Get-ClipboardImages -MaxDim $MaxImageDim
                    if ($clipImgs.Count -gt 0) {
                        foreach ($ci in $clipImgs) {
                            $imagesToSend.Add($ci.Base64)
                            Write-Host "[i] Dolaczono obraz ze schowka: $(Format-ImageInfo -ImgInfo $ci)" -ForegroundColor DarkGray
                        }
                    } else {
                        if (-not [string]::IsNullOrEmpty($cmdArgs)) {
                            Write-Host "[!] Nie znaleziono pliku obrazu i brak zdjecia/screena w schowku." -ForegroundColor Yellow
                        } else {
                            Write-Host "[!] Brak obrazu w schowku. Zrob zrzut ekranu (Win+Shift+S) albo wpisz: /img sciezka.png pytanie" -ForegroundColor Yellow
                        }
                        continue
                    }
                }

                $promptToSend = if (-not [string]::IsNullOrEmpty($imgQuestion)) {
                    $imgQuestion
                } else {
                    "Przeanalizuj ten obraz. Jesli zawiera kod, zadanie lub blad, podaj poprawne rozwiazanie bez komentarzy w kodzie."
                }
            }
            elseif ($cmdName -eq "paste") {
                $clipImgs = Get-ClipboardImages -MaxDim $MaxImageDim
                if ($clipImgs.Count -gt 0) {
                    foreach ($ci in $clipImgs) {
                        $imagesToSend.Add($ci.Base64)
                        Write-Host "[i] Dolaczono obraz ze schowka: $(Format-ImageInfo -ImgInfo $ci)" -ForegroundColor DarkGray
                    }
                    $promptToSend = if (-not [string]::IsNullOrEmpty($cmdArgs)) {
                        $cmdArgs
                    } else {
                        "Przeanalizuj ten obraz. Jesli zawiera kod, zadanie lub blad, podaj poprawne rozwiazanie bez komentarzy w kodzie."
                    }
                } else {
                    $clip = ""
                    try { $clip = Get-Clipboard -Raw } catch {}
                    if ([string]::IsNullOrWhiteSpace($clip)) {
                        Write-Host "[!] Schowek jest pusty (brak obrazu ani tekstu)." -ForegroundColor Yellow
                        continue
                    }
                    $question = if (-not [string]::IsNullOrEmpty($cmdArgs)) { $cmdArgs } else { "Przeanalizuj ten kod, wskaz ewentualne bledy i zaproponuj poprawke:" }
                    $clipLines = ($clip -split "`r?`n").Count
                    Write-Host "[i] Dolaczono tekst ze schowka ($clipLines linii)." -ForegroundColor DarkGray
                    $fence = '```'
                    $promptToSend = "$question`n`n$fence`n$clip`n$fence"
                }
            }
            elseif ($cmdName -eq "file") {
                if ([string]::IsNullOrEmpty($cmdArgs) -or $cmdArgs -notmatch '^(?:"([^"]+)"|(\S+))(?:\s+(.*))?$') {
                    Write-Host "[!] Podaj sciezke do pliku, np.: /file app.py znajdz blad" -ForegroundColor Yellow
                    continue
                }
                $filePath = if ($Matches[1]) { $Matches[1] } else { $Matches[2] }
                $question = if ($Matches[3]) { $Matches[3].Trim() } else { "Przeanalizuj ten plik z kodem, wyjasnij jak dziala i wskaz ewentualne bledy:" }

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
            elseif ($cmdName -eq "multiline") {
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
        }
    }

    $userMessage = @{ role = "user"; content = $promptToSend }
    if ($imagesToSend.Count -gt 0) {
        $userMessage["images"] = [string[]]$imagesToSend.ToArray()
    }
    $Messages.Add($userMessage)
    Prune-OldImagesFromHistory -Messages $Messages -KeepRecentImageTurns 2

    while ($Messages.Count -gt 25) {
        $Messages.RemoveAt(1)
    }

    Write-Host ""
    Write-Host "AI>" -ForegroundColor Cyan
    try {
        $reply = Invoke-OllamaChatStream -Messages $Messages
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
        Write-Host "       Upewnij sie, ze model jest pobrany (ollama pull $ModelName) i Ollama dziala." -ForegroundColor Yellow
    }
    Write-Host ""
}

if ($stopOnExit) {
    Stop-LoadedModel | Out-Null
    Write-Host "[OK] Czat zamkniety i model $ModelName zostal wyladowany z pamieci." -ForegroundColor Yellow
} else {
    Write-Host "[i] Czat zamkniety. Model zostaje w pamieci w tle przez $($Cfg['keep_alive']) (otworz: ai | wylacz: ai -Stop)." -ForegroundColor DarkGray
}
