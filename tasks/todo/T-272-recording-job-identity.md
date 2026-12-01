---
id: T-272
title: Nahrávání tisku – rozlišit tisky podle ID úlohy i názvu souboru (jako okno kamery z T-253)
status: todo
owner: core-dev
priority: P3
platform: all
depends_on: [T-253]
---

## Cíl
Nález z review T-253 (2026-11-29): okno kamery pozná nový tisk podle ID úlohy **a** názvu souboru
(`PrintJobIdentity.ConflictsWith`, `src/LayerPeek.Core/Printers/PrintJobIdentity.cs`), protože žádný doložený zdroj
nezaručuje, že PrusaLink ID úloh na tiskárně nikdy nezopakuje (restart firmwaru, aktualizace). Nahrávání tisku
(`CameraRecordingService`) dál věří jen ID (`PrintJobIdentity.IsOther`, pravidlo „ID má přednost“): se stejným ID
a jiným souborem by záznam pokračoval do stejného souboru. Rozhodnutí uživatele 2026-11-29: sjednotit v samostatném
úkolu.

## Rozsah
- `CameraRecordingService` přejde na stejné pravidlo jako okno kamery: dva tisky se liší, když se liší známé ID nebo
  známý název souboru; chybějící část se nepočítá (název souboru, který přijde o snímek později, tisk nerozdělí).
- Ověřit, že se nezmění běžné scénáře (stejný tisk s občas chybějícím názvem nebo ID, pauza, výpadek spojení,
  dotisk stejného souboru s novým ID).
- Upravit test `RecordingRuleTrustsTheIdFirst` a doplnit testy pro opakované ID s jiným souborem.
- `docs/architecture.md` (nahrávání), `CHANGELOG.md`, manuály jen pokud popisují rozdělení záznamů.

## Akceptační kritéria
- [ ] Stejné ID a jiný název souboru = nový záznam; ostatní scénáře beze změny (testy).
- [ ] Jedno pravidlo v `PrintJobIdentity` pro okno kamery i nahrávání, bez duplicitní logiky.
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné)

## Poznámky k implementaci
(vyplní agent po dokončení)
