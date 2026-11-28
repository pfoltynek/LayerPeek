---
id: T-269
title: Linux – uživatelská dokumentace (README, příručky ve všech jazycích, CHANGELOG, snímky)
status: todo
owner: ui-dev
priority: P2
platform: linux
depends_on: [T-256, T-258, T-259, T-260, T-265, T-266]
---

## Cíl
Před prvním vydáním pro Linux musí veřejná a uživatelská dokumentace Linux popisovat: podporované distribuce a prostředí,
instalaci, odinstalaci, kde jsou data a logy, omezení (Wayland, GNOME bez AppIndicator, bez Secret Service).

## Rozsah
- `README.md` (anglicky) a `README.cz.md` (česky, synchronně): odznak platforem (dnes „Windows 10/11 | macOS (Apple
  Silicon)“), texty o oznamovací oblasti, notifikacích a heslech („Windows Credential Manager or the macOS Keychain“),
  instalace pro Linux, požadavky.
- `manuals/<lang>/manual.md` – všech 8 jazyků (`manuals/en` je zdroj; cs, de, es, fr, it, pl, sk): oddíly pro Linux
  v jednom souboru vedle Windows a macOS (instalace, ikona v panelu a rozšíření AppIndicator pro GNOME, klávesové zkratky,
  složky dat/logů z T-254, klíčenka T-258, autostart T-266, omezení Waylandu T-260, kamera a FFmpeg T-262, odinstalace).
- `CHANGELOG.md`: položka o podpoře Linuxu.
- Snímky `docs/images/<lang>/`: pokud se v příručce zobrazují platformně odlišné snímky, doplnit linuxové (vykresluje
  aplikace, viz postup v `docs/`), jinak zapsat, že se použijí stávající.
- `docs/prerequisites.md`: kontrola, že linuxový oddíl (T-253, T-262, T-264) odpovídá skutečnosti.

## Akceptační kritéria
- [ ] README.md a README.cz.md uvádějí Linux se stejným obsahem
- [ ] Všech 8 příruček má linuxové oddíly se stejným obsahem jako anglický zdroj
- [ ] Postup instalace z příručky ověřený na referenční distribuci (nebo bod v T-270)
- [ ] CHANGELOG.md má položku
- [ ] `dotnet build` a `dotnet test` bez chyb a varování (testy kontrolující příručky/odkazy, pokud existují)

## Otevřené otázky
- (žádné vlastní; obsah závisí na rozhodnutích v T-253, T-254, T-256, T-258, T-260, T-262, T-265, T-266)

## Poznámky k implementaci
(vyplní agent po dokončení)
