---
id: T-255
title: Linux – písmo Inter a referenční snímky UI testů (`Snapshots/linux/`) z buildovacího kontejneru
status: done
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
- [x] Inter je výchozí písmo na Linuxu, popsané v `docs/architecture.md` (tabulka platforem, řádek „Písmo oken“)
- [x] Kontrola rozložení všech pomocných oken ve všech jazycích zapsaná v poznámkách
- [x] Sada `Snapshots/linux/` vygenerovaná v buildovacím kontejneru; `dotnet test -p:LayerPeekFFmpegEnabled=false`
      v kontejneru projde bez selhání
- [x] Opakovaný běh snímkových testů v kontejneru je stabilní (3 běhy po sobě bez rozdílu)
- [x] Postup přegenerování snímků Linuxu zdokumentovaný
- [x] `dotnet build` a `dotnet test` bez chyb a varování (Linux, hostitel i kontejner: 11 648 testů, 0 selhání;
      Windows a macOS v plné kontrole větve T-273 / T-274)

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
- **Písmo:** `AppFont.UseAppFont` dává přibalené Inter na macOS i Linuxu (`AppFont.UsesInter`); znaky mimo Inter z fallbacku
  fontconfig (výchozí `FontFallbacks`). Windows beze změny (Segoe UI). UI testy kreslí Inter bez záložních písem na všech
  OS už od T-223 (`HeadlessTestApp`), změna se týká jen běžící aplikace.
- **Sada `Snapshots/linux/`:** 161 souborů (101 oken + 60 ikon trayu v `TrayIcons/`), názvy 1:1 se sadou Windows
  (`Snapshots/`), bez `rendered-on.txt` (ten zapisuje jen macOS). Vygenerováno v buildovacím kontejneru (Ubuntu 24.04)
  příkazem z `docs/prerequisites.md` (oddíl Linux) přes novou volbu `build/linux/container.sh --export <cesta>`.
- **Porovnání:** žádný snímek nemá jinou velikost než na Windows a macOS. Proti Windows je medián rozdílných pixelů
  (práh 40) 0,09 %, nejvýš 0,62 % (`diagnostics-worst-it`); 7 snímků je pixelově shodných, ikony trayu jsou bajtově
  shodné (60/60). Rozdíly jsou jen v hranách glyfů a v časových řetězcích: ICU na Linuxu dává v `en-US` před „PM“ úzkou
  nezlomitelnou mezeru U+202F (ověřeno: `10/15/2026 2:00:00\u202FPM`), Windows (NLS) běžnou mezeru. Proti macOS 1,7 %
  (medián) až 5 % – jiný rasterizér (Core Graphics), stejné rozložení.
- **Oprava testovacích dat:** `FakeCameraRecordings.FixedDefaultFolder` vracel mimo Windows cestu macOS
  (`/Users/me/Movies/LayerPeek`); na Linuxu teď `/home/me/Videos/LayerPeek` (snímek `settings-recording`).
- **Kontrola rozložení (ui-designer):** prošly všechny lokalizované snímky (25: de, fr, it, pl, es, cs) a celá sada
  přes porovnání se sadou Windows: žádný text se neořezává ani nepřekrývá mimo zamýšlené výpustky (`…`), které jsou
  stejné jako na Windows; rozložení je s Windows shodné, takže platí dosavadní kontroly nejdelších překladů (T-033).
  Pozn. pro T-259: snímky „notifikace vypnuté“ (`settings-general-turned-off-de`, `settings-general-test-sent-fr`)
  ukazují text „… in Windows ausgeschaltet“ / „… dans Windows“ – stav vynucený testem; na Linuxu se varování podle
  rozhodnutí skryje (T-259), pak se snímky přegenerují.
- **Stabilita:** 3 běhy `dotnet test --project tests/LayerPeek.App.UiTests` v kontejneru po sobě: 1 676 prošlo,
  0 selhalo, 107 přeskočeno, pokaždé stejně.
- **Mimo kontejner:** stejná sada prošla beze změny i na hostiteli CachyOS (1 676 / 0) – testy kreslí jen přibalené Inter
  a SkiaSharp nese vlastní rasterizér. Technické rozhodnutí: snímky se na Linuxu porovnávají i mimo kontejner (žádné
  přeskakování); generují se jen v kontejneru, a kdyby se na jiném hostiteli lišily, rozhoduje běh v kontejneru
  (zapsáno v `docs/prerequisites.md`). Obdoba `rendered-on.txt` pro Linux zatím není potřeba.
- **CI (T-267):** až bude linuxový job, sadu na jeho obrazu potvrdit (stejný `build/linux/Containerfile`).
- **Výsledek 2026-11-28:** `dotnet build` 0 chyb / 0 varování; `dotnet test` 11 648 testů, 10 608 prošlo, 0 selhalo,
  1 040 přeskočeno – na hostiteli CachyOS i v kontejneru Ubuntu 24.04.
