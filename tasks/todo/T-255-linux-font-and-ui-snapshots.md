---
id: T-255
title: Linux – písmo Inter a referenční snímky UI testů (`Snapshots/linux/`) z buildovacího kontejneru
status: todo
owner: ui-designer + ui-dev
priority: P2
platform: linux
depends_on: [T-253]
---

> **Rozhodnutí uživatele 2026-11-28 (T-255 otázka 1):** výchozí písmo oken na Linuxu je přibalené Inter (jako na macOS,
> T-223), ne systémové písmo z fontconfig.

> **Rozhodnutí uživatele 2026-11-28 (T-255 otázka 2):** referenční snímky Linuxu vznikají na obrazu CI, jakmile existuje
> T-267, a lokálně ve stejném obrazu kontejneru (T-253), aby se shodovaly. Na hostitelském systému (CachyOS apod.) se
> sada negeneruje.

> **Rozhodnutí uživatele 2026-11-28 (upřesnění T-253 otázky 2):** Ubuntu 22.04 se nepodporuje; sdílený buildovací
> kontejner je Ubuntu 24.04 (glibc 2.39). Důvod: standardní podpora 22.04 končí v dubnu 2027 a první vydání pro Linux vyjde
> až po celém rozpadu.

## Cíl
Zavést Inter jako výchozí písmo na Linuxu, zkontrolovat rozložení pomocných oken s ním a založit linuxovou sadu
referenčních snímků UI testů, aby `dotnet test` na Linuxu procházel celý.

Stav: 156 snímkových testů v `tests/LayerPeek.App.UiTests` na Linuxu selže, protože neexistuje sada
`tests/LayerPeek.App.UiTests/Snapshots/linux/` (`SnapshotAssert.ReferenceSet.Linux`, každý OS má vlastní sadu; vytvoří se
s `LAYERPEEK_UPDATE_SNAPSHOTS=1`). `Platform/AppFont.UseAppFont` dává Inter jen na macOS (T-223).

## Rozsah
- ui-dev: `AppFont.UseAppFont` použije Inter i na Linuxu (`Avalonia.Fonts.Inter` už je v řešení, SIL OFL 1.1); záložní
  písma pro znaky mimo Inter z fontconfig. Testy rozložení s Inter na Linuxu (obdoba T-214 / T-223).
- ui-designer: zkontrolovat Nastavení, Diagnostiku, O aplikaci, okno kamery a překryvy ve všech jazycích (nejdelší
  překlady de/fr) – texty se nesmí ořezávat ani překrývat; výsledek do poznámek, případné úpravy rozložení jako
  samostatné úkoly.
- Vygenerovat `Snapshots/linux/*.png` v buildovacím kontejneru z T-253 (`LAYERPEEK_UPDATE_SNAPSHOTS=1`), každý snímek
  prohlédnout okem a porovnat s Windows a macOS sadou; seznam souborů do poznámek. Zdokumentovat příkaz pro přegenerování
  (v `docs/`, kde je dnes postup pro ostatní OS).
- Testy snímků mimo kontejner (na hostiteli s jinými záložními písmy / verzí knihoven) se mohou lišit – rozhodnout
  technicky (bez změny produktu), zda se na Linuxu mimo kontejner porovnávají; doporučený postup zapsat do poznámek
  a `docs/`.
- Až bude T-267 hotový, sadu přegenerovat / potvrdit na obrazu CI (pokud se obraz CI liší od lokálního kontejneru,
  sjednotit je).

## Akceptační kritéria
- [ ] Inter je výchozí písmo na Linuxu, popsané v `docs/architecture.md` (tabulka platforem, řádek „Písmo oken“)
- [ ] Kontrola rozložení všech pomocných oken ve všech jazycích zapsaná v poznámkách
- [ ] Sada `Snapshots/linux/` vygenerovaná v buildovacím kontejneru; `dotnet test -p:LayerPeekFFmpegEnabled=false`
      v kontejneru projde bez selhání
- [ ] Opakovaný běh snímkových testů v kontejneru je stabilní (3 běhy po sobě bez rozdílu)
- [ ] Postup přegenerování snímků Linuxu zdokumentovaný
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
(vyplní agent po dokončení)
