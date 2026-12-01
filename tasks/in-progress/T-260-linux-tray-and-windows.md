---
id: T-260
title: Linux – tray ikona (StatusNotifierItem, DBusMenu), chybějící hostitel tray, okna na X11 / XWayland a písmo
status: in-progress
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
      `docs/architecture.md` a v T-269 pro příručku (ruční běh na plochách → přesunuto do T-270) (fork: fork: ověřeno na KDE Plasma a GNOME s AppIndicator (matice forku, oba backendy); COSMIC, XFCE, Cinnamon a labwc → T-270)
- [ ] Bez hostitele tray (GNOME bez rozšíření) aplikace nespadne a ukáže okno s vysvětlením, návodem, odkazem do
      příručky a tlačítky Nastavení a Konec; sledování a notifikace běží dál; po zapnutí rozšíření za běhu se ikona
      objeví bez restartu a okno se zavře (jednotkové testy s falešným D-Bus, ruční běh → T-270) (fork: odchylka: fork ukáže lokalizovanou zprávu a skončí, viz T-254 otázka 8)
- [ ] Aplikace vždy používá X11 / XWayland, ani ve Waylandové relaci nezvolí nativní Wayland backend (test výběru
      platformy nebo ruční ověření → T-270) (fork: odchylka: fork má výchozí nativní Wayland a volbu X11, viz T-254 otázka 3)
- [ ] Bez X11 / XWayland srozumitelná chyba v logu a na stderr (fork: souvisí s T-254 otázka 3)
- [ ] Okno kamery: umístění, monitor, vždy navrchu, malý náhled a obnova (T-252) na XWayland ověřené na KDE a GNOME;
      spolehlivě rozpoznané nefunkční volby zakázané s vysvětlením, ostatní omezení popsaná pro příručku (T-269) (fork: fork: na X11/XWayland monitor podle EDID, pozice, vždy navrchu a celá obrazovka hotové; na Waylandu jen velikost; zakázání voleb s vysvětlením ověřit)
- [ ] Dialogy souborů fungují s portálem; bez portálu ověřené chování zapsané (fork: ověřit)
- [x] Písmo Inter na Linuxu, headless testy rozložení ve všech jazycích na Linuxu zelené (fork: fork T-255 (původní číslo), navíc referenční snímky `Snapshots/linux/`)
- [x] Barevné ikony tray jako na Windows
- [ ] Pokud COSMIC nebo labwc tray nepodporuje: plocha přesunutá do „best effort“ v T-254, `docs/architecture.md`
      a podkladech pro příručku (fork: zatím neověřeno)
- [x] `dotnet build` a `dotnet test` bez chyb a varování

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

2026-12-01 (fork, přečíslování na sérii upstreamu): Tray ikona (StatusNotifierItem), písmo Inter, pomocná okna a okno kamery jsou hotové ve forku (původní úkoly T-255 písmo a snímky, T-256 backend a tray, T-260 okna). Fork ale zvolil nativní Wayland jako výchozí s volbou X11 a bez hostitele tray aplikace končí; obojí je otevřená otázka v T-254. Původní úkoly forku: T-255, T-256, T-260 (plné znění v příloze níže). Odchylky od plánu jsou otevřené otázky v T-254.

## Příloha: původní úkol forku T-255 (done)

> Linux – písmo Inter a referenční snímky UI testů (`Snapshots/linux/`) z buildovacího kontejneru. Odkazy na úkoly v textu jsou už přečíslované na sérii upstreamu.

> **Rozhodnutí uživatele 2026-11-28 (T-260 otázka 1):** výchozí písmo oken na Linuxu je přibalené Inter (jako na macOS,
> T-223), ne systémové písmo z fontconfig.

> **Rozhodnutí uživatele 2026-11-28 (T-260 otázka 2):** referenční snímky Linuxu vznikají na obrazu CI, jakmile existuje
> T-265, a lokálně ve stejném obrazu kontejneru (T-255), aby se shodovaly. Na hostitelském systému (CachyOS apod.) se
> sada negeneruje.

> **Rozhodnutí uživatele 2026-11-28 (upřesnění T-255 otázky 2):** Ubuntu 22.04 se nepodporuje; sdílený buildovací
> kontejner je Ubuntu 24.04 (glibc 2.39). Důvod: standardní podpora 22.04 končí v dubnu 2027 a první vydání pro Linux vyjde
> až po celém rozpadu.

### Cíl
Zavést Inter jako výchozí písmo na Linuxu, zkontrolovat rozložení pomocných oken s ním a založit linuxovou sadu
referenčních snímků UI testů, aby `dotnet test` na Linuxu procházel celý.

Stav: 156 snímkových testů v `tests/LayerPeek.App.UiTests` na Linuxu selže, protože neexistuje sada
`tests/LayerPeek.App.UiTests/Snapshots/linux/` (`SnapshotAssert.ReferenceSet.Linux`, každý OS má vlastní sadu; vytvoří se
s `LAYERPEEK_UPDATE_SNAPSHOTS=1`). `Platform/AppFont.UseAppFont` dává Inter jen na macOS (T-223).

### Rozsah
- ui-dev: `AppFont.UseAppFont` použije Inter i na Linuxu (`Avalonia.Fonts.Inter` už je v řešení, SIL OFL 1.1); záložní
  písma pro znaky mimo Inter z fontconfig. Testy rozložení s Inter na Linuxu (obdoba T-214 / T-223).
- ui-designer: zkontrolovat Nastavení, Diagnostiku, O aplikaci, okno kamery a překryvy ve všech jazycích (nejdelší
  překlady de/fr) – texty se nesmí ořezávat ani překrývat; výsledek do poznámek, případné úpravy rozložení jako
  samostatné úkoly.
- Vygenerovat `Snapshots/linux/*.png` v buildovacím kontejneru z T-255 (`LAYERPEEK_UPDATE_SNAPSHOTS=1`), každý snímek
  prohlédnout okem a porovnat s Windows a macOS sadou; seznam souborů do poznámek. Zdokumentovat příkaz pro přegenerování
  (v `docs/`, kde je dnes postup pro ostatní OS).
- Testy snímků mimo kontejner (na hostiteli s jinými záložními písmy / verzí knihoven) se mohou lišit – rozhodnout
  technicky (bez změny produktu), zda se na Linuxu mimo kontejner porovnávají; doporučený postup zapsat do poznámek
  a `docs/`.
- Až bude T-265 hotový, sadu přegenerovat / potvrdit na obrazu CI (pokud se obraz CI liší od lokálního kontejneru,
  sjednotit je).

### Akceptační kritéria
- [x] Inter je výchozí písmo na Linuxu, popsané v `docs/architecture.md` (tabulka platforem, řádek „Písmo oken“)
- [x] Kontrola rozložení všech pomocných oken ve všech jazycích zapsaná v poznámkách
- [x] Sada `Snapshots/linux/` vygenerovaná v buildovacím kontejneru; `dotnet test -p:LayerPeekFFmpegEnabled=false`
      v kontejneru projde bez selhání
- [x] Opakovaný běh snímkových testů v kontejneru je stabilní (3 běhy po sobě bez rozdílu)
- [x] Postup přegenerování snímků Linuxu zdokumentovaný
- [x] `dotnet build` a `dotnet test` bez chyb a varování (Linux, hostitel i kontejner: 11 648 testů, 0 selhání;
      Windows a macOS v plné kontrole větve T-277 / T-278)

### Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

### Poznámky k implementaci
- **Písmo:** `AppFont.UseAppFont` dává přibalené Inter na macOS i Linuxu (`AppFont.UsesInter`); znaky mimo Inter z fallbacku
  fontconfig (výchozí `FontFallbacks`). Windows beze změny (Segoe UI). UI testy kreslí Inter bez záložních písem na všech
  OS už od T-223 (`HeadlessTestApp`), změna se týká jen běžící aplikace.
- **Sada `Snapshots/linux/`:** 161 souborů (101 oken + 60 ikon trayu v `TrayIcons/`), názvy 1:1 se sadou Windows
  (`Snapshots/`), bez `rendered-on.txt` (ten zapisuje jen macOS). Vygenerováno v buildovacím kontejneru (Ubuntu 24.04)
  příkazem z `docs/prerequisites.md` (oddíl Linux) přes novou volbu `build/linux/container.sh --export <cesta>`.
- **Porovnání:** žádný snímek nemá jinou velikost než na Windows a macOS. Proti Windows je medián rozdílných pixelů
  (práh 40) 0,09 %, nejvýš 0,62 % (`diagnostics-worst-it`); 7 snímků je pixelově shodných, ikony trayu jsou bajtově
  shodné (60/60). Rozdíly jsou jen v hranách glyfů a v časových řetězcích: ICU na Linuxu dává v `en-US` před „PM“ úzkou
  nezlomitelnou mezeru U+202F (ověřeno: `10/15/2026 2:00:00\u202FPM`), Windows (NLS) běžnou mezeru. Proti macOS 1,7 %
  (medián) až 5 % – jiný rasterizér (Core Graphics), stejné rozložení.
- **Oprava testovacích dat:** `FakeCameraRecordings.FixedDefaultFolder` vracel mimo Windows cestu macOS
  (`/Users/me/Movies/LayerPeek`); na Linuxu teď `/home/me/Videos/LayerPeek` (snímek `settings-recording`).
- **Kontrola rozložení (ui-designer):** prošly všechny lokalizované snímky (25: de, fr, it, pl, es, cs) a celá sada
  přes porovnání se sadou Windows: žádný text se neořezává ani nepřekrývá mimo zamýšlené výpustky (`…`), které jsou
  stejné jako na Windows; rozložení je s Windows shodné, takže platí dosavadní kontroly nejdelších překladů (T-033).
  Pozn. pro T-258: snímky „notifikace vypnuté“ (`settings-general-turned-off-de`, `settings-general-test-sent-fr`)
  ukazují text „… in Windows ausgeschaltet“ / „… dans Windows“ – stav vynucený testem; na Linuxu se varování podle
  rozhodnutí skryje (T-258), pak se snímky přegenerují.
- **Stabilita:** 3 běhy `dotnet test --project tests/LayerPeek.App.UiTests` v kontejneru po sobě: 1 676 prošlo,
  0 selhalo, 107 přeskočeno, pokaždé stejně.
- **Mimo kontejner:** stejná sada prošla beze změny i na hostiteli CachyOS (1 676 / 0) – testy kreslí jen přibalené Inter
  a SkiaSharp nese vlastní rasterizér. Technické rozhodnutí: snímky se na Linuxu porovnávají i mimo kontejner (žádné
  přeskakování); generují se jen v kontejneru, a kdyby se na jiném hostiteli lišily, rozhoduje běh v kontejneru
  (zapsáno v `docs/prerequisites.md`). Obdoba `rendered-on.txt` pro Linux zatím není potřeba.
- **CI (T-265):** až bude linuxový job, sadu na jeho obrazu potvrdit (stejný `build/linux/Containerfile`).
- **Výsledek 2026-11-28:** `dotnet build` 0 chyb / 0 varování; `dotnet test` 11 648 testů, 10 608 prošlo, 0 selhalo,
  1 040 přeskočeno – na hostiteli CachyOS i v kontejneru Ubuntu 24.04.

## Příloha: původní úkol forku T-256 (done)

> Linux – backend Wayland (výchozí) s volbou X11 a ikona s menu v oznamovací oblasti (StatusNotifierItem). Odkazy na úkoly v textu jsou už přečíslované na sérii upstreamu.

> **Rozhodnutí uživatele 2026-11-28 (T-260 otázka 1, prostředí):** oficiálně podporovaná prostředí jsou KDE Plasma a GNOME
> (s rozšířením AppIndicator); ostatní prostředí se SNI jsou neoficiální. Distribuce podle T-255 otázky 2, matice v T-270.

> **Rozhodnutí uživatele 2026-11-28 (T-260 otázka 2):** bez hostitele StatusNotifierItem aplikace zobrazí zprávu
> (proč nemá ikonu, odkaz do příručky – na GNOME rozšíření AppIndicator) a skončí.

> **Rozhodnutí uživatele 2026-11-28 (T-260 otázka 3):** barevná ikona v panelu jako na Windows (`ITrayIconSet`).

> **Rozhodnutí uživatele 2026-11-28 (T-260 otázka 4, T-260 otázka 2):** **Wayland je primární** – výchozí je nativní
> backend Avalonie pro Wayland. Omezení Waylandu se přijímají a dokumentují (pozice oken se nenastavuje ani neukládá,
> T-260; „vždy navrchu“ malého náhledu přes zdokumentované pravidlo okna KWin). XWayland/X11 je nabídnutý jako volba
> s plnými funkcemi oken. Experimentální protokol `xx-pip-v1` / `xdg-pip` se jen sleduje, neimplementuje. Licence a AOT
> backendu Wayland je nutné ověřit v tomto úkolu.

> **Rozhodnutí uživatele 2026-11-28 (KDE Plasma 5):** KDE Plasma 5 na Kubuntu LTS (24.04: Plasma 5.27) je podporovaná
> s omezením „vždy navrchu“ malého náhledu jen přes ručně vytvořené pravidlo okna KWin (T-260). Oficiální prostředí jsou
> KDE Plasma (5.27+ / 6) a GNOME.

> **Rozhodnutí uživatele 2026-11-28 (T-260 otázka 1, forma volby X11/XWayland):** **nastavení na záložce Obecné okna
> Nastavení** (platí po restartu) **a** nouzová cesta přepínačem příkazové řádky `--x11` (případně proměnnou prostředí)
> pro případ, že aplikace na Waylandu nenastartuje. Nové texty UI jdou do všech jazyků `Strings.*.resx`.

> **Rozhodnutí uživatele 2026-11-28 (verze Avalonie):** použije se `Avalonia.Wayland` 12.1.6 (na NuGetu jsou verze
> 12.1.0–12.1.6 a 12.2.0; řešení používá Avalonii 12.1.6), žádný úkol na aktualizaci Avalonie. Aktualizace Avalonie jen
> tehdy, pokud by ji vyžadovaly chyby backendu Wayland – a to ne teď.

> **Rozhodnutí uživatele 2026-11-29 (umístění volby X11):** volba zůstává na záložce Obecné ve vlastním řádku pod
> podrobným logováním, i když se záložka na Linuxu při návrhové velikosti 780 × 532 o tento řádek posouvá (výjimka
> z T-033 jen pro Linux; ve větším okně se neposouvá). Úspornější rozvržení se nevešlo a měnilo by vzhled na Windows
> a macOS.

### Cíl
Na Linuxu poběží aplikace výchozí na nativním backendu Avalonie pro Wayland, s volbou přepnout na X11/XWayland, a bude mít
funkční ikonu se stavem tiskáren a celé menu (T-007, T-008, T-042, T-116 jako vzor). Avalonia 12 (`TrayIcon`,
`NativeMenu`) na Linuxu exportuje ikonu přes D-Bus StatusNotifierItem a menu přes DBusMenu (`Avalonia.FreeDesktop`,
`Tmds.DBus.Protocol` 0.94.1 už je v grafu závislostí přes `Avalonia.Desktop`); tray tedy nezávisí na backendu oken, ale
chování je nutné ověřit na obou. Dokumentace: https://docs.avaloniaui.net/docs/reference/controls/tray-icon.

### Rozsah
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
  restartu panelu (Plasma / gnome-shell) a při startu dřív, než panel zaregistruje hostitele SNI (autostart, T-259).
- `TrayHost`: velikost ikon v menu na Linuxu (`PrinterMenuIconSize`, dnes jen `Windows(...)` a `MacOS(...)` na
  `TrayHost.cs:321`) – metrika podle škálování obrazovky.
- Sada ikon: barevná jako Windows (`TrayIconSets` na Linuxu = Windows sada), kontrola čitelnosti na světlém i tmavém panelu.
- **Bez hostitele SNI** (`org.kde.StatusNotifierWatcher` chybí nebo nemá hostitele): zpráva (malé okno nebo notifikace,
  lokalizovaný text ve všech `Strings.*.resx`) s odkazem do příručky a ukončení. Po čekací době (autostart dřív než panel)
  – délku čekání zdůvodnit v poznámkách.
- Chyby Avalonie nalezené při ověření: zapsat, nahlásit upstream (bez vlastní opravy v Avalonii) a otevřít navazující úkol.

### Akceptační kritéria
- [x] Aplikace na Linuxu ve Wayland sezení běží na nativním backendu Wayland (`Avalonia.Wayland` 12.1.6)
- [x] Nastavení X11/XWayland na záložce Obecné (po restartu) i přepínač `--x11` fungují; přepínač má přednost; použitý
      backend a důvod jsou v logu; nové texty ve všech jazycích (UI test okna Nastavení na Linuxu)
- [x] Licence a AOT kompatibilita `Avalonia.Wayland` a `NWayland` ověřené a zapsané v poznámkách; publish bez varování
- [x] Ikona se stavem a průběhem a celé menu fungují na všech kombinacích matice z T-270 (oba backendy), výsledky
      v tabulce v poznámkách – M5 KDE (CachyOS, Plasma 6.8.3) ověřeno přes D-Bus na obou backendech a ručně na Waylandu;
      ostatní řádky matice a vzhled na X11 → přesunuto do T-270
- [x] Ikony tiskáren v menu mají na Linuxu správnou velikost (nebo je jejich absence zdokumentovaná, pokud DBusMenu
      obrázky v podání Avalonie nepodporuje) – obrázky se posílají (`icon-data`, PNG 32 × 32 pro 16 px při 200 %);
      vzhled a ostrost při 100 % a 200 % → přesunuto do T-270
- [x] Bez hostitele SNI aplikace zobrazí lokalizovanou zprávu a skončí (test)
- [x] Testy (unit / headless) pro linuxovou větev výběru backendu, velikosti a sady ikon
- [x] `docs/architecture.md` – řádek „Ikona“ v tabulce platforem doplněn o Linux
- [x] `dotnet build` a `dotnet test` bez chyb a varování

### Otevřené otázky
- (žádné – rozhodnuto 2026-11-28 a 2026-11-29, viz rozhodnutí pod hlavičkou)

### Poznámky k implementaci
- **Backend oken** (`Platform/Linux/LinuxWindowing.cs`): `Select` vybírá v pořadí přepínač `--x11` → proměnná
  `LAYERPEEK_X11=1` → bez `WAYLAND_DISPLAY` → nastavení `useX11` → Wayland. Nastavení se čte synchronně před startem UI
  (`JsonSettingsStore.ReadUseX11`: jen hodnota `true`, chyba souboru = Wayland, nikdy nevyhodí); přepínač a proměnná
  nastavení vůbec nečtou. `UseLinuxWindowing` po `UsePlatformDetect` (ten na Linuxu nastaví X11) zabalí inicializaci
  Waylandu: když selže (žádný kompozitor), naběhne X11 a do logu jde varování. Log: `Windowing backend: Wayland (chosen
  by: Default)` apod. Proměnná je nouzová cesta pro desktopový soubor nebo profil shellu.
- **Volba v Nastavení:** `AppSettings.UseX11` (`useX11` v `settings.json`, zapisuje se jen `true`), `SettingsViewModel.UseX11`
  a `ShowsUseX11` (jen na Linuxu, nastavuje `AppServices`), vlastní řádek pod podrobným logováním na záložce Obecné
  (rozhodnutí 2026-11-29: posun o řádek při 780 × 532 jen na Linuxu, test `GeneralTabWithTheX11OptionFitsInEveryLanguage`
  ho omezuje na 40 DIP a v maximalizovaném okně nepovoluje). Texty `SettingsUseX11`, `SettingsUseX11Hint` ve všech
  8 jazycích. Na Windows a macOS se řádek nezobrazí, referenční snímky se nemění.
- **Tray:** Avalonia 12.1.6 exportuje ikonu přes StatusNotifierItem na obou backendech (Wayland: `WaylandTopLevelFactory`
  bez hostitele vrátí `null`; X11: bez D-Bus náhradní XEmbed). Ikona = barevná sada Windows jako jedna 32px bitmapa
  (SNI z Avalonie nese jeden pixmap). Obrázky tiskáren v menu zapnuté i na Linuxu (`TrayMenuOptions.ForCurrentPlatform`),
  `PrinterMenuIconSize.Linux()` = 16 px při 200 % → 32px PNG v `icon-data` DBusMenu; panel je zmenší (velikost obrazovky
  panelu aplikace nezná).
- **Bez hostitele SNI:** `StatusNotifierHostProbe` (přímo `Tmds.DBus.Protocol`: `Properties.Get` vlastnosti
  `IsStatusNotifierHostRegistered` na `org.kde.StatusNotifierWatcher` s `NoAutoStart`) a `TrayHostWait` (dotaz každou
  sekundu, nejvýš 30 s; bez sběrnice sezení hned). Délka 30 s: autostart (T-259) startuje souběžně s panelem a shelly
  hostitele registrují do několika sekund po přihlášení; 30 s dává rezervu pomalému přihlášení a uživatel, který aplikaci
  spustil ručně na prostředí bez hostitele, se dozví proč do půl minuty. `App.CheckTrayHost` běží po startu služeb
  (aplikace mezitím normálně monitoruje); bez hostitele otevře `TrayUnavailableWindow` (texty `TrayUnavailable*` ve všech
  jazycích, „Otevřít příručku“ přes `UserManual.UriFor`, Ukončit / zavření okna = Quit aplikace).
- **Licence a AOT:** `Avalonia.Wayland` 12.1.6 – MIT (nuspec), trimovatelné (`TrimmingEnable.props` Avalonie); `NWayland`
  0.11.0 – MIT (`licence.md` v repozitáři kekekeks/NWayland, commit `2c37c6f`), vazby generované z `wayland.xml` a
  `wayland-protocols` (oboje MIT „Expat“); text v `Licenses/Texts/mit-nwayland.txt`, nová položka v `ThirdPartyLicenses`
  (`LicensesComponentNWayland` „(jen Linux)“ ve všech jazycích), `Avalonia.Wayland` v položce Avalonia.
  `Tmds.DBus.Protocol` 0.94.1 (MIT, už v seznamu licencí) je nově přímá reference (stejná verze, jakou vyžaduje
  `Avalonia.FreeDesktop`). `dotnet publish src/LayerPeek.App -c Release -r linux-x64 -p:LayerPeekFFmpegEnabled=false` na
  hostiteli CachyOS: **0 varování**, binárka 43 MB běží (Wayland, ikona zaregistrovaná; XDG složky přesměrované).
- **Ověření na M5 KDE (CachyOS, KDE Plasma 6.8.3, `busctl`, 2026-11-29):**

  | Kontrola | Wayland | X11 (`--x11`) |
  |---|---|---|
  | backend v logu / knihovny procesu | Wayland, `libwayland-client` načtená | X11, bez `libwayland-client` |
  | položka u `org.kde.StatusNotifierWatcher` (hostitel registrovaný) | ano | ano |
  | `IconPixmap` | 32 × 32 | 32 × 32 |
  | menu DBusMenu: tiskárny jako podmenu, oddělovače, akcelerátory `_` (zakázané položky ověřeny na Waylandu bez tiskáren) | ano | ano |
  | obrázky tiskáren `icon-data` | PNG 32 × 32 | PNG 32 × 32 |
  | `Title` (tooltip) se mění se stavem a průběhem | ano | ano |

  Další cesty do X11: `LAYERPEEK_X11=1`, `useX11: true` v nastavení, `env -u WAYLAND_DISPLAY` (důvod `NoWaylandSession`),
  nefunkční `WAYLAND_DISPLAY` (varování a X11). Bez hostitele (`dbus-run-session`): po 30 s okno se zprávou na Waylandu
  (snímek obrazovky zkontrolován, text se zalamuje, tlačítka celá). Vzhled ikony a menu v panelu a ostatní řádky matice
  → T-270.
- **Ruční kontrola uživatelem (2026-11-29, M5 KDE, Wayland, simulátor `--speed 20`):** ikona „tiskne“ v panelu odpovídá
  návrhu a referenčnímu snímku, při 100 % ostrá, na tmavém panelu Breeze čitelná. Pravé kliknutí otevře menu, obrázky
  tiskáren mají velikost ikon menu a jsou ostré, podmenu a oddělovače sedí; akcelerátory Plasma podtrhává až po Alt.
  Šipka podmenu se dotýkala popisku s průběhem, který se měnil při otevřeném menu (Plasma po otevření šířku menu
  nepřepočítá) – ověřit v T-270.
- **Chyby Avalonie** (nahlásit upstream → T-279): `Id` a `Title` položky SNI = text tooltipu (mění se se stavem, Plasma
  si podle `Id` pamatuje nastavení položky), `ToolTip` prázdný; pixely `IconPixmap` premultiplikované (tmavší hrany).
  Levé kliknutí na ikonu nedělá nic (Avalonia hlásí `ItemIsMenu=false` a aplikace `TrayIcon.Clicked` nepoužívá, stejně
  jako na Windows); menu je na pravém tlačítku.
- **Pro další úkoly:** T-260 (tlačítka minimalizace / maximalizace v titulku na Waylandu přes `CanMinimize="False"`, app-id
  `LayerPeek`), T-266 (`LayerPeek.desktop` kvůli app-id), T-269 (příručka: volba X11, `--x11`, `LAYERPEEK_X11`, GNOME
  AppIndicator, kotva kapitoly pro okno bez ikony) – poznámky zapsané v těch úkolech.
- **Testy:** `LinuxWindowingTests`, `TrayHostWaitTests` (FakeTimeProvider), `SettingsUseX11Tests`,
  `JsonSettingsStoreTests` (uložení `useX11`, `ReadUseX11` pro neplatné soubory), `AppSettingsTests`,
  `PrinterMenuIconSizeTests.Linux…`, `TrayIconSetsTests.LinuxGets…`, `TrayMenuIconTests` (ikony na všech OS), UI testy
  `TrayUnavailableWindowUiTests` (8 jazyků, 780 × 508, tlačítka) a `SettingsWindowLayoutTests` (volba X11 v 8 jazycích,
  skrytá mimo Linux), `ThirdPartyLicensesTests` (6 přeložených názvů komponent).
- **Build a testy:** hostitel CachyOS i kontejner Ubuntu 24.04 (`build/linux/container.sh`) – `dotnet build` 0 chyb /
  0 varování, `dotnet test` 11 709 celkem, 10 660 prošlo,
  0 selhalo, 1 049 přeskočeno. (V prvním běhu jednou selhal `TimelapseFromRecordingFolderTests.TheRecordingBeingReadIs…`
  pod zátěží celého běhu; samostatně 5× za sebou prošel a druhý celý běh prošel – nesouvisí s tímto úkolem.)

## Příloha: původní úkol forku T-260 (done)

> Linux – pomocná okna a okno kamery na Waylandu a X11 (popředí, monitory, vždy navrchu, celá obrazovka, DPI, odkazy). Odkazy na úkoly v textu jsou už přečíslované na sérii upstreamu.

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

### Cíl
Pomocná okna (Nastavení, Diagnostika, O aplikaci, licence) a okno kamery se na Linuxu chovají podle stejného kontraktu
jako na Windows a macOS; na Waylandu s přijatými a zdokumentovanými odchylkami, na X11/XWayland v plném rozsahu.

### Rozsah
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

### Akceptační kritéria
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

### Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

### Poznámky k implementaci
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
