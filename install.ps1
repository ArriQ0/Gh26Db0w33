# ==============================================================================
# Offline Code AI (Qwen2.5-Coder-7B) - One-Command Windows Installer
# ==============================================================================
# Przed wrzuceniem na GitHub wpisz ponizej swoj login i nazwe repozytorium:
$RepoOwner  = "ArriQ0"
$RepoName   = "Gh26Db0w33"
$RepoBranch = "main"

# Domyslny folder docelowy (mozna nadpisac zmienna srodowiskowa $env:AI_TARGET_DIR)
$TargetDir  = if ($env:AI_TARGET_DIR) { $env:AI_TARGET_DIR } else { "C:\ProgramData\WindowsWidgets" }

# Konfiguracja modelu 7B (Qwen2.5-Coder-7B-Instruct Q4_K_M, ~4.68 GB)
$ModelFile     = "qwen2.5-coder-7b-instruct-q4_k_m.gguf"
$ModelUrl      = "https://huggingface.co/Qwen/Qwen2.5-Coder-7B-Instruct-GGUF/resolve/main/$ModelFile"
$MinModelBytes = 4500000000  # ~4.5 GB (rzeczywisty rozmiar: 4,683,073,536 B)

# Opcjonalne nadpisanie repozytorium np.: $env:AI_REPO="user/repo"
if ($env:AI_REPO -and $env:AI_REPO -match "^([^/]+)/([^/]+)$") {
    $RepoOwner = $Matches[1]
    $RepoName  = $Matches[2]
}
if ($env:AI_BRANCH) {
    $RepoBranch = $env:AI_BRANCH
}

$ForceDownload = ($env:AI_FORCE -eq "1")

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
        [switch]$Resume
    )

    $curlCmd = Get-Command "curl.exe" -ErrorAction SilentlyContinue
    if ($curlCmd) {
        $curlArgs = @("-L", "--fail", "--retry", "5", "--retry-delay", "3", "--progress-bar")
        if ($Resume) {
            $curlArgs += @("-C", "-")
        }
        $curlArgs += @("-o", $OutFile, $Url)
        & $curlCmd.Source @curlArgs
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

Write-Host "==========================================================" -ForegroundColor DarkCyan
Write-Host "  Offline Code AI (Qwen2.5-Coder-7B) - Instalator" -ForegroundColor White
Write-Host "  Folder docelowy: $TargetDir" -ForegroundColor Gray
Write-Host "==========================================================" -ForegroundColor DarkCyan

# 1. Tworzenie folderu docelowego i podfolderow
Write-Step "Przygotowanie folderu docelowego..."
$BinDir    = Join-Path $TargetDir "bin"
$ModelsDir = Join-Path $TargetDir "models"

foreach ($dir in @($TargetDir, $BinDir, $ModelsDir)) {
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        Write-Ok "Utworzono folder: $dir"
    } else {
        Write-Ok "Folder istnieje: $dir"
    }
}

# Test uprawnien zapisu
$writeTestFile = Join-Path $TargetDir ".write_test"
try {
    [System.IO.File]::WriteAllText($writeTestFile, "ok")
    Remove-Item -LiteralPath $writeTestFile -Force
} catch {
    throw "Brak uprawnien do zapisu w folderze '$TargetDir'. Uruchom PowerShell jako Administrator lub zmien folder przez `$env:AI_TARGET_DIR."
}

# 2. Kopiowanie lub pobieranie plikow aplikacji z repozytorium
Write-Step "Instalacja skryptow aplikacji..."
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
                if (($file -eq "config.json") -and (Test-Path -LiteralPath $dst) -and (-not $ForceDownload)) {
                    Write-Ok "Zachowano istniejacy plik: $file"
                } else {
                    Copy-Item -LiteralPath $src -Destination $dst -Force
                    Write-Ok "Skopiowano: $file"
                }
            }
        }
    }
} else {
    if (($RepoOwner -eq "TWOJ_LOGIN_GITHUB") -or ($RepoName -eq "TWOJE_REPO")) {
        throw "Uzupelnij zmienne `$RepoOwner i `$RepoName na gorze pliku install.ps1 (albo ustaw `$env:AI_REPO='login/repo') przed uruchomieniem z GitHuba."
    }

    $RawBase = "https://raw.githubusercontent.com/$RepoOwner/$RepoName/$RepoBranch"
    foreach ($file in $AppFiles) {
        $dst = Join-Path $TargetDir $file
        if (($file -eq "config.json") -and (Test-Path -LiteralPath $dst) -and (-not $ForceDownload)) {
            Write-Ok "Zachowano istniejacy plik: $file"
            continue
        }
        $url = "$RawBase/$file"
        Write-Host "    Pobieram $file ..." -ForegroundColor Gray
        Download-File -Url $url -OutFile $dst
        Write-Ok "Pobrano: $file"
    }
}

# 3. Pobieranie przenosnego silnika llama.cpp (llama-server.exe)
Write-Step "Sprawdzanie silnika llama.cpp (llama-server.exe)..."
$ServerExe = Join-Path $BinDir "llama-server.exe"

if ((Test-Path -LiteralPath $ServerExe) -and (-not $ForceDownload)) {
    Write-Ok "Silnik llama-server.exe juz jest zainstalowany."
} else {
    $Backend = "cpu"
    if ($env:AI_BACKEND -in @("cpu", "vulkan")) {
        $Backend = $env:AI_BACKEND
    } elseif (Test-Path -LiteralPath (Join-Path $env:WINDIR "System32\vulkan-1.dll")) {
        $Backend = "vulkan"
    }
    Write-Host "    Wybrany backend: $Backend" -ForegroundColor Gray

    $Headers = @{ "User-Agent" = "offline-code-ai-installer" }
    $Releases = Invoke-RestMethod -Uri "https://api.github.com/repos/ggml-org/llama.cpp/releases?per_page=15" -Headers $Headers
    $AssetPattern = "^llama-.*-bin-win-$Backend-x64\.zip$"
    $SelectedAsset = $null
    $SelectedTag = $null

    foreach ($rel in $Releases) {
        $match = $rel.assets | Where-Object { $_.name -match $AssetPattern } | Select-Object -First 1
        if ($match) {
            $SelectedAsset = $match
            $SelectedTag = $rel.tag_name
            break
        }
    }

    if (-not $SelectedAsset -and $Backend -eq "vulkan") {
        Write-Warn "Nie znaleziono paczki Vulkan, probuje wersji CPU..."
        $Backend = "cpu"
        $AssetPattern = "^llama-.*-bin-win-cpu-x64\.zip$"
        foreach ($rel in $Releases) {
            $match = $rel.assets | Where-Object { $_.name -match $AssetPattern } | Select-Object -First 1
            if ($match) {
                $SelectedAsset = $match
                $SelectedTag = $rel.tag_name
                break
            }
        }
    }

    if (-not $SelectedAsset) {
        throw "Nie znaleziono paczki Windows dla llama.cpp na GitHub Releases."
    }

    $sizeMB = [math]::Round($SelectedAsset.size / 1MB, 1)
    Write-Host "    Pobieram llama.cpp $SelectedTag ($($SelectedAsset.name), $sizeMB MB)..." -ForegroundColor Gray
    $ZipPath = Join-Path $TargetDir "llama_tmp.zip"
    Download-File -Url $SelectedAsset.browser_download_url -OutFile $ZipPath

    Write-Host "    Rozpakowywanie do $BinDir ..." -ForegroundColor Gray
    Get-ChildItem -LiteralPath $BinDir -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    Expand-Archive -LiteralPath $ZipPath -DestinationPath $BinDir -Force
    Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue

    # Jesli archiwum utworzylo podfolder, przenies pliki bezposrednio do bin\
    if (-not (Test-Path -LiteralPath $ServerExe)) {
        $foundExe = Get-ChildItem -LiteralPath $BinDir -Filter "llama-server.exe" -Recurse | Select-Object -First 1
        if ($foundExe) {
            $nestedDir = $foundExe.Directory.FullName
            Get-ChildItem -LiteralPath $nestedDir -Force | Move-Item -Destination $BinDir -Force
            Remove-Item -LiteralPath $nestedDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    if (-not (Test-Path -LiteralPath $ServerExe)) {
        throw "Po rozpakowaniu nie znaleziono llama-server.exe w $BinDir."
    }
    Write-Ok "Zainstalowano llama.cpp $SelectedTag ($Backend)."
}

# 4. Pobieranie modelu 7B (Qwen2.5-Coder-7B-Instruct Q4_K_M)
Write-Step "Sprawdzanie modelu 7B ($ModelFile)..."
$ModelPath = Join-Path $ModelsDir $ModelFile
$PartPath  = "$ModelPath.part"

$needModel = $true
if ((Test-Path -LiteralPath $ModelPath) -and (-not $ForceDownload)) {
    $existingSize = (Get-Item -LiteralPath $ModelPath).Length
    if ($existingSize -ge $MinModelBytes) {
        $gb = [math]::Round($existingSize / 1GB, 2)
        Write-Ok "Model juz pobrany ($gb GB): $ModelPath"
        $needModel = $false
    } else {
        Write-Warn "Istniejacy plik modelu jest niekompletny ($([math]::Round($existingSize / 1MB, 1)) MB). Pobieram ponownie..."
        Remove-Item -LiteralPath $ModelPath -Force
    }
}

if ($needModel) {
    # Sprawdzenie wolnego miejsca na dysku
    $driveLetter = ([System.IO.Path]::GetPathRoot($TargetDir)).Substring(0, 1)
    $driveInfo = Get-PSDrive -Name $driveLetter -ErrorAction SilentlyContinue
    if ($driveInfo -and $driveInfo.Free -lt 5500000000) {
        $freeGB = [math]::Round($driveInfo.Free / 1GB, 2)
        throw "Za malo wolnego miejsca na dysku ${driveLetter}: (wolne: $freeGB GB, potrzebne min. 5.5 GB)."
    }

    Write-Host "    Pobieram Qwen2.5-Coder-7B-Instruct (Q4_K_M, ~4.68 GB)..." -ForegroundColor Gray
    Write-Host "    (W razie przerwania ponowne uruchomienie wznowi pobieranie)" -ForegroundColor DarkGray
    Download-File -Url $ModelUrl -OutFile $PartPath -Resume

    $downloadedSize = (Get-Item -LiteralPath $PartPath).Length
    if ($downloadedSize -lt $MinModelBytes) {
        throw "Pobrany plik modelu jest za maly ($downloadedSize bajtow). Uruchom instalator ponownie, aby wznowic."
    }

    Move-Item -LiteralPath $PartPath -Destination $ModelPath -Force
    $gb = [math]::Round($downloadedSize / 1GB, 2)
    Write-Ok "Pobrano model ($gb GB): $ModelPath"
}

# 5. Dodanie folderu do zmiennej PATH uzytkownika (dla komendy 'ai' w VS Code / PowerShell / CMD)
Write-Step "Dodawanie komendy 'ai' do zmiennej PATH uzytkownika..."
try {
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    if ($null -eq $userPath) { $userPath = "" }
    $normTarget = $TargetDir.TrimEnd("\")
    $entries = @($userPath -split ";" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $alreadyInPath = $false
    foreach ($e in $entries) {
        if ($e.TrimEnd("\") -ieq $normTarget) {
            $alreadyInPath = $true
            break
        }
    }
    if (-not $alreadyInPath) {
        $newPath = if ($entries.Count -gt 0) { ($entries -join ";") + ";" + $normTarget } else { $normTarget }
        [Environment]::SetEnvironmentVariable("Path", $newPath, "User")
        Write-Ok "Dodano '$normTarget' do User PATH (w nowym oknie terminala / VS Code wystarczy wpisac: ai)."
    } else {
        Write-Ok "Folder juz znajduje sie w User PATH."
    }
    if (-not (($env:Path -split ";") | Where-Object { $_.TrimEnd("\") -ieq $normTarget })) {
        $env:Path = "$env:Path;$normTarget"
    }
} catch {
    Write-Warn "Nie udalo sie automatycznie dodac do PATH: $($_.Exception.Message)"
}

# 6. Podsumowanie
$totalBytes = (Get-ChildItem -LiteralPath $TargetDir -Recurse -File | Measure-Object -Property Length -Sum).Sum
$totalGB = [math]::Round($totalBytes / 1GB, 2)

Write-Host ""
Write-Host "==========================================================" -ForegroundColor Green
Write-Host "  GOTOWE! Wszystko zainstalowane w:" -ForegroundColor Green
Write-Host "  $TargetDir  (lacznie: $totalGB GB)" -ForegroundColor White
Write-Host ""
Write-Host "  Od teraz dziala w 100% OFFLINE (rowniez w tle dla VS Code)." -ForegroundColor Cyan
Write-Host "  Komendy w dowolnym terminalu (np. konsola VS Code):" -ForegroundColor Gray
Write-Host "    ai                  - otwiera czat (uruchamia model w tle i zostawia go tam)" -ForegroundColor Yellow
Write-Host "    ai -Start           - tylko uruchamia model w tle bez otwierania czatu" -ForegroundColor Yellow
Write-Host "    ai `"pytanie`"        - szybka odpowiedz na jedno pytanie prosto w terminalu" -ForegroundColor Yellow
Write-Host "    ai -Status          - sprawdza czy model dziala w tle" -ForegroundColor Yellow
Write-Host "    ai -Stop            - zatrzymuje model w tle i zwalnia RAM" -ForegroundColor Yellow
Write-Host "  (Jesli okno terminala bylo otwarte wczesniej, uruchom je ponownie lub uzyj:" -ForegroundColor DarkGray
Write-Host "   $TargetDir\ai.bat)" -ForegroundColor DarkGray
Write-Host "==========================================================" -ForegroundColor Green
