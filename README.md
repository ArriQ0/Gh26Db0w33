# Offline Code AI (`qwen3-vl:8b` + oficjalna Ollama)

Asystent AI do kodu i obrazów działający w konsoli Windows (PowerShell, CMD, **VS Code**, **PyCharm**) w **100% offline**.

- **Silnik:** oficjalna, podpisana cyfrowo **Ollama** uruchamiana w trybie bezokienkowym (`ollama serve` w tle — bez wyskakującego okna desktopowego i bez fałszywych alarmów antywirusa).
- **Model:** `qwen3-vl:8b` (~6,2 GB, pobierany jednorazowo) — model multimodalny (kod, wiedza ogólna, zdjęcia, zrzuty ekranu, diagramy) skonfigurowany tak, aby **zawsze generował czysty kod bez komentarzy**.
- **Skrypty konsolowe:** instalowane w standardowym folderze użytkownika **`%LOCALAPPDATA%\offline-cd`** — obsługa zdjęć i screenów (`Win + Shift + S` → `/paste` lub `/img`), automatyczne sklejanie wieloliniowego wklejania (`Ctrl+V`), streaming na żywo, kolorowanie bloków kodu i szybkie kopiowanie do schowka (`/copy`).

---

## 1. Instalacja na dowolnym komputerze (jedna komenda)

Działa **zarówno w PowerShellu, jak i w CMD** (po zakończeniu okno CMD zamknie się automatycznie):

```cmd
powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/ArriQ0/Gh26Db0w33/main/install.ps1 | iex"
```

Skrypt automatycznie:
1. Tworzy folder `%LOCALAPPDATA%\offline-cd` i pobiera skrypty z `ArriQ0/Gh26Db0w33`.
2. Pobiera bezpośrednio oficjalną, podpisaną paczkę przenośną `ollama-windows-amd64.zip` (~1,65 GB, bez ciężkiej aplikacji desktopowej) z GitHub Releases i błyskawicznie ją rozpakowuje wbudowanym `tar.exe` (kilkanaście sekund zamiast wielominutowego instalatora `OllamaSetup.exe`).
3. Zamyka okienko desktopowe Ollamy (jeśli otworzył je instalator), uruchamia czysty serwer `ollama serve` w tle, pobiera model `qwen3-vl:8b` (~6,2 GB) i automatycznie usuwa starsze modele tekstowe (`qwen2.5-coder:7b` / `q3_K_M`), jeśli były wcześniej pobrane.
4. Dodaje folder skryptów do zmiennej `PATH` użytkownika (komenda `ai`) i automatycznie zamyka okno CMD.

Po zakończeniu instalacji internet nie jest już potrzebny.

---

## 2. Używanie w tle w VS Code / PyCharm / terminalu (100% offline)

Po instalacji (w już otwartym IDE zrestartuj IDE raz, żeby złapało nowy `PATH`) wpisujesz w dowolnym terminalu po prostu **`ai`**:

| Komenda w terminalu | Działanie |
|---|---|
| `ai` | Otwiera czat (utrzymuje model w pamięci w tle przez `30m` — kolejne `ai` startuje natychmiast) |
| `ai -Image blad.png "napraw kod"` | Szybka jednorazowa analiza obrazu/screena z pliku |
| `ai -Paste "co tu jest źle?"` | Wysyła zrzut ekranu (`Win + Shift + S`) lub kod ze schowka w trybie jednorazowym |
| `ai -Start` *(lub `start-bg.bat`)* | Wstępnie ładuje model do pamięci w tle bez otwierania czatu |
| `ai "jak odwrócić listę w Pythonie"` | Szybka jednorazowa odpowiedź prosto w konsoli |
| `ai -Copy "napisz quicksort w C++"` | Szybka odpowiedź + automatyczne skopiowanie kodu do schowka |
| `ai -Status` | Pokazuje wersję Ollamy oraz użycie RAM/VRAM przez załadowany model |
| `ai -Stop` *(lub `stop.bat`)* | Natychmiast wyładowuje model z RAM/VRAM |
| `ai -CpuOnly` | Wymusza generowanie na samym CPU |

---

## 3. Komendy wewnątrz czatu (kod i zdjęcia)

- Zwykłe zaznaczanie tekstu myszką oraz **wklejanie wielu linii naraz (`Ctrl+V`)** działają automatycznie (wszystkie wklejone linie łączą się w jedno zapytanie).
- **Wysyłanie zrzutów ekranu:** naciśnij **`Win + Shift + S`**, wytnij fragment ekranu, a następnie w czacie wpisz po prostu `/paste napraw to` lub `/img co tu jest?` (działa też skopiowanie pliku `.png`/`.jpg` przez `Ctrl+C` w Eksploratorze Windows).
- Wszystko wpisane w jednej linii zaczynające się od `/` (z wyjątkiem `//` i `/*`) jest traktowane jako komenda i **nigdy nie zostaje przypadkowo wysłane do AI**:
  - drobne literówki w bezpiecznych komendach poprawiają się same (np. `/copa` → `/copy`, `/imgg` → `/img`, `/patse` → `/paste`, `/flie` → `/file`, `/hlp` → `/help`),
  - literówki w komendach czyszczących/zamykających (np. `/clera`, `/exot`, `/stpo`) oraz nieznane komendy są blokowane z podpowiedzią,
  - jeśli celowo chcesz wysłać do AI pojedynczą linię zaczynającą się od `/`, poprzedź ją ukośnikiem `\/` (np. `\/etc/hosts`).

| Komenda | Działanie |
|---|---|
| `/img plik.png [pytanie]` lub `/i` | Wysyła obraz z dysku (`.png`, `.jpg`, `.jpeg`, `.bmp`, `.gif`, `.webp`) lub zrzut ekranu ze schowka (`Win + Shift + S`) |
| `/paste [pytanie]` lub `/p` | Automatycznie wykrywa czy w schowku jest **screen/obraz** czy **tekst/kod** i wysyła z pytaniem |
| `/copy` lub `/c` | Kopiuje **ostatni blok kodu** z odpowiedzi AI prosto do schowka (czysty kod, bez ` ``` `) |
| `/copy 1`, `/copy 2` | Kopiuje konkretny (N-ty) blok kodu z ostatniej odpowiedzi |
| `/copy all` lub `/ca` | Kopiuje **całą** ostatnią odpowiedź do schowka |
| `/file plik.py [pytanie]` lub `/f` | Wczytuje lokalny plik z Twojego projektu i wysyła go z pytaniem |
| `/m` | Tryb wieloliniowy — wklejasz wiele linii kodu i kończysz linią `/end` |
| `/clear` | Czyści historię rozmowy |
| `/help` | Wyświetla listę komend |
| `/exit` lub `/q` | Zamyka czat (model zostaje w pamięci w tle zgodnie z `keep_alive`) |
| `/stop` | Zamyka czat **i natychmiast wyładowuje model** z RAM/VRAM |

---

## 4. Konfiguracja (`config.json`)

W pliku `%LOCALAPPDATA%\offline-cd\config.json` możesz zmienić m.in.:
- `model` — domyślnie `qwen3-vl:8b` (~6,2 GB); na słabszym laptopie możesz ustawić lżejszy `qwen3-vl:4b` (~3,3 GB),
- `max_image_dim` — maks. rozdzielczość dłuższego boku wysyłanego zdjęcia (domyślnie `1600` px — ostrzy tekst na screenach i przyspiesza analizę),
- `keep_alive` — ile czasu model ma zostać w pamięci po zamknięciu czatu (domyślnie `"30m"`, albo `"-1"` do ręcznego `ai -Stop`),
- `ctx_size` — okno kontekstu (domyślnie `8192`),
- `temperature` — `0.2` (niska wartość = precyzyjny kod).

---

## 5. Ścieżki instalacji i pełne odinstalowanie

Program instaluje się w standardowych katalogach użytkownika:
- **Skrypty i konfiguracja:** `%LOCALAPPDATA%\offline-cd`
- **Silnik Ollama:** `%LOCALAPPDATA%\Programs\Ollama` (oraz dane/logi w `%LOCALAPPDATA%\Ollama`)
- **Pobrane modele AI:** `%USERPROFILE%\.ollama`

Aby wszystko czysto usunąć (zatrzymać Ollamę, uruchomić jej oficjalny deinstalator, skasować pobrane modele, usunąć wpis z `PATH` oraz usunąć folder skryptów), kliknij dwukrotnie **`uninstall.bat`** w folderze `%LOCALAPPDATA%\offline-cd` albo wpisz w konsoli:

```cmd
uninstall
```

*(Z parametrem `uninstall -Force` pomija pytanie o potwierdzenie.)*
