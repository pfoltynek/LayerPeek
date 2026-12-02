---
id: T-285
title: Pester testy ReleaseOrchestrator.Tests.ps1 – timeout 15 min při plném běhu testů
status: todo
owner: qa-reviewer
priority: P3
platform: all
depends_on: []
---

## Cíl
Po sloučení podpory Linuxu (PR #2, 2026-12-02) selhal na Macu plný `dotnet test` jediným testem:
`LayerPeek.Scripts.Tests.PesterScriptTests.ScriptPesterTestsPass(relativePath: "scripts/ReleaseTools/ReleaseOrchestrator.Tests.ps1", timeoutMinutes: 15)`
s `System.TimeoutException: pwsh did not finish within 00:15:00`. Na Macu zároveň běžely testy jiných sessions.

Samotný soubor spuštěný přes `Invoke-Pester` prošel (130 prošlo, 0 selhalo, 1 přeskočen), ale trval **10 min 55 s**
z 15 min (2026-11-30 asi 5 min, před přidáním testů dvou strojů T-200 a změn linuxové série). Rezerva je malá, takže
plný běh testů na vytíženém počítači padá na timeout bez skutečné chyby. Cíl: aby tento soubor spolehlivě doběhl v limitu
i při souběhu všech testovacích projektů, bez ztráty pokrytí.

## Rozsah
- Změřit čas jednotlivých `Describe` / `It` (`Invoke-Pester` s `-Output Detailed`, případně `PassThru` a časy) na Macu
  i Windows a najít nejdražší části (nejspíš `scripts/release.ps1 on two machines` – desítky sekund na `It` –,
  `end to end`, `immutable releases` a zakládání jednorázových repozitářů).
- Zrychlit nejdražší části bez ztráty pokrytí (např. sdílené připravené repozitáře v `BeforeAll` místo opakovaného
  zakládání, kopie šablony repozitáře, méně volání `git` / `pwsh` v pomocných funkcích).
- Pokud zrychlení nestačí: rozdělit soubor na více souborů (každý vlastní řádek `InlineData` v
  `tests/LayerPeek.Scripts.Tests/PesterScriptTests.cs`), aby běžely paralelně a každý měl vlastní limit.
- Zvýšení limitu `timeoutMinutes` jen jako poslední možnost a s rozhodnutím uživatele (viz otevřené otázky).

## Akceptační kritéria
- [ ] Změřené časy před a po změně zapsané v `## Poznámky k implementaci` (Mac, případně Windows).
- [ ] `ReleaseOrchestrator.Tests.ps1` (nebo soubory po rozdělení) doběhne samostatně nejvýš za polovinu svého limitu.
- [ ] Pokrytí zůstává: počet testů a kontrolované scénáře se nesníží (kromě sloučení duplicit, zdůvodněných v poznámkách).
- [ ] Plný `dotnet test` na Macu projde bez timeoutu Pester testů.
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- Smí se jako poslední možnost zvýšit `timeoutMinutes` pro tento soubor (z 15 min), pokud zrychlení ani rozdělení
  nestačí? (rozhodne uživatel, neblokuje měření ani zrychlení)

## Poznámky k implementaci
(vyplní agent po dokončení)
