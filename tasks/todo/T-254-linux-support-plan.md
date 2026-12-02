---
id: T-254
title: Linux – plán podpory, rozhodnutí o rozsahu a platformní vrstva (série T-254 až T-270)
status: todo
owner: architect
priority: P2
platform: all
depends_on: []
---

> **Rozhodnutí uživatele 2026-11-29:** LayerPeek bude podporovat Linux. Rozsah je pevný (viz „Rozhodnutí o rozsahu“
> níže); úkoly série jsou T-255 až T-270 s novou hodnotou `platform: linux` (implementace a ověření jen na počítači nebo
> ve VM s Linuxem, obdoba `macos`; pravidlo v `tasks/README.md`).

## Cíl
Zapsat rozhodnutí uživatele o podpoře Linuxu, rozdělit práci na úkoly pro jednoho vývojářského agenta, popsat
platformní vrstvu Linuxu v `docs/architecture.md`, připravit osnovu oddílu Linux v `docs/prerequisites.md` a nechat
uživatele rozhodnout průřezové otázky (knihovna D-Bus, způsob sestavení `linux-arm64`), na kterých stojí ostatní úkoly
série.

## Rozhodnutí o rozsahu (uživatel 2026-11-29)

| Oblast | Rozhodnutí |
|---|---|
| Distribuce | Debian 12 a 13 a odvozené (Ubuntu, Kubuntu, Linux Mint, Pop!_OS včetně prostředí COSMIC), Fedora a odvozené, openSUSE Tumbleweed, Arch (přes AUR), Raspberry Pi OS 64bit |
| Architektury | `linux-x64` a `linux-arm64` – **obě už ve fázi 1** (kvůli Raspberry Pi OS 64bit) |
| Prostředí plochy | KDE Plasma, XFCE, Cinnamon, COSMIC, plocha Raspberry Pi OS (labwc) a GNOME. **GNOME jen s rozšířením AppIndicator**: příručka popíše jeho instalaci, aplikace pozná chybějícího hostitele tray ikony a řekne to uživateli |
| Minimální glibc | **2.35** (sestavení v kontejneru / prostředí Ubuntu 22.04) |
| Testování před vydáním | ruční referenční sada před každým vydáním: **Debian 13 KDE, Ubuntu 24.04 GNOME, Fedora KDE, Pop!_OS COSMIC, Raspberry Pi OS 64bit na Raspberry Pi 5**; vše ostatní „best effort“ (chyby se opravují, netestuje se). Raspberry Pi 4 je od 2026-11-29 „best effort“; Pop!_OS COSMIC se ověřuje ve VM, a pokud tam nepoběží použitelně, stane se „best effort“ (pravidlo v T-270) |
| Balení | všechny čtyři cesty: **AppImage přes Velopack** (automatické aktualizace jako na Windows / macOS), **AUR PKGBUILD**, **.deb a .rpm** přiložené k GitHub Release (bez vlastního repozitáře apt/dnf), **Flathub** |
| Nepodporováno | 32bitové systémy, plochy bez hostitele tray ikony, čistý Wayland bez XWayland, systémy bez úložiště Secret Service (aplikace běží, ale hesla neuloží) |

## Rozsah
- **Pravidlo `platform: linux`** v `tasks/README.md` (hotovo v tomto úkolu): implementuje a ověřuje se jen na Linuxu
  (počítač nebo VM); žádný úkol `all`, `windows` ani `macos` na úkolu `linux` nezávisí; úkoly `linux` závisí na svém
  sdíleném protějšku. Nová tabulka „Linux (`linux`)“ v přehledu a sběrný ověřovací úkol T-270.
- **Rozpad do úkolů** (hotovo v tomto úkolu):

| Úkol | Obsah | Owner |
|---|---|---|
| T-255 | zelený build a testy na Linuxu, Native AOT publish `linux-x64` (bez FFmpeg), cesty dat podle XDG | qa-reviewer |
| T-256 | FFmpeg ze zdrojů pro `linux-x64` a `linux-arm64` (načítání `.so`, licence, zdroj u vydání) | core-dev |
| T-257 | úložiště hesel Secret Service | core-dev |
| T-258 | notifikace přes `org.freedesktop.Notifications`, ve Flatpaku portál | ui-dev |
| T-259 | autostart (XDG autostart, Flatpak Background portal) | ui-dev |
| T-260 | tray ikona a okna: chybějící hostitel tray, DBusMenu, XWayland, omezení Waylandu, písmo | ui-dev + ui-designer |
| T-261 | zabezpečení socketu jediné instance (`SO_PEERCRED`, složka) | core-dev |
| T-262 | systémové události: probuzení, zamčení (pauza kamery); vypnutý displej bez zamčení se neřeší | ui-dev |
| T-263 | výkon kamery na Raspberry Pi 5 (fáze 1 jen software), VAAPI jako druhý krok | core-dev |
| T-264 | aktualizace: `ReleaseOs.Linux`, `SHA256SUMS-linux.txt`, Velopack AppImage, kanály balíčků | ui-dev |
| T-265 | CI – job Linux x64 v kontejneru Ubuntu 22.04 + křížový publish arm64 | qa-reviewer |
| T-266 | vydání: build v kontejneru Ubuntu 22.04 (glibc 2.35), AppImage přes Velopack, `.tar.gz`, skripty vydání | qa-reviewer |
| T-267 | balíčky `.deb` / `.rpm` a AUR PKGBUILD | qa-reviewer |
| T-268 | Flathub (manifest, offline zdroje, oprávnění sandboxu) | qa-reviewer + ui-dev |
| T-269 | příručky ve všech 8 jazycích, README.md / README.cz.md | architect |
| T-270 | sběrný ověřovací úkol Linux (referenční sada) | qa-reviewer |

- **`docs/architecture.md`:** oddíl „Linux (plán T-254 až T-270)“ – platformní služby, jejich rozhraní v Core
  a umístění implementací v App (`src/LayerPeek.App/Platform/Linux/`), D-Bus, XWayland, balíčkové kanály (hotovo jako
  plán, doplněno o rozhodnutí 2026-11-29).
- **`docs/prerequisites.md`:** osnova oddílu „Linux“ (hotovo jako osnova; konkrétní balíčky doplní T-255, T-256, T-266).
- Po odpovědích uživatele zapsat rozhodnutí do tohoto úkolu, do dotčených úkolů série a do `docs/architecture.md`.

## Akceptační kritéria
- [x] Rozhodnutí uživatele 2026-11-29 zapsaná v tomto úkolu
- [x] Pravidlo `platform: linux`, tabulka Linux a sběrný úkol T-270 v `tasks/README.md`
- [x] Úkoly T-255 až T-270 založené s `depends_on`, ownerem a akceptačními kritérii
- [x] `docs/architecture.md` – oddíl Linux (plán)
- [x] `docs/prerequisites.md` – osnova oddílu Linux
- [x] Otázky 1 a 2 rozhodnuté uživatelem, rozhodnutí zapsané zde, v dotčených úkolech a v `docs/architecture.md`

## Průřezová rozhodnutí série (uživatel 2026-11-29, druhé kolo)

Odpovědi uživatele na otevřené otázky T-254 až T-270 (všechny 2026-11-29); podrobnosti jsou v jednotlivých úkolech.

| Oblast | Rozhodnutí | Úkoly |
|---|---|---|
| Knihovna D-Bus | **Tmds.DBus.Protocol přímo** (MIT, `IsTrimmable`, v AOT binárce už je přes `Avalonia.FreeDesktop` 12.1.6 → 0.94.1); explicitní `PackageReference` + `PackageVersion` v `Directory.Packages.props` **sladěná s verzí, kterou táhne Avalonia**, hlídaná automatickou kontrolou | T-257, T-258, T-259, T-260, T-262 |
| Prostředí buildu | **jeden kontejner Ubuntu 22.04** (glibc 2.35) v Docker Desktop s backendem WSL2 na Windows (licence Docker Personal, potvrzeno uživatelem); `linux-x64` nativně, `linux-arm64` **křížově** se sysroot arm64 (AOT i FFmpeg přes `aarch64-linux-gnu-gcc`); vydání se sestavují v něm. VM a Raspberry Pi 5 jen na testování | T-256, T-265, T-266, T-267 |
| Cesty dat | XDG: nastavení `~/.config/LayerPeek`, logy `~/.local/state/LayerPeek/logs`, cache `~/.cache/LayerPeek`; respektují `XDG_CONFIG_HOME` / `XDG_STATE_HOME` / `XDG_CACHE_HOME` | T-255 |
| ID aplikace | `io.github.pfoltynek.LayerPeek` (soubor `.desktop`, notifikace, Flatpak, AppStream); balíček a binárka `layerpeek` | T-258, T-259, T-266, T-267, T-268 |
| Okna a písmo | vždy X11 / XWayland (bez volby uživatele); spolehlivě rozpoznané nefunkční volby zakázané s vysvětlením, zbytek v příručce; písmo Inter; barevné ikony tray jako na Windows | T-255, T-260 |
| Bez hostitele tray | malé okno s vysvětlením, návodem (rozšíření AppIndicator), odkazem do příručky a tlačítky Nastavení a Konec; sledování a notifikace běží dál | T-260 |
| Notifikace | Flatpak portál `org.freedesktop.portal.Notification`, ostatní kanály přímo `org.freedesktop.Notifications`; tlačítko nastavení oznámení OS se na Linuxu skryje | T-258 |
| Hesla | Secret Service přímo přes D-Bus (bez libsecret), jen relace `plain`; ve Flatpaku stejný kód přes `--talk-name=org.freedesktop.secrets`; chybějící služba = hláška u pole hesla v Nastavení + řádek v Diagnostice s odkazem do příručky; bez migrace | T-257, T-268 |
| Autostart | jako instalátor Windows: výchozí zapnuto u AppImage / deb / rpm / AUR / Flatpak, jen pro uživatele (`~/.config/autostart`, žádné `/etc/xdg/autostart`); `.tar.gz` bez autostartu; přesunutý AppImage tiše opraví cestu při startu | T-259 |
| Aktualizace | AppImage přes Velopack; deb / rpm / AUR / `.tar.gz` jen upozornění s odkazem na stránku vydání; Flathub kontrola vypnutá; jeden `SHA256SUMS-linux.txt` pro obě architektury, nahraný poslední | T-264, T-266 |
| Kamera | fáze 1 jen softwarové dekódování (bez libva); VAAPI jako druhý krok v T-263, pak výchozí „Automaticky“ s náhradou softwarem; libva (MIT) přibalená v AppImage a `.tar.gz`, závislost balíčků deb / rpm / AUR, ve Flatpaku z runtime; bez ovladače VAAPI software; bez `h264_v4l2m2m` | T-263 |
| Vydání | Linux v nejbližším řádném vydání po dokončení série (žádné samostatné předběžné vydání); README a příručky označí Linux jako beta, dokud neprojde referenční sada (T-270); i `.tar.gz` | T-266, T-269 |
| Balení | nfpm (MIT, jen nástroj buildu, nepřibaluje se); deb / rpm bez GPG podpisu (ověření přes `SHA256SUMS-linux.txt`); AUR `layerpeek-bin` z vydaného `.tar.gz`, účet AUR uživatele, PKGBUILD generuje skript vydání; Flathub runtime `org.freedesktop.Platform`, vydavatel uživatel přes GitHub, žádost o ověření vývojáře | T-266, T-267, T-268 |
| CI | `ubuntu-24.04` se stejným obrazem kontejneru Ubuntu 22.04 jako vydání; integrační testy Secret Service a notifikací pod `dbus-run-session` (+ `gnome-keyring` v kontejneru) | T-265 |
| Ověřování | jen ruční postup `docs/linux-manual-testing.md` (bez `tools/linux-verify.ps1`); VM Hyper-V / VirtualBox na Windows (referenční sada x64), VM UTM / Parallels na Macu (`linux-arm64`), Raspberry Pi 5 s Raspberry Pi OS 64bit; Raspberry Pi OS zůstává v referenční sadě, jen na Pi 5 (Pi 4 „best effort“); COSMIC ve VM, při nepoužitelném běhu „best effort“ | T-270 |
| Systémové události | jen spánek / probuzení (logind) a zamčení obrazovky; vypnutý displej bez zamčení se neřeší | T-262 |
| Jediná instance | socket v `$XDG_RUNTIME_DIR/LayerPeek/` (náhrada: dnešní složka podle uživatele v dočasné složce) + kontrola `SO_PEERCRED` | T-261 |

**Pravidlo pro Tmds.DBus.Protocol** (potvrzeno uživatelem 2026-11-29): `PackageReference` a `PackageVersion` přidá ten z úkolů T-257, T-258, T-259,
T-260, T-262, který se implementuje jako první, spolu se sdíleným připojením k sběrnici v
`src/LayerPeek.App/Platform/Linux/` a automatickou kontrolou (test nebo MSBuild cíl), která selže, když se
`PackageVersion` rozejde s verzí, kterou vyžaduje `Avalonia.FreeDesktop` (např. po aktualizaci Avalonie). Ostatní úkoly
je použijí. V poznámkách uvést licenci (MIT) a kompatibilitu s AOT / trimováním (`IsTrimmable`, bez reflexe; generátor
`Tmds.DBus.Generator` se nepoužije, pokud ho uživatel neschválí).

**Kontejner buildu** (potvrzeno uživatelem 2026-11-29): definici obrazu (`build/linux/Dockerfile`: Ubuntu 22.04, .NET SDK podle `global.json`, clang,
toolchain FFmpeg, `gcc-aarch64-linux-gnu` a sysroot arm64) založí T-256 (křížový překlad FFmpeg a AOT `linux-arm64`),
T-265 ho použije v CI a T-266 / T-267 ho rozšíří o `pwsh`, `vpk` a nfpm.

## Otevřené otázky
1. ~~Knihovna pro D-Bus~~ → **Tmds.DBus.Protocol přímo**, `PackageVersion` sladěná s verzí z `Avalonia.FreeDesktop`
   a hlídaná automatickou kontrolou (rozhodnuto 2026-11-29).
2. ~~Sestavení `linux-arm64` a místo buildu vydání~~ → **varianta (a)**: jeden kontejner Ubuntu 22.04 v Docker Desktop
   (WSL2) na Windows, `linux-x64` nativně, `linux-arm64` křížově se sysroot arm64 (AOT i FFmpeg); vydání se sestavují
   tam, VM a Raspberry Pi 5 jen na testování (rozhodnuto 2026-11-29).

**Odchylky implementace ve forku (2026-12-01):** linuxový port ve forku (`vkantos/LayerPeek`, větev `feature/linux-support`) vznikl podle rozpadu z 2026-11-28 a je
přečíslovaný na tuto sérii (mapování v poznámkách níže). Většina služeb je implementovaná, ale některá rozhodnutí se liší
od tohoto plánu. Každý bod rozhodne správce: buď přijme stav forku, nebo zůstane u plánu (pak zbývající práce
zůstane v příslušném úkolu).

3. **Okna – backend:** fork má výchozí nativní Wayland (`Avalonia.Wayland` 12.1.6, MIT) s volbou X11/XWayland
   v Nastavení a přepínačem `--x11`; plán říká vždy X11 / XWayland bez volby (T-260).
4. **Build a minimální glibc:** fork staví v kontejneru Ubuntu 24.04 (glibc 2.39, `build/linux/Containerfile`,
   `build/linux/container.sh`, Podman nebo Docker na Linuxu); plán říká Ubuntu 22.04 (glibc 2.35) v Docker Desktop na
   Windows (T-255, T-256, T-265, T-266).
5. **Architektury:** fork jen `linux-x64`; plán `linux-arm64` už ve fázi 1 (Raspberry Pi OS na Pi 5) (T-256, T-265,
   T-266).
6. **Balení a kanály:** fork jen AppImage přes Velopack (navíc přidání do nabídky aplikací při prvním spuštění
   a odinstalace z Nastavení); plán navíc `.tar.gz`, `.deb` / `.rpm`, AUR, Flathub a rozpoznání kanálu (T-264, T-266
   až T-268).
7. **Secret Service – relace:** fork šifruje přenos (`dh-ietf1024-sha256-aes128-cbc-pkcs7`, zálohou `plain`); plán jen
   `plain` (T-257).
8. **Bez hostitele tray:** fork ukáže lokalizovanou zprávu a skončí; plán okno s návodem, aplikace běží dál (T-260).
9. **Autostart:** fork soubor `LayerPeek.desktop` a nabídka při prvním spuštění AppImage; plán
   `io.github.pfoltynek.LayerPeek.desktop` a výchozí zapnutí (T-259).
10. **Snímky UI na Linuxu:** fork má referenční sadu `tests/LayerPeek.App.UiTests/Snapshots/linux/` z buildovacího
    kontejneru; plán porovnání snímků na Linuxu přeskakuje (T-255).
11. **Testy D-Bus:** fork testuje proti falešným službám, integrace s `gnome-keyring` pod `dbus-run-session` chybí
    (T-257, T-265).
12. **Hardwarové dekódování:** uživatel forku 2026-11-29 rozhodl VA-API neimplementovat; plán má VAAPI jako druhý krok
    (T-263).
13. **Ověřování:** fork má matici M1–M5 (Ubuntu/Kubuntu 24.04 a 26.04, nejnovější ne-LTS, Debian stable,
    Arch/CachyOS; GNOME a KDE; Wayland a X11), skript `tools/linux-verify.ps1` (T-275) a testovací VM `tools/test-vms`
    (T-276, T-280 až T-284); plán ruční referenční sadu bez skriptu (T-270).

Otázky 1 a 2 jsou rozhodnuté; otázky 3 až 13 (odchylky forku) čekají na rozhodnutí správce.
 Blokující otázky plánu jsou rozhodnuté; úkol zůstává v `todo/` jako plán série.

## Poznámky k implementaci
2026-11-29 (architect): založena série T-255 až T-270, pravidlo `platform: linux` v `tasks/README.md`, oddíl Linux
v `docs/architecture.md` (plán) a osnova v `docs/prerequisites.md`. Úkol zůstává v `todo/`, dokud uživatel nerozhodne
otázky 1 a 2.
2026-11-29 (architect): zapsané odpovědi uživatele na otázky celé série (oddíl „Průřezová rozhodnutí série“),
rozhodnutí promítnutá do T-255 až T-270, `docs/architecture.md` a `docs/prerequisites.md`. Blokující otázky jsou
rozhodnuté, úkol zůstává v `todo/` jako plán. T-259 nově závisí na T-264 (rozpoznání kanálu pro výchozí stav
autostartu).
2026-11-29 (architect, třetí kolo): uživatel rozhodl doplňující otázky T-257 (4, 5), T-263 (4), T-270 (3, 4), složku
logů `~/.local/state/LayerPeek/logs` a potvrdil strukturální návrhy (Dockerfile v T-256, pravidlo pro
Tmds.DBus.Protocol, závislost T-259 na T-264, zakázané volby s vysvětlením u HW dekódování ve fázi 1 a u aktualizací ve
Flatpaku). V sérii nezůstává žádná otevřená otázka.
2026-12-01 (fork): linuxový port z forku přečíslovaný na tuto sérii. Mapování původních úkolů forku: T-252 → T-273,
T-253 + T-254 + T-264 → T-255, T-255 + T-256 + T-260 → T-260, T-257 → T-261, T-258 → T-257, T-259 → T-258,
T-261 → T-262, T-262 → T-256, T-263 → T-263, T-265 → T-264 + T-266, T-266 → T-259, T-267 → T-265, T-269 → T-269,
T-270 → T-270; úkoly bez protějšku v plánu dostaly nová čísla: T-268 → T-274 (E2E a vývojářské skripty), T-271 → T-275
(`tools/linux-verify.ps1`), T-272 → T-276 (testovací VM, průzkum), T-273 → T-277 a T-274 → T-278 (plná kontrola
větve na Windows a macOS), T-275 → T-279 (upstream report SNI v Avalonii), T-276 až T-280 → T-280 až T-284 (testovací
VM). Odchylky od plánu jsou otázky 3 až 13 výše.
