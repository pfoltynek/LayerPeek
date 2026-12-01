---
id: T-271
title: Nestabilní test EnumerationDoesNotBlockTheCallersThread – limit 500 ms při plném běhu testů nestačí
status: todo
owner: qa-reviewer
priority: P3
platform: all
depends_on: []
---

## Cíl
Při plném `dotnet test` na Windows (2026-11-29, větev T-252, která FFmpeg nemění) selhal
`LayerPeek.Camera.FFmpeg.Tests.FFmpegCameraFeedFileTests.EnumerationDoesNotBlockTheCallersThread`:
`MoveNextAsync blocked for 00:00:00.6534893` (limit 500 ms, `FFmpegCameraFeedFileTests.cs:294`). Samotný projekt
prošel třikrát po sobě. Test měří stopkami čas synchronní části prvního `MoveNextAsync`, takže při souběhu všech
testovacích projektů závisí na zátěži počítače. Rozhodnutí uživatele 2026-11-29: samostatný úkol.

Další výskyt 2026-11-29 (větev T-253, plný `dotnet test`): selhal
`FFmpegCameraFeedRtspTests.StreamWithoutVideoIsRejectedWithoutProbing` (časový test RTSP), samostatně prošel 3×.
Projít v tomto úkolu i ostatní časově citlivé testy v `LayerPeek.Camera.FFmpeg.Tests` stejným způsobem.

## Rozsah
- Zjistit, co v synchronní části `MoveNextAsync` může trvat (start vlákna dekodéru, alokace, zámky) a jestli jde
  o skutečné blokování, nebo jen o plánování vláken pod zátěží.
- Test přepsat tak, aby ověřoval, že volání nečeká na otevření a probe videa, nezávisle na zátěži (např. dekodér
  zablokovaný na bráně, dokud volání nevrátí; nebo `ValueTask` není dokončený a vrátí se dřív, než se uvolní brána),
  bez prodlužování limitu „naslepo“.
- Pokud jde o skutečné blokování v produkčním kódu, opravit ho (`core-dev`).

## Akceptační kritéria
- [ ] Příčina zjištěná a zapsaná v poznámkách.
- [ ] Test neověřuje čas stopkami (nebo jen s doloženou rezervou) a pořád selže, když `MoveNextAsync` synchronně
      otevírá video.
- [ ] Plný `dotnet test` 3× po sobě bez selhání těchto testů (i `StreamWithoutVideoIsRejectedWithoutProbing`).
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné)

## Poznámky k implementaci
(vyplní agent po dokončení)
