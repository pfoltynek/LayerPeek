---
id: T-280
title: Testovací VM – host Windows 11 Pro v Incusu na Linuxu, bezobslužná instalace, build a testy
status: done
owner: qa-reviewer
priority: P3
platform: linux
depends_on: [T-276]
---

> **Rozhodnutí uživatele 2026-11-30 (T-272):** testovací VM s Windows 11 jde vytvořit i na Linuxu automaticky (Incus).
> Edice **Windows 11 Pro** ze standardního ISO z microsoft.com/software-download/windows11 (upřesnění téhož dne:
> Enterprise Evaluation je za formulářem), s obecným instalačním klíčem edice Pro (nainstaluje, neaktivuje); ISO si
> uživatel stáhne ručně a skriptu předá cestu (odkazy platí jen pro sezení, skript od Microsoftu nic nestahuje).
> Účel: **build a testy na Windows** (T-273) a **ruční ověření aplikace** (přihlášené sezení pro `tools/windows-verify.ps1`, instalátor; T-124, T-125). Hostitel Hyper-V
> uvnitř této VM se nepožaduje (T-278 je pro hostitele s Windows).

## Cíl
Stroj `W1` z `tools/test-vms/matrix.json` (`windowsGuests`) vytvořený jedním příkazem `test-vms.ps1 create -Row W1
-Iso <cesta>` bez klikání, s build a testy přes `test-vms.ps1 build` stejně jako u linuxových strojů. Výchozí bod je
prototyp z T-272 v `tools/test-vms/guest/windows/` (`autounattend.xml`, `provision.ps1`, `build-and-test.ps1`)
a `tools/test-vms/prototype/make-windows-vm.sh` (popis v `docs/test-vms.md`, oddíl „Host Windows 11“).

## Rozsah
- Prototyp z T-272 na standardním ISO Windows 11 (první zkouška 2026-11-30 v `docs/test-vms.md`, oddíl „Host Windows 11“):
  přebalení bez rootu (`7z` + `mkisofs` s `efisys_noprompt.bin`), ISO přes USB, disk s vyšší prioritou zavádění,
  `International-Core` v `oobeSystem`, pravidlo firewallu SSH pro všechny profily; opravy z první zkoušky ověřit
  instalací načisto, úplně bez zásahu.
- Poskytovatel Incus pro hosty Windows (T-277 má Linux): `incus init --empty --vm`, vTPM, Secure Boot, disk NVMe, ISO
  jako svazky `--type=iso` (mezipaměť přebaleného ISO podle hashe), seed ISO s vyplněným `autounattend.xml` jen dočasně
  (heslo a klíč SSH jen ve stavové složce mimo repozitář, seed po instalaci smazat), adresa z `incus network
  list-leases`, příkazy a kopie přes `ssh` / `scp` (agent Incusu ve Windows není), snímek `provisioned`.
- `provision.ps1`: virtio-win guest tools, OpenSSH Server s klíčem hostitele, Git, PowerShell 7 a Pester, MSYS2 s balíčky
  z `docs/prerequisites.md`, Build Tools for Visual Studio 2026 s „Desktop development with C++“, .NET SDK podle
  `global.json`; vypnutý spánek a zámek obrazovky (ruční ověření v okně VM).
- `build-and-test.ps1` přes SSH: clone z `git bundle`, `dotnet build`, `dotnet test` (sada snímků Windows, E2E s Edge),
  volitelně `dotnet publish -r win-x64` (Native AOT).
- Doba instalace, velikost a odchylky (např. přeskočené testy) zapsat do `docs/test-vms.md`.
- Pester testy částí bez VM (vyplnění šablony bez úniku hesla do logu nebo příkazové řádky, sestavené příkazy `incus`).

## Akceptační kritéria
- [x] `W1` se vytvoří jedním příkazem bez klikání ze standardního ISO (Windows 11 Pro) a přihlásí se automaticky
- [x] Heslo a klíč SSH nejsou v repozitáři, v příkazové řádce ani v logu; seed ISO po instalaci neexistuje
- [x] `test-vms.ps1 build -Row W1` projde (build bez varování, testy bez selhání; odchylky zapsané) → kolísavé časově
  citlivé testy přesunuty do T-273 (rozhodnutí uživatele 2026-12-01); build bez varování, `verify` v téže VM bez selhání
- [x] V okně VM jde spustit `tools/windows-verify.ps1` (přihlášené sezení)
- [x] Postup, předpoklady (ISO, `7z`, `mkisofs` z cdrtools) a doba přípravy zapsané v `docs/test-vms.md`
- [x] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné)

## Poznámky k implementaci

Stav z T-272 (2026-11-30): první zkouška prototypu na anglickém ISO 25H2 (build 26300) v `docs/test-vms.md`, oddíl
„Zkouška W1“: build bez varování, testy v přihlášeném sezení (naplánovaná úloha s `RunLevel Limited`,
`prototype/windows-build-and-test.sh`) prošly kromě dvou alokačních, které zvlášť prošly. Opravy z první zkoušky (ISO
přes USB, pořadí zavádění, `International-Core` v `oobeSystem`, firewall SSH pro všechny profily) čekají na instalaci
načisto bez zásahu. Stroj `layerpeek-w1` se snímkem `provisioned` zůstává v Incusu (vypnutý).

Implementace 2026-12-01:
- `tools/test-vms/test-vms.ps1` a `TestVms.psm1`: řádek `W1` z `matrix.json` (`windowsGuests`, bez desktopu) s příkazy
  `create -Row W1 -Iso … -VirtioIso … [-Language]`, `build`, `verify` (`windows-verify.ps1 -Unattended`), `console`,
  `snapshot`, `restore`, `stop`, `start`, `delete`, `list`. Seed (`New-TestVmWindowsSeed`): šablona vyplněná v procesu
  PowerShellu, heslo jen v `autounattend.xml` (escapované pro XML), nikdy v příkazové řádce. Příkazy přes SSH jako
  `powershell -EncodedCommand`; build a verify jako naplánovaná úloha v přihlášeném sezení (`RunLevel Limited`), start
  až po automatickém přihlášení (`quser`) a s kontrolou, že se úloha rozběhla; zpráva `verify` přes `tar.exe`.
- Poskytovatel Incus: `New-TestVmWindowsInstance` (přebalení ISO `7z` + `mkisofs` bez rootu, mezipaměť svazku podle
  hashe, seed ISO, `incus init --empty`, NVMe s `boot.priority=20`, vTPM, ISO přes USB), `Remove-TestVmWindowsMedia`
  (seed svazek smazaný), `Get-TestVmAddress` (DHCP lease podle MAC), `Test-TestVmWindowsPrerequisites` (`check`),
  kontrola volného místa (disk + 15 GiB). Prototypy `make-windows-vm.sh` a `windows-build-and-test.sh` smazané.
- Hesla VM jako u linuxových strojů (20 malých písmen); místní účet pracovní skupiny složitost nevyžaduje (instalace prošla).
- `matrix.json`: W1 8 vCPU / 12 GiB (na 4 vCPU / 8 GiB testy 19 min a kolísaly).
- Zkouška (`docs/test-vms.md`, „Zkouška W1 2026-12-01“): `create` 36 min bez zásahu, build bez varování, `verify`
  `win.test` 12 430 / 0 selhání; `build` ve 3 bězích 1–2 kolísavé testy → T-273.
- Pester: `tools/test-vms/test-vms.Tests.ps1` (58 testů: buňka W1, seed bez úniku hesla a s escapováním, 15 znaků
  jména počítače, `-EncodedCommand`, `list`, poskytovatel bez Windows, adresa z leases). Na hostiteli `dotnet build`
  0 varování, `LayerPeek.Scripts.Tests` prošly.

