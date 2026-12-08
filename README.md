# Offline Code AI (Qwen2.5-Coder-7B)

Lekki, przenośny asystent AI do kodu działający w konsoli Windows (w tym w terminalu **VS Code**) w **100% offline** — bez konieczności instalowania Pythona ani Ollamy.

Całość instaluje się w jednym folderze **`C:\ProgramData\WindowsWidgets`** (folder tworzony jest automatycznie, jeśli nie istnieje):
- **Model:** `Qwen2.5-Coder-7B-Instruct` (`Q4_K_M`, ~4,68 GB)
- **Silnik:** przenośne `llama.cpp` (`llama-server.exe`, ~25–39 MB, auto-detekcja GPU Vulkan lub CPU) działające **w tle**
- **Klient:** czysty PowerShell (`chat.ps1` + `ai.bat`) — natychmiastowe podłączanie do serwera w tle, streaming na żywo, kolorowanie bloków kodu i szybkie kopiowanie do schowka (`/copy`).

> **Dlaczego na GitHuba trafiają tylko skrypty (~45 KB)?**  
> GitHub blokuje pliki powyżej 100 MB, więc nie wrzucasz tam samego pliku modelu (4,68 GB). Instalator `install.ps1` pobiera automatycznie skrypty z Twojego repozytorium, oficjalną binarkę `llama.cpp` z GitHub Releases oraz model 7B bezpośrednio z Hugging Face. Po zakończeniu instalacji internet nie jest już potrzebny.

---

## 1. Jak wrzucić projekt na GitHub (jednorazowo)

Wrzuć wszystkie pliki projektu (`install.ps1`, `chat.ps1`, `ai.bat`, `run.bat`, `start-bg.bat`, `stop.bat`, `config.json`, `.gitignore`, `README.md`) do publicznego repozytorium `ArriQ0/Gh26Db0w33`:

```powershell
git init
git add .
git commit -m "Initial offline code AI setup"
git branch -M main
git remote add origin https://github.com/ArriQ0/Gh26Db0w33.git
git push -u origin main
```

---

## 2. Instalacja na dowolnym komputerze (jedna komenda)

Otwórz **PowerShell** i wklej:

```powershell
irm https://raw.githubusercontent.com/ArriQ0/Gh26Db0w33/main/install.ps1 | iex
```

Skrypt automatycznie:
1. Sprawdzi, czy istnieje `C:\ProgramData\WindowsWidgets` (jeśli nie — utworzy go wraz z `bin\` i `models\`).
2. Pobierze skrypty i konfigurację z repozytorium.
3. Pobierze najnowszą przenośną wersję `llama.cpp` (Vulkan dla kart GPU lub CPU).
4. Pobierze model `qwen2.5-coder-7b-instruct-q4_k_m.gguf` (~4,68 GB) z obsługą wznawiania w razie przerwania.
5. Doda `C:\ProgramData\WindowsWidgets` do `PATH` użytkownika, żeby w terminalu (np. VS Code) działała krótka komenda `ai`.

### Opcjonalne ustawienia przed uruchomieniem jednej komendy
- Wymuszenie wersji wyłącznie na CPU:
  ```powershell
  $env:AI_BACKEND="cpu"; irm https://raw.githubusercontent.com/ArriQ0/Gh26Db0w33/main/install.ps1 | iex
  ```
- Inny folder docelowy:
  ```powershell
  $env:AI_TARGET_DIR="D:\MojAI"; irm https://raw.githubusercontent.com/ArriQ0/Gh26Db0w33/main/install.ps1 | iex
  ```

---

## 3. Praca w tle i używanie w konsoli VS Code (100% offline)

Po instalacji otwórz dowolny terminal (np. wbudowany terminal w **VS Code** `` Ctrl+` ``) i używaj krótkiej komendy **`ai`**:

| Komenda w terminalu | Działanie |
|---|---|
| `ai` | Otwiera czat; jeśli serwer nie działa — uruchamia model 7B w tle; jeśli już działa — **łączy się natychmiast** (<0,1 s) |
| `ai -Start` (lub `start-bg.bat`) | Tylko uruchamia model w tle (bez otwierania czatu) |
| `ai "jak odwrócić listę w Pythonie"` | Szybka jednorazowa odpowiedź prosto w terminalu VS Code |
| `ai -Copy "napisz quicksort w C++"` | Szybka odpowiedź + automatyczne skopiowanie kodu do schowka |
| `ai -Status` | Sprawdza, czy model działa w tle (PID, port, użyty RAM) |
| `ai -Stop` (lub `stop.bat`) | Wyłącza model w tle i zwalnia ~5 GB RAM/VRAM |
| `ai -CpuOnly` | Wymusza uruchomienie w trybie samego CPU |

Gdy zamkniesz czat przez `/exit` albo zamkniesz panel terminala w VS Code, **model nadal zostaje w tle**, więc przy kolejnym `ai` odpowiada od razu bez ponownego ładowania.

*(Jeśli VS Code był otwarty jeszcze przed instalacją, otwórz w nim nowy terminal albo uruchom bezpośrednio `C:\ProgramData\WindowsWidgets\ai.bat`.)*

---

## 4. Komendy wewnątrz czatu (kopiowanie i praca z kodem)

Zwykłe zaznaczanie tekstu myszką w konsoli działa normalnie, a dodatkowo masz szybkie komendy:

| Komenda | Działanie |
|---|---|
| `/copy` lub `/c` | Kopiuje **ostatni blok kodu** z odpowiedzi AI prosto do schowka (czysty kod, bez ` ``` `) |
| `/copy 1`, `/copy 2` | Kopiuje konkretny (N-ty) blok kodu z ostatniej odpowiedzi |
| `/copy all` lub `/ca` | Kopiuje **całą** ostatnią odpowiedź do schowka |
| `/paste [pytanie]` lub `/p` | Wkleja kod ze schowka i wysyła go razem z pytaniem (np. `/p znajdź błąd`) |
| `/file plik.py [pytanie]` lub `/f` | Wczytuje lokalny plik z Twojego projektu (np. z folderu otwartego w VS Code) i wysyła go z pytaniem |
| `/m` | Tryb wieloliniowy — wklejasz wiele linii kodu i kończysz linią `/end` |
| `/clear` | Czyści historię rozmowy |
| `/help` | Wyświetla listę komend |
| `/exit` lub `/q` | Zamyka czat (**model zostaje w tle**) |
| `/stop` | Zamyka czat **i zatrzymuje model w tle** (zwalnia RAM/VRAM) |

---

## 5. Konfiguracja (`config.json`)

W pliku `C:\ProgramData\WindowsWidgets\config.json` możesz zmienić m.in.:
- `ctx_size` — długość pamięci kontekstu (domyślnie `8192`; na mocniejszym sprzęcie możesz zwiększyć do `16384` lub `32768`),
- `gpu_layers` — `"auto"` (domyślnie) lub `"0"` (tylko CPU),
- `temperature` — `0.2` (niska wartość = bardziej precyzyjny i powtarzalny kod),
- `system_prompt` — instrukcja zachowania modelu.
