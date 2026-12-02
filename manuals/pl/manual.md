# Instrukcja obsługi LayerPeek

*Dla LayerPeek 1.1 w systemach Windows 10/11 i macOS (Apple Silicon); Linux (x64) od pierwszego wydania, które go obejmie.* · [Inne języki](../README.md)

LayerPeek pilnuje Twoich drukarek 3D Prusa przez sieć lokalną i pokazuje ich stan w obszarze powiadomień systemu
Windows lub na pasku menu macOS. Nie ma okna głównego: wszystko zaczyna się od menu ikony. Ta instrukcja opisuje oba
systemy; tam, gdzie Windows i macOS się różnią, tekst o tym wspomina albo pokazuje oba warianty.

W **Linuksie** ikona znajduje się w zasobniku systemowym panelu (KDE Plasma albo GNOME z rozszerzeniem AppIndicator).
Tam, gdzie Linux się różni, tekst o tym mówi; instalacja i jego szczególne cechy są w [2.3 Linux](#23-linux).

> [!NOTE]
> LayerPeek to niezależny projekt społeczności, a nie oficjalny produkt firmy Prusa Research.

## Spis treści

1. [Czego potrzebujesz](#1-czego-potrzebujesz)
2. [Instalacja](#2-instalacja)
3. [Pierwsze kroki](#3-pierwsze-kroki)
4. [Ikona i jej menu](#4-ikona-i-jej-menu)
5. [Okno kamery](#5-okno-kamery)
6. [Widżety](#6-widżety)
7. [Powiadomienia](#7-powiadomienia)
8. [Nagrywanie, dashcam i timelapse](#8-nagrywanie-dashcam-i-timelapse)
9. [Wykrywanie błędów wydruku (eksperymentalne)](#9-wykrywanie-błędów-wydruku-eksperymentalne)
10. [Diagnostyka](#10-diagnostyka)
11. [Przegląd ustawień](#11-przegląd-ustawień)
12. [Aktualizacje](#12-aktualizacje)
13. [Gdzie są przechowywane Twoje dane](#13-gdzie-są-przechowywane-twoje-dane)
14. [Zabezpieczenie dostępu do PrusaLink](#14-zabezpieczenie-dostępu-do-prusalink)
15. [Rozwiązywanie problemów](#15-rozwiązywanie-problemów)
16. [Odinstalowanie](#16-odinstalowanie)

## 1. Czego potrzebujesz

- **Drukarki Prusa z firmware Buddy 6.x i PrusaLink**: CORE One (przetestowana), MK4/MK4S, MK3.9/MK3.9S, MK3.5/MK3.5S,
  XL oraz MINI/MINI+. Original Prusa MK3/MK3S nie ma wbudowanego PrusaLink i nie jest obsługiwana.
- **Komputera w tej samej sieci lokalnej** co drukarka:
  - Windows 10 lub 11 (x64), Windows 11 (ARM64),
  - macOS 14 lub nowszy na Apple Silicon (M1 lub nowszy).
  - Linux (x64) z KDE Plasma 5.27 lub nowszym albo GNOME z rozszerzeniem AppIndicator: Ubuntu i Kubuntu 24.04
    i 26.04 LTS oraz najnowsze wydanie Ubuntu, Debian stable, Arch Linux i CachyOS. Inne dystrybucje, których
    środowisko wyświetla ikony w zasobniku (StatusNotifierItem), mogą działać, ale nie są przetestowane; Ubuntu 22.04
    i Fedora nie są obsługiwane.
- **Kamery (opcjonalnie):** dowolnej kamery ze strumieniem **RTSP H.264** dostępnym z Twojego komputera, na przykład
  kamery Prusa Buddy3D. Bez kamery nadal masz ikonę, powiadomienia i diagnostykę.

LayerPeek działa wyłącznie w sieci lokalnej. Nie korzysta z Prusa Connect ani z żadnej innej usługi w chmurze. Poza
domem możesz połączyć się z drukarkami przez VPN do swojej sieci domowej.

Na razie przetestowano tylko CORE One. Masz inny model? Wyślij krótki [raport zgodności drukarki](https://github.com/pfoltynek/LayerPeek/issues/new?template=printer_compatibility.yml) (formularz po angielsku); wystarczy jedna próba w systemie Windows lub macOS.

## 2. Instalacja

Pobierz najnowszą wersję ze strony [Releases](https://github.com/pfoltynek/LayerPeek/releases).

> [!IMPORTANT]
> Aktualizacje w ramach wersji 1.x zachowują Twoje ustawienia; pliki ustawień starszych wersji zawsze się wczytują.
> Kompilacje nie są podpisane przez Microsoft ani notaryzowane przez Apple. Dlatego system ostrzeże Cię przy pierwszym
> uruchomieniu; poniższe kroki pokazują, jak to obejść.

### 2.1 Windows

Do wyboru masz dwa pakiety:

| Pakiet | Co robi |
|---|---|
| **Instalator** `LayerPeek-X.Y.Z-win-x64-Setup.exe` / `LayerPeek-X.Y.Z-win-arm64-Setup.exe` (zalecany) | Instaluje LayerPeek tylko dla Twojego użytkownika, bez uprawnień administratora, do `%LOCALAPPDATA%\LayerPeek`, dodaje go do menu Start, uruchamia po zalogowaniu i potrafi się sam aktualizować. |
| **ZIP** `LayerPeek-X.Y.Z-win-x64.zip` / `LayerPeek-X.Y.Z-win-arm64.zip` | Rozpakuj go w dowolnym miejscu i uruchom `LayerPeek.exe`. Nie uruchamia się po zalogowaniu i nie aktualizuje się sam (zamiast tego otwiera stronę wydania). |

Każdy pakiet jest dostępny dla Windows na **x64** (`win-x64`, procesory Intel i AMD) i dla Windows na **ARM64**
(`win-arm64`, na przykład laptopy ze Snapdragonem). Który jest Ci potrzebny, pokazuje **Ustawienia → System →
Informacje** przy **Typ systemu**: *x64* oznacza pliki `win-x64`, *ARM* pliki `win-arm64`. Z zainstalowanej wersji x64
na wersję ARM64 przejdź ręcznie: odinstaluj wersję x64 (**Ustawienia → Aplikacje → Zainstalowane aplikacje → LayerPeek
→ Odinstaluj**), a potem zainstaluj wersję ARM64. Ustawienia i hasła zostają; instalacja nigdy sama nie zmienia
architektury.

Przy pierwszym uruchomieniu filtr Windows SmartScreen wyświetli komunikat **„System Windows ochronił ten komputer”**
z informacją *Nieznany wydawca*. Kliknij **Więcej informacji**, a następnie **Uruchom mimo to**.

### 2.2 macOS

| Pakiet | Co robi |
|---|---|
| **Obraz dysku** `LayerPeek-X.Y.Z-osx-arm64.dmg` (zalecany) | Otwórz go i przeciągnij **LayerPeek** do folderu **Aplikacje**. |
| **Archiwum** `LayerPeek-X.Y.Z-osx-arm64.tar.gz` | Zawiera `LayerPeek.app`; rozpakuj je i przenieś aplikację do folderu **Aplikacje**. |

Zawsze uruchamiaj LayerPeek z folderu **Aplikacje**, a nie bezpośrednio z obrazu dysku ani z folderu Pobrane: tylko
stamtąd może się otwierać podczas logowania i sam się aktualizować.

Przy pierwszym uruchomieniu Gatekeeper zablokuje aplikację (*„Apple nie może zweryfikować…”*):

1. Kliknij **Gotowe**.
2. Otwórz **Ustawienia systemowe → Prywatność i ochrona**, przewiń w dół i kliknij **Otwórz mimo to** obok komunikatu
   dotyczącego LayerPeek.
3. Potwierdź hasłem lub Touch ID i ponownie otwórz LayerPeek.

Zaawansowani użytkownicy mogą zamiast tego usunąć flagę kwarantanny w Terminalu:
`xattr -dr com.apple.quarantine /Applications/LayerPeek.app`.

LayerPeek mieszka wyłącznie na pasku menu. Nie ma ikony w Docku i nie pojawia się w przełączniku aplikacji (⌘⇥).

### 2.3 Linux

| Pakiet | Co robi |
|---|---|
| **AppImage** `LayerPeek-X.Y.Z-linux-x64.AppImage` | Jeden plik, w którym jest wszystko: bez instalacji i bez uprawnień administratora. Potrafi dodać się do menu aplikacji, uruchamiać się po zalogowaniu i sam się aktualizować. |

1. Zapisz plik we własnym folderze, na przykład `~/Applications` (utwórz go). Zostaw go tam: LayerPeek może sam się
   aktualizować tylko w folderze, w którym możesz zapisywać.
2. Zezwól na uruchamianie: w menedżerze plików otwórz **Właściwości** pliku i zezwól na uruchamianie go jako programu,
   albo w terminalu: `chmod +x ~/Applications/LayerPeek-*.AppImage`.
3. Uruchom go dwukrotnym kliknięciem lub z terminala.

Do uruchomienia AppImage potrzebuje FUSE, które zwykle jest zainstalowane. Jeśli się nie uruchamia i zgłasza brak FUSE,
zainstaluj pakiet `fuse3` (Ubuntu, Debian: `sudo apt install fuse3`; Arch, CachyOS: `sudo pacman -S fuse3`); starsze
`libfuse2` nie jest potrzebne. Bez FUSE uruchomi się też tak:
`~/Applications/LayerPeek-X.Y.Z-linux-x64.AppImage --appimage-extract-and-run`.

Przy pierwszym uruchomieniu okno **Skonfiguruj LayerPeek** proponuje **Dodaj do menu aplikacji (okna i powiadomienia
otrzymają też ikonę LayerPeek)** i **Uruchamiaj po zalogowaniu**, oba zaznaczone. **Zastosuj** ustawia to, co jest
zaznaczone, **Nie teraz** nic. Okno już się nie pojawi; oba można później zmienić na karcie **Start i aktualizacje**
w ustawieniach. Jeśli przeniesiesz AppImage do innego folderu, uruchom go stamtąd raz: pozycja w menu i uruchamianie po
zalogowaniu podążą za nim.

**Ikona w panelu.** KDE Plasma pokazuje ją w zasobniku systemowym; jeśli jest ukryta za strzałką, otwórz ustawienia
zasobnika (prawym przyciskiem na strzałce) i ustaw, aby LayerPeek był zawsze widoczny. GNOME pokazuje ikony w zasobniku
tylko z rozszerzeniem **AppIndicator**: w Ubuntu jest już włączone; w Debianie, Archu i CachyOS zainstaluj pakiet
`gnome-shell-extension-appindicator`, wyloguj się i zaloguj ponownie, a w aplikacji **Rozszerzenia** włącz
**AppIndicator and KStatusNotifierItem Support**. Bez zasobnika systemowego LayerPeek pokazuje okno **LayerPeek nie ma
ikony w zasobniku systemowym** z przyciskiem **Otwórz instrukcję** i kończy działanie.

**Wayland i X11.** LayerPeek domyślnie działa w Waylandzie (w sesji X11 w X11). W Waylandzie okna rozmieszcza
środowisko: monitor i pozycja okna kamery z ustawień nie są używane, a **Zawsze na wierzchu** nie działa (mały podgląd
zob. [5.2](#52-zawsze-na-wierzchu)). Jeśli okna nie zachowują się prawidłowo, włącz na karcie **Ogólne** opcję
**Używaj X11 (XWayland) zamiast Waylanda**; działa po ponownym uruchomieniu. Jeśli LayerPeek w ogóle nie uruchamia się
w Waylandzie, uruchom go raz z `--x11` (albo ze zmienną środowiskową `LAYERPEEK_X11=1`) i włącz tę opcję.

**Hasła.** LayerPeek zapisuje hasła w pęku kluczy Twojego środowiska (Secret Service: GNOME Keyring, KWallet albo
KeePassXC z włączoną integracją Secret Service). Gdy nie działa żaden pęk kluczy, ustawienia drukarki o tym informują:
hasło działa wtedy tylko do zamknięcia LayerPeek.

## 3. Pierwsze kroki

### 3.1 Włącz PrusaLink w drukarce

Na wyświetlaczu drukarki otwórz **Ustawienia → Sieć → PrusaLink** (*Settings → Network → PrusaLink*). Sprawdź, czy
PrusaLink jest włączony, i zanotuj:

- **adres IP** drukarki (lub jej nazwę hosta),
- **nazwę użytkownika** (domyślnie `maker`),
- **hasło**.

### 3.2 Dodaj drukarkę

1. Znajdź ikonę LayerPeek:
   - **Windows:** w obszarze powiadomień na prawym końcu paska zadań. Jeśli jej nie widzisz, kliknij strzałkę
     **`^`** (Pokaż ukryte ikony) i przeciągnij ikonę na pasek zadań, żeby była stale widoczna.
   - **macOS:** na pasku menu u góry ekranu.
2. Otwórz menu ikony (**Windows:** kliknij ikonę prawym przyciskiem myszy, **macOS:** kliknij ją) i wybierz
   **Dodaj drukarkę…**. Otworzy się okno **Ustawienia** na karcie **Drukarki**.
3. Wypełnij:
   - **Linux:** w zasobniku systemowym panelu (jeśli go brakuje, zob. [2.3](#23-linux)).
   - **Nazwa:** dowolna nazwa, np. `CORE One`.
   - **Adres:** adres IP lub nazwa hosta, np. `192.168.1.20` lub `http://prusa-mk4.local`.
   - **Nazwa użytkownika** i **Hasło:** wartości z drukarki.
4. Kliknij **Testuj połączenie**. Działające połączenie zgłosi kod modelu i wersję firmware.
5. Kliknij **Zapisz**.

<p align="center">
  <img src="../../docs/images/pl/settings-printers.png" alt="Ustawienia, karta Drukarki z trzema drukarkami" width="620">
</p>

Ikona od razu zaczyna pokazywać stan drukarki. Kolejne drukarki dodajesz tak samo: **Dodaj drukarkę** na karcie
**Drukarki**.

**macOS 15 i nowszy:** przy pierwszym połączeniu z drukarką lub kamerą system zapyta o dostęp do **sieci lokalnej**.
Kliknij **Pozwól**. Jeśli odmówiłeś, zajrzyj do rozdziału [Rozwiązywanie problemów](#15-rozwiązywanie-problemów).

Hasło jest przechowywane w **Menedżerze poświadczeń systemu Windows** lub w **pęku kluczy macOS**, nigdy w pliku
ustawień. Gdy później edytujesz drukarkę, pole hasła pokazuje **Bez zmian**; pozostaw je puste, aby zachować zapisane
hasło.

W Linuksie hasło trafia do pęku kluczy Twojego środowiska (Secret Service, zob. [2.3](#23-linux)).

**Ostrzeżenie pod adresem:** adres `http://`, który może być poza siecią lokalną (publiczny adres IP albo nazwa hosta
inna niż nazwa bez kropki lub z końcówką `.local`, `.lan` czy `.home.arpa`), pokazuje ostrzeżenie zamiast podpowiedzi.
PrusaLink loguje bez szyfrowania, więc hasło może zostać przechwycone po drodze. Zapisać adres i tak można. Lepiej użyj
`https://` przez odwrotne proxy albo VPN. Link **Więcej informacji** obok ostrzeżenia otwiera rozdział [Zabezpieczenie
dostępu do PrusaLink](#14-zabezpieczenie-dostępu-do-prusalink).

### 3.3 Dodaj kamerę (opcjonalnie)

1. W **Ustawienia → Drukarki** wybierz drukarkę i otwórz jej podkartę **Kamera**.
2. Włącz **Używaj kamery (pozycja „Pokaż kamerę” w menu obszaru powiadomień)**.
3. Wpisz **Adres strumienia RTSP**, np. `rtsp://192.168.1.21/live` dla kamery Buddy3D (domyślny port to 554).
   Nie wpisuj do adresu nazwy użytkownika ani hasła.
4. Kliknij **Testuj kamerę**. Działająca kamera pokaże obraz i swoją rozdzielczość.
5. Kliknij **Zapisz** i wybierz **Pokaż kamerę** w podmenu drukarki.

Tak jak adres drukarki, również adres kamery, który może być poza siecią lokalną, pokazuje ostrzeżenie: RTSP nie jest
szyfrowany, więc obraz z kamery może zostać przechwycony po drodze. Zapisać adres i tak można; lepiej użyj VPN. Ten sam
link obok otwiera rozdział [Zabezpieczenie dostępu do PrusaLink](#14-zabezpieczenie-dostępu-do-prusalink).

### 3.4 Obraz drukarki

Lista drukarek pokazuje obrazek każdej drukarki, wybrany automatycznie według modelu. Kliknij obrazek, aby wybrać inny
model, ogólną ilustrację lub własny obraz (PNG, JPG).

## 4. Ikona i jej menu

### 4.1 Co pokazuje ikona

Ikona pokazuje najważniejszy stan wszystkich Twoich drukarek:

| Stan | Znaczenie |
|---|---|
| **Gotowa** | drukarka jest bezczynna |
| **Drukuje** | ikona wypełnia się wraz z postępem wydruku |
| **Wstrzymano** | wydruk jest wstrzymany |
| **Zakończono** / **Zatrzymano** | wydruk się skończył |
| **Wymaga interwencji** | drukarka czeka na Ciebie (np. wymiana filamentu lub pytanie na wyświetlaczu) |
| **Błąd** | drukarka zgłasza błąd |
| **Offline** | nie można połączyć się z drukarką |
| **Nieprawidłowe dane logowania** | drukarka odrzuciła nazwę użytkownika lub hasło |

Najedź myszą na ikonę, aby zobaczyć szczegóły w podpowiedzi: postęp, pozostały czas i nazwę pliku. Gdy kamera drukarki
jest nagrywana, podpowiedź pokazuje **Trwa nagrywanie**.

### 4.2 Menu

- **Windows:** kliknij ikonę prawym przyciskiem myszy.
- **macOS:** kliknij ikonę na pasku menu.
- **Linux:** kliknij ikonę lewym lub prawym przyciskiem, zależnie od środowiska.

Menu zawiera:

- **Jedno podmenu dla każdej drukarki**, w nagłówku z nazwą drukarki, stanem i postępem, a w nim:
  - **Pokaż kamerę** / **Ukryj kamerę** oraz **Przenieś kamerę na wierzch**, gdy okno jest otwarte,
  - **Nagrywaj** / **Zatrzymaj nagrywanie**, **Odtwórz ostatnie nagranie**, **Otwórz folder z nagraniami**,
  - **Zapisz ostatnie 2 min** (gdy dashcam jest włączony, zob. [8.3](#83-dashcam-ostatnie-minuty)),
  - pozycje timelapse (eksperymentalne, zob. [8.4](#84-timelapse-eksperymentalny)),
  - **Otwórz PrusaLink**: otwiera interfejs webowy PrusaLink drukarki w przeglądarce, od razu zalogowany. Twoje hasło
    nigdy nie jest przekazywane przeglądarce.
- **Diagnostyka…** (zob. [10](#10-diagnostyka))
- **Ustawienia…**
- **Dostępna nowa wersja X.Y.Z** (tylko gdy jest dostępna aktualizacja, zob. [12](#12-aktualizacje))
- **Podręcznik użytkownika**: otwiera tę instrukcję
- **O programie**
- **Zakończ**

Zanim dodasz pierwszą drukarkę, menu zamiast podmenu drukarek oferuje **Dodaj drukarkę…**.

## 5. Okno kamery

<p align="center">
  <img src="../../docs/images/pl/camera-window.jpg" alt="Okno kamery podczas wydruku z widżetami stanu, nazwy wydruku, czasów i temperatur" width="860">
</p>

Otwórz je pozycją **Pokaż kamerę** w podmenu drukarki. Okno pokazuje obraz z kamery na żywo, a na nim
[widżety](#6-widżety). Przyciski w oknie pojawiają się, gdy najedziesz na nie myszą.

### 5.1 Trzy tryby

| Tryb | Jak przełączyć | Do czego służy |
|---|---|---|
| **Zwykłe okno** | przycisk w oknie lub dwukrotne kliknięcie w małym podglądzie | wygodne oglądanie, dowolny rozmiar, dowolny monitor |
| **Mały podgląd** | przycisk **Mały podgląd, zawsze na wierzchu** | małe okno, które przez cały dzień zostaje nad innymi oknami |
| **Pełny ekran** | **Windows, Linux:** F11 · **macOS:** ⌃⌘F · lub dwukrotne kliknięcie obrazu; **Esc** wraca | cały ekran |

Mały podgląd ma pod obrazem pasek informacji (postęp, pozostały czas, godzina zakończenia). Dwa przyciski rozwijają
kolejne wiersze: **nazwę wydruku** i **wykres temperatur**. To, co pokazuje pasek, ustawisz w podkarcie
**Okno kamery** drukarki (zob. [11.1](#111-drukarki)).

Aby oszczędzać procesor, mały podgląd domyślnie pokazuje najwyżej 15 klatek na sekundę, co małemu obrazowi wystarcza;
zwykłe okno i pełny ekran pokazują każdą klatkę kamery. Limit ustawisz na karcie **Kamera** w ustawieniach (zob.
[11.6](#116-kamera)).

W lewym górnym rogu obrazu mały podgląd pokazuje, ile klatek na sekundę rzeczywiście wyświetla, oraz ustawiony limit,
np. „14 / 15 kl./s” (przy profilu **Płynny** „24 kl./s, bez limitu”). Gdy przyciski okna potrzebują miejsca, etykieta
znika, dopóki przyciski znów się nie ukryją; wyłączysz ją na karcie **Kamera**.

Okno przestaje też pobierać klatki, gdy nikt go nie widzi: gdy jest zminimalizowane, przy zablokowanym komputerze lub
wyłączonym ekranie, w Windows także gdy okno jest na innym pulpicie wirtualnym (okno tylko zasłonięte innymi oknami
działa dalej), a w macOS gdy nie widać żadnej jego części, np. gdy inne okna zasłaniają je całkowicie lub jest na innym
biurku (po około dwóch sekundach). Chwilę po powrocie obraz wraca od następnej klatki kluczowej kamery. Nagrywanie,
dashcam, timelapse i wykrywanie błędów wydruku w tym czasie działają dalej.

<p align="center">
  <img src="../../docs/images/pl/camera-mini.jpg" alt="Mały podgląd z paskiem informacji, wierszem nazwy wydruku i wierszem wykresu temperatur" width="400">
</p>

### 5.2 Zawsze na wierzchu

Przycisk pinezki w oknie pokazuje, czy okno zostaje nad innymi oknami, i jednym kliknięciem to przełącza. Ta sama opcja
jest w menu kontekstowym okna (**Zawsze na wierzchu**).

**Linux w Waylandzie:** przycisk tam nie działa, decyduje środowisko. W **KDE Plasma** mały podgląd utrzyma na
wierzchu reguła okna (nazwy według angielskiego interfejsu):

1. W małym podglądzie naciśnij **Alt+F3** (menu okna) i wybierz **More Actions → Configure Special Window Settings…**.
   Reguła jest już ustawiona na klasę okna `LayerPeek.MiniPreview`, którą ma tylko mały podgląd.
2. Kliknij **Add Property…**, wybierz **Keep above other windows** (Plasma 5: **Keep above**), ustaw **Force** i **Yes**
   i potwierdź przyciskiem **OK** lub **Apply**.

W **GNOME** naciśnij w małym podglądzie **Alt+Spacja** i wybierz **Always on Top** (Zawsze na wierzchu); GNOME nie
zapamiętuje tego na następny raz. W X11 (także z opcją **Używaj X11 (XWayland) zamiast Waylanda**, zob.
[2.3](#23-linux)) przycisk działa jak w Windows.

### 5.3 Menu kontekstowe okna

Kliknij obraz prawym przyciskiem myszy (w macOS także z klawiszem Control), aby otworzyć **Edytuj układ**,
**Zawsze na wierzchu**, nagrywanie, dashcam i timelapse.

### 5.4 Gdy połączenie zostanie przerwane

Okno samo łączy się ponownie, gdy kamera lub Wi-Fi na chwilę zniknie; w tym czasie pokazuje **Łączenie z kamerą…** lub
**Brak sygnału**. Kolejna próba następuje po 5 sekundach; dopóki kamera jest nieosiągalna, przerwa podwaja się aż do
jednej minuty. Okno na bieżąco pokazuje, mniej więcej za ile nastąpi kolejna próba; otwarcie okna, przywrócenie go po
zminimalizowaniu lub kliknięcie **Testuj kamerę** w ustawieniach od razu ponawia połączenie. Gdy drukarka zostanie
wyłączona, okno się zamyka i otwiera ponownie w tym samym miejscu, gdy drukarka wróci. Możesz to wyłączyć
w **Ustawienia → Drukarki → Okno kamery** (**Zamknij, gdy drukarka się wyłączy, i otwórz ponownie po jej włączeniu**).
Okno zamknięte ręcznie pozostaje zamknięte.

## 6. Widżety

Widżety to karty nad obrazem z kamery. Każda drukarka ma własny zestaw i układ.

| Widżet | Pokazuje |
|---|---|
| **Stan** | nazwę drukarki, stan i postęp w procentach |
| **Czasy** | pozostały czas, kiedy wydruk się skończy, czas drukowania |
| **Temperatury** | dyszę i stół (aktualna / docelowa) z wykresem z ostatnich 60 minut |
| **Nazwa wydruku** | czytelną nazwę pliku z materiałem, wysokością warstwy i dyszą; większe rozmiary dodają podgląd G-code |
| **Stygnięcie** | po wydruku: jak bardzo ostygły dysza i stół i kiedy można bezpiecznie wyłączyć drukarkę |

Każdy widżet ma trzy rozmiary: **S**, **M** i **L**. Na przykładzie temperatur: S pokazuje wartości, M dodaje wykres,
L etykiety i zakres temperatur.

<p align="center">
  <img src="../../docs/images/pl/widget-sizes.jpg" alt="Widżet Temperatury w rozmiarach S, M i L" width="860">
</p>

### 6.1 Wybór widżetów

W **Ustawienia → Widżety** wybierz u góry drukarkę i zaznacz widżety, które chcesz. Zaznaczenie widżetu pokazuje jego
własne ustawienia, np. progi stygnięcia dyszy i stołu. **Użyj układu dla wszystkich drukarek** kopiuje układ do
pozostałych drukarek. **Krycie tła kart** sprawia, że tekst pozostaje czytelny na jasnym obrazie (dla wszystkich
drukarek).

<p align="center">
  <img src="../../docs/images/pl/settings-widgets.png" alt="Ustawienia, karta Widżety" width="620">
</p>

### 6.2 Rozmieszczanie widżetów w oknie kamery

Kliknij **Edytuj układ** w oknie kamery (lub **Edytuj układ w oknie kamery…** w **Ustawienia → Widżety**). W trybie
układu:

- **przeciągnij** widżet w jedno z sześciu miejsc (u góry i u dołu, po lewej, pośrodku i po prawej),
- kliknij widżet, aby otworzyć jego opcje: **Rozmiar** (Mały, Średni, Duży) i **Wyróżnij** (pokazuje kluczową wartość
  w kolorze akcentu),
- **Przywróć domyślne** przywraca domyślny układ, **Gotowe** go zapisuje.

Z klawiatury: **Spacja** podnosi widżet, **klawisze strzałek** go przesuwają, **Enter** otwiera jego opcje, a **Esc**
odrzuca zmiany. Jeśli okno jest za małe, najpierw je powiększ.

<p align="center">
  <img src="../../docs/images/pl/camera-layout-mode.jpg" alt="Tryb układu z opcjami rozmiaru widżetu Temperatury" width="860">
</p>

## 7. Powiadomienia

LayerPeek pokazuje natywne powiadomienia systemowe o tych zdarzeniach (każde można włączyć lub wyłączyć w
**Ustawienia → Ogólne**):

- rozpoczęcie, zakończenie, wstrzymanie, wznowienie i zatrzymanie wydruku,
- drukarka wymaga interwencji (także odrzucone hasło), błąd,
- drukarka przeszła w tryb offline lub znów jest online,
- **Pozostało N minut**, żebyś zdążył podejść do drukarki, gdy wydruk się kończy (**Powiadom, gdy do końca druku
  zostanie tyle minut**, 0 = wyłączone),
- **Drukarka ostygła**: dysza i stół mają temperaturę poniżej progów widżetu **Stygnięcie** i drukarkę można
  bezpiecznie wyłączyć.

**Dźwięk** może być wyłączony, włączony tylko dla ważnych powiadomień albo dla wszystkich powiadomień.
**Wyślij powiadomienie testowe** pokazuje przykładowe powiadomienie, dzięki czemu sprawdzisz, czy powiadomienia do
Ciebie docierają.

- **Windows:** jeśli powiadomienia dla LayerPeek są wyłączone w **Ustawienia → System → Powiadomienia**, ustawienia
  LayerPeek o tym informują i oferują **Otwórz ustawienia powiadomień**. Sprawdź też tryb **Nie przeszkadzać**.
- **macOS:** pierwsze powiadomienie poprosi o pozwolenie; kliknij **Pozwól**. Jeśli powiadomienia są wyłączone w
  **Ustawienia systemowe → Powiadomienia**, ustawienia LayerPeek oferują **Otwórz ustawienia powiadomień**. Sprawdź też
  **Tryb skupienia** (Focus).
- **Linux:** powiadomienia trafiają do usługi powiadomień środowiska. LayerPeek nie widzi, czy je tam wyłączono, więc
  jego ustawienia nie pokazują ostrzeżenia. Jeśli **Wyślij powiadomienie testowe** się nie powiedzie, nie działa żadna
  usługa powiadomień (minimalne środowisko może potrzebować np. `dunst` lub `mako`). Sprawdź też tryb **Nie
  przeszkadzać**.

Kliknięcie powiadomienia drukarki otwiera interfejs webowy PrusaLink tej drukarki. Alarm błędu wydruku otwiera okno
kamery, nieudane nagrywanie otwiera kartę **Nagrywanie** w ustawieniach, a zakończona konwersja timelapse otwiera folder
z nagraniami.

## 8. Nagrywanie, dashcam i timelapse

Wszystkie nagrania zostają na Twoim dysku. Domyślnie trafiają do folderu **Wideo** (Windows) lub **Filmy** (macOS),
do podfolderu `LayerPeek`, w osobnym podfolderze dla każdej drukarki, nazwanym według czasu i wydruku. Wideo jest
zapisywane jako MP4 bez ponownego kodowania, więc prawie nie obciąża procesora.

W Linuksie trafiają do Twojego folderu Wideo (folder XDG `VIDEOS`, zwykle `~/Videos`) w podfolderze `LayerPeek`.

<p align="center">
  <img src="../../docs/images/pl/camera-recording.jpg" alt="Górna część okna kamery ze wskaźnikami TL i REC" width="860">
</p>

Podczas nagrywania kamery okno kamery pokazuje czerwony wskaźnik **REC**, a podczas tworzenia timelapse bursztynowy
**TL**.

### 8.1 Nagrywanie ręczne

**Nagrywaj** / **Zatrzymaj nagrywanie** w podmenu drukarki lub przycisk nagrywania w oknie kamery.
**Odtwórz ostatnie nagranie** i **Otwórz folder z nagraniami** znajdziesz w podmenu drukarki.

### 8.2 Nagrywanie każdego wydruku

Włącz **Nagrywaj każdy wydruk** w podkarcie **Kamera** drukarki. Każdy wydruk jest nagrywany od początku do
minuty po jego zakończeniu, także bez otwartego okna kamery.

<p align="center">
  <img src="../../docs/images/pl/settings-camera.png" alt="Ustawienia, podkarta Kamera drukarki z automatycznym nagrywaniem, dashcamem i timelapse" width="620">
</p>

### 8.3 Dashcam: ostatnie minuty

Włącz **Zachowuj ostatnie minuty (dashcam)** w podkarcie **Kamera** drukarki. Podczas wydruku LayerPeek przechowuje
w pamięci ostatnie 2 minuty obrazu z kamery (ok. 8 MB na minutę i drukarkę); nic nie jest zapisywane na dysku, dopóki
nagranie nie zostanie zapisane. Ostatnie minuty wraz z 30 sekundami po zdarzeniu są zapisywane:

- automatycznie przy błędzie wydruku, gdy drukarka wymaga interwencji, gdy wydruk zostanie zatrzymany i gdy wykrywanie
  błędów wydruku podniesie alarm (każdą z tych opcji można wyłączyć na karcie **Nagrywanie**),
- ręcznie pozycją **Zapisz ostatnie 2 min** w podmenu drukarki lub w menu kontekstowym okna kamery.

Długość (1–10 minut) ustawisz na karcie **Nagrywanie**.

### 8.4 Timelapse (eksperymentalny)

Timelapse to krótki film z całego wydruku: domyślnie jedna klatka co 30 sekund, żadna podczas pauzy wydruku,
odtwarzany z prędkością 30 klatek na sekundę. Zapisuje się jako `…_timelapse.mp4` obok nagrań.

- **Ręcznie:** **Uruchom timelapse (eksperymentalny)** / **Zatrzymaj timelapse (eksperymentalny)** w podmenu drukarki
  lub przycisk stopera w oknie kamery. **Odtwórz ostatni timelapse** znajdziesz w podmenu.
- **Każdy wydruk:** **Twórz timelapse wydruków** w podkarcie **Kamera** drukarki.
- **Interwał:** na karcie **Nagrywanie**, 5–600 sekund, albo przełącz na **Co N-tą warstwę (szacunek)**: klatka, gdy
  zaczyna się nowa warstwa. PrusaLink nie zgłasza warstw, więc LayerPeek szacuje je na podstawie wysokości osi Z.
- **Utwórz timelapse z nagrania… (eksperymentalny)** tworzy timelapse z istniejącego nagrania LayerPeek.
- **Eksportuj timelapse do JPEG… (eksperymentalny)** zapisuje klatki timelapse jako ponumerowane pliki JPEG, np. do
  własnej obróbki wideo.

Obie konwersje pokazują postęp w pozycji menu, gdzie możesz je też anulować, a powiadomienie da Ci znać, gdy się
zakończą.

### 8.5 Folder i limit rozmiaru

Na karcie **Nagrywanie** możesz zmienić **Folder na nagrania** oraz **Limit rozmiaru wszystkich nagrań (GB)**
(domyślnie 50 GB). Po przekroczeniu limitu najstarsze nagrania są usuwane; gdy na dysku zostanie mniej niż 5 GB
wolnego miejsca, nagrywanie się zatrzymuje. Nieudane nagrywanie wyświetla powiadomienie.

<p align="center">
  <img src="../../docs/images/pl/settings-recording.png" alt="Ustawienia, karta Nagrywanie" width="620">
</p>

## 9. Wykrywanie błędów wydruku (eksperymentalne)

LayerPeek może obserwować wydruk przez kamerę i ostrzec Cię, gdy na stole coś pójdzie nie tak. Działa wyłącznie na
Twoim komputerze; obraz z kamery nigdy go nie opuszcza.

<p align="center">
  <img src="../../docs/images/pl/settings-detection.jpg" alt="Ustawienia, podkarta Wykrywanie z obszarem stołu nad obrazem z kamery" width="620">
</p>

### 9.1 Włączanie

Domyślnie jest wyłączone i trzeba je włączyć w dwóch miejscach:

1. **Szukaj błędów wydruku w obrazie z kamery** na karcie **Nagrywanie** (dla wszystkich drukarek),
2. **Pilnuj wydruków tej drukarki kamerą** w podkarcie **Wykrywanie** drukarki.

Drukarka musi mieć włączoną kamerę. Wykrywanie działa tylko podczas drukowania i przy włączonym oświetleniu komory,
także bez otwartego okna kamery.

### 9.2 Obszar stołu

**Obszar stołu** to część obrazu, która jest obserwowana. Przeciągnij myszą nowy prostokąt, przesuń go lub zmień jego
rozmiar, chwytając za róg, albo użyj klawiszy strzałek (Shift + strzałki zmieniają rozmiar). **Cały obraz** obserwuje
cały obraz, **Wczytaj obraz** pobiera nowy obraz z kamery, a w przypadku CORE One **Domyślny dla Core One** przywraca
jego ustawienie wstępne.

### 9.3 Detektory

- **Zmiana na stole** zauważa część, która zniknęła lub się przesunęła, oraz nowy materiał na stole (spaghetti,
  oderwana część). **Ciemny filament** pomaga przy czarnym lub bardzo ciemnym filamencie, kosztem większej liczby
  fałszywych alarmów.
- **Drukowanie w powietrzu** (domyślnie wyłączone, tylko dla drukarek, których stół podczas drukowania opuszcza się
  w dół: CORE One, CORE One L, XL) zauważa, że drukarka dalej drukuje, ale nic już nie przyrasta, np. gdy skończył się
  filament.

**Czułość** (0–100, domyślnie 50): wyższa oznacza więcej alarmów, także fałszywych; niższa oznacza mniej alarmów, ale
błąd może zostać przeoczony.

### 9.4 Alarm

Alarm to powiadomienie **Możliwy błąd wydruku – …** z obrazem z kamery. Kliknięcie go otwiera okno kamery. Przycisk
**Fałszywy alarm** zapisuje lokalny wpis do dostrajania; nic nie opuszcza Twojego komputera. Na karcie **Nagrywanie**
ustawisz, jak często alarm się powtarza, czy zapisywać obraz każdego alarmu i jak często sprawdzać kamerę
(2–5 sekund).

> [!WARNING]
> Wykrywanie nie ocenia jakości pierwszej warstwy, nie zauważa problemów przy dyszy ani wad wewnątrz części. Może
> przeoczyć błąd albo podnieść fałszywy alarm. Nie polegaj na nim jako jedynym zabezpieczeniu wydruku bez nadzoru.

## 10. Diagnostyka

**Diagnostyka…** w menu ikony (drukarkę wybierasz u góry okna) pokazuje model drukarki i firmware, aktualny stan,
temperatury dyszy i stołu (aktualną i docelową), wentylatory, prędkość druku, przepływ i wysokość Z oraz wykres
temperatur z ostatnich 30 minut, 2 godzin lub 24 godzin. Historia jest przechowywana tylko w pamięci i zaczyna się
w chwili uruchomienia LayerPeek.

<p align="center">
  <img src="../../docs/images/pl/diagnostics.png" alt="Okno Diagnostyka z historią temperatur" width="620">
</p>

## 11. Przegląd ustawień

Otwórz **Ustawienia…** z menu ikony. Zmiany obowiązują po kliknięciu **Zapisz**; **Anuluj** je odrzuca.

### 11.1 Drukarki

Lista drukarek z przyciskami **Dodaj drukarkę** i **Usuń**. Każda drukarka ma podkarty:

- **Drukarka:** nazwa, adres, nazwa użytkownika, hasło, **Testuj połączenie**.
- **Kamera:** adres RTSP, **Testuj kamerę**, automatyczne nagrywanie, dashcam i timelapse wydruków.
- **Okno kamery:** **Otwórz jako** (jak ostatnio, zwykłe okno, mały podgląd, pełny ekran), monitor, rozmiar,
  położenie i **Zawsze na wierzchu** dla zwykłego okna i małego podglądu, **Zapamiętaj ostatnią pozycję i rozmiar**,
  **Zamknij, gdy drukarka się wyłączy, i otwórz ponownie po jej włączeniu** oraz to, co pokazuje pasek informacji
  małego podglądu.
- **Wykrywanie:** wykrywanie błędów wydruku dla tej drukarki (zob. [9](#9-wykrywanie-błędów-wydruku-eksperymentalne)).

### 11.2 Widżety

Widżety każdej drukarki, ich ustawienia i krycie kart (zob. [6](#6-widżety)).

### 11.3 Nagrywanie

Folder i limit rozmiaru nagrań, dashcam, timelapse i wykrywanie błędów wydruku (zob.
[8](#8-nagrywanie-dashcam-i-timelapse) i [9](#9-wykrywanie-błędów-wydruku-eksperymentalne)). Funkcje eksperymentalne
mają oznaczenie **Eksperymentalne**.

### 11.4 Ogólne

- **Powiadomienia:** które zdarzenia, **Dźwięk**, przypomnienie o pozostałych minutach, **Wyślij powiadomienie
  testowe**.
- **Interwał odpytywania (sekundy):** jak często drukarki są pytane o swój stan.
- **Język:** **Język systemu** lub jeden z: English, Čeština, Slovenčina, Deutsch, Español, Français, Italiano, Polski.
  Zmienia tylko teksty; liczby, daty i godziny są zgodne z ustawieniami regionalnymi Twojego systemu.
- **Szczegółowe logi (Debug):** włączaj tylko wtedy, gdy ktoś Cię o to poprosi przy rozwiązywaniu problemu.
- **Używaj X11 (XWayland) zamiast Waylanda** (tylko Linux): zob. [2.3](#23-linux).

### 11.5 Start i aktualizacje

- **Windows:** **Uruchamiaj po zalogowaniu się do systemu Windows**. Domyślnie włączone; dostępne tylko w wersji
  zainstalowanej, nie w wersji ZIP.
- **macOS:** **Otwieraj podczas logowania**. Domyślnie wyłączone; dostępne tylko wtedy, gdy LayerPeek jest w folderze
  Aplikacje. Jeśli wyłączyłeś LayerPeek w **Ustawienia systemowe → Ogólne → Rzeczy i rozszerzenia otwierane podczas
  logowania**, tylko Ty możesz go tam ponownie włączyć; przycisk **Otwórz Ustawienia systemowe** zaprowadzi Cię we
  właściwe miejsce.
- **Linux:** **Uruchamiaj po zalogowaniu** i sekcja **Menu aplikacji** (**Dodaj do menu**, **Usuń z menu**). Oba
  działają tylko wtedy, gdy LayerPeek działa ze swojego pliku AppImage. Jest tu też **Odinstaluj…** (zob.
  [16](#16-odinstalowanie)).
- **Automatycznie sprawdzaj aktualizacje**, **Oferuj wersje wstępne** i **Sprawdź teraz** (zob. [12](#12-aktualizacje)).

### 11.6 Kamera

Ustawienia wszystkich kamer (kamerę każdej drukarki ustawisz w jej podkarcie **Kamera**, zob. [11.1](#111-drukarki)).

- **Liczba klatek małego podglądu:** ile klatek na sekundę pokazuje mały podgląd. **Oszczędny** (10 kl./s),
  **Zrównoważony** (15 kl./s, domyślnie) lub **Płynny** (każda klatka kamery); suwakiem ustawisz inny limit od 1 do
  30 kl./s (**Własny**). Mniej klatek to mniejsze obciążenie procesora i mniej kopiowanych danych; kamera jest nadal
  odczytywana w całości, więc nagrania, timelapse i wykrywanie błędów druku się nie zmieniają. Zwykłe okno i pełny ekran
  zawsze pokazują każdą klatkę. Zmiana obowiązuje dla otwartego małego podglądu po **Zapisz**.
- **Pokazuj liczbę klatek w małym podglądzie:** etykieta z rzeczywistą liczbą klatek i limitem w lewym górnym rogu
  obrazu małego podglądu; domyślnie włączona. Zmiana obowiązuje w otwartym małym podglądzie po **Zapisz**.
- **Dekodowanie sprzętowe:** **Automatycznie** (domyślnie) pozwala sprzętowi graficznemu dekodować wideo okna kamery
  i małego podglądu, gdy to możliwe, a w przeciwnym razie dekoduje je procesor; zmniejsza to obciążenie procesora.
  **Wyłączone** zawsze dekoduje procesorem: mniej pamięci i brak dekodera systemowego, ale większe obciążenie procesora.
  Wybierz **Wyłączone**, gdy obraz kamery jest uszkodzony lub czarny, po problemach ze sterownikiem grafiki albo aby
  oszczędzić pamięć. W systemie Windows na razie także **Automatycznie** dekoduje procesorem. Test kamery
  i wykrywanie błędów druku zawsze używają procesora. Zmiana obowiązuje po **Zapisz**; otwarte okno kamery przełącza się
  od następnej klatki kluczowej kamery (zwykle w ciągu kilku sekund), bez ponownego łączenia.
  W Linuksie także **Automatycznie** dekoduje na procesorze.

## 12. Aktualizacje

Krótko po uruchomieniu, a potem raz dziennie LayerPeek pyta GitHub, czy pojawiła się nowa wersja (możesz to wyłączyć).
Nowa wersja pojawi się jako **Dostępna nowa wersja X.Y.Z** w menu ikony i jednorazowo jako powiadomienie.

- **Windows, wersja zainstalowana:** pozycja menu pobiera aktualizację, zamyka LayerPeek i uruchamia nową wersję.
- **Windows, wersja ZIP:** pozycja menu otwiera stronę wydania; nowy plik ZIP pobierz ręcznie.
- **Windows, instalacja przez winget:** również tu użyj pozycji menu. `winget upgrade` (także w ramach
  `winget upgrade --all`) też działa, ale gwałtownie zamyka uruchomiony LayerPeek, nie uruchamia go ponownie (uruchom go
  z menu Start) i usuwa pliki dziennika w `%LOCALAPPDATA%\LayerPeek\logs`.
- **macOS:** pozycja menu pobiera aktualizację i ponownie uruchamia LayerPeek, ale tylko wtedy, gdy aplikacja jest
  w folderze **Aplikacje** (nie na obrazie dysku ani w folderze Pobrane).
- **Linux:** pozycja menu pobiera aktualizację do `/var/tmp`, zastępuje plik AppImage i uruchamia nową wersję, ale
  tylko wtedy, gdy AppImage leży w folderze, w którym możesz zapisywać. W przeciwnym razie karta **Start i aktualizacje**
  prosi o jego przeniesienie, na przykład do `~/Applications`, a pozycja menu otwiera stronę wydania.

Twoje ustawienia i hasła zostają zachowane.

**Aktualizacja odrzucona:** zainstalowana wersja przyjmuje aktualizację tylko wtedy, gdy da się zweryfikować jej podpis.
Jeśli się nie da, LayerPeek niczego nie instaluje: pokazuje powiadomienie (raz dla każdej oferowanej wersji; kliknięcie
otwiera ustawienia) oraz błąd na karcie **Uruchamianie i aktualizacje**, a menu ikony zamiast nowej wersji pokazuje
**Aktualizacja odrzucona…** (powiadomienie o nowej wersji znika). Tak pozostaje, dopóki kolejne sprawdzenie się nie
powiedzie: wtedy nowa wersja jest znowu oferowana, a powiadomienie o niej pojawia się jeszcze raz. Nie instaluj tej
wersji ręcznie, samo wydanie mogło zostać podmienione: poczekaj na kolejne wydanie lub śledź ogłoszenia projektu.

## 13. Gdzie są przechowywane Twoje dane

| Co | Windows | macOS |
|---|---|---|
| Ustawienia | `%APPDATA%\LayerPeek\settings.json` | `~/Library/Application Support/LayerPeek/settings.json` |
| Hasła | Menedżer poświadczeń systemu Windows | pęk kluczy logowania |
| Logi | `%LOCALAPPDATA%\LayerPeek\logs` | `~/Library/Logs/LayerPeek` |
| Nagrania | `Videos\LayerPeek` | `Movies/LayerPeek` |

W Linuksie (foldery XDG; zmienne `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_STATE_HOME` i `XDG_CACHE_HOME` je przenoszą):

| Co | Linux |
|---|---|
| Ustawienia | `~/.config/LayerPeek/settings.json` |
| Inne dane (np. obrazy drukarek) | `~/.local/share/LayerPeek` |
| Hasła | pęk kluczy (Secret Service), pozycje `LayerPeek/…` |
| Logi | `~/.local/state/LayerPeek/logs` |
| Pamięć podręczna | `~/.cache/LayerPeek` |
| Nagrania | `Videos/LayerPeek` |

Historia temperatur jest przechowywana tylko w pamięci. LayerPeek łączy się wyłącznie z dodanymi przez Ciebie
drukarkami i kamerami oraz, jeśli nie wyłączysz sprawdzania aktualizacji, z serwisem GitHub (lista wydań, bez żadnego
konta, oraz pobranie aktualizacji, którą sam uruchomisz). Nie ma żadnej telemetrii.

## 14. Zabezpieczenie dostępu do PrusaLink

PrusaLink w drukarce używa tylko nieszyfrowanego **HTTP**; sama drukarka nie oferuje HTTPS. Prusa projektuje PrusaLink
do sieci lokalnej i odradza dostęp do niego z internetu przez przekierowanie portu na routerze; zamiast tego zaleca
szyfrowany VPN. W sieci domowej, z której korzystasz tylko Ty, zwykle to wystarcza. Czytaj dalej, jeśli sieć między
komputerem a drukarką współdzielą inne osoby lub urządzenia (wspólne Wi-Fi, biuro, warsztat, akademik) albo jeśli chcesz
mieć dostęp do drukarki z zewnątrz.

Adres drukarki `http://` lub adres kamery, który może być poza siecią lokalną, dostaje w ustawieniach ostrzeżenie (zob.
[3.2 Dodaj drukarkę](#32-dodaj-drukarkę)); zapisać go i tak można.

### 14.1 Na czym polega ryzyko

- **Każdy, kto widzi ruch** między komputerem a drukarką, może go odczytać: stan drukarki, nazwy plików i G-code
  wysyłany przez interfejs webowy PrusaLink.
- **Logowanie:** LayerPeek loguje się przez HTTP Digest, jedyny sposób logowania, jaki drukarka oferuje poza kluczem
  API. Samo hasło nie jest wysyłane, ale Digest w drukarce to stara odmiana z MD5 (RFC 2069). Z jednego przechwyconego
  logowania napastnik może próbować odgadnąć hasło offline, a przez maksymalnie 5 minut może powtarzać to samo
  przechwycone żądanie. Digest nie chroni treści: kto może zmieniać ruch, może zmieniać dane.
- **Klucz API:** narzędzia logujące się kluczem API (nagłówek `X-Api-Key`) wysyłają samo hasło PrusaLink, czytelne dla
  każdego, kto podsłuchuje. W PrusaSlicerze wybierz więc **HTTP digest** zamiast klucza API.
- **Z hasłem** każdy w pełni steruje drukarką przez PrusaLink: uruchamia i zatrzymuje wydruki, wysyła i usuwa pliki.

### 14.2 Hasło

Drukarka sama tworzy hasło; obecny firmware składa je z 15 losowych znaków spośród 57 liter i cyfr (bez łatwych do
pomylenia 0, O, 1, l i I). Odgadnięcie takiego hasła z przechwyconego logowania jest w praktyce niewykonalne.
W drukarkach z firmware Buddy nie możesz wpisać własnego hasła, możesz tylko wygenerować nowe.

Wygeneruj nowe hasło zawsze, gdy stare mogło wyciec (udostępnione zdjęcie wyświetlacza lub kodu QR PrusaLink, który
zawiera hasło, albo klucz API użyty w niezaufanej sieci):

1. W drukarce otwórz **Ustawienia → Sieć → PrusaLink** (*Settings → Network → PrusaLink*) i wybierz **Generuj hasło**
   (*Generate Password*).
2. W LayerPeek otwórz **Ustawienia → Drukarki**, wybierz drukarkę, na podkarcie **Drukarka** wpisz nowe hasło w polu
   **Hasło**, kliknij **Testuj połączenie** i **Zapisz**.
3. Zmień je też w innych narzędziach korzystających z PrusaLink (PrusaSlicer i inne).

### 14.3 Oddzielna sieć i zapora

- Umieść drukarki i kamery w **oddzielnej sieci** routera (dla urządzeń IoT, VLAN). Pozwól komputerowi z LayerPeek na
  dostęp do nich: port TCP **80** drukarki (PrusaLink) i port RTSP kamery (domyślnie **554**). Sieci dla gości często
  blokują połączenia między urządzeniami; sprawdź instrukcję routera.
- **Nigdy nie przekierowuj portu routera** do drukarki. Aby mieć do niej dostęp z zewnątrz, połącz się z siecią domową
  przez VPN.
- Sam LayerPeek niczego w sieci nie udostępnia: **Otwórz PrusaLink** nasłuchuje tylko na `127.0.0.1` Twojego komputera.
  Zapora komputera nie potrzebuje dla LayerPeek żadnej nowej reguły.

### 14.4 HTTPS przez odwrotne proxy

Na małym komputerze obok drukarki (na przykład Raspberry Pi) działa odwrotne proxy, **Caddy** lub **nginx**. LayerPeek
komunikuje się z proxy przez HTTPS; tylko proxy rozmawia z drukarką przez nieszyfrowane HTTP. Połącz proxy i drukarkę
krótkim kablem lub podłącz je do tego samego switcha, a jeśli router na to pozwala, zezwól na dostęp do drukarki tylko
proxy.

- W LayerPeek wpisz jako adres drukarki adres proxy, np. `https://printer.home.arpa`. Nazwa musi prowadzić do proxy
  (wpis DNS w routerze lub plik `hosts`).
- Używaj **jednej nazwy hosta lub jednego portu na drukarkę**, a nie ścieżki typu `https://proxy/mk4/`. Drukarka
  sprawdza logowanie według ścieżki żądania, więc przy proxy, które usuwa taki prefiks, drukarka odrzuca hasło.
- Kamera (RTSP) nie przechodzi przez proxy; LayerPeek łączy się z nią bezpośrednio.

**Caddy** (plik `Caddyfile`, `192.168.1.20` to drukarka):

```caddyfile
printer.home.arpa {
	tls internal
	reverse_proxy 192.168.1.20
}
```

Dzięki `tls internal` Caddy wystawia certyfikat z własnego urzędu certyfikacji (CA). Zaufaj jego certyfikatowi głównemu
na swoim komputerze (zobacz [14.5](#145-zaufanie-do-certyfikatu-na-komputerze)); gdy Caddy działa jako usługa systemu
Linux, jest to plik `/var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt`. Caddy przekazuje ścieżkę
i nagłówki logowania bez zmian.

**nginx** (blok `server`, np. w `/etc/nginx/conf.d/printer.conf`):

```nginx
server {
    listen 443 ssl;
    server_name printer.home.arpa;
    ssl_certificate     /etc/nginx/tls/printer.crt;
    ssl_certificate_key /etc/nginx/tls/printer.key;
    client_max_body_size 0;

    location / {
        proxy_pass http://192.168.1.20;
    }
}
```

`proxy_pass` bez ścieżki przekazuje ścieżkę bez zmian. `client_max_body_size 0` znosi limit 1 MB, aby działało wysyłanie
G-code przez interfejs webowy PrusaLink. nginx potrzebuje certyfikatu z Twojego własnego CA, utworzonego na przykład za
pomocą OpenSSL:

```sh
openssl req -x509 -newkey rsa:3072 -nodes -days 3650 -subj "/CN=Printer proxy CA" \
  -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign" \
  -keyout ca.key -out ca.crt
openssl req -newkey rsa:3072 -nodes -subj "/CN=printer.home.arpa" -keyout printer.key -out printer.csr
printf "subjectAltName=DNS:printer.home.arpa\nextendedKeyUsage=serverAuth\n" > printer.ext
openssl x509 -req -in printer.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 825 \
  -extfile printer.ext -out printer.crt
```

Skopiuj `printer.crt` i `printer.key` na proxy, a `ca.crt` na swoje komputery; `ca.key` przechowuj bezpiecznie i poza
siecią. Certyfikat serwera jest ważny 825 dni, najdłużej, ile akceptuje macOS.

### 14.5 Zaufanie do certyfikatu na komputerze

LayerPeek akceptuje tylko certyfikaty, którym ufa Twój system. Certyfikat samopodpisany albo certyfikat z CA, której
system nie zna, nie działa: **Testuj połączenie** zgłasza *„Bezpieczne połączenie (https) nie powiodło się. Spróbuj
adresu z http:// lub sprawdź certyfikat drukarki.”*, drukarka jest **Offline**, a **Diagnostyka** pokazuje *„Bezpieczne
połączenie (https) z drukarką nie powiodło się.”* LayerPeek nie potrafi sam zaufać pojedynczemu certyfikatowi; dodaj
certyfikat swojego CA (`ca.crt` lub `root.crt` z Caddy) do systemu:

- **Windows:** naciśnij **Win+R**, uruchom `certmgr.msc`, kliknij prawym przyciskiem **Zaufane główne urzędy
  certyfikacji → Certyfikaty** (*Trusted Root Certification Authorities → Certificates*), wybierz **Wszystkie zadania →
  Importuj…** i zaimportuj plik do magazynu **Zaufane główne urzędy certyfikacji**; potwierdź ostrzeżenie
  o zabezpieczeniach. Albo w terminalu: `certutil -user -addstore Root ca.crt`.
- **macOS:** otwórz **Dostęp do pęku kluczy** (przez Spotlight), wybierz pęk **logowanie** (*login*) i przeciągnij plik
  do okna. Kliknij dwukrotnie certyfikat, rozwiń **Zaufanie** i ustaw **Przy używaniu tego certyfikatu** na **Zawsze
  ufaj** (*Always Trust*); potwierdź hasłem.
- **Linux:** Ubuntu, Debian: `sudo cp ca.crt /usr/local/share/ca-certificates/printer-proxy-ca.crt`, a potem
  `sudo update-ca-certificates`; Arch, CachyOS: `sudo trust anchor --store ca.crt`. Następnie zamknij LayerPeek
  i uruchom go ponownie.

Następnie ponownie uruchom **Testuj połączenie**.

Źródła: PrusaLink [w sieci lokalnej](https://help.prusa3d.com/article/prusa-connect-and-prusalink-explained_302608),
[przekierowanie portu i VPN](https://help.prusa3d.com/article/prusalink-sl1-sl1s_146094), [HTTP digest
w PrusaSlicerze](https://help.prusa3d.com/article/prusalink-troubleshooting_304411); firmware: [port 80 bez
TLS](https://github.com/prusa3d/Prusa-Firmware-Buddy/blob/7d8bf6858b363c453c0617bceab5e66997d8fc25/lib/WUI/http_lifetime.cpp),
[Digest i klucz
API](https://github.com/prusa3d/Prusa-Firmware-Buddy/blob/7d8bf6858b363c453c0617bceab5e66997d8fc25/lib/WUI/nhttp/req_parser.cpp),
[ważność
nonce](https://github.com/prusa3d/Prusa-Firmware-Buddy/blob/7d8bf6858b363c453c0617bceab5e66997d8fc25/src/common/http/types.h),
[tworzenie
hasła](https://github.com/prusa3d/Prusa-Firmware-Buddy/blob/7d8bf6858b363c453c0617bceab5e66997d8fc25/lib/WUI/wui.cpp)
i [długość](https://github.com/prusa3d/Prusa-Firmware-Buddy/blob/7d8bf6858b363c453c0617bceab5e66997d8fc25/src/persistent_stores/store_instances/config_store/constants.hpp),
[menu
PrusaLink](https://github.com/prusa3d/Prusa-Firmware-Buddy/blob/7d8bf6858b363c453c0617bceab5e66997d8fc25/src/gui/screen_prusa_link.cpp);
[RFC 2069](https://www.rfc-editor.org/rfc/rfc2069); [Caddy
`reverse_proxy`](https://caddyserver.com/docs/caddyfile/directives/reverse_proxy),
[`tls`](https://caddyserver.com/docs/caddyfile/directives/tls), [katalog danych](https://caddyserver.com/docs/running);
[nginx `proxy_pass`](https://nginx.org/en/docs/http/ngx_http_proxy_module.html#proxy_pass),
[`client_max_body_size`](https://nginx.org/en/docs/http/ngx_http_core_module.html#client_max_body_size); [wymagania
Apple dotyczące certyfikatów](https://support.apple.com/en-us/103769), [Dostęp do pęku
kluczy](https://support.apple.com/guide/keychain-access/change-the-trust-settings-of-a-certificate-kyca11871/mac);
[certutil](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/certutil).

## 15. Rozwiązywanie problemów

**Ikona nie jest widoczna (Windows).** Kliknij strzałkę **`^`** w obszarze powiadomień i przeciągnij ikonę LayerPeek
na pasek zadań.

**Brak ikony w Linuksie.** GNOME potrzebuje rozszerzenia AppIndicator, a KDE może ukryć ikonę za strzałką: zob.
[2.3](#23-linux).

**LayerPeek nie uruchamia się w Linuksie.** Jeśli AppImage zgłasza brak FUSE, zob. [2.3](#23-linux). Jeśli uruchamia
się tylko z `--x11`, włącz na karcie **Ogólne** opcję **Używaj X11 (XWayland) zamiast Waylanda**. Logi są
w `~/.local/state/LayerPeek/logs`.

**Hasło znika po ponownym uruchomieniu (Linux).** Nie działa żaden pęk kluczy. Zainstaluj i uruchom GNOME Keyring,
KWallet lub KeePassXC (z włączoną integracją Secret Service) i wpisz hasło ponownie.

**Drukarka jest Offline.** Sprawdź, czy drukarka jest włączona i podłączona do sieci, czy adres jest poprawny
(wypróbuj go w przeglądarce) i czy Twój komputer jest w tej samej sieci. Uruchom **Testuj połączenie** w ustawieniach
drukarki.

**Nieprawidłowe dane logowania.** Wpisz ponownie nazwę użytkownika i hasło z menu drukarki **Ustawienia → Sieć →
PrusaLink** i zapisz.

**Bezpieczne połączenie (https) nie powiodło się.** Adres drukarki zaczyna się od `https://`. Albo prowadzi bezpośrednio
do drukarki, która nie oferuje HTTPS (użyj `http://`), albo Twój system nie ufa certyfikatowi proxy: zobacz
[14.5](#145-zaufanie-do-certyfikatu-na-komputerze).

**Brak połączenia w macOS.** Dostęp do sieci lokalnej może być wyłączony. LayerPeek wtedy oferuje **Otwórz Ustawienia
systemowe**; włącz LayerPeek w **Ustawienia systemowe → Prywatność i ochrona → Sieć lokalna**.

**Kamera pokazuje Brak sygnału.** Sprawdź adres RTSP przyciskiem **Testuj kamerę** oraz to, czy kamera jest włączona
i osiągalna. Nie wpisuj do adresu nazwy użytkownika ani hasła.

**Obraz kamery jest uszkodzony lub czarny** (adres i **Testuj kamerę** są w porządku). Ustaw **Ustawienia →
Kamera → Dekodowanie sprzętowe** na **Wyłączone** i zapisz; okno kamery dekoduje wtedy procesorem (zob.
[11.6](#116-kamera)).

**Powiadomienia się nie pojawiają.** Użyj **Wyślij powiadomienie testowe** w **Ustawienia → Ogólne** i sprawdź tryb
**Nie przeszkadzać** (Windows) lub **Tryb skupienia** (macOS).

**Zgłaszanie błędu.** Otwórz **O programie** z menu ikony:

- **Zapisz pakiet diagnostyczny…** zapisuje plik ZIP z logami, informacjami o wersji i systemie oraz ustawieniami,
  **bez haseł i kluczy**. Dołącz go do zgłoszenia błędu.
- **Kopiuj informacje do schowka** kopiuje krótki raport.
- **Otwórz folder z logami** otwiera logi.

Jeśli ktoś poprosi Cię o szczegółowy log, włącz **Szczegółowe logi (Debug)** w **Ustawienia → Ogólne**, powtórz problem,
zapisz pakiet i ponownie wyłącz szczegółowe logi.

Błędy i pomysły zgłaszaj w [issues](https://github.com/pfoltynek/LayerPeek/issues) w serwisie GitHub. Podaj model
drukarki, wersję firmware i system operacyjny.

## 16. Odinstalowanie

- **Windows, wersja zainstalowana:** **Ustawienia → Aplikacje → Zainstalowane aplikacje → LayerPeek → Odinstaluj**.
- **Windows, wersja ZIP:** zakończ LayerPeek i usuń jego folder.
- **macOS:** zakończ LayerPeek (**Zakończ** w jego menu) i przenieś **LayerPeek** z folderu **Aplikacje** do Kosza.
- **Linux:** **Odinstaluj…** na karcie **Start i aktualizacje** usuwa LayerPeek z menu aplikacji i z uruchamiania po
  zalogowaniu i go zamyka; potem usuń plik AppImage (**Otwórz folder** go pokaże). Jeśli usuniesz tylko plik, pozycja
  w menu zostanie.

Odinstalowanie zachowuje Twoje ustawienia, hasła i nagrania. Aby je również usunąć, skasuj foldery z rozdziału
[13](#13-gdzie-są-przechowywane-twoje-dane) oraz wpisy LayerPeek w Menedżerze poświadczeń (Windows) lub w aplikacji
Dostęp do pęku kluczy (macOS).

W Linuksie usuń foldery z [13](#13-gdzie-są-przechowywane-twoje-dane) i pozycje `LayerPeek/…` w pęku kluczy (GNOME:
aplikacja **Hasła i klucze**, KDE: **KWalletManager**).
