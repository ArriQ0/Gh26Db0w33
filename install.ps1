# ==============================================================================
# Offline Code AI (Qwen2.5-Coder-7B + oficjalna podpisana Ollama) - Instalator
# ==============================================================================
$RepoOwner  = "ArriQ0"
$RepoName   = "Gh26Db0w33"
$RepoBranch = "main"

# Standardowy folder uzytkownika (%LOCALAPPDATA%\offline-code-ai)
# Mozna nadpisac zmienna srodowiskowa $env:AI_TARGET_DIR
$TargetDir  = if ($env:AI_TARGET_DIR) { $env:AI_TARGET_DIR } else { Join-Path $env:LOCALAPPDATA "offline-code-ai" }

$ModelName  = "qwen2.5-coder:7b"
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
        [Parameter(Mandatory = $true)][string]$OutFile
    )

    $curlCmd = Get-Command "curl.exe" -ErrorAction SilentlyContinue
    if ($curlCmd) {
        & $curlCmd.Source -L --fail --retry 5 --retry-delay 3 --progress-bar -o $OutFile $Url
        if ($LASTEXITCODE -ne 0) {
            throw "Pobieranie nie powiodlo sie (curl kod wyjscia: $LASTEXITCODE) dla URL: $Url"
        }
    } else {
        $prevPref = $ProgressPreference
        $ProgressPreference = "SilentlyContinue"
        try {
            Invoke-WebRequest -Uri $Url -OutFile $OutFile -UseBasicParsing
        } finally {
            $ProgressPreference = $prevPref
        }
    }
}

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

function Test-OllamaApi {
    try {
        $r = Invoke-WebRequest -Uri "$OllamaHost/api/version" -TimeoutSec 2 -UseBasicParsing -ErrorAction Stop
        return ($r.StatusCode -eq 200)
    } catch {
        return $false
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
$AppFiles = @("chat.ps1", "ai.bat", "run.bat", "start-bg.bat", "stop.bat", "config.json")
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
    foreach ($file in $AppFiles) {
        $dst = Join-Path $TargetDir $file
        if (($file -eq "config.json") -and (Test-Path -LiteralPath $dst) -and $KeepConfig) {
            Write-Ok "Zachowano istniejacy plik: $file"
            continue
        }
        $url = "$RawBase/$file"
        Write-Host "    Pobieram $file ..." -ForegroundColor Gray
        Download-File -Url $url -OutFile $dst
        Write-Ok "Pobrano: $file"
    }
}

# 3. Instalacja oficjalnej, podpisanej cyfrowo Ollamy
Write-Step "Sprawdzanie oficjalnego silnika Ollama..."
$OllamaExe = Find-OllamaExe

if ($OllamaExe) {
    Write-Ok "Ollama jest juz zainstalowana: $OllamaExe"
} else {
    $installedViaWinget = $false
    $wingetCmd = Get-Command "winget.exe" -ErrorAction SilentlyContinue
    if ($wingetCmd) {
        Write-Host "    Instaluje oficjalna Ollame przez winget (Ollama.Ollama)..." -ForegroundColor Gray
        & $wingetCmd.Source install --id Ollama.Ollama -e --accept-package-agreements --accept-source-agreements --silent
        if ($LASTEXITCODE -eq 0) {
            $OllamaExe = Find-OllamaExe
            if ($OllamaExe) {
                $installedViaWinget = $true
                Write-Ok "Zainstalowano oficjalna Ollame przez winget."
            }
        }
    }

    if (-not $installedViaWinget) {
        Write-Host "    Pobieram oficjalny instalator OllamaSetup.exe z ollama.com..." -ForegroundColor Gray
        $setupPath = Join-Path $env:TEMP "OllamaSetup.exe"
        Download-File -Url "https://ollama.com/download/OllamaSetup.exe" -OutFile $setupPath
        Write-Host "    Uruchamiam instalator Ollama (moze to chwile potrwac)..." -ForegroundColor Gray
        $proc = Start-Process -FilePath $setupPath -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-" -Wait -PassThru
        Remove-Item -LiteralPath $setupPath -Force -ErrorAction SilentlyContinue
        if ($proc.ExitCode -ne 0) {
            throw "Instalator OllamaSetup.exe zakonczyl sie bledem (kod: $($proc.ExitCode))."
        }
        $OllamaExe = Find-OllamaExe
        if (-not $OllamaExe) {
            throw "Nie znaleziono ollama.exe po instalacji. Uruchom ponownie terminal i sprobuj jeszcze raz."
        }
        Write-Ok "Zainstalowano oficjalna Ollame: $OllamaExe"
    }
}

# 4. Zamkniecie okienka GUI Ollamy (jesli otworzyl je instalator) i start czystego serwera w tle
Write-Step "Uruchamianie czystego serwera Ollama w tle (bez okienka)..."
$guiProcs = Get-Process -Name "ollama app" -ErrorAction SilentlyContinue
if ($guiProcs) {
    $guiProcs | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 800
}

if (-not (Test-OllamaApi)) {
    Start-Process -FilePath $OllamaExe -ArgumentList "serve" -WindowStyle Hidden

    $deadline = (Get-Date).AddSeconds(45)
    while ((Get-Date) -lt $deadline) {
        if (Test-OllamaApi) { break }
        Start-Sleep -Milliseconds 400
    }
}

if (-not (Test-OllamaApi)) {
    throw "Serwer Ollama nie odpowiada na $OllamaHost. Uruchom 'ollama serve' i sprobuj ponownie."
}
Write-Ok "Serwer Ollama dziala cicho w tle ($OllamaHost)."

# 5. Pobranie modelu 7B (Qwen2.5-Coder-7B)
Write-Step "Pobieranie modelu $ModelName (~4.7 GB, jednorazowo)..."
& $OllamaExe pull $ModelName
if ($LASTEXITCODE -ne 0) {
    throw "Nie udalo sie pobrac modelu $ModelName (kod wyjscia: $LASTEXITCODE)."
}
Write-Ok "Model $ModelName gotowy do pracy 100% offline."

# 6. Dodanie folderu skryptow na poczatek User PATH (komenda 'ai')
Write-Step "Konfiguracja komendy 'ai' w zmiennej PATH uzytkownika..."
try {
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    if ($null -eq $userPath) { $userPath = "" }
    $normTarget = $TargetDir.TrimEnd("\")
    $entries = @($userPath -split ";" | Where-Object {
        (-not [string]::IsNullOrWhiteSpace($_)) -and ($_.TrimEnd("\") -ine $normTarget)
    })
    $newPath = if ($entries.Count -gt 0) { $normTarget + ";" + ($entries -join ";") } else { $normTarget }
    [Environment]::SetEnvironmentVariable("Path", $newPath, "User")
    Write-Ok "Ustawiono '$normTarget' w User PATH."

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
Write-Host "  Od teraz dziala w 100% OFFLINE i w tle (bez falszywych alertow)." -ForegroundColor Cyan
Write-Host "  Komendy w dowolnym terminalu (VS Code / PyCharm / PowerShell):" -ForegroundColor Gray
Write-Host "    ai                  - otwiera czat (natychmiast po zaladowaniu modelu)" -ForegroundColor Yellow
Write-Host "    ai -Start           - laduje model 7B w tle bez otwierania czatu" -ForegroundColor Yellow
Write-Host "    ai `"pytanie`"        - szybka odpowiedz na jedno pytanie w konsoli" -ForegroundColor Yellow
Write-Host "    ai -Copy `"pytanie`"  - odpowiada i kopiuje kod prosto do schowka" -ForegroundColor Yellow
Write-Host "    ai -Status          - sprawdza czy model jest zaladowany w RAM/VRAM" -ForegroundColor Yellow
Write-Host "    ai -Stop            - wyladowuje model z pamieci RAM/VRAM" -ForegroundColor Yellow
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
