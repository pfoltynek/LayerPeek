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
omezení na Waylandu / XWayland. Podpora Linuxu je v README i příručkách označená jako **beta**, dokud neprojde
referenční sada T-270 (rozhodnuto 2026-11-29).

## Rozsah
- **Příručka (`manuals/en/manual.md`, pak 7 překladů):**
  - označení **beta** u Linuxu (do průchodu referenční sady T-270);
  - podporované distribuce, architektury (`x86_64`, `aarch64`), plochy a minimální glibc 2.35 (T-254); co se
    nepodporuje (32bit, plochy bez tray, čistý Wayland bez XWayland, bez Secret Service = bez hesel); plochy, které
    T-260 přesune do „best effort“;
  - instalace a odinstalace: AppImage (spustitelný bit, FUSE 2 / `libfuse2t64` podle T-266, umístění souboru kvůli
    aktualizacím), `.tar.gz` (bez autostartu a samoaktualizace), `.deb` / `.rpm` (bez GPG podpisu – ověření přes
    `SHA256SUMS-linux.txt`), AUR `layerpeek-bin`, Flathub (oddíly kanálů z T-267 / T-268 doplní ty úkoly, až budou
    hotové);
  - GNOME: instalace a zapnutí rozšíření AppIndicator (Ubuntu ho má předinstalované jako „Ubuntu AppIndicators“,
    Fedora / Debian GNOME `gnome-shell-extension-appindicator`); okno, které aplikace ukáže bez hostitele tray
    (vysvětlení, návod, tlačítka Nastavení a Konec – T-260); na toto místo příručky odkazuje okno z aplikace;
  - hesla: Secret Service (GNOME Keyring, KWallet, KeePassXC), hláška u pole hesla a řádek v Diagnostice bez služby
    (T-257) – na toto místo příručky odkazují;
  - notifikace (bez tlačítka nastavení oznámení OS), autostart (výchozí zapnutý mimo `.tar.gz`), aktualizace podle
    kanálu: AppImage automaticky, deb / rpm / AUR / `.tar.gz` jen upozornění, Flathub přes Flatpak (T-258, T-259,
    T-264);
  - kamera: jen softwarové dekódování ve fázi 1, po kroku 2 T-263 VAAPI s náhradou softwarem; Raspberry Pi 5
    s doporučením podle měření, Raspberry Pi 4 „best effort“ (T-263);
  - omezení oken (vždy navrchu, umístění, zlomkové měřítko) podle zjištění T-260; Raspberry Pi – doporučení pro kameru
    podle měření T-263 (pokud je hotový);
  - řešení problémů: kde jsou logy a nastavení (`~/.config/LayerPeek`, `~/.local/state/LayerPeek/logs`,
    `~/.cache/LayerPeek`, respektují `XDG_*`; ve Flatpaku `~/.var/app/io.github.pfoltynek.LayerPeek/`; T-255),
    diagnostický balíček.
- **README.md / README.cz.md:** Linux v přehledu platforem (pořadí **Windows, macOS, Linux**) s označením **beta**,
  odkazy ke stažení, krátké požadavky. **Bez snímků obrazovky z Linuxu** (rozhodnuto 2026-11-29); headless rendering
  snímků v `docs/images/<lang>/` se o Linux nerozšiřuje.
- **`docs/troubleshooting.md`** (je-li relevantní) – Linux.
- Konzistence: shodná struktura nadpisů ve všech 8 jazycích (stávající testy příruček, pokud existují).

## Akceptační kritéria
- [ ] `manuals/en/manual.md` má oddíl Linux podle rozsahu; všech 7 překladů obsahově shodných
- [ ] `README.md` a `README.cz.md` zmiňují Linux (pořadí Windows, macOS, Linux; označení beta), podporované systémy
      a kanály instalace a jsou v souladu; žádné snímky obrazovky z Linuxu
- [ ] Postup odstranění označení beta po průchodu referenční sady (T-270) zapsaný v `docs/release.md`
- [ ] Odkazy v příručkách a README fungují (testy odkazů, pokud existují)
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. ~~Snímky obrazovky z Linuxu~~ → ne, stačí text (rozhodnuto 2026-11-29).
2. ~~Pořadí platforem v README a označení~~ → pořadí Windows, macOS, Linux; Linux označený jako beta, dokud neprojde
   referenční sada T-270 (rozhodnuto 2026-11-29, viz T-266 otázka 3).

## Poznámky k implementaci
(vyplní agent po dokončení)
