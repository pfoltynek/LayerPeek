---
id: T-260
title: Linux – backend Wayland (výchozí) s volbou X11 a ikona s menu v oznamovací oblasti (StatusNotifierItem)
status: done
owner: ui-dev
priority: P2
platform: linux
depends_on: [T-255]
---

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
  restartu panelu (Plasma / gnome-shell) a při startu dřív, než panel zaregistruje hostitele SNI (autostart, T-259).
- `TrayHost`: velikost ikon v menu na Linuxu (`PrinterMenuIconSize`, dnes jen `Windows(...)` a `MacOS(...)` na
  `TrayHost.cs:321`) – metrika podle škálování obrazovky.
- Sada ikon: barevná jako Windows (`TrayIconSets` na Linuxu = Windows sada), kontrola čitelnosti na světlém i tmavém panelu.
- **Bez hostitele SNI** (`org.kde.StatusNotifierWatcher` chybí nebo nemá hostitele): zpráva (malé okno nebo notifikace,
  lokalizovaný text ve všech `Strings.*.resx`) s odkazem do příručky a ukončení. Po čekací době (autostart dřív než panel)
  – délku čekání zdůvodnit v poznámkách.
- Chyby Avalonie nalezené při ověření: zapsat, nahlásit upstream (bez vlastní opravy v Avalonii) a otevřít navazující úkol.

## Akceptační kritéria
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

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28 a 2026-11-29, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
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
