# Ruční ověření na Linuxu (souhrnný postup)

Co na Linuxu zbývá ověřit pro linuxové a sdílené úkoly, sbírá úkol
[T-270 „Linux – ruční ověření“](../tasks/todo/T-270-linux-manual-verification.md) (ověřovací matice M1–M5 × GNOME/KDE ×
Wayland/X11). Automatické a polo-automatické kontroly provede skript `tools/linux-verify.ps1` (T-275, obdoba
`tools/windows-verify.ps1` a `tools/macos-verify.ps1`); ručně zbývá jen to, na co se zeptá, a body T-270 bez kontroly.
Protějšky: [windows-manual-testing.md](windows-manual-testing.md), [macos-manual-testing.md](macos-manual-testing.md).

> Stav: sepsáno 2026-11-30 (T-275). Když úkol přidá nebo změní ruční krok na Linuxu, upraví se skript, tento soubor
> a bod v T-270.

## Než začnete

- Přihlášení v grafickém sezení (KDE Plasma nebo GNOME, Wayland nebo X11), ne přes SSH: kontroly čtou proměnné sezení
  (`XDG_CURRENT_DESKTOP`, `XDG_SESSION_TYPE`) a sběrnici D-Bus sezení.
- Nástroje podle [prerequisites.md](prerequisites.md), oddíl Linux: .NET SDK z `global.json`, `pwsh` 7.6 a Pester 5+,
  `gdbus` (glib2), pro `linux.container` Podman nebo Docker, pro `linux.aot-smoke` `clang` a `lld`, pro
  `linux.update-e2e` `squashfs-tools`.
- AppImage pro `linux.glibc`, `linux.install` a další: nejdřív `pwsh scripts/release-build.ps1 -SkipFeedSignature`
  (na Linuxu v buildovacím kontejneru; `artifacts/release/<verze>/dist/LayerPeek-<verze>-linux-x64.AppImage`
  a `artifacts/release/<verze>/publish/linux-x64`). Bez nich jsou tyto kontroly `SKIP`.
- LayerPeek nesmí běžet (kontroly se zásahem na jeho ukončení počkají, nejvýš 3 minuty).
- Jiný řádek matice než váš systém: virtuální stroj s desktopem podle [test-vms.md](test-vms.md) (T-280 až T-283).
- Hesla ani API klíče nikdy nevkládejte do chatu ani do úkolů. Heslo simulátoru (`simulator`) tajné není.

## Spuštění

```bash
pwsh tools/linux-verify.ps1 -ListChecks          # kontroly a kritéria, která uzavírají
pwsh tools/linux-verify.ps1                      # vše, interaktivně (ptá se před každým zásahem)
pwsh tools/linux-verify.ps1 -Unattended          # jen automatické kontroly; nic se neptá
pwsh tools/linux-verify.ps1 -Only linux.install,linux.first-start,linux.notification,linux.mini-preview
pwsh tools/linux-verify.ps1 -Only linux.autostart-login,linux.uninstall   # po odhlášení a přihlášení
pwsh tools/linux-verify.ps1 -RestoreOnly         # jen obnova profilu po přerušeném běhu
```

Výsledky `PASS` / `FAIL` / `SKIP` (s důvodem) / `MANUAL` (potvrzeno „y“), zpráva `report.md` a `report.json` v
`artifacts/verify/<čas>/` s commitem, verzí, **řádkem matice T-270** („Matrix row (T-270)“, např. `M5 KDE Wayland
(CachyOS)`), prostředím (distribuce, jádro, glibc, verze Plasma / KWin / KDE Frameworks / GNOME, hostitel ikon
v oznamovací oblasti, služba Secret Service, server notifikací, FUSE) a důkazy. Kód 1 při jakémkoli `FAIL`, 2 když skript
nemohl běžet. Body T-270 s kontrolou `linux.X` se odškrtávají podle pravidla v [tasks/README.md](../tasks/README.md)
(oddíl „Sběrný ověřovací úkol Linux“).

Průchod skriptu (bez skutečných kontrol) ověřují Pester testy `tools/linux-verify.Tests.ps1` (spouští je i `dotnet test`
v `LayerPeek.Scripts.Tests`): skutečný hlavní běh v podřízeném `pwsh` s odpověďmi `y` / `n` na standardním vstupu,
`-Unattended`, ponechaná instalace mezi běhy, tvrdé přerušení uprostřed běhu a dokončení obnovy `-RestoreOnly`
(nabídka aplikací, ikony, autostart, položky klíčenky a složky XDG v sandboxu, proměnná `LAYERPEEK_VERIFY_STANDINS`
jako u Windows). Čisté pomocné funkce (řádek matice, `/etc/os-release`, kontrola souborů `.desktop`) testuje stejný
soubor na všech OS; `-ListChecks` a `-SelfTest` testuje `tools/VerifyTools.Tests.ps1`.

| Kontrola | Druh | Uzavírá (bod T-270) |
|---|---|---|
| `linux.environment` | automaticky | řádek matice a verze prostředí do zprávy; T-257 (která služba Secret Service běží), T-260 (hostitel SNI) |
| `linux.fuse` | automaticky | T-266 (požadavek FUSE na této distribuci: `fusermount3` / `fusermount`, `/dev/fuse`) |
| `linux.build` | automaticky | T-255 (postup z `prerequisites.md`: `dotnet build` Debug i Release bez varování) |
| `linux.test` | automaticky | T-255 (celý `dotnet test` bez selhání) |
| `linux.container` | automaticky (bez Podmanu i Dockeru SKIP s důvodem, např. ve VM matice) | T-255 (buildovací kontejner se stejným výsledkem), T-265 (místní běh jobu `linux-minimum`: `build/linux/container.sh -- bash build/linux/ci.sh minimum`) |
| `linux.aot-smoke` | automaticky | T-255 (AOT publish `linux-x64` a smoke start na této distribuci; profil zálohuje a vrací `scripts/aot-smoke.ps1`) |
| `linux.glibc` | automaticky | T-255 (publish vydání potřebuje nejvýš glibc 2.39) |
| `linux.keyring` | se svolením | T-257 (uložit, přečíst, přepsat a smazat heslo přes Secret Service tohoto prostředí: `SecretServiceIntegrationTests` jen v kolekci `session` v paměti, nikdy v přihlašovací klíčence) |
| `linux.update-e2e` | se svolením | T-266 (aktualizace AppImage přes Velopack a testovací feed, `LinuxUpdateE2ETests`) |
| `linux.install` | se svolením | T-266 (AppImage z vydání v `~/Applications/LayerPeek-verify`), T-269 (příručka 2.3) |
| `linux.first-start` | ručně | T-266 (okno „Set up LayerPeek“, položka v nabídce), T-259 (platný soubor autostartu), T-260 (ikona a menu na této kombinaci) |
| `linux.notification` | ručně | T-258 (notifikace v jazyce aplikace, klik otevře web tiskárny; simulátor) |
| `linux.mini-preview` | ručně | T-260 (malý náhled navrchu: KDE pravidlo okna z příručky 5.2, GNOME Alt+mezerník, X11 tlačítko), T-269 (příručka 5.2) |
| `linux.real-printer` | ručně | T-256, T-263 (skutečná tiskárna a kamera: okno, snímek, nahrávání, dashcam, timelapse) |
| `linux.autostart-login` | ručně | T-259 (spuštění po skutečném odhlášení a přihlášení), T-260 (ikona i při autostartu dřív než panel) |
| `linux.uninstall` | se svolením | T-266 („Odinstalovat…“ nenechá nic v nabídce ani autostartu); obnova profilu |
| `linux.profile-unchanged` | automaticky (na konci) | T-274 (sledovaná místa profilu se během nezměnila, `tools/profile-snapshot.ps1`) |

## Ověřovací AppImage (`linux.install` → `linux.first-start` … → `linux.autostart-login` → `linux.uninstall`)

`linux.install` zkopíruje AppImage z `artifacts/release/<verze>/dist/` do `~/Applications/LayerPeek-verify/` a povolí
jeho spouštění. Předtím:

- odsune složky LayerPeek (`~/.config/LayerPeek`, `~/.local/share/LayerPeek`, `~/.local/state/LayerPeek`,
  `~/.cache/LayerPeek`, podle proměnných XDG) vedle sebe jako `<složka>.aot-smoke-backup` a zapíše žurnál
  `~/.local/share/LayerPeek.verify-install-journal.json` (mechanismus `scripts/aot-smoke.ps1`);
- uloží do `~/.local/share/LayerPeek.verify-install-state.json` obsah vašich položek nabídky
  (`~/.local/share/applications/LayerPeek*.desktop`), ikon (`~/.local/share/icons/hicolor/**/LayerPeek.*`) a souboru
  autostartu (`~/.config/autostart/LayerPeek.desktop`) a seznam vašich položek klíčenky se `service=LayerPeek`.

Aplikace tak startuje s prázdným profilem a ukáže okno „Set up LayerPeek“. Ověřovací AppImage zůstává mezi běhy
(skript to na konci napíše), aby šlo ověřit autostart po skutečném odhlášení a přihlášení:

1. `pwsh tools/linux-verify.ps1 -Only linux.install,linux.first-start,linux.notification,linux.mini-preview` – v okně
   „Set up LayerPeek“ nechte obě volby zaškrtnuté a klikněte na **Apply**.
2. Odhlásit se a znovu přihlásit.
3. `pwsh tools/linux-verify.ps1 -Only linux.autostart-login,linux.uninstall` – `linux.uninstall` požádá o
   **Nastavení → Spuštění a aktualizace → Odinstalovat… → Odinstalovat a ukončit**, zkontroluje, že v nabídce ani
   v autostartu nic nezůstalo, a vrátí všechno zpět: smaže položky nabídky, ikony a autostart z běhu a zapíše ty
   původní, smaže položky klíčenky LayerPeek, které běh přidal (heslo simulátoru nebo skutečné tiskárny), smaže
   `~/Applications/LayerPeek-verify` a vrátí složky.

Po přerušeném běhu (zavřený terminál, pád, restart) dokončí obnovu `pwsh tools/linux-verify.ps1 -RestoreOnly` (nic
nespouští ani neukončuje; běžící ověřovací AppImage nejdřív ukončete z jeho menu). Položku klíčenky v zamčené kolekci
skript smazat nemusí (Secret Service by chtěl potvrzení); vypíše ji a smažte ji ručně (GNOME: **Hesla a klíče**,
KDE: **KWalletManager**, položky `LayerPeek/…`).

`linux.profile-unchanged` na konci běhu porovná sledovaná místa profilu (`tools/profile-snapshot.ps1`, Linux od T-274)
se stavem na začátku; dokud ověřovací AppImage zůstává nainstalovaný, je `SKIP`.

## Body T-270 bez kontroly skriptu

Ručně podle T-270 (postup u každého bodu): ikony tiskáren a čitelnost ikony při různém škálování a motivu, GNOME bez
rozšíření AppIndicator, druhý uživatelský účet (T-261), prostředí bez Secret Service a bez serveru notifikací, okna na
X11 a Waylandu, DPI a klávesnice (T-260), zamčení, spánek a vypnutý displej (T-262), přesun AppImage a složka bez práva
zápisu (T-266, T-259), aktualizace přes skutečný feed GitHubu (první vydání pro Linux), první běh CI na `develop`
(T-265) a postup instalace z příručky krok za krokem (T-269).
