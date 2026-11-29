---
id: T-269
title: Linux – uživatelská dokumentace (README, příručky ve všech jazycích, CHANGELOG, snímky)
status: todo
owner: ui-dev
priority: P2
platform: linux
depends_on: [T-254, T-256, T-258, T-259, T-260, T-262, T-265, T-266]
---

## Cíl
Před prvním vydáním pro Linux (až po celém rozpadu T-253 až T-271, rozhodnutí uživatele 2026-11-28) musí veřejná
a uživatelská dokumentace Linux popisovat: podporované distribuce a prostředí (Ubuntu/Kubuntu LTS 24.04 a 26.04 a nejnovější
ne-LTS, Debian stable GNOME/KDE, Arch/CachyOS KDE/GNOME; KDE Plasma 5.27+ / 6 a GNOME s AppIndicator oficiálně; Ubuntu
22.04 a Fedora podporované nejsou), instalaci AppImage,
aktualizace, odinstalaci, kde jsou data a logy, omezení (Wayland, GNOME bez AppIndicator, bez Secret Service).

## Rozsah
- `README.md` (anglicky) a `README.cz.md` (česky, synchronně): odznak platforem (dnes „Windows 10/11 | macOS (Apple
  Silicon)“), texty o oznamovací oblasti, notifikacích a heslech („Windows Credential Manager or the macOS Keychain“),
  instalace pro Linux, požadavky.
- `manuals/<lang>/manual.md` – všech 8 jazyků (`manuals/en` je zdroj; cs, de, es, fr, it, pl, sk): oddíly pro Linux
  v jednom souboru vedle Windows a macOS: instalace AppImage do složky s právem zápisu (např. `~/Applications`), FUSE /
  `libfuse2` podle distribuce (T-265), přidání do nabídky a autostart při prvním spuštění (T-265, T-266), ikona v panelu
  a rozšíření AppIndicator pro GNOME (bez něj aplikace skončí se zprávou, T-256), Wayland jako výchozí a volba X11 v Nastavení i
  přepínač `--x11` (T-256), omezení Waylandu – pozice oken kamery se neukládá, „vždy navrchu“ malého náhledu přes pravidlo okna KWin
  (postup krok za krokem podle app-id z T-260: třída okna `LayerPeek.MiniPreview`, vlastnost „Ponechat nad ostatními“; na
  KDE Plasma 5 / Kubuntu 24.04 jediná cesta), klávesové zkratky, složky XDG (T-254), klíčenka a co dělat bez
  Secret Service (T-258), kamera (T-262), odinstalace tlačítkem „Odinstalovat“ v Nastavení a ručním smazáním AppImage (T-265).
- `CHANGELOG.md`: položka o podpoře Linuxu.
- Snímky `docs/images/<lang>/`: pokud se v příručce zobrazují platformně odlišné snímky, doplnit linuxové (vykresluje
  aplikace, viz postup v `docs/`), jinak zapsat, že se použijí stávající.
- `docs/prerequisites.md`: kontrola, že linuxový oddíl (T-253, T-262, T-264) odpovídá skutečnosti.

> **Poznámka z T-265 (2026-11-29):** příručka má popsat: uložení AppImage do složky s právem zápisu (`~/Applications`)
> a `chmod +x`; FUSE (statický runtime potřebuje jen `fusermount3` / `fusermount`, balíček `fuse3`; nouzově
> `--appimage-extract-and-run`); okno prvního spuštění a sekci Nabídka aplikací; „Odinstalovat…“ a ruční smazání dat
> (`~/.config/LayerPeek`, `~/.local/share/LayerPeek`, `~/.local/state/LayerPeek`, `~/.cache/LayerPeek`, hesla v klíčence
> pod službou LayerPeek); že aktualizace stahuje Velopack do `/var/tmp`.

## Akceptační kritéria
- [ ] README.md a README.cz.md uvádějí Linux se stejným obsahem
- [ ] Všech 8 příruček má linuxové oddíly se stejným obsahem jako anglický zdroj
- [ ] Postup instalace z příručky ověřený na referenční distribuci (nebo bod v T-270)
- [ ] CHANGELOG.md má položku
- [ ] `dotnet build` a `dotnet test` bez chyb a varování (testy kontrolující příručky/odkazy, pokud existují)

> **Poznámka z T-256 (2026-11-29):** příručka má popsat volbu „Používat X11 (XWayland) místo Waylandu“ (Nastavení →
> Obecné, platí po restartu), nouzový přepínač `--x11` a proměnnou `LAYERPEEK_X11=1` (když aplikace na Waylandu
> nenastartuje) a pro GNOME instalaci rozšíření AppIndicator. Okno „LayerPeek nemá ikonu v oznamovací oblasti“ odkazuje
> zatím na začátek příručky (`UserManual.UriFor`); po napsání kapitoly ho přesměrovat na její kotvu (obdoba
> `UserManual.SecurityChapterUriFor`).

## Otevřené otázky
- (žádné vlastní; obsah závisí na rozhodnutích v T-253, T-254, T-256, T-258, T-260, T-262, T-265, T-266)

## Poznámky k implementaci
(vyplní agent po dokončení)
