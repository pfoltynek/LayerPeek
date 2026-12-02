---
id: T-280
title: Testovací VM – společná vrstva `tools/test-vms` (matice, prerekvizity v hostu, git clone → build → test)
status: done
owner: qa-reviewer
priority: P3
platform: all
depends_on: [T-276]
---

> **Rozhodnutí uživatele 2026-11-30 (T-276):** na Linuxu Incus, na Windows Hyper-V; vytvoření stroje je vlastní pro
> každý hypervisor, instalace prerekvizit a „git clone → build → test“ je společná vrstva, kterou později použije
> i poskytovatel pro macOS.

## Cíl
Společná část nástroje pro testovací virtuální stroje s Linuxem podle návrhu v [docs/test-vms.md](../../docs/test-vms.md):
sdílený popis matice T-270, skripty v hostu a orchestrace na hostiteli, nezávislá na hypervisoru. Poskytovatelé
(Incus T-281, Hyper-V T-282, macOS T-283) implementují jen rozhraní z dokumentu.

## Rozsah
- `tools/test-vms/matrix.json` podle návrhu (řádky M1–M5, image pro Incus a cloud image pro ostatní, desktopy a jejich
  sezení; sezení, které distribuce nemá, chybí).
- `tools/test-vms/guest/provision.sh` (root): desktop buňky podle rodiny distribuce, prerekvizity z
  `docs/prerequisites.md`, uživatel s autologinem do zvoleného sezení, .NET SDK podle `global.json` pro uživatele,
  `pwsh` a Pester (pro `linux-verify.ps1` a testy skriptů), prohlížeč pro E2E podle `prerequisites.md` (Chromium
  distribuce; na Ubuntu jen snap, tam volba `--with-chrome` pro Google Chrome z `.deb`); přepnutí sezení na hotovém
  stroji (`--session` bez reinstalace). Výchozí bod je prototyp z T-276 v `tools/test-vms/guest/` (zkouška a poučení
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
- [x] `matrix.json`, skripty v hostu a `test-vms.ps1` podle návrhu v `docs/test-vms.md`
- [x] Pester testy s falešným poskytovatelem procházejí na Linuxu, Windows i macOS (CI) (Linux a Windows ověřené;
  macOS → přesunuto do T-127)
- [x] Žádné heslo ani klíč v repozitáři, v příkazové řádce procesu ani v logu (test)
- [x] Celý průchod s jedním skutečným poskytovatelem → ověří T-281 (Incus) (→ přesunuto do T-281)
- [x] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné)

## Poznámky k implementaci
- `tools/test-vms/TestVms.psm1` (matice, buňky, jména, stavová složka 0700 a tajemství 0600 mimo repozitář, kroky
  `create` / `session` / `build` / `verify` / `copy-appimage` / `list`, volání poskytovatele jen přes rozhraní;
  `Import-TestVmProvider` odmítne modul bez některé funkce) a `tools/test-vms/test-vms.ps1` (příkazy `check`, `list`,
  `create`, `session`, `build`, `verify`, `copy-appimage`, `console`, `snapshot`, `restore`, `stop`, `start`, `delete`).
- Skripty v hostu (`guest/`) dokončené z prototypu T-276: `provision.sh` navíc PowerShell 7.6.10 jako dotnet tool
  s runtime .NET 10 a Pester (jako `docs/prerequisites.md`), Chromium distribuce (Debian, Arch) nebo s `--with-chrome`
  Google Chrome na Ubuntu, `--switch-session`; `build-and-test.sh` testuje jako CI (alokační testy T-220 zvlášť);
  nový `run-in-session.sh` (prostředí grafického sezení z `systemctl --user show-environment`) pro `verify`.
- Heslo jde do VM jen jako soubor (`/root/test-vm-password`, 0600), `provision.sh` ho po `chpasswd` smaže; Pester test
  hlídá, že se neobjeví v žádném argumentu volání poskytovatele.
- Pester `tools/test-vms/test-vms.Tests.ps1` (zapojený do `LayerPeek.Scripts.Tests`): matice proti T-270 a
  `Get-VerifyLinuxMatrixRow`, buňky a odmítnutí sezení, tajemství, `create` a `build` s falešným poskytovatelem, quoting
  pro ssh. Na Linuxu i ve Windows 11 (VM `layerpeek-w1`) prošly; macOS (CI nebo Mac) → T-127.
- `shellcheck` na hostiteli není, skripty v hostu kontrolované `bash -n`.
- Nové závislosti žádné (jen pwsh, git a nástroje hypervisoru na hostiteli).
