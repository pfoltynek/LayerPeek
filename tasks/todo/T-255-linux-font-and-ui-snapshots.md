---
id: T-255
title: Linux – písmo aplikace a referenční snímky UI testů (`Snapshots/linux/`)
status: todo
owner: ui-designer + ui-dev
priority: P2
platform: linux
depends_on: [T-253]
---

## Cíl
Rozhodnout výchozí písmo oken na Linuxu, zkontrolovat rozložení pomocných oken s ním a založit linuxovou sadu
referenčních snímků UI testů, aby `dotnet test` na Linuxu procházel celý.

Stav: 156 snímkových testů v `tests/LayerPeek.App.UiTests` na Linuxu selže, protože neexistuje sada
`tests/LayerPeek.App.UiTests/Snapshots/linux/` (`SnapshotAssert.ReferenceSet.Linux`, každý OS má vlastní sadu; vytvoří se
s `LAYERPEEK_UPDATE_SNAPSHOTS=1`). `Platform/AppFont.UseAppFont` dává přibalené Inter jen na macOS (T-223); jinde platí
výchozí písmo Avalonie – na Windows Segoe UI, na Linuxu to, co vrátí fontconfig (liší se podle distribuce a nainstalovaných
písem, takže by se lišily i snímky a rozložení mezi stroji).

## Rozsah
- ui-designer: podle rozhodnutí (otázka 1) zkontrolovat Nastavení, Diagnostiku, O aplikaci, okno kamery a překryvy ve
  všech jazycích (nejdelší překlady de/fr) – texty se nesmí ořezávat ani překrývat; výsledek do poznámek, případné úpravy
  rozložení jako samostatné úkoly.
- ui-dev: větev pro Linux v `AppFont` (pokud se volí Inter), testy rozložení s písmem Linuxu (obdoba T-214 / T-223).
- Vygenerovat `Snapshots/linux/*.png` na Linuxu (`LAYERPEEK_UPDATE_SNAPSHOTS=1`), každý snímek prohlédnout okem a
  porovnat s Windows sadou; seznam souborů do poznámek. Ověřit, že snímky jsou stabilní při opakovaném běhu (vyhlazení
  písma, hinting) – jinak navrhnout toleranci jako otevřenou otázku.
- Pokud se má sada generovat i na CI (T-267), zapsat, na jaké distribuci/obrazu vznikla (snímky závisí na verzi Skia a
  dostupných záložních písmech).

## Akceptační kritéria
- [ ] Výchozí písmo na Linuxu podle rozhodnutí uživatele (otázka 1), popsané v `docs/architecture.md` (tabulka platforem)
- [ ] Kontrola rozložení všech pomocných oken ve všech jazycích zapsaná v poznámkách
- [ ] Sada `Snapshots/linux/` existuje a `dotnet test -p:LayerPeekFFmpegEnabled=false` na Linuxu projde bez selhání
- [ ] Opakovaný běh snímkových testů na stejném stroji je stabilní (3 běhy po sobě bez rozdílu)
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Písmo oken na Linuxu** (blokuje úkol). Možnosti: (a) přibalené Inter jako na macOS (stejný vzhled na všech
   distribucích, snímky nezávislé na nainstalovaných písmech; balíček `Avalonia.Fonts.Inter` už je v řešení, SIL OFL 1.1);
   (b) systémové písmo z fontconfig (nativnější vzhled, ale rozložení i snímky závislé na distribuci). **Doporučení:** (a).
2. **Kde vznikají referenční snímky Linuxu** – (a) na vývojářském stroji (CachyOS), (b) jen na CI obrazu Ubuntu (T-267),
   aby šly snímky reprodukovat. Rozdíly mezi distribucemi mohou snímky rozbít. **Doporučení:** (b), pokud T-267 projde;
   do té doby (a) a před zavedením CI sadu přegenerovat na CI obrazu.

## Poznámky k implementaci
(vyplní agent po dokončení)
