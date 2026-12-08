# Offline Code AI (Qwen2.5-Coder-7B + oficjalna Ollama)

Asystent AI do kodu działający w konsoli Windows (PowerShell, CMD, **VS Code**, **PyCharm**) w **100% offline**.

- **Silnik:** oficjalna, podpisana cyfrowo **Ollama** uruchamiana w trybie bezokienkowym (`ollama serve` w tle — bez wyskakującego okna desktopowego i bez fałszywych alarmów antywirusa).
- **Model:** `qwen2.5-coder:7b` (~4,7 GB, pobierany jednorazowo) — skonfigurowany tak, aby **zawsze generował czysty kod bez komentarzy**.
- **Skrypty konsolowe:** instalowane w standardowym folderze użytkownika **`%LOCALAPPDATA%\offline-code-ai`** — automatyczne sklejanie wieloliniowego wklejania (`Ctrl+V`), streaming na żywo, kolorowanie bloków kodu i szybkie kopiowanie do schowka (`/copy`).

---

## 1. Instalacja na dowolnym komputerze (jedna komenda)

Działa **zarówno w PowerShellu, jak i w CMD** (po zakończeniu okno CMD zamknie się automatycznie):

```cmd
powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/ArriQ0/Gh26Db0w33/main/install.ps1 | iex"
```

Skrypt automatycznie:
1. Tworzy folder `%LOCALAPPDATA%\offline-code-ai` i pobiera skrypty z `ArriQ0/Gh26Db0w33`.
2. Instaluje oficjalną, podpisaną Ollamę (`winget` lub `OllamaSetup.exe` z `ollama.com`, jeśli nie jest jeszcze zainstalowana).
3. Zamyka okienko desktopowe Ollamy (jeśli otworzył je instalator), uruchamia czysty serwer `ollama serve` w tle i pobiera model `qwen2.5-coder:7b`.
4. Dodaje folder skryptów do zmiennej `PATH` użytkownika (komenda `ai`) i automatycznie zamyka okno CMD.

Po zakończeniu instalacji internet nie jest już potrzebny.

---

## 2. Używanie w tle w VS Code / PyCharm / terminalu (100% offline)

Po instalacji (w już otwartym IDE zrestartuj IDE raz, żeby złapało nowy `PATH`) wpisujesz w dowolnym terminalu po prostu **`ai`**:

| Komenda w terminalu | Działanie |
|---|---|
| `ai` | Otwiera czat (utrzymuje model w pamięci w tle przez `30m` — kolejne `ai` startuje natychmiast) |
| `ai -Start` *(lub `start-bg.bat`)* | Wstępnie ładuje model 7B do pamięci w tle bez otwierania czatu |
| `ai "jak odwrócić listę w Pythonie"` | Szybka jednorazowa odpowiedź prosto w konsoli |
| `ai -Copy "napisz quicksort w C++"` | Szybka odpowiedź + automatyczne skopiowanie kodu do schowka |
| `ai -Status` | Pokazuje wersję Ollamy oraz użycie RAM/VRAM przez załadowany model |
| `ai -Stop` *(lub `stop.bat`)* | Natychmiast wyładowuje model 7B z RAM/VRAM |
| `ai -CpuOnly` | Wymusza generowanie na samym CPU |

---

## 3. Komendy wewnątrz czatu

Zwykłe zaznaczanie tekstu myszką oraz **wklejanie wielu linii naraz (`Ctrl+V`)** działają automatycznie (wszystkie wklejone linie łączą się w jedno zapytanie). Dodatkowo masz szybkie komendy:

| Komenda | Działanie |
|---|---|
| `/copy` lub `/c` | Kopiuje **ostatni blok kodu** z odpowiedzi AI prosto do schowka (czysty kod, bez ` ``` `) |
| `/copy 1`, `/copy 2` | Kopiuje konkretny (N-ty) blok kodu z ostatniej odpowiedzi |
| `/copy all` lub `/ca` | Kopiuje **całą** ostatnią odpowiedź do schowka |
| `/paste [pytanie]` lub `/p` | Wkleja kod ze schowka i wysyła go razem z pytaniem (np. `/p znajdź błąd`) |
| `/file plik.py [pytanie]` lub `/f` | Wczytuje lokalny plik z Twojego projektu i wysyła go z pytaniem |
| `/m` | Tryb wieloliniowy — wklejasz wiele linii kodu i kończysz linią `/end` |
| `/clear` | Czyści historię rozmowy |
| `/help` | Wyświetla listę komend |
| `/exit` lub `/q` | Zamyka czat (model zostaje w pamięci w tle zgodnie z `keep_alive`) |
| `/stop` | Zamyka czat **i natychmiast wyładowuje model** z RAM/VRAM |

---

## 4. Konfiguracja (`config.json`)

W pliku `%LOCALAPPDATA%\offline-code-ai\config.json` możesz zmienić m.in.:
- `model` — np. `qwen2.5-coder:7b` lub większy `qwen2.5-coder:14b`,
- `keep_alive` — ile czasu model ma zostać w pamięci po zamknięciu czatu (domyślnie `"30m"`, albo `"-1"` żeby trzymał go cały czas do ręcznego `ai -Stop`),
- `ctx_size` — okno kontekstu (domyślnie `8192`),
- `temperature` — `0.2` (niska wartość = precyzyjny kod).
