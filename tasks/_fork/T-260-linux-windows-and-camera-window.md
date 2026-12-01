---
id: T-260
title: Linux – pomocná okna a okno kamery na Waylandu a X11 (popředí, monitory, vždy navrchu, celá obrazovka, DPI, odkazy)
status: done
owner: ui-dev
priority: P2
platform: linux
depends_on: [T-260]
---

> **Rozhodnutí uživatele 2026-11-28 (T-260 otázka 4, T-260 otázka 2):** Wayland je primární (nativní backend Avalonie,
> T-260). Omezení Waylandu se přijímají a dokumentují: **pozice oken se na Waylandu nenastavuje ani neukládá** (okna
> kamery, umístění malého náhledu, umístění v režimu rozložení). „Vždy navrchu“ malého náhledu na Waylandu zajistí
> zdokumentované **pravidlo okna KWin**; malý náhled proto dostane stabilní, rozpoznatelný titulek a app-id a, pokud to
> Avalonia podporuje, tag přes `xdg-toplevel-tag-v1` (wayland-protocols 1.43, KWin 6.7) – podporu ověřit, jinak zapsat.
> Experimentální `xx-pip-v1` / `xdg-pip` se jen sleduje (poznámka v dokumentaci a v tomto úkolu), neimplementuje.
> XWayland/X11 (volba z T-260) má plné funkce oken. Pro srovnání: Firefox PiP na KDE Wayland zůstává navrchu přes pravidlo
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
- [x] Tabulka chování (operace × Wayland / X11 × kombinace matice z T-270) v poznámkách
- [x] Na Waylandu se pozice oken kamery nenastavuje ani neukládá; uložené pozice z X11 zůstanou (testy)
- [x] Malý náhled má stabilní titulek a app-id; podpora `xdg-toplevel-tag-v1` v Avalonii ověřená (tag nastavený, nebo
      zapsáno, že ho Avalonia neumí); pravidlo okna KWin „vždy navrchu“ ověřené na KDE Plasma 6 i Plasma 5.27 (Kubuntu
      24.04, ruční pravidlo bez tagu) na Waylandu a popsané pro T-269 – app-id `LayerPeek.MiniPreview` ověřené v KWin 6.8;
      tag Avalonia 12.1.6 neumí (zapsáno); ověření pravidla → přesunuto do T-270
- [x] Na X11/XWayland si okno kamery pamatuje monitor (EDID, náhradně název výstupu) a pozici; „vždy navrchu“ a celá
      obrazovka fungují – monitor podle EDID, roh a „vždy navrchu“ ověřené na KDE X11 (M5); celá obrazovka a zbytek matice
      → přesunuto do T-270
- [x] Okno otevřené z menu se dostane do popředí, nebo alespoň na pracovní plochu s upozorněním prostředí (zdokumentováno)
      – KWin 6.8 Wayland i X11 ověřeno; GNOME a Plasma 5.27 → přesunuto do T-270
- [x] Otevření webu tiskárny, složky logů a nahrávky funguje přes výchozí aplikace prostředí – web ověřen v T-258
      (`xdg-open`, KDE); složky, nahrávky a GNOME → přesunuto do T-270
- [x] Testy pro linuxové větve (`ScreenCatalog` s EDID a náhradou, launcher, „bez pozice“ na Waylandu), bez reflexe
- [x] `docs/architecture.md` – řádky „Vytažení okna do popředí“ a „Okno kamery – monitor…“ doplněny o Linux, omezení
      Waylandu a sledování `xx-pip-v1` zapsané
- [x] `dotnet build` a `dotnet test` bez chyb a varování

> **Poznámka z T-260 (2026-11-29):** na KDE Plasma 6.8.3 (Wayland, výchozí dekorace serveru) má okno s `CanMinimize` /
> `CanMaximize="False"` (okno „nemá ikonu“ `TrayUnavailableWindow`, stejně nastavené O aplikaci) v titulku přesto tlačítka
> minimalizace a maximalizace; ověřit na obou backendech a u pomocných oken. App-id oken na Waylandu je výchozí
> `WaylandPlatformOptions.AppId` = název vstupního sestavení `LayerPeek` (pravidla KWin a soubor `.desktop` z T-266 na něj
> navazují); do té doby má okno obecnou ikonu Waylandu.

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
**Co Avalonia 12.1.6 na Linuxu umí (zdroj `Avalonia.Wayland` / `Avalonia.X11` 12.1.6, ověřeno naživo na CachyOS, KDE
Plasma 6.8.3, tři monitory DP-1 / HDMI-A-1 / eDP-1):**

| Operace | Wayland (výchozí) | X11 / XWayland (`--x11`) |
|---|---|---|
| Pozice okna (`Position`, `Move`) | nečte se (vždy 0,0) ani nenastavuje; okno umístí kompozitor | jako Windows |
| Okno kamery – monitor a roh z nastavení | nepoužije se (jen velikost); vysvětlivka v Nastavení | ano, monitor podle EDID (ověřeno: uložený `edid:LEN-63FD-V90EX17R` s jiným názvem výstupu → DP-1) |
| Zapamatovaná pozice | uloží se jen velikost, pozice z X11 zůstane (bez ní pozice z výchozího nastavení) | ano |
| „Vždy navrchu“ (`Topmost`) | nic; malý náhled přes pravidlo KWin podle app-id `LayerPeek.MiniPreview`; GNOME ručně | `_NET_WM_STATE_ABOVE` (ověřeno `keepAbove=true`) |
| Okno navrchu bez tlačítka na panelu | nic (tlačítko zůstává) | `_NET_WM_STATE_SKIP_TASKBAR` (ověřeno) |
| Celá obrazovka | `xdg_toplevel.set_fullscreen` | `_NET_WM_STATE_FULLSCREEN` (ručně v T-270) |
| Přesun / změna velikosti tažením (malý náhled) | `BeginMoveDrag` / `BeginResizeDrag` fungují | ano |
| Vytažení do popředí | `Activate` nic → `LinuxWindowActivator` okno skryje a ukáže (KWin: navrch s fokusem, ověřeno) | `_NET_ACTIVE_WINDOW` |
| Tlačítka min./max. (`CanMinimize`, `CanMaximize`) | ignorována (dekorace serveru má vždy obě) | maximalizace skrytá, minimalizace zůstává (KWin) |
| Ikona okna (`Icon`) | nic; ikona z `.desktop` podle app-id (T-266) | `_NET_WM_ICON` |
| Dialogy souborů | portál FileChooser (rodič přes `xdg-foreign-v2`), jinak dialog Avalonie | portál, GTK, dialog Avalonie |
| DPI | škálování po okně (`wp_fractional_scale`), `Screen.Scaling` = 1 | `Screen.Scaling` podle XRandR / `Xft.dpi` |

Kombinace matice T-270 (M1–M5 × GNOME/KDE × backend) ověří body přesunuté do T-270; tady ověřen řádek M5 KDE (oba backendy).

- **Jedno místo pro odchylky:** `Platform/WindowingCapabilities` (`PlacesWindows`, `KeepsWindowsOnTop`, `RaisesWindows`);
  `LinuxWindowing` nastaví `Wayland` po startu backendu Wayland (před prvním oknem). `CameraWindow.Windowing` (init, z
  `CameraWindows` / `AuxiliaryWindowFactory`, testy předají `WindowingCapabilities.Wayland`): `MoveTo` místo přímého
  `Position`, `MonitorOf` bez pracovní plochy, `EnsureOnScreen` a korekce rámečku jen s `PlacesWindows`,
  `WindowStartupLocation.Manual` jen s ním; `RememberPlacement` přes `CameraWindowPlanner.WithPositionOf`.
- **App-id malého náhledu (návrh zapsaný podle úkolu):** `LayerPeek.MiniPreview` přes `WaylandProperties.AppId` v módu
  Mini, jinak výchozí `LayerPeek`. Titulek zůstává lokalizovaný („Core One – Camera“); pravidlo KWin se váže na třídu
  okna (app-id), ne na titulek, takže funguje ve všech jazycích i na Plasma 5.27. Cena: malý náhled na Waylandu nemá
  ikonu z `.desktop` (na ostatních systémech je okno navrchu bez tlačítka na panelu). `xdg-toplevel-tag-v1`: Avalonia
  12.1.6 protokol nemá (ve zdrojích ani v NWayland 0.11.0) – tag se nenastavuje. `xx-pip-v1` / `xdg-pip` se jen sleduje.
- **Monitor:** `Platform/Linux/LinuxMonitorIdentity` + `MonitorEdid` (základní blok EDID: výrobce PNP, kód produktu,
  sériové číslo binární i textové `0xFF`, název `0xFC`) z `/sys/class/drm/card*-<výstup>/edid` (sysfs hlásí velikost 0,
  čte se do 32 KiB; výstup s `/`, `*`, `?`, `.`/`..` se nehledá). Cesta zařízení `edid:<výrobce>-<kód>-<sériové>` jen se
  sériovým číslem (panel notebooku ho nemá → identifikace podle názvu); název „<model z EDID> (<výstup>)“ rozliší i dva
  stejné monitory bez sériového čísla. Bez nové nativní závislosti. Ovladač X11 s vlastními názvy výstupů (amdgpu DDX
  `DisplayPort-0`) EDID nenajde → jen název výstupu.
- **Vytažení do popředí:** `LinuxWindowActivator` (z `WindowsWindowActivator.ForCurrentPlatform`, backend se ptá při
  každém volání). Na Waylandu skrýt + ukázat jen neaktivní viditelné okno; velikost zůstává (ověřeno: okno kamery 960 × 568
  znovu navrchu, `active=true`).
- **Nastavení:** vysvětlivka `SettingsCameraWindowWaylandHint` (8 jazyků) pod „Pamatovat…“ na záložce Okno kamery,
  jen s `SettingsViewModel.ShowsWaylandWindowHint` (= `WindowingCapabilities.Current.IsLimited`). Volby „Vždy navrchu“
  zůstávají (platí po přepnutí na X11, bez pádu).
- **Bez implementace na Linuxu (ověřeno, nic se nevolá):** `IWindowShell`, `IAppPresence`, `IWindowCloaking`,
  `TrayIconPromotion`, jump list, AppUserModelID – v `App` / `AppServices` jen větve Windows/macOS, Linux dostane
  `NoWindowShell`, `NoAppPresence`, `NoWindowCloaking` nebo nic.
- **Odkazy:** `ProcessUrlLauncher`, `ProcessFolderLauncher`, `ProcessFileLauncher` už měly větev `/usr/bin/xdg-open`
  (absolutní cesta, argument zvlášť, bez shellu; `PrinterWebAddress.IsSafeToLaunch` platí stejně, URL i cesta jdou jen
  jako jeden argument procesu `xdg-open`). Doplněn test složky na Linuxu, komentáře.
- **Testy:** `LinuxMonitorIdentityTests` (EDID tří skutečných monitorů, chybné EDID, náhrada výstupem, nebezpečné názvy),
  `CameraWindowPlannerTests.WaylandKeepsTheRememberedPositionWithTheNewSize`, `CameraWindowWaylandUiTests` (velikost bez
  pozice, pozice z X11 zachovaná, výchozí pozice bez zapamatované, app-id malého náhledu), `WindowActivatorUiTests`
  (X11, Wayland skrýt/ukázat, aktivní okno beze změny, aktivátor podle OS), `SettingsWindowLayoutTests` (vysvětlivka ve
  všech jazycích bez useknutí, max. 3 řádky, skrytá mimo Wayland), `ProcessFolderLauncherTests.LinuxStartsXdgOpenByAbsolutePath`.
- **Ověřeno naživo (M5 KDE Plasma 6.8.3):** Wayland – okno kamery umístil kompozitor, „Přenést kameru do popředí“ okno
  aktivovalo, malý náhled má třídu `LayerPeek.MiniPreview`, uložená mini pozice z výchozího nastavení; X11 – malý náhled
  v rohu primárního monitoru navrchu bez tlačítka na panelu, uložený monitor podle EDID nalezen i se změněným názvem.
  KWin skripty pro výpis oken: třída, geometrie, `keepAbove`, výstup.
- **Přesunuto do T-270:** pravidlo KWin na Plasma 6 / 5.27, GNOME, celá obrazovka a režim rozložení na X11, složky a
  nahrávky, dialogy souborů, zlomkové škálování, klávesnice.
