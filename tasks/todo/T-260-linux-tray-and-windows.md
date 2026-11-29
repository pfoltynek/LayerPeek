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
  (`Activate` – na některých plochách otevře menu, jinde nic). **Barevné ikony jako na Windows** (`ITrayIconSet`,
  rozhodnuto 2026-11-29; žádná symbolická monochromatická sada), ostrost při 100 / 125 / 200 % (SNI posílá pixmapy,
  výběr velikosti dělá hostitel).
- **Chybějící hostitel tray:** detekce přes D-Bus (`org.kde.StatusNotifierWatcher` neexistuje, nebo
  `IsStatusNotifierHostRegistered = false`; Tmds.DBus.Protocol podle T-254, pokud je úkol první, kdo ji použije, přidá
  `PackageVersion` a kontrolu sladění s Avalonií), i pozdější připojení hostitele (signál
  `StatusNotifierHostRegistered`, např. GNOME rozšíření zapnuté po startu). **Co uživatel uvidí** (rozhodnuto
  2026-11-29): **malé okno** s vysvětlením, proč ikona chybí, a návodem (rozšíření AppIndicator; na GNOME rozpoznaném
  přes `XDG_CURRENT_DESKTOP` konkrétně pro GNOME), **odkazem do příručky** (T-269) a tlačítky **Nastavení** a **Konec**.
  Sledování tiskáren a notifikace běží dál i bez ikony. Když se hostitel objeví, ikona se zobrazí a okno se samo zavře.
  Zavření okna uživatelem aplikaci neukončí (znovu se ukáže při dalším startu bez hostitele). Návrh okna dělá
  ui-designer (nové texty ve všech 8 `Strings.*.resx`).
- **Backend okna:** aplikace běží **vždy na X11 / XWayland** (rozhodnuto 2026-11-29, bez volby uživatele – žádná
  proměnná prostředí ani nastavení pro nativní Wayland). Pokud Avalonia 12.1.x nabízí nativní Wayland backend, aplikace
  ho explicitně nepoužije (např. `X11PlatformOptions` / pořadí platforem v `AppBuilder`; ověřit a zapsat). Bez `DISPLAY`
  (čistý Wayland bez XWayland) skončit srozumitelnou chybou do logu a na stderr.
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
  **Nefunkční volby** (rozhodnuto 2026-11-29): co aplikace **spolehlivě rozpozná** jako nefunkční (umístění okna,
  vždy navrchu…), se v Nastavení / menu ukáže **zakázané s vysvětlením** (nové texty ve všech 8 jazycích); co rozpoznat
  nejde, se jen popíše v příručce (T-269). Nic se nemá tiše nedít bez vysvětlení.
- **Systémové dialogy souborů** (nahrávání, timelapse, diagnostický balíček): Avalonia použije
  `org.freedesktop.portal.FileChooser`; bez portálu (`xdg-desktop-portal-*` chybí) ověřit náhradu (T-048 / T-146 už
  počítají s „no portal on Linux“) a zapsat do prerekvizit.
- **Písmo:** na Linuxu **přibalené Inter** jako na macOS (rozhodnuto 2026-11-29; `Platform/AppFont.cs` dnes Inter jen
  na macOS, T-223 – rozšířit o Linux); headless testy rozložení ve všech 8 jazycích na Linuxu s Inter, porovnání snímků
  se na Linuxu přeskočí (T-255 otázka 2).
- **COSMIC a labwc** (rozhodnuto 2026-11-29): pokud na jedné z nich StatusNotifierItem nefunguje, plocha se přesune do
  „best effort“ (zapsat do T-254, `docs/architecture.md` a příručky) a uživatel dostane okno „chybí hostitel tray“;
  žádné náhradní řešení (XEmbed apod.).
- **ui-designer:** posoudit tray menu a barevnou ikonu na KDE (světlý / tmavý panel), GNOME s AppIndicator, COSMIC
  a labwc; návrh okna „chybí hostitel tray“ (bez změn kódu mimo XAML / SVG).
- **Testy:** jednotkové testy detekce hostitele (falešný D-Bus), rozhodování o omezeních podle backendu; headless UI
  testy na Linuxu; ruční kontroly → T-270.

## Akceptační kritéria
- [ ] Tray ikona se stavem a průběhem a celé menu fungují na KDE Plasma, GNOME + AppIndicator, COSMIC, XFCE, Cinnamon
      a labwc (Raspberry Pi OS); co plocha neumí (tooltip, obrázky v menu, levý klik), je zapsané v
      `docs/architecture.md` a v T-269 pro příručku (ruční běh na plochách → přesunuto do T-270)
- [ ] Bez hostitele tray (GNOME bez rozšíření) aplikace nespadne a ukáže okno s vysvětlením, návodem, odkazem do
      příručky a tlačítky Nastavení a Konec; sledování a notifikace běží dál; po zapnutí rozšíření za běhu se ikona
      objeví bez restartu a okno se zavře (jednotkové testy s falešným D-Bus, ruční běh → T-270)
- [ ] Aplikace vždy používá X11 / XWayland, ani ve Waylandové relaci nezvolí nativní Wayland backend (test výběru
      platformy nebo ruční ověření → T-270)
- [ ] Bez X11 / XWayland srozumitelná chyba v logu a na stderr
- [ ] Okno kamery: umístění, monitor, vždy navrchu, malý náhled a obnova (T-252) na XWayland ověřené na KDE a GNOME;
      spolehlivě rozpoznané nefunkční volby zakázané s vysvětlením, ostatní omezení popsaná pro příručku (T-269)
- [ ] Dialogy souborů fungují s portálem; bez portálu ověřené chování zapsané
- [ ] Písmo Inter na Linuxu, headless testy rozložení ve všech jazycích na Linuxu zelené
- [ ] Barevné ikony tray jako na Windows
- [ ] Pokud COSMIC nebo labwc tray nepodporuje: plocha přesunutá do „best effort“ v T-254, `docs/architecture.md`
      a podkladech pro příručku
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. ~~Chybějící hostitel tray ikony – co uživatel uvidí?~~ → malé okno s vysvětlením a návodem (rozšíření AppIndicator),
   odkazem do příručky a tlačítky Nastavení a Konec; sledování a notifikace běží dál; po objevení hostitele se ukáže
   ikona a okno se zavře (rozhodnuto 2026-11-29).
2. ~~Nativní Wayland backend Avalonie~~ → vždy X11 / XWayland, bez volby uživatele (rozhodnuto 2026-11-29).
3. ~~Ikona v tray na Linuxu~~ → barevné ikony jako na Windows (rozhodnuto 2026-11-29).
4. ~~Funkce, které na dané ploše nejdou~~ → spolehlivě rozpoznané se v Nastavení zakážou s vysvětlením, zbytek popíše
   příručka (rozhodnuto 2026-11-29).
5. ~~Písmo oken na Linuxu~~ → přibalené Inter (rozhodnuto 2026-11-29, souvisí s T-255 otázka 2).
6. ~~COSMIC a labwc bez StatusNotifierItem~~ → taková plocha se stane „best effort“, uživatel dostane okno z otázky 1;
   žádné náhradní řešení (rozhodnuto 2026-11-29).

## Poznámky k implementaci
(vyplní agent po dokončení)
