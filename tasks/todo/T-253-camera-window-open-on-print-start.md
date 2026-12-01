---
id: T-253
title: Okno kamery – automaticky otevřít náhled, když tiskárna začne tisknout (volitelné)
status: todo
owner: architect
priority: P3
platform: all
depends_on: [T-252]
---

## Cíl
Rozhodnutí uživatele 2026-11-29 (při analýze T-252): obecná funkce „otevřít náhled kamery, když tiskárna začne
tisknout“, samostatně od T-252. Pokryje i tisk, který začal, když počítač vůbec neběžel, nebo tisk spuštěný přes
PrusaSlicer či přímo z tiskárny, zatímco aplikace běží v trayi.

## Rozsah
- Nový spouštěč v automatu oken kamery (`CameraWindowAutoVisibility`) nebo vlastní pozorovatel nad událostí
  `PrintEventKind.PrintStarted` (`PrintEventDetector`): otevřít okno kamery tiskárny se zapnutou kamerou, tiše a bez
  fokusu jako u T-151.
- Okno, které uživatel během tohoto tisku zavřel, se během téhož tisku znovu neotevře.
- Vztah k T-150 / T-252: automatické zavření po vypnutí tiskárny a obnova po restartu se nesmí rušit ani zdvojit
  (jedno okno, jeden příkaz `Open`).
- Rozpad na úkoly (Core / App / UI / E2E) udělá `architect` po zodpovězení otázek.

## Akceptační kritéria
- [ ] Otevřené otázky zodpovězené uživatelem a zapsané do úkolu.
- [ ] Návrh chování v `docs/architecture.md`, rozpad na implementační úkoly.
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. Volba v nastavení: nová globální, nebo u každé tiskárny? Výchozí zapnuto, nebo vypnuto?
2. Otevřít i tisk, který už běžel při startu aplikace (aplikace ho nezažila začít)? T-252 řeší jen okna otevřená při
   posledním ukončení.
3. Režim okna: poslední použitý (normální / malý náhled), nebo vždy malý náhled?
4. Zavřít okno samo po skončení tisku (`Finished` / `Stopped`)? Pokud ano, s jakou prodlevou?
5. Víc tiskáren tiskne najednou: otevřít okno každé z nich?

## Poznámky k implementaci
(vyplní agent po dokončení)
