---
id: T-269
title: Linux – příručky ve všech 8 jazycích a README.md / README.cz.md (instalace, GNOME AppIndicator, omezení)
status: todo
owner: architect
priority: P2
platform: linux
depends_on: [T-257, T-258, T-259, T-260, T-264, T-266]
---

> Plán a rozhodnutí uživatele 2026-11-29: T-254. Navazuje na T-171 (příručka ve všech jazycích). Pravidlo CLAUDE.md:
> zdroj je `manuals/en/manual.md`, uživatelsky viditelná změna se promítne do všech `manuals/<lang>/manual.md`
> (cs, de, en, es, fr, it, pl, sk); `README.md` (EN) a `README.cz.md` se drží v souladu.

## Cíl
Uživatel Linuxu najde v příručce i v README, které distribuce a plochy jsou podporované, jak LayerPeek nainstalovat
(AppImage, deb, rpm, AUR, Flathub), jak na GNOME zapnout rozšíření AppIndicator, co dělat bez Secret Service a jaká jsou
omezení na Waylandu / XWayland.

## Rozsah
- **Příručka (`manuals/en/manual.md`, pak 7 překladů):**
  - podporované distribuce, architektury (`x86_64`, `aarch64`), plochy a minimální glibc 2.35 (T-254); co se
    nepodporuje (32bit, plochy bez tray, čistý Wayland bez XWayland, bez Secret Service = bez hesel);
  - instalace a odinstalace: AppImage (spustitelný bit, FUSE 2 / `libfuse2t64` podle T-266, umístění souboru kvůli
    aktualizacím), `.deb` / `.rpm`, AUR, Flathub (oddíly kanálů z T-267 / T-268 doplní ty úkoly, až budou hotové);
  - GNOME: instalace a zapnutí rozšíření AppIndicator (Ubuntu ho má předinstalované jako „Ubuntu AppIndicators“,
    Fedora / Debian GNOME `gnome-shell-extension-appindicator`), co aplikace ukáže bez něj (T-260 otázka 1);
  - hesla: Secret Service (GNOME Keyring, KWallet, KeePassXC), hláška bez služby (T-257);
  - notifikace, autostart, aktualizace podle kanálu (T-258, T-259, T-264);
  - omezení oken (vždy navrchu, umístění, zlomkové měřítko) podle zjištění T-260; Raspberry Pi – doporučení pro kameru
    podle měření T-263 (pokud je hotový);
  - řešení problémů: kde jsou logy a nastavení (cesty z T-255), diagnostický balíček.
- **README.md / README.cz.md:** Linux v přehledu platforem, odkazy ke stažení, krátké požadavky; snímky obrazovky
  z Linuxu jen podle otázky 1.
- **`docs/troubleshooting.md`** (je-li relevantní) – Linux.
- Konzistence: shodná struktura nadpisů ve všech 8 jazycích (stávající testy příruček, pokud existují).

## Akceptační kritéria
- [ ] `manuals/en/manual.md` má oddíl Linux podle rozsahu; všech 7 překladů obsahově shodných
- [ ] `README.md` a `README.cz.md` zmiňují Linux, podporované systémy a kanály instalace a jsou v souladu
- [ ] Odkazy v příručkách a README fungují (testy odkazů, pokud existují)
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Snímky obrazovky z Linuxu** v příručce a README (např. tray menu na KDE a GNOME): přidat, nebo stačí text?
   Snímky v `docs/images/<lang>/` dnes renderuje aplikace headless – mají se rozšířit o vzhled na Linuxu?
2. **Pořadí platforem v README** (Windows, macOS, Linux) a zda Linux v README označit jako novou / beta podporu u prvního
   vydání.

## Poznámky k implementaci
(vyplní agent po dokončení)
