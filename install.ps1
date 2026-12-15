# ==============================================================================
# Offline Code AI (Qwen3-VL-8B + oficjalna podpisana Ollama) - Instalator
# ==============================================================================
$RepoOwner  = "ArriQ0"
$RepoName   = "Gh26Db0w33"
$RepoBranch = "main"

# Standardowy folder uzytkownika (%LOCALAPPDATA%\offline-cd)
# Mozna nadpisac zmienna srodowiskowa $env:AI_TARGET_DIR
$TargetDir  = if ($env:AI_TARGET_DIR) { $env:AI_TARGET_DIR } else { Join-Path $env:LOCALAPPDATA "offline-cd" }

$ModelName  = "qwen3-vl:8b"
$OldModels  = @("qwen2.5-coder:7b", "qwen2.5-coder:7b-instruct-q3_K_M")
$OllamaHost = "http://127.0.0.1:11434"

if ($env:AI_REPO -and $env:AI_REPO -match "^([^/]+)/([^/]+)$") {
    $RepoOwner = $Matches[1]
    $RepoName  = $Matches[2]
}
if ($env:AI_BRANCH) {
    $RepoBranch = $env:AI_BRANCH
}
$KeepConfig = ($env:AI_KEEP_CONFIG -eq "1")

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Write-Step($msg) {
    Write-Host "`n==> $msg" -ForegroundColor Cyan
}

function Write-Ok($msg) {
    Write-Host "    [OK] $msg" -ForegroundColor Green
}

function Write-Warn($msg) {
    Write-Host "    [!] $msg" -ForegroundColor Yellow
}

function Download-File {
    param(
        [Parameter(Mandatory = $true)][string]$Url,
        [Parameter(Mandatory = $true)][string]$OutFile,
        [switch]$Resume,
        [switch]$Quiet
    )

    $curlCmd = Get-Command "curl.exe" -ErrorAction SilentlyContinue
    if ($curlCmd) {
        $curlArgs = @(
            "-L", "--fail",
            "--connect-timeout", "15",
            "--happy-eyeballs-timeout-ms", "200",
            "--speed-limit", "10240",
            "--speed-time", "25",
            "--retry", "5",
            "--retry-delay", "2"
        )
        if ($Resume) { $curlArgs += @("-C", "-") }
        if ($Quiet)  { $curlArgs += @("-sS") } else { $curlArgs += @("--progress-bar") }
        $curlArgs += @("-o", $OutFile, $Url)

        & $curlCmd.Source @curlArgs
        if ($LASTEXITCODE -ne 0) {
            throw "Pobieranie nie powiodlo sie (curl kod wyjscia: $LASTEXITCODE) dla URL: $Url"
        }
    } else {
        $prevPref = $ProgressPreference
        $ProgressPreference = "SilentlyContinue"
        try {
            Invoke-WebRequest -Uri $Url -OutFile $OutFile -UseBasicParsing -TimeoutSec 60
        } finally {
            $ProgressPreference = $prevPref
        }
    }
}

function Download-SmallFilesBatch {
    param(
        [string]$BaseUrl,
        [string[]]$Files,
        [string]$DestDir
    )

    $curlCmd = Get-Command "curl.exe" -ErrorAction SilentlyContinue
    if ($curlCmd -and $Files.Count -gt 1) {
        # Jedno polaczenie HTTP/2 dla wszystkich malych plikow (ulamki sekundy)
        $curlArgs = @(
            "-L", "--fail", "-sS",
            "--connect-timeout", "15",
            "--happy-eyeballs-timeout-ms", "200",
            "--retry", "3",
            "--retry-delay", "1"
        )
        foreach ($f in $Files) {
            $curlArgs += @("-o", (Join-Path $DestDir $f), "$BaseUrl/$f")
        }
        & $curlCmd.Source @curlArgs
        if ($LASTEXITCODE -eq 0) {
            return
        }
    }

    foreach ($f in $Files) {
        Download-File -Url "$BaseUrl/$f" -OutFile (Join-Path $DestDir $f) -Quiet
    }
}

function Find-OllamaExe {
    $candidates = @(
        (Join-Path $env:LOCALAPPDATA "Programs\Ollama\ollama.exe"),
        (Join-Path $env:ProgramFiles "Ollama\ollama.exe")
    )
    foreach ($c in $candidates) {
        if (Test-Path -LiteralPath $c) {
            return $c
        }
    }
    $cmd = Get-Command "ollama.exe" -ErrorAction SilentlyContinue
    if ($cmd -and (Test-Path -LiteralPath $cmd.Source)) {
        return $cmd.Source
    }
    return $null
}

function Test-OllamaApi {
    # Bezposrednie szybkie sprawdzenie 127.0.0.1 bez WPAD/proxy (.NET)
    $curlCmd = Get-Command "curl.exe" -ErrorAction SilentlyContinue
    if ($curlCmd) {
        & $curlCmd.Source -sf --noproxy "*" --max-time 2 "$OllamaHost/api/version" | Out-Null
        return ($LASTEXITCODE -eq 0)
    }
    try {
        $req = [System.Net.HttpWebRequest]::Create("$OllamaHost/api/version")
        $req.Proxy   = $null
        $req.Timeout = 2000
        $resp = $req.GetResponse()
        $ok = ($resp.StatusCode -eq 200)
        $resp.Close()
        return $ok
    } catch {
        return $false
    }
}

function Get-LocalJson {
    param([string]$Url)
    try {
        $req = [System.Net.HttpWebRequest]::Create($Url)
        $req.Proxy   = $null
        $req.Timeout = 5000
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
    } catch {
        return $null
    }
}

Write-Host "==========================================================" -ForegroundColor DarkCyan
Write-Host "  Offline Code AI ($ModelName + Ollama) - Instalator" -ForegroundColor White
Write-Host "  Folder skryptow: $TargetDir" -ForegroundColor Gray
Write-Host "==========================================================" -ForegroundColor DarkCyan

# 1. Tworzenie standardowego folderu aplikacji uzytkownika
Write-Step "Przygotowanie folderu docelowego..."
if (-not (Test-Path -LiteralPath $TargetDir)) {
    New-Item -ItemType Directory -Path $TargetDir -Force | Out-Null
    Write-Ok "Utworzono folder: $TargetDir"
} else {
    Write-Ok "Folder istnieje: $TargetDir"
}

# 2. Instalacja skryptow aplikacji z repozytorium
Write-Step "Instalacja skryptow konsolowych..."
$AppFiles = @("chat.ps1", "ai.bat", "run.bat", "start-bg.bat", "stop.bat", "uninstall.bat", "uninstall.ps1", "config.json")
$IsLocalSource = (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) -and (Test-Path (Join-Path $PSScriptRoot "chat.ps1"))

if ($IsLocalSource) {
    $resolvedSource = (Resolve-Path -LiteralPath $PSScriptRoot).Path.TrimEnd("\")
    $resolvedTarget = (Resolve-Path -LiteralPath $TargetDir).Path.TrimEnd("\")

    if ($resolvedSource -ieq $resolvedTarget) {
        Write-Ok "Skrypty sa juz w folderze docelowym."
    } else {
        foreach ($file in $AppFiles) {
            $src = Join-Path $PSScriptRoot $file
            $dst = Join-Path $TargetDir $file
            if (Test-Path -LiteralPath $src) {
                if (($file -eq "config.json") -and (Test-Path -LiteralPath $dst) -and $KeepConfig) {
                    Write-Ok "Zachowano istniejacy plik: $file"
                } else {
                    Copy-Item -LiteralPath $src -Destination $dst -Force
                    Write-Ok "Skopiowano: $file"
                }
            }
        }
    }
} else {
    $RawBase = "https://raw.githubusercontent.com/$RepoOwner/$RepoName/$RepoBranch"
    $toDownload = @()
    foreach ($file in $AppFiles) {
        $dst = Join-Path $TargetDir $file
        if (($file -eq "config.json") -and (Test-Path -LiteralPath $dst) -and $KeepConfig) {
            Write-Ok "Zachowano istniejacy plik: $file"
        } else {
            $toDownload += $file
        }
    }
    if ($toDownload.Count -gt 0) {
        Write-Host "    Pobieram $($toDownload.Count) plikow skryptow..." -ForegroundColor Gray
        Download-SmallFilesBatch -BaseUrl $RawBase -Files $toDownload -DestDir $TargetDir
        Write-Ok "Pobrano skrypty: $($toDownload -join ', ')"
    }
}

# 3. Instalacja oficjalnej, podpisanej cyfrowo Ollamy (szybki ZIP zamiast wolnego OllamaSetup.exe!)
Write-Step "Sprawdzanie oficjalnego silnika Ollama..."
$OllamaExe = Find-OllamaExe

if ($OllamaExe) {
    Write-Ok "Ollama jest juz zainstalowana: $OllamaExe"
} else {
    $ollamaDir = Join-Path $env:LOCALAPPDATA "Programs\Ollama"
    $zipPath   = Join-Path $env:TEMP "ollama-windows-amd64.zip"
    $zipUrl    = "https://github.com/ollama/ollama/releases/latest/download/ollama-windows-amd64.zip"

    Write-Host "    Pobieram oficjalna paczke ollama-windows-amd64.zip (~1.65 GB, bez GUI)..." -ForegroundColor Gray
    Download-File -Url $zipUrl -OutFile $zipPath -Resume

    if (-not (Test-Path -LiteralPath $ollamaDir)) {
        New-Item -ItemType Directory -Path $ollamaDir -Force | Out-Null
    }

    $tarCmd = Get-Command "tar.exe" -ErrorAction SilentlyContinue
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    if ($tarCmd) {
        Write-Host "    Rozpakowywanie Ollama (tar.exe)..." -ForegroundColor Gray
        & $tarCmd.Source -xf $zipPath -C $ollamaDir
        if ($LASTEXITCODE -ne 0) {
            throw "Rozpakowywanie archiwum Ollama nie powiodlo sie (tar kod: $LASTEXITCODE)."
        }
    } else {
        Write-Host "    Rozpakowywanie Ollama (Expand-Archive)..." -ForegroundColor Gray
        Expand-Archive -LiteralPath $zipPath -DestinationPath $ollamaDir -Force
    }
    $sw.Stop()
    Remove-Item -LiteralPath $zipPath -Force -ErrorAction SilentlyContinue

    $OllamaExe = Find-OllamaExe
    if (-not $OllamaExe) {
        throw "Nie znaleziono ollama.exe po rozpakowaniu do $ollamaDir."
    }
    Write-Ok "Rozpakowano oficjalna Ollame w $([math]::Round($sw.Elapsed.TotalSeconds, 1))s: $OllamaExe"
}

# 4. Zamkniecie okienka GUI Ollamy (jesli otworzyl je instalator) i start czystego serwera w tle
Write-Step "Uruchamianie czystego serwera Ollama w tle (bez okienka)..."
$guiProcs = Get-Process -Name "ollama app" -ErrorAction SilentlyContinue
if ($guiProcs) {
    $guiProcs | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 700
}

if (-not (Test-OllamaApi)) {
    Start-Process -FilePath $OllamaExe -ArgumentList "serve" -WindowStyle Hidden

    $deadline = (Get-Date).AddSeconds(45)
    while ((Get-Date) -lt $deadline) {
        if (Test-OllamaApi) { break }
        Start-Sleep -Milliseconds 300
    }
}

if (-not (Test-OllamaApi)) {
    throw "Serwer Ollama nie odpowiada na $OllamaHost. Uruchom 'ollama serve' i sprobuj ponownie."
}
Write-Ok "Serwer Ollama dziala cicho w tle ($OllamaHost)."

# 5. Pobranie modelu multimodalnego (qwen3-vl:8b, ~6.2 GB)
Write-Step "Sprawdzanie modelu $ModelName (~6.2 GB)..."
$tagsResp = Get-LocalJson -Url "$OllamaHost/api/tags"
$alreadyPulled = $false
if ($tagsResp -and $tagsResp.models) {
    $alreadyPulled = [bool]($tagsResp.models | Where-Object { $_.name -eq $ModelName })
}

if ($alreadyPulled) {
    Write-Ok "Model $ModelName jest juz pobrany."
} else {
    Write-Host "    Pobieranie modelu $ModelName (~6.2 GB, jednorazowo)..." -ForegroundColor Gray
    & $OllamaExe pull $ModelName
    if ($LASTEXITCODE -ne 0) {
        throw "Nie udalo sie pobrac modelu $ModelName (kod wyjscia: $LASTEXITCODE)."
    }
    Write-Ok "Model $ModelName gotowy do pracy 100% offline (kod + zdjecia)."
}

# Usuniecie starszego, ciezszego wariantu modelu (jesli byl wczesniej pobrany)
$tagsAfter = Get-LocalJson -Url "$OllamaHost/api/tags"
if ($tagsAfter -and $tagsAfter.models) {
    foreach ($oldModel in $OldModels) {
        $hasOld = $tagsAfter.models | Where-Object { $_.name -eq $oldModel }
        if ($hasOld) {
            Write-Host "    Usuwam starszy, ciezszy model $oldModel (oszczednosc miejsca)..." -ForegroundColor Gray
            & $OllamaExe rm $oldModel | Out-Null
            if ($LASTEXITCODE -eq 0) {
                Write-Ok "Usunieto stary model: $oldModel"
            }
        }
    }
}

# 6. Dodanie folderu skryptow na poczatek User PATH (tylko jesli wymaga zmiany)
Write-Step "Konfiguracja komendy 'ai' w zmiennej PATH uzytkownika..."
try {
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    if ($null -eq $userPath) { $userPath = "" }
    $normTarget = $TargetDir.TrimEnd("\")
    $entries = @($userPath -split ";" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

    if ($entries.Count -gt 0 -and ($entries[0].TrimEnd("\") -ieq $normTarget)) {
        Write-Ok "Folder '$normTarget' jest juz na poczatku User PATH."
    } else {
        $filtered = @($entries | Where-Object { $_.TrimEnd("\") -ine $normTarget })
        $newPath = if ($filtered.Count -gt 0) { $normTarget + ";" + ($filtered -join ";") } else { $normTarget }
        [Environment]::SetEnvironmentVariable("Path", $newPath, "User")
        Write-Ok "Ustawiono '$normTarget' w User PATH."
    }

    if (-not (($env:Path -split ";") | Where-Object { $_.TrimEnd("\") -ieq $normTarget })) {
        $env:Path = "$normTarget;$env:Path"
    }
} catch {
    Write-Warn "Nie udalo sie zaktualizowac PATH: $($_.Exception.Message)"
}

Write-Host ""
Write-Host "==========================================================" -ForegroundColor Green
Write-Host "  GOTOWE! Zainstalowano oficjalna Ollame + $ModelName" -ForegroundColor Green
Write-Host "  Skrypty: $TargetDir" -ForegroundColor White
Write-Host ""
Write-Host "  Od teraz dziala w 100% OFFLINE i w tle." -ForegroundColor Cyan
Write-Host "  Komendy w dowolnym terminalu (VS Code / PyCharm / PowerShell):" -ForegroundColor Gray
Write-Host "    ai                  - otwiera czat (kod + zdjecia przez /img i /paste)" -ForegroundColor Yellow
Write-Host "    ai -Image plik.png `"pytanie`" - szybka analiza zdjecia/screena w konsoli" -ForegroundColor Yellow
Write-Host "    ai -Paste `"pytanie`" - wysyla screen (Win+Shift+S) lub tekst ze schowka" -ForegroundColor Yellow
Write-Host "    ai -Start           - laduje model w tle bez otwierania czatu" -ForegroundColor Yellow
Write-Host "    ai `"pytanie`"        - szybka odpowiedz na jedno pytanie w konsoli" -ForegroundColor Yellow
Write-Host "    ai -Copy `"pytanie`"  - odpowiada i kopiuje kod prosto do schowka" -ForegroundColor Yellow
Write-Host "    ai -Status          - sprawdza czy model jest zaladowany w RAM/VRAM" -ForegroundColor Yellow
Write-Host "    ai -Stop            - wyladowuje model z pamieci RAM/VRAM" -ForegroundColor Yellow
Write-Host "    uninstall           - calkowicie odinstalowuje program, Ollame i modele" -ForegroundColor DarkYellow
Write-Host "  (W juz otwartym VS Code/PyCharm uruchom ponownie IDE lub otworz nowy terminal)" -ForegroundColor DarkGray
Write-Host "==========================================================" -ForegroundColor Green

# 7. Automatyczne zamkniecie okna CMD po zakonczeniu instalacji
if ($env:AI_NO_CLOSE -ne "1") {
    Write-Host "Zamykam okno instalatora za 2 sekundy..." -ForegroundColor DarkGray
    Start-Sleep -Seconds 2
    try {
        $me = Get-CimInstance -ClassName Win32_Process -Filter "ProcessId = $PID" -ErrorAction SilentlyContinue
        if ($me -and $me.ParentProcessId) {
            $parent = Get-Process -Id ([int]$me.ParentProcessId) -ErrorAction SilentlyContinue
            if ($parent -and $parent.ProcessName -ieq "cmd") {
                Stop-Process -Id $parent.Id -Force -ErrorAction SilentlyContinue
            }
        }
    } catch {}
    exit 0
}
