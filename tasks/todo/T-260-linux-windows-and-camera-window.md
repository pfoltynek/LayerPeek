---
id: T-260
title: Linux – pomocná okna a okno kamery na Waylandu a X11 (popředí, monitory, vždy navrchu, celá obrazovka, DPI, odkazy)
status: todo
owner: ui-dev
priority: P2
platform: linux
depends_on: [T-256]
---

> **Rozhodnutí uživatele 2026-11-28 (T-256 otázka 4, T-260 otázka 2):** Wayland je primární (nativní backend Avalonie,
> T-256). Omezení Waylandu se přijímají a dokumentují: **pozice oken se na Waylandu nenastavuje ani neukládá** (okna
> kamery, umístění malého náhledu, umístění v režimu rozložení). „Vždy navrchu“ malého náhledu na Waylandu zajistí
> zdokumentované **pravidlo okna KWin**; malý náhled proto dostane stabilní, rozpoznatelný titulek a app-id a, pokud to
> Avalonia podporuje, tag přes `xdg-toplevel-tag-v1` (wayland-protocols 1.43, KWin 6.7) – podporu ověřit, jinak zapsat.
> Experimentální `xx-pip-v1` / `xdg-pip` se jen sleduje (poznámka v dokumentaci a v tomto úkolu), neimplementuje.
> XWayland/X11 (volba z T-256) má plné funkce oken. Pro srovnání: Firefox PiP na KDE Wayland zůstává navrchu přes pravidlo
> okna KWin nebo experimentální `xx-pip-v1` v KWinu (vypnuté, `KWIN_WAYLAND_SUPPORT_XX_PIP_V1=1`).

> **Rozhodnutí uživatele 2026-11-28 (T-260 otázka 1):** monitor se identifikuje podle EDID (výrobce, model, sériové
> číslo), náhradně podle názvu výstupu (např. `DP-1`). Na Waylandu platí omezení pozice výše.

> **Rozhodnutí uživatele 2026-11-28 (KDE Plasma 5):** KDE Plasma 5 na Kubuntu LTS (24.04: Plasma 5.27) je podporovaná
> s omezením: „vždy navrchu“ malého náhledu tam jde jen přes **ručně vytvořené pravidlo okna KWin** (bez
> `xdg-toplevel-tag-v1`, který má až KWin 6.7). Oficiální prostředí zůstávají KDE Plasma (5.27+ / 6) a GNOME.

## Cíl
Pomocná okna (Nastavení, Diagnostika, O aplikaci, licence) a okno kamery se na Linuxu chovají podle stejného kontraktu
jako na Windows a macOS; na Waylandu s přijatými a zdokumentovanými odchylkami, na X11/XWayland v plném rozsahu.

## Rozsah
- **Wayland (výchozí backend):** okna kamery (běžné okno, malý náhled, režim rozložení `CameraLayoutOverlay`) při
  otevření pozici nenastavují a při zavření ji neukládají (velikost ano, pokud ji Avalonia hlásí); uložené pozice
  z X11 sezení se na Waylandu ignorují, ne mažou. Odchylky v kódu za jedním místem (např. schopnost backendu „umí
  pozici“), ne rozptýlené kontroly OS.
- **Malý náhled a „vždy navrchu“ na Waylandu:** stabilní titulek a app-id okna malého náhledu (anglický identifikátor,
  ne lokalizovaný titulek, aby pravidlo KWin fungovalo ve všech jazycích – návrh zapsat do poznámek), ověřit, zda
  Avalonia umí `xdg-toplevel-tag-v1`, a nastavit tag; postup pravidla okna KWin („Keep above“, podle app-id/tagu/titulku)
  do příručky (T-269); na KDE Plasma 5 (Kubuntu 24.04) jen ruční pravidlo podle app-id/titulku (bez tagu). Na GNOME
  Waylandu „vždy navrchu“ jen ručně z nabídky okna – zapsat. `Topmost` v aplikaci na
  Waylandu: co Avalonia udělá (nic / chyba) – volba v Nastavení musí zůstat bez pádu, s vysvětlivkou, pokud nefunguje
  (lokalizovaný text ve všech `Strings.*.resx`).
- **X11/XWayland:** plné chování – pozice a monitor (T-035), `Topmost` (T-037), celá obrazovka, malý náhled
  (`CameraWindow.Mini`), editor výřezu detekce (`DetectionRegionEditor`), režim rozložení.
- **Identifikace monitoru:** `ScreenCatalog` – EDID (výrobce + model + sériové číslo; zdroj podle backendu: XRandR
  vlastnost `EDID` na X11, `/sys/class/drm/*/edid` / `wl_output`/`xdg-output` název na Waylandu – co je dostupné bez nové
  nativní závislosti), náhradně název výstupu. Na Waylandu slouží jen k zobrazení (pozice se nenastavuje).
- Vytažení okna do popředí z menu a při druhém startu (`WindowActivator`, Windows `ForegroundRaiser` T-119, macOS
  `MacAppActivation`): na X11 `_NET_ACTIVE_WINDOW`, na Waylandu `xdg-activation` (token z SNI aktivace) – co z toho dá
  Avalonia; zapsat chování podle prostředí.
- `IWindowShell`, `IAppPresence`, `IWindowCloaking`, `TrayIconPromotion`, jump list, AppUserModelID – na Linuxu „žádná“
  implementace (ověřit, že se nic nevolá a nic nepadá).
- Systémové DPI a škálování (zlomkové škálování 125 % / 150 % na Waylandu i X11, `Scaling` z Avalonie).
- Otevírání webu, složek a souborů: `ProcessUrlLauncher` už má větev `UrlLaunchPlatform.Linux` – ověřit `xdg-open`
  (nebo `gio open`) včetně bezpečnostních pravidel `PrinterWebAddress.IsSafeToLaunch` a toho, že se tajné údaje nedostanou
  do příkazové řádky; `FolderLauncher`, `RecordingFileLauncher`.
- Dialogy souborů (`IRecordingFilePicker`, export timelapse): portál `org.freedesktop.portal.FileChooser` vs. vlastní
  dialog Avalonie – co Avalonia použije a zda filtr přípon funguje (obdoba T-243).
- Klávesové zkratky (Ctrl+…), `MenuAccessKeys` v oknech.
- `docs/architecture.md`: omezení Waylandu a sledovaný protokol `xx-pip-v1` / `xdg-pip` (stav k datu, neimplementuje se).

## Akceptační kritéria
- [ ] Tabulka chování (operace × Wayland / X11 × kombinace matice z T-270) v poznámkách
- [ ] Na Waylandu se pozice oken kamery nenastavuje ani neukládá; uložené pozice z X11 zůstanou (testy)
- [ ] Malý náhled má stabilní titulek a app-id; podpora `xdg-toplevel-tag-v1` v Avalonii ověřená (tag nastavený, nebo
      zapsáno, že ho Avalonia neumí); pravidlo okna KWin „vždy navrchu“ ověřené na KDE Plasma 6 i Plasma 5.27 (Kubuntu
      24.04, ruční pravidlo bez tagu) na Waylandu a popsané pro T-269
- [ ] Na X11/XWayland si okno kamery pamatuje monitor (EDID, náhradně název výstupu) a pozici; „vždy navrchu“ a celá
      obrazovka fungují
- [ ] Okno otevřené z menu se dostane do popředí, nebo alespoň na pracovní plochu s upozorněním prostředí (zdokumentováno)
- [ ] Otevření webu tiskárny, složky logů a nahrávky funguje přes výchozí aplikace prostředí
- [ ] Testy pro linuxové větve (`ScreenCatalog` s EDID a náhradou, launcher, „bez pozice“ na Waylandu), bez reflexe
- [ ] `docs/architecture.md` – řádky „Vytažení okna do popředí“ a „Okno kamery – monitor…“ doplněny o Linux, omezení
      Waylandu a sledování `xx-pip-v1` zapsané
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

> **Poznámka z T-256 (2026-11-29):** na KDE Plasma 6.8.3 (Wayland, výchozí dekorace serveru) má okno s `CanMinimize` /
> `CanMaximize="False"` (okno „nemá ikonu“ `TrayUnavailableWindow`, stejně nastavené O aplikaci) v titulku přesto tlačítka
> minimalizace a maximalizace; ověřit na obou backendech a u pomocných oken. App-id oken na Waylandu je výchozí
> `WaylandPlatformOptions.AppId` = název vstupního sestavení `LayerPeek` (pravidla KWin a soubor `.desktop` z T-265 na něj
> navazují); do té doby má okno obecnou ikonu Waylandu.

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
(vyplní agent po dokončení)
