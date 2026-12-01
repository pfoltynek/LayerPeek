---
id: T-269
title: Linux – uživatelská dokumentace (README, příručky ve všech jazycích, CHANGELOG, snímky)
status: done
owner: ui-dev
priority: P2
platform: linux
depends_on: [T-255, T-260, T-257, T-258, T-260, T-256, T-266, T-259]
---

## Cíl
Před prvním vydáním pro Linux (až po celém rozpadu T-254 až T-270 a T-274 až T-284, rozhodnutí uživatele 2026-11-28) musí veřejná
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
  `libfuse2` podle distribuce (T-266), přidání do nabídky a autostart při prvním spuštění (T-266, T-259), ikona v panelu
  a rozšíření AppIndicator pro GNOME (bez něj aplikace skončí se zprávou, T-260), Wayland jako výchozí a volba X11 v Nastavení i
  přepínač `--x11` (T-260), omezení Waylandu – pozice oken kamery se neukládá, „vždy navrchu“ malého náhledu přes pravidlo okna KWin
  (postup krok za krokem podle app-id z T-260: třída okna `LayerPeek.MiniPreview`, vlastnost „Ponechat nad ostatními“; na
  KDE Plasma 5 / Kubuntu 24.04 jediná cesta), klávesové zkratky, složky XDG (T-255), klíčenka a co dělat bez
  Secret Service (T-257), kamera (T-256), odinstalace tlačítkem „Odinstalovat“ v Nastavení a ručním smazáním AppImage (T-266).
- `CHANGELOG.md`: položka o podpoře Linuxu.
- Snímky `docs/images/<lang>/`: pokud se v příručce zobrazují platformně odlišné snímky, doplnit linuxové (vykresluje
  aplikace, viz postup v `docs/`), jinak zapsat, že se použijí stávající.
- `docs/prerequisites.md`: kontrola, že linuxový oddíl (T-255, T-256, T-255) odpovídá skutečnosti.

> **Poznámka z T-266 (2026-11-29):** příručka má popsat: uložení AppImage do složky s právem zápisu (`~/Applications`)
> a `chmod +x`; FUSE (statický runtime potřebuje jen `fusermount3` / `fusermount`, balíček `fuse3`; nouzově
> `--appimage-extract-and-run`); okno prvního spuštění a sekci Nabídka aplikací; „Odinstalovat…“ a ruční smazání dat
> (`~/.config/LayerPeek`, `~/.local/share/LayerPeek`, `~/.local/state/LayerPeek`, `~/.cache/LayerPeek`, hesla v klíčence
> pod službou LayerPeek); že aktualizace stahuje Velopack do `/var/tmp`.

## Akceptační kritéria
- [x] README.md a README.cz.md uvádějí Linux se stejným obsahem
- [x] Všech 8 příruček má linuxové oddíly se stejným obsahem jako anglický zdroj
- [x] Postup instalace z příručky ověřený na referenční distribuci (nebo bod v T-270) → přesunuto do T-270
- [x] CHANGELOG.md má položku
- [x] `dotnet build` a `dotnet test` bez chyb a varování (testy kontrolující příručky/odkazy, pokud existují)

> **Poznámka z T-260 (2026-11-29):** příručka má popsat volbu „Používat X11 (XWayland) místo Waylandu“ (Nastavení →
> Obecné, platí po restartu), nouzový přepínač `--x11` a proměnnou `LAYERPEEK_X11=1` (když aplikace na Waylandu
> nenastartuje) a pro GNOME instalaci rozšíření AppIndicator. Okno „LayerPeek nemá ikonu v oznamovací oblasti“ odkazuje
> zatím na začátek příručky (`UserManual.UriFor`); po napsání kapitoly ho přesměrovat na její kotvu (obdoba
> `UserManual.SecurityChapterUriFor`).

## Otevřené otázky
- (žádné vlastní; obsah závisí na rozhodnutích v T-255, T-255, T-260, T-257, T-260, T-256, T-266, T-259)

## Poznámky k implementaci
**Příručky (`manuals/<jazyk>/manual.md`, všech 8).** Číslování kapitol zůstává (kotva kapitoly 14 hlídaná
`UserManualTests`); Linux přibyl do stávajících kapitol a jako nová podkapitola **2.3 Linux** (kotva `23-linux` je ve
všech jazycích stejná):
- hlavička a úvod (Linux od prvního vydání, které ho nabídne; odkaz na 2.3), kapitola 1 (podporované distribuce
  a prostředí, nepodporované Ubuntu 22.04 a Fedora);
- 2.3: AppImage do `~/Applications`, povolení spouštění / `chmod +x`, FUSE (`fuse3`, ne `libfuse2`,
  `--appimage-extract-and-run`), okno „Set up LayerPeek“ a přesun, ikona v panelu (KDE, GNOME s AppIndicator, okno bez
  oznamovací oblasti), Wayland / X11 (`--x11`, `LAYERPEEK_X11=1`, volba v Obecné), hesla (Secret Service, bez klíčenky);
- 3.2 (kde je ikona, heslo v klíčence), 4.2 (klik), 5.1 (F11 i v Linuxu), 5.2 (Wayland: pravidlo KWin přes Alt+F3 pro
  třídu `LayerPeek.MiniPreview`, GNOME Alt+Space), 7 (služba upozornění, `dunst`/`mako`), 8 (složka Videa XDG), 11.4
  (volba X11), 11.5 (spouštění po přihlášení, Nabídka aplikací, Odinstalovat), 11.6 (Automaticky = procesor), 12
  (aktualizace AppImage, `/var/tmp`, složka bez zápisu), 13 (tabulka XDG), 14.5 (`update-ca-certificates`,
  `trust anchor`), 15 (žádná ikona, nespuštění, ztracené heslo), 16 (Odinstalovat… a smazání dat a položek klíčenky).
Názvy prvků UI LayerPeek přesně podle `Strings.<jazyk>.resx`; názvy prvků KDE/GNOME v anglické podobě s poznámkou
„názvy podle anglického prostředí“ (čeština navíc „Ponechat nad ostatními“ z T-260). Pasáže vložené skriptem podle
struktury (stejné místo ve všech jazycích), všechny vnitřní odkazy `(#…)` ověřené proti nadpisům; francouzština
s nezlomitelnou mezerou před `: ; ? !`. `manuals/README.md` zmiňuje Linux.

**Odkaz z aplikace.** Okno „LayerPeek nemá ikonu v oznamovací oblasti“ (T-260) otevírá
`UserManual.LinuxChapterUriFor` (`…/manual.md#23-linux`) místo začátku příručky. Testy
`TheLinuxChapterIsAHeadingOfTheManualOfItsLanguage` (8 jazyků) a `TheLinuxChapterOfAnUntranslatedLanguageIsTheEnglishOne`.

**README.md / README.cz.md** (synchronně): odznak platforem s Linuxem, ikona / notifikace / hesla, složka Videa,
řádek v tabulce platforem, oddíl „Linux (x64)“ v instalaci, nastavení (X11, Spouštět po přihlášení, aktualizace
AppImage), tabulka dat se sloupcem Linux, build ze zdrojů (`clang`, `lld`, `linux-x64`), komponenty třetích stran
(zdroje FFmpeg pro Linux a runtime AppImage s libfuse LGPL-2.1).

**CHANGELOG.md:** položka „Linux (x64)“ v `[Unreleased] → Added`.

**Snímky:** příručky a README používají snímky oken vykreslené aplikací (stejné na všech OS, `docs/images/<jazyk>/`);
žádný snímek není platformně odlišný, linuxové se nepřidávají.

**`docs/prerequisites.md`:** linuxový oddíl odpovídá (T-255, T-256, T-255, T-274); opraveny dva zastaralé odkazy
(první vydání po T-254 až T-270 a T-274 až T-284, ladicí symboly do AppImage nejdou).

**Přesunuto do T-270:** ověření postupu instalace z příručky na Kubuntu 24.04, CachyOS KDE a Ubuntu GNOME včetně
přesných názvů položek KDE / GNOME (pravidlo okna, nastavení oznamovací oblasti, Seahorse, KWalletManager) a důvěry
certifikátu.
