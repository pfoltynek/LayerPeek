---
id: T-260
title: Linux – tray ikona (StatusNotifierItem, DBusMenu), chybějící hostitel tray, okna na X11 / XWayland a písmo
status: todo
owner: ui-dev + ui-designer
priority: P2
platform: linux
depends_on: [T-254, T-255]
---

> Plán a rozhodnutí uživatele 2026-11-29: T-254. Plochy: KDE Plasma, XFCE, Cinnamon, COSMIC, Raspberry Pi OS (labwc),
> GNOME jen s rozšířením AppIndicator. Nepodporuje se plocha bez hostitele tray ikony ani čistý Wayland bez XWayland.
> Protějšky: T-007 / T-008 / T-042 (tray Windows), T-018 / T-116 (menu bar macOS), T-035 / T-037 / T-038 (okno kamery).

## Cíl
Na referenčních plochách se zobrazí ikona LayerPeeku se stavem a průběhem a úplné menu (podmenu tiskáren, kamera,
nahrávání, timelapse, Nastavení, Diagnostika, Příručka, Konec); bez hostitele tray ikony aplikace uživateli řekne, co
chybí. Pomocná okna a okno kamery se chovají podle možností X11 / XWayland a omezení jsou zdokumentovaná.

## Rozsah
- **Tray v Avalonii 12 na Linuxu:** `TrayIcon` = D-Bus StatusNotifierItem (`org.kde.StatusNotifierItem`) a menu přes
  `com.canonical.dbusmenu` (`Avalonia.FreeDesktop`). Ověřit a zapsat, co z `NativeMenu` projde: podmenu, zaškrtávací
  položky, zakázané položky, oddělovače, ikony položek / obrázky tiskáren (T-039, T-116 – v DBusMenu jen `icon-data`
  PNG, velikost podle plochy), tooltip (SNI `ToolTip`, GNOME AppIndicator ho neukazuje), klik levým tlačítkem
  (`Activate` – na některých plochách otevře menu, jinde nic). Barevná ikona (`ITrayIconSet`) vs. monochromatická
  symbolická ikona (otázka 3), ostrost při 100 / 125 / 200 % (SNI posílá pixmapy, výběr velikosti dělá hostitel).
- **Chybějící hostitel tray:** detekce přes D-Bus (`org.kde.StatusNotifierWatcher` neexistuje, nebo
  `IsStatusNotifierHostRegistered = false`; knihovna podle T-254 otázka 1), i pozdější připojení hostitele (signál
  `StatusNotifierHostRegistered`, např. GNOME rozšíření zapnuté po startu). Co uživatel uvidí – otázka 1. Rozpoznat
  GNOME (`XDG_CURRENT_DESKTOP`) a ukázat návod na rozšíření AppIndicator (odkaz do příručky, T-269).
- **Backend okna:** aplikace běží na X11 nebo XWayland (rozhodnutí T-254). Ověřit, zda Avalonia 12.1.x na Linuxu
  nabízí i nativní Wayland backend a zda ho má aplikace vypnout (např. `X11PlatformOptions`, proměnná prostředí) –
  otázka 2. Bez `DISPLAY` (čistý Wayland bez XWayland) skončit srozumitelnou chybou do logu a na stderr.
- **Okna na Waylandu / XWayland:** ověřit a zapsat do `docs/architecture.md` (řádek „Okno kamery – monitor, vždy
  navrchu…“ pro Linux):
  - umístění a monitor okna kamery (T-035) a obnova po restartu (T-252) – XWayland okno umístí, nativní Wayland ne;
  - „vždy navrchu“ (T-037, T-117) = `_NET_WM_STATE_ABOVE`; zda ho KWin, Mutter, cosmic-comp a labwc u XWayland oken
    dodrží;
  - malý náhled bez rámečku (T-089, T-118), celá obrazovka, vytažení do popředí (T-119: focus stealing prevention
    na KDE / GNOME → `_NET_ACTIVE_WINDOW` / xdg-activation);
  - zlomkové měřítko u XWayland oken (rozmazání na GNOME / KDE se škálováním), identifikace monitoru (název z EDID přes
    XRandR, obdoba `MonitorNameNative`);
  - skrytí pomocných oken z panelu úloh (tray-only aplikace), `WM_CLASS` / `StartupWMClass` shodné s `.desktop` (T-259).
  Co nejde, se v UI zakáže nebo popíše (otázka 4), ne jen tiše nefunguje.
- **Systémové dialogy souborů** (nahrávání, timelapse, diagnostický balíček): Avalonia použije
  `org.freedesktop.portal.FileChooser`; bez portálu (`xdg-desktop-portal-*` chybí) ověřit náhradu (T-048 / T-146 už
  počítají s „no portal on Linux“) a zapsat do prerekvizit.
- **Písmo:** Linux nemá jednotné systémové písmo (Noto Sans, Cantarell, Ubuntu, DejaVu…); rozložení oken je laděné na
  Segoe UI / Inter. `Platform/AppFont.cs` dnes používá Inter jen na macOS (T-223) – otázka 5. Podle rozhodnutí upravit
  a pokrýt headless testy rozložení ve všech 8 jazycích (T-255 otázka 2).
- **ui-designer:** posoudit tray menu a ikonu na KDE (světlý / tmavý panel), GNOME s AppIndicator, COSMIC a labwc;
  případný návrh symbolické ikony do `docs/design/` (bez změn kódu mimo XAML / SVG).
- **Testy:** jednotkové testy detekce hostitele (falešný D-Bus), rozhodování o omezeních podle backendu; headless UI
  testy na Linuxu; ruční kontroly → T-270.

## Akceptační kritéria
- [ ] Tray ikona se stavem a průběhem a celé menu fungují na KDE Plasma, GNOME + AppIndicator, COSMIC, XFCE, Cinnamon
      a labwc (Raspberry Pi OS); co plocha neumí (tooltip, obrázky v menu, levý klik), je zapsané v
      `docs/architecture.md` a v T-269 pro příručku (ruční běh na plochách → přesunuto do T-270)
- [ ] Bez hostitele tray (GNOME bez rozšíření) aplikace nespadne a uživatel dostane informaci podle otázky 1; po zapnutí
      rozšíření za běhu se ikona objeví bez restartu
- [ ] Bez X11 / XWayland srozumitelná chyba v logu a na stderr
- [ ] Okno kamery: umístění, monitor, vždy navrchu, malý náhled a obnova (T-252) na XWayland ověřené na KDE a GNOME;
      omezení popsaná, nedostupné volby v UI podle otázky 4
- [ ] Dialogy souborů fungují s portálem; bez portálu ověřené chování zapsané
- [ ] Písmo podle odpovědi na otázku 5, headless testy rozložení ve všech jazycích na Linuxu zelené
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Chybějící hostitel tray ikony – co uživatel uvidí?** (a) malé okno s vysvětlením a odkazem do příručky (jediné UI,
   které tray-only aplikace bez tray má), (b) notifikace (pokud běží démon), (c) obojí, (d) jen log a ukončení. Má
   aplikace dál sledovat tiskárny a posílat notifikace i bez ikony?
2. **Nativní Wayland backend Avalonie** (pokud ho 12.1.x nabízí): vynutit X11 / XWayland (rozhodnutí T-254 „plán běžet
   na X11 / XWayland“), nebo nechat volbu uživateli (proměnná prostředí / nastavení)?
3. **Ikona v tray na Linuxu:** barevná ikona jako na Windows, nebo monochromatická symbolická jako v menu baru macOS
   (lépe zapadne do panelů GNOME / KDE / COSMIC)? Rozhoduje uživatel s ui-designerem.
4. **Funkce, které na dané ploše nejdou** (vždy navrchu, umístění okna): skrýt / zakázat v UI s vysvětlením, nebo nechat
   a jen popsat v příručce?
5. **Písmo oken na Linuxu:** přibalené Inter (jako macOS od T-223; stejné rozložení na všech distribucích), nebo
   systémové písmo plochy (vzhled podle systému, rozložení se může lišit a přetékat)?
6. **COSMIC a labwc (Raspberry Pi OS):** podpora StatusNotifierItem je u nich neověřená. Pokud tray na jedné z nich
   nefunguje, vyřadit ji z podporovaných ploch, nebo hledat náhradu (např. XEmbed – Avalonia ho nemá)?

## Poznámky k implementaci
(vyplní agent po dokončení)
