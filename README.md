# Offline Code AI (Qwen2.5-Coder-7B)

Lekki, przenośny asystent AI do kodu działający w konsoli Windows w **100% offline** (bez konieczności instalowania Pythona ani Ollamy).

Całość instaluje się w jednym folderze **`C:\ProgramData\WindowsWidgets`** (folder tworzony jest automatycznie, jeśli nie istnieje):
- **Model:** `Qwen2.5-Coder-7B-Instruct` (`Q4_K_M`, ~4,68 GB)
- **Silnik:** przenośne `llama.cpp` (`llama-server.exe`, ~25–39 MB, auto-detekcja GPU Vulkan lub CPU)
- **Klient:** czysty PowerShell (`chat.ps1` + `run.bat`) — streaming na żywo, kolorowanie bloków kodu i szybkie kopiowanie do schowka (`/copy`).

> **Dlaczego na GitHuba trafiają tylko skrypty (~15 KB)?**  
> GitHub blokuje pliki powyżej 100 MB, więc nie wrzucasz tam samego pliku modelu (4,68 GB). Instalator `install.ps1` pobiera automatycznie skrypty z Twojego repozytorium, oficjalną binarkę `llama.cpp` z GitHub Releases oraz model 7B bezpośrednio z Hugging Face. Po zakończeniu instalacji internet nie jest już potrzebny.

---

## 1. Jak wrzucić projekt na GitHub (jednorazowo)

1. Otwórz plik `install.ps1` i na samej górze wpisz swój login oraz nazwę repozytorium:
   ```powershell
   $RepoOwner  = "ArriQ0"
   $RepoName   = "Gh26Db0w33"
   $RepoBranch = "main"
   ```
2. Utwórz nowe **publiczne** repozytorium na GitHubie i wrzuć do niego pliki projektu (`install.ps1`, `chat.ps1`, `run.bat`, `config.json`, `.gitignore`, `README.md`):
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

Otwórz **PowerShell** i wklej jedną komendę (podmień login i nazwę repo):

```powershell
irm https://raw.githubusercontent.com/ArriQ0/Gh26Db0w33/main/install.ps1 | iex
```

Skrypt automatycznie:
1. Sprawdzi, czy istnieje `C:\ProgramData\WindowsWidgets` (jeśli nie — utworzy go wraz z `bin\` i `models\`).
2. Pobierze `chat.ps1`, `run.bat` i `config.json`.
3. Pobierze najnowszą przenośną wersję `llama.cpp` (Vulkan dla kart GPU lub CPU).
4. Pobierze model `qwen2.5-coder-7b-instruct-q4_k_m.gguf` (~4,68 GB) z obsługą wznawiania w razie przerwania.

### Opcjonalne ustawienia przed uruchomieniem jednej komendy
- Wymuszenie wersji wyłącznie na CPU (np. na komputerze bez dedykowanej karty):
  ```powershell
  $env:AI_BACKEND="cpu"; irm https://raw.githubusercontent.com/ArriQ0/Gh26Db0w33/main/install.ps1 | iex
  ```
- Inny folder docelowy:
  ```powershell
  $env:AI_TARGET_DIR="D:\MojAI"; irm https://raw.githubusercontent.com/ArriQ0/Gh26Db0w33/main/install.ps1 | iex
  ```
- Instalacja lokalna (jeśli sklonowałeś repo Gitem):
  ```powershell
  powershell -ExecutionPolicy Bypass -File .\install.ps1
  ```

---

## 3. Uruchomienie (100% offline)

Po instalacji nie potrzebujesz już internetu. Uruchom w konsoli:

```cmd
C:\ProgramData\WindowsWidgets\run.bat
```

Jeśli chcesz wymusić tryb samego CPU (bez GPU):

```cmd
C:\ProgramData\WindowsWidgets\run.bat -CpuOnly
```

---

## 4. Komendy w konsoli (kopiowanie i praca z kodem)

Zwykłe zaznaczanie tekstu myszką w konsoli działa normalnie, a dodatkowo masz szybkie komendy:

| Komenda | Działanie |
|---|---|
| `/copy` lub `/c` | Kopiuje **ostatni blok kodu** z odpowiedzi AI prosto do schowka (czysty kod, bez ` ``` `) |
| `/copy 1`, `/copy 2` | Kopiuje konkretny (N-ty) blok kodu z ostatniej odpowiedzi |
| `/copy all` lub `/ca` | Kopiuje **całą** ostatnią odpowiedź do schowka |
| `/paste [pytanie]` lub `/p` | Wkleja kod ze schowka i wysyła go razem z pytaniem (np. `/p znajdź błąd`) |
| `/file plik.py [pytanie]` lub `/f` | Wczytuje lokalny plik z kodem i wysyła go z pytaniem |
| `/m` | Tryb wieloliniowy — wklejasz wiele linii kodu i kończysz linią `/end` |
| `/clear` | Czyści historię rozmowy |
| `/help` | Wyświetla listę komend |
| `/exit` lub `/q` | Zamyka czat i zatrzymuje lokalny proces modelu |

---

## 5. Konfiguracja (`config.json`)

W pliku `C:\ProgramData\WindowsWidgets\config.json` możesz zmienić m.in.:
- `ctx_size` — długość pamięci kontekstu (domyślnie `8192`; na mocniejszym sprzęcie możesz zwiększyć do `16384` lub `32768`),
- `gpu_layers` — `"auto"` (domyślnie) lub `"0"` (tylko CPU),
- `temperature` — `0.2` (niska wartość = bardziej precyzyjny i powtarzalny kod),
- `system_prompt` — instrukcja zachowania modelu.
