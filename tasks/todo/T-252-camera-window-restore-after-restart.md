---
id: T-252
title: Okno kamery – po startu aplikace znovu otevřít okna otevřená při ukončení, pokud tiskárna tiskne
status: todo
owner: core-dev
priority: P2
platform: all
depends_on: [T-150, T-151]
---

## Cíl
Poznatek z používání (uživatel 2026-11-29): uživatel vypne počítač dřív než tiskárnu, která ještě tiskne. Po dalším
spuštění aplikace (autostart) čeká, že se náhled kamery sám otevře, protože tiskárna pořád tiskne. Dnes se to
nestane:

- Po startu se okno kamery samo otevře jen přes příznak „zavřeno automaticky“ (`camera-windows.json`, T-150). Ten
  vzniká jen tehdy, když aplikace okno sama zavřela po 30 s `Offline` (`CameraWindowAutoVisibility.EvaluateAt`).
  Při vypnutí počítače tiskárna offline nebyla, takže příznak nevznikne.
- Okna otevřená při ukončení aplikace se podle rozhodnutí 4 z T-150 neobnovují
  (`CameraWindowAutoVisibility` – „Windows open when the app ended are not reopened by this class“).

**Rozhodnutí uživatele 2026-11-29 (mění rozhodnutí 4 z T-150):**
1. Okna kamery otevřená při ukončení se po startu obnovují **vždy**: při vypnutí / odhlášení / restartu počítače
   i při ukončení přes „Ukončit“ v menu.
2. Okno se otevře **jen když tiskárna tiskne** (`Printing` nebo `Paused`, stabilně po dobu T₂ = 10 s jako u T-150).
   Když tiskárna po startu netiskne, okno se neotevře a zapamatování se zapomene.
3. Řídí to **stávající volba** „Automaticky zavírat a znovu otevírat okno kamery“ (`AppSettings.CameraWindowAutoClose`).
   Žádná nová volba v nastavení.
4. Obecná funkce „otevřít náhled, když tiskárna začne tisknout“ je samostatný úkol T-253.

## Rozsah
- **Core (`CameraWindowAutoVisibility`):** nový druh zapamatování „otevřeno při ukončení“ vedle „zavřeno automaticky“
  (oba přežijí restart). Okno s tímto příznakem se otevře příkazem `Open`, až bude tiskárna po T₂ stabilně `Printing` /
  `Paused`. První stabilní snímek v jiném stavu než `Offline` a mimo tisk příznak zapomene (`ForgetAutoClosed`
  nebo nový příkaz). Snímky `Offline` ho nechají čekat (tiskárna se může zapínat později než počítač). Stejná pravidla
  jako u stávajícího příznaku: ruční otevření / zavření, vypnutá kamera, vypnutá volba a odebraná tiskárna příznak
  zapomenou; spánek a skoky hodin podle rozhodnutí 9 z T-150.
- **Úložiště (`JsonCameraWindowStateStore`):** nový seznam v `camera-windows.json` (např. `openAtExit`). Starší soubory
  bez něj se musí číst dál a soubor s ním musí zůstat čitelný i starší verzí (`LenientStringListConverter`, verze
  souboru beze změny, nebo zdůvodnit).
- **Ukončení z menu (`App.StopHostAsync`):** před `DetachCameraWindows` / `CameraWindows.Shutdown` zapsat otevřená okna
  (jen tiskárny se zapnutou kamerou a zapnutou volbou). Zápis stihnout v rámci stávajícího čekání hostitele na uložení
  stavu oken.
- **Ukončení systémem (`App.OnDesktopExit`, vypnutí / odhlášení Windows, ukončení session na macOS):** dnes běží jen
  `RequestStop` a `DetachCameraWindows` se nevolá. Pokud Avalonia při ukončení okna zavře, pozorovatel to vezme jako ruční
  zavření (`WindowClosedByUser`) a smaže příznaky. **Ověřit** (headless test nebo log) a opravit: odpojit pozorovatele a
  zapsat otevřená okna dřív, než se okna zavřou (např. `ShutdownRequested`), potom krátce počkat na zápis
  (`WaitForPendingSaveAsync`, řádově 1–2 s; Windows dává při vypínání jen pár sekund).
- Tiché otevření bez fokusu jako u T-151 (`ShowAutomatically`), na posledním místě a v posledním režimu (normální /
  malý náhled).
- Log: řádek Information při obnově okna po startu (jen id tiskárny) a při zapomenutí příznaku, protože tiskárna netiskla.
- Dokumentace: `docs/architecture.md` (pravidla automatu), manuály všech jazyků (popis volby), `CHANGELOG.md` (Unreleased).
  Tooltip / nápověda volby `SettingsCameraWindowAutoCloseHint` ve všech 8 `Strings.*.resx`, pokud se mění význam volby
  (znění navrhne `ui-designer`).

## Akceptační kritéria
- [ ] Unit testy automatu: příznak z minulého běhu + `Printing` 10 s → `Open` právě jednou; + `Paused` → `Open`;
      + `Idle` / `Finished` → okno zůstane zavřené a příznak se zapomene; + `Offline` → čeká; krátký tisk (< 10 s) nic;
      vypnutá volba / kamera, odebraná tiskárna, ruční otevření a zavření příznak zapomenou; spánek / skok hodin.
- [ ] Testy úložiště: zápis a čtení nového seznamu, starý soubor bez něj, poškozená hodnota, limit počtu záznamů.
- [ ] Testy pozorovatele (`CameraWindowAutoVisibilityObserverTests`): příznak z minulého běhu → tiché otevření.
- [ ] Headless UI test: ukončení z menu s otevřeným oknem uloží příznak; ukončení systémem uloží příznak a nesmaže
      existující příznak „zavřeno automaticky“.
- [ ] E2E proti simulátoru (Windows): tiskárna tiskne → okno otevřené → ukončit aplikaci → spustit → okno se samo otevře
      bez fokusu; tiskárna netiskne → neotevře se.
- [ ] Ruční ověření: skutečné vypnutí a zapnutí počítače s autostartem při běžícím tisku (Windows → T-125, macOS → T-127).
- [ ] Manuály všech jazyků, `docs/architecture.md`, `CHANGELOG.md` a texty ve všech jazycích aktualizované.
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- Počítat jako „tiskne“ i stav `Attention` (tisk čeká na zásah, např. došel filament)? Návrh: ano. Neblokuje návrh
  automatu, rozhodnout před implementací.

## Poznámky k implementaci
(vyplní agent po dokončení)
