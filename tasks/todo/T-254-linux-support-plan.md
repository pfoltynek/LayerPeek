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
| Testování před vydáním | ruční referenční sada před každým vydáním: **Debian 13 KDE, Ubuntu 24.04 GNOME, Fedora KDE, Pop!_OS COSMIC, Raspberry Pi OS 64bit (Pi 4 / Pi 5)**; vše ostatní „best effort“ (chyby se opravují, netestuje se) |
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
| T-258 | notifikace přes `org.freedesktop.Notifications` | ui-dev |
| T-259 | autostart (XDG autostart, Flatpak Background portal) | ui-dev |
| T-260 | tray ikona a okna: chybějící hostitel tray, DBusMenu, XWayland, omezení Waylandu, písmo | ui-dev + ui-designer |
| T-261 | zabezpečení socketu jediné instance (`SO_PEERCRED`, složka) | core-dev |
| T-262 | systémové události: probuzení, zamčení, spořič / vypnutý displej (pauza kamery) | ui-dev |
| T-263 | hardwarové dekódování VAAPI a výkon na Raspberry Pi | core-dev |
| T-264 | aktualizace: `ReleaseOs.Linux`, `SHA256SUMS-linux.txt`, Velopack AppImage, kanály balíčků | ui-dev |
| T-265 | CI – job Linux x64 (+ arm64) | qa-reviewer |
| T-266 | vydání: build v prostředí glibc 2.35, AppImage přes Velopack, skripty vydání | qa-reviewer |
| T-267 | balíčky `.deb` / `.rpm` a AUR PKGBUILD | qa-reviewer |
| T-268 | Flathub (manifest, offline zdroje, oprávnění sandboxu) | qa-reviewer + ui-dev |
| T-269 | příručky ve všech 8 jazycích, README.md / README.cz.md | architect |
| T-270 | sběrný ověřovací úkol Linux (referenční sada) | qa-reviewer |

- **`docs/architecture.md`:** oddíl „Linux (plán T-254 až T-270)“ – platformní služby, jejich rozhraní v Core
  a umístění implementací v App (`src/LayerPeek.App/Platform/Linux/`), D-Bus, XWayland, balíčkové kanály (hotovo jako
  plán; po odpovědích na otázky 1–2 doplnit).
- **`docs/prerequisites.md`:** osnova oddílu „Linux“ (hotovo jako osnova; konkrétní balíčky doplní T-255, T-256, T-266).
- Po odpovědích uživatele zapsat rozhodnutí do tohoto úkolu, do dotčených úkolů série a do `docs/architecture.md`.

## Akceptační kritéria
- [x] Rozhodnutí uživatele 2026-11-29 zapsaná v tomto úkolu
- [x] Pravidlo `platform: linux`, tabulka Linux a sběrný úkol T-270 v `tasks/README.md`
- [x] Úkoly T-255 až T-270 založené s `depends_on`, ownerem a akceptačními kritérii
- [x] `docs/architecture.md` – oddíl Linux (plán)
- [x] `docs/prerequisites.md` – osnova oddílu Linux
- [ ] Otázky 1 a 2 rozhodnuté uživatelem, rozhodnutí zapsané zde, v dotčených úkolech a v `docs/architecture.md`

## Otevřené otázky
1. **Knihovna pro D-Bus** (notifikace T-258, Background portal T-259, detekce hostitele tray T-260, systémové události
   T-262, případně Secret Service T-257): zjištěno 2026-11-29, že `Avalonia.FreeDesktop` 12.1.6 (součást
   `Avalonia.Desktop`) už závisí na **Tmds.DBus.Protocol 0.94.1** (MIT, https://github.com/tmds/Tmds.DBus). Možnosti:
   - (a) používat **Tmds.DBus.Protocol přímo** (explicitní `PackageReference` + `PackageVersion` sladěná s verzí,
     kterou táhne Avalonia; kompatibilitu s Native AOT a trimováním ověřit – nízkoúrovňové API bez reflexe, generátor
     `Tmds.DBus.Generator` by byl další nástroj);
   - (b) vlastní minimální klient D-Bus nad Unix socketem (bez závislosti, víc vlastního kódu a testů);
   - (c) nativní knihovny přes `[LibraryImport]` (libnotify LGPL-2.1+, libdbus AFL/GPL-2) nebo nástroje
     (`notify-send`, `gdbus`) – další běhové závislosti, akce notifikací přes CLI nejdou spolehlivě.
2. **Sestavení `linux-arm64`** (AOT i FFmpeg; T-256, T-265, T-266) při minimální glibc 2.35:
   - (a) křížový překlad na x64 v kontejneru Ubuntu 22.04 se sysroot arm64 (Native AOT křížový překlad pro Linux
     popisuje https://learn.microsoft.com/dotnet/core/deploying/native-aot/cross-compile ; FFmpeg s
     `--enable-cross-compile --arch=aarch64` a `aarch64-linux-gnu-gcc`);
   - (b) nativní build na arm64 (Raspberry Pi 5, VM arm64 nebo běžec GitHub Actions `ubuntu-24.04-arm` / `ubuntu-22.04-arm`
     – pro veřejné repozitáře zdarma; vydání se ale sestavují lokálně);
   - (c) emulace `qemu-user` v kontejneru arm64 (pomalé, hlavně FFmpeg).
   Kde se mají sestavovat vydání pro Linux (vlastní počítač s Linuxem, VM na Windows/Macu, WSL2)?

## Poznámky k implementaci
2026-11-29 (architect): založena série T-255 až T-270, pravidlo `platform: linux` v `tasks/README.md`, oddíl Linux
v `docs/architecture.md` (plán) a osnova v `docs/prerequisites.md`. Úkol zůstává v `todo/`, dokud uživatel nerozhodne
otázky 1 a 2.
