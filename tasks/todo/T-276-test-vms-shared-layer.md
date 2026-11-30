---
id: T-276
title: Testovací VM – společná vrstva `tools/test-vms` (matice, prerekvizity v hostu, git clone → build → test)
status: todo
owner: qa-reviewer
priority: P3
platform: all
depends_on: [T-272]
---

> **Rozhodnutí uživatele 2026-11-30 (T-272):** na Linuxu Incus, na Windows Hyper-V; vytvoření stroje je vlastní pro
> každý hypervisor, instalace prerekvizit a „git clone → build → test“ je společná vrstva, kterou později použije
> i poskytovatel pro macOS.

## Cíl
Společná část nástroje pro testovací virtuální stroje s Linuxem podle návrhu v [docs/test-vms.md](../../docs/test-vms.md):
sdílený popis matice T-270, skripty v hostu a orchestrace na hostiteli, nezávislá na hypervisoru. Poskytovatelé
(Incus T-277, Hyper-V T-278, macOS T-279) implementují jen rozhraní z dokumentu.

## Rozsah
- `tools/test-vms/matrix.json` podle návrhu (řádky M1–M5, image pro Incus a cloud image pro ostatní, desktopy a jejich
  sezení; sezení, které distribuce nemá, chybí).
- `tools/test-vms/guest/provision.sh` (root): desktop buňky podle rodiny distribuce, prerekvizity z
  `docs/prerequisites.md`, uživatel s autologinem do zvoleného sezení, .NET SDK podle `global.json` pro uživatele,
  `pwsh` a Pester (pro `linux-verify.ps1` a testy skriptů), prohlížeč pro E2E podle `prerequisites.md` (Chromium
  distribuce; na Ubuntu jen snap, tam volba `--with-chrome` pro Google Chrome z `.deb`); přepnutí sezení na hotovém
  stroji (`--session` bez reinstalace). Výchozí bod je prototyp z T-272 v `tools/test-vms/guest/` (zkouška a poučení
  v `docs/test-vms.md`: paměť 10 GiB, dlouhé příkazy přes `systemd-run`, uid/gid přes `id`).
- `tools/test-vms/guest/build-and-test.sh` (uživatel): clone nebo fetch z `git bundle`, `dotnet build`, `dotnet test`,
  výsledek a log zpět na hostitele.
- `tools/test-vms/TestVms.psm1` a `tools/test-vms/test-vms.ps1`: příkazy `list`, `create`, `build`, `copy-appimage`,
  `verify`, `console`, `snapshot`, `restore`, `delete`; výběr poskytovatele podle OS hostitele (`-Provider` pro přepsání);
  heslo uživatele VM vygenerované a uložené jen mimo repozitář (cesty v dokumentu), do hosta jako soubor.
- Pester testy (`tools/test-vms/test-vms.Tests.ps1`, zapojené do `LayerPeek.Scripts.Tests`) s falešným poskytovatelem:
  pořadí kroků, jména strojů, odmítnutí sezení mimo matici, heslo nikdy v příkazové řádce ani v logu, `matrix.json`
  odpovídá tabulce v T-270 a `Get-VerifyLinuxMatrixRow`.
- `shellcheck` na skripty v hostu, pokud je dostupný (jinak `bash -n`).
- Odkaz z `docs/prerequisites.md` a `docs/linux-manual-testing.md` (postup s VM).

## Akceptační kritéria
- [ ] `matrix.json`, skripty v hostu a `test-vms.ps1` podle návrhu v `docs/test-vms.md`
- [ ] Pester testy s falešným poskytovatelem procházejí na Linuxu, Windows i macOS (CI)
- [ ] Žádné heslo ani klíč v repozitáři, v příkazové řádce procesu ani v logu (test)
- [ ] Celý průchod s jedním skutečným poskytovatelem → ověří T-277 (Incus)
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné)

## Poznámky k implementaci
(vyplní agent po dokončení)
