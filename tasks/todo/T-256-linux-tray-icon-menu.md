---
id: T-256
title: Linux – backend Wayland (výchozí) s volbou X11 a ikona s menu v oznamovací oblasti (StatusNotifierItem)
status: todo
owner: ui-dev
priority: P2
platform: linux
depends_on: [T-253]
---

> **Rozhodnutí uživatele 2026-11-28 (T-256 otázka 1, prostředí):** oficiálně podporovaná prostředí jsou KDE Plasma a GNOME
> (s rozšířením AppIndicator); ostatní prostředí se SNI jsou neoficiální. Distribuce podle T-253 otázky 2, matice v T-270.

> **Rozhodnutí uživatele 2026-11-28 (T-256 otázka 2):** bez hostitele StatusNotifierItem aplikace zobrazí zprávu
> (proč nemá ikonu, odkaz do příručky – na GNOME rozšíření AppIndicator) a skončí.

> **Rozhodnutí uživatele 2026-11-28 (T-256 otázka 3):** barevná ikona v panelu jako na Windows (`ITrayIconSet`).

> **Rozhodnutí uživatele 2026-11-28 (T-256 otázka 4, T-260 otázka 2):** **Wayland je primární** – výchozí je nativní
> backend Avalonie pro Wayland. Omezení Waylandu se přijímají a dokumentují (pozice oken se nenastavuje ani neukládá,
> T-260; „vždy navrchu“ malého náhledu přes zdokumentované pravidlo okna KWin). XWayland/X11 je nabídnutý jako volba
> s plnými funkcemi oken. Experimentální protokol `xx-pip-v1` / `xdg-pip` se jen sleduje, neimplementuje. Licence a AOT
> backendu Wayland je nutné ověřit v tomto úkolu.

> **Rozhodnutí uživatele 2026-11-28 (KDE Plasma 5):** KDE Plasma 5 na Kubuntu LTS (24.04: Plasma 5.27) je podporovaná
> s omezením „vždy navrchu“ malého náhledu jen přes ručně vytvořené pravidlo okna KWin (T-260). Oficiální prostředí jsou
> KDE Plasma (5.27+ / 6) a GNOME.

> **Rozhodnutí uživatele 2026-11-28 (T-256 otázka 1, forma volby X11/XWayland):** **nastavení na záložce Obecné okna
> Nastavení** (platí po restartu) **a** nouzová cesta přepínačem příkazové řádky `--x11` (případně proměnnou prostředí)
> pro případ, že aplikace na Waylandu nenastartuje. Nové texty UI jdou do všech jazyků `Strings.*.resx`.

> **Rozhodnutí uživatele 2026-11-28 (verze Avalonie):** použije se `Avalonia.Wayland` 12.1.6 (na NuGetu jsou verze
> 12.1.0–12.1.6 a 12.2.0; řešení používá Avalonii 12.1.6), žádný úkol na aktualizaci Avalonie. Aktualizace Avalonie jen
> tehdy, pokud by ji vyžadovaly chyby backendu Wayland – a to ne teď.

## Cíl
Na Linuxu poběží aplikace výchozí na nativním backendu Avalonie pro Wayland, s volbou přepnout na X11/XWayland, a bude mít
funkční ikonu se stavem tiskáren a celé menu (T-007, T-008, T-042, T-116 jako vzor). Avalonia 12 (`TrayIcon`,
`NativeMenu`) na Linuxu exportuje ikonu přes D-Bus StatusNotifierItem a menu přes DBusMenu (`Avalonia.FreeDesktop`,
`Tmds.DBus.Protocol` 0.94.1 už je v grafu závislostí přes `Avalonia.Desktop`); tray tedy nezávisí na backendu oken, ale
chování je nutné ověřit na obou. Dokumentace: https://docs.avaloniaui.net/docs/reference/controls/tray-icon.

## Rozsah
- **Backend Wayland:** balíček `Avalonia.Wayland` (NuGet uvádí MIT, závislosti `Avalonia`, `Avalonia.FreeDesktop`,
  `NWayland`; https://www.nuget.org/packages/avalonia.wayland/, nativní backend od 12.1, https://avaloniaui.net/blog/release-12-1).
  Verze `Avalonia.Wayland` 12.1.6 v `Directory.Packages.props` (shodná s Avalonií). Ověřit a zapsat do poznámek: licenci
  `Avalonia.Wayland` i `NWayland`, AOT/trim kompatibilitu (publish bez varování). Registrace v `Program`/`AppBuilder` jen
  na Linuxu.
- **Volba X11/XWayland:** výběr backendu při startu – Wayland výchozí; X11, když je zapnuté nastavení na záložce Obecné
  (nová volba v nastavení, viditelná jen na Linuxu, platí po restartu; text a nápověda ve všech `Strings.*.resx`), když
  je zadaný přepínač `--x11` (nouzová cesta; případná proměnná prostředí – název zvolit a zdokumentovat) nebo když
  Wayland sezení není (`WAYLAND_DISPLAY` chybí). Přepínač má přednost před nastavením. Do logu zapsat použitý backend
  a důvod. Návrh umístění volby v Nastavení: ui-designer (v mezích záložky Obecné).
- **Tray** – ověřit a zapsat do poznámek na matici z T-270 (oba backendy): zobrazení ikony, překreslení při změně stavu
  a průběhu, levý / prostřední / pravý klik (SNI `Activate` vs. menu), podmenu tiskáren, zaškrtávací a zakázané položky,
  obrázky tiskáren v menu (T-116 obdoba; DBusMenu `icon-data`), akcelerátory (`MenuAccessKeys`), tooltip, ikona po
  restartu panelu (Plasma / gnome-shell) a při startu dřív, než panel zaregistruje hostitele SNI (autostart, T-266).
- `TrayHost`: velikost ikon v menu na Linuxu (`PrinterMenuIconSize`, dnes jen `Windows(...)` a `MacOS(...)` na
  `TrayHost.cs:321`) – metrika podle škálování obrazovky.
- Sada ikon: barevná jako Windows (`TrayIconSets` na Linuxu = Windows sada), kontrola čitelnosti na světlém i tmavém panelu.
- **Bez hostitele SNI** (`org.kde.StatusNotifierWatcher` chybí nebo nemá hostitele): zpráva (malé okno nebo notifikace,
  lokalizovaný text ve všech `Strings.*.resx`) s odkazem do příručky a ukončení. Po čekací době (autostart dřív než panel)
  – délku čekání zdůvodnit v poznámkách.
- Chyby Avalonie nalezené při ověření: zapsat, nahlásit upstream (bez vlastní opravy v Avalonii) a otevřít navazující úkol.

## Akceptační kritéria
- [ ] Aplikace na Linuxu ve Wayland sezení běží na nativním backendu Wayland (`Avalonia.Wayland` 12.1.6)
- [ ] Nastavení X11/XWayland na záložce Obecné (po restartu) i přepínač `--x11` fungují; přepínač má přednost; použitý
      backend a důvod jsou v logu; nové texty ve všech jazycích (UI test okna Nastavení na Linuxu)
- [ ] Licence a AOT kompatibilita `Avalonia.Wayland` a `NWayland` ověřené a zapsané v poznámkách; publish bez varování
- [ ] Ikona se stavem a průběhem a celé menu fungují na všech kombinacích matice z T-270 (oba backendy), výsledky
      v tabulce v poznámkách
- [ ] Ikony tiskáren v menu mají na Linuxu správnou velikost (nebo je jejich absence zdokumentovaná, pokud DBusMenu
      obrázky v podání Avalonie nepodporuje)
- [ ] Bez hostitele SNI aplikace zobrazí lokalizovanou zprávu a skončí (test)
- [ ] Testy (unit / headless) pro linuxovou větev výběru backendu, velikosti a sady ikon
- [ ] `docs/architecture.md` – řádek „Ikona“ v tabulce platforem doplněn o Linux
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
(vyplní agent po dokončení)
