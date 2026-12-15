# ==============================================================================
# Offline Code AI - Czysty deinstalator (Ollama + modele + skrypty + PATH)
# ==============================================================================
param(
    [switch]$Force
)

$ErrorActionPreference = "Continue"
$BaseDir = $PSScriptRoot.TrimEnd("\")

Write-Host "==========================================================" -ForegroundColor DarkYellow
Write-Host "  Offline Code AI - Odinstalowanie" -ForegroundColor White
Write-Host "  Folder skryptow: $BaseDir" -ForegroundColor Gray
Write-Host "==========================================================" -ForegroundColor DarkYellow
Write-Host ""
Write-Host "Zostana usuniete:" -ForegroundColor Yellow
Write-Host "  1. Procesy i oficjalna instalacja Ollama (%LOCALAPPDATA%\Programs\Ollama)" -ForegroundColor Gray
Write-Host "  2. Pobrane modele i dane Ollamy (%USERPROFILE%\.ollama, %LOCALAPPDATA%\Ollama)" -ForegroundColor Gray
Write-Host "  3. Wpis z User PATH dla: $BaseDir" -ForegroundColor Gray
Write-Host "  4. Folder skryptow: $BaseDir" -ForegroundColor Gray
Write-Host ""

if (-not $Force) {
    $ans = Read-Host "Czy na pewno chcesz calkowicie odinstalowac? [T/N]"
    if ($ans -notmatch '^(t|tak|y|yes)$') {
        Write-Host "[i] Anulowano odinstalowanie." -ForegroundColor DarkGray
        exit 0
    }
}

function Write-Step($msg) {
    Write-Host "`n==> $msg" -ForegroundColor Cyan
}

function Write-Ok($msg) {
    Write-Host "    [OK] $msg" -ForegroundColor Green
}

# 1. Zatrzymanie procesow Ollamy
Write-Step "Zatrzymywanie procesow Ollama..."
foreach ($procName in @("ollama app", "ollama")) {
    $procs = Get-Process -Name $procName -ErrorAction SilentlyContinue
    if ($procs) {
        $procs | Stop-Process -Force -ErrorAction SilentlyContinue
        Write-Ok "Zatrzymano proces: $procName"
    }
}
Start-Sleep -Milliseconds 800

# 2. Oficjalny deinstalator Ollamy
Write-Step "Odinstalowywanie oficjalnej Ollamy..."
$ollamaDir = Join-Path $env:LOCALAPPDATA "Programs\Ollama"
$uninsExe  = Join-Path $ollamaDir "unins000.exe"

if (Test-Path -LiteralPath $uninsExe) {
    $p = Start-Process -FilePath $uninsExe -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART" -PassThru
    $spinChars = @("|", "/", "-", "\")
    $idx = 0
    while (-not $p.HasExited) {
        $ch = $spinChars[$idx % $spinChars.Length]
        $idx++
        Write-Host "`r    [$ch] Odinstalowywanie Ollama...   " -NoNewline -ForegroundColor Gray
        Start-Sleep -Milliseconds 300
    }
    Write-Host "`r                                       `r" -NoNewline
    Write-Ok "Uruchomiono oficjalny deinstalator Ollamy."
} else {
    Write-Ok "Oficjalny deinstalator Ollamy nie zostal znaleziony (pomijam)."
}

# 3. Usuniecie folderow z modelami i pozostalosciami Ollamy
Write-Step "Usuwanie pobranych modeli i danych Ollamy..."
$ollamaDataDirs = @(
    (Join-Path $env:USERPROFILE ".ollama"),
    (Join-Path $env:LOCALAPPDATA "Ollama"),
    $ollamaDir
)

foreach ($dir in $ollamaDataDirs) {
    if (Test-Path -LiteralPath $dir) {
        try {
            Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction Stop
            Write-Ok "Usunieto: $dir"
        } catch {
            Write-Host "    [!] Nie udalo sie w pelni usunac '$dir': $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }
}

# 4. Usuniecie folderu skryptow ze zmiennej PATH uzytkownika
Write-Step "Czyszczenie zmiennej PATH uzytkownika..."
try {
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    if (-not [string]::IsNullOrWhiteSpace($userPath)) {
        $entries = @($userPath -split ";" | Where-Object {
            (-not [string]::IsNullOrWhiteSpace($_)) -and
            ($_.TrimEnd("\") -ine $BaseDir) -and
            ($_.TrimEnd("\") -ine $ollamaDir)
        })
        $newPath = $entries -join ";"
        if ($newPath -ne $userPath) {
            [Environment]::SetEnvironmentVariable("Path", $newPath, "User")
            Write-Ok "Usunieto wpis z User PATH."
        } else {
            Write-Ok "User PATH nie wymagal zmian."
        }
    }
} catch {
    Write-Host "    [!] Nie udalo sie zaktualizowac User PATH: $($_.Exception.Message)" -ForegroundColor Yellow
}

# 5. Usuniecie samego folderu skryptow po wyjsciu ze skryptu
Write-Step "Usuwanie folderu skryptow..."
$isDevRepo = (Test-Path -LiteralPath (Join-Path $BaseDir ".git")) -or ($BaseDir -like "*\scratch\offline-code-ai")
if ($isDevRepo) {
    Write-Host "    [!] Wykryto folder repozytorium deweloperskiego ($BaseDir) - pomijam samousuniecie zrodel." -ForegroundColor Yellow
} elseif (Test-Path -LiteralPath $BaseDir) {
    # Przenies katalog roboczy na %TEMP%, aby nie blokowac usuwanego folderu
    Set-Location -LiteralPath $env:TEMP
    $cleanupCmd = "/c ping 127.0.0.1 -n 3 >nul & rmdir /s /q `"$BaseDir`""
    Start-Process -FilePath "cmd.exe" -ArgumentList $cleanupCmd -WindowStyle Hidden
    Write-Ok "Zaplanowano usuniecie folderu: $BaseDir"
}

Write-Host ""
Write-Host "==========================================================" -ForegroundColor Green
Write-Host "  GOTOWE! Offline Code AI i Ollama zostaly odinstalowane." -ForegroundColor Green
Write-Host "==========================================================" -ForegroundColor Green
Start-Sleep -Seconds 2
exit 0
