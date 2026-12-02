---
id: T-281
title: Testovací VM – poskytovatel Incus (hostitel Linux) a stroje pro celou matici T-270
status: done
owner: qa-reviewer
priority: P3
platform: linux
depends_on: [T-280, T-275]
---

## Cíl
Poskytovatel `tools/test-vms/providers/Incus.psm1` podle rozhraní v [docs/test-vms.md](../../docs/test-vms.md) a
ověření celého průchodu společné vrstvy (T-280) na hostiteli s Incusem: pro každý řádek M1–M5 matice T-270 stroj
s GNOME i s KDE, build a testy uvnitř a běh `tools/linux-verify.ps1` v grafickém sezení stroje.

## Rozsah
- Funkce rozhraní přes `incus` (VM z `images:<distribuce>/cloud`, agent místo SSH, `incus file push`, snímky,
  `incus console --type=vga`).
- Kontrola předpokladů s návodem: `incus` v `PATH`, uživatel ve skupině `incus` (nebo `incus-admin`), KVM, `remote-viewer`.
- Všech 10 strojů (M1–M5 × GNOME/KDE) už vytvořil prototyp T-276 (`tools/test-vms/prototype/make-linux-vm.sh`, časy,
  velikosti a verze v `docs/test-vms.md`); T-281 je vytvoří znovu přes `test-vms.ps1 create` (stejná jména, předtím
  smazat) a prototyp odstraní.
- `test-vms.ps1 build` na každém stroji; `test-vms.ps1 verify` aspoň na jednom stroji GNOME a jednom KDE (zpráva
  `linux-verify.ps1` s řádkem matice stroje).
- Zjištění z T-276 ověřit: které řádky mají sezení X11 (Ubuntu 25.10+ GNOME ne, Plasma 6.8+ ne); rozšíření AppIndicator
  na Debianu a Archu zapnuté.
- Pester testy poskytovatele s falešným `incus` (jen kontrola sestavených příkazů), na všech OS.

## Akceptační kritéria
- [x] Poskytovatel Incus podle rozhraní; Pester testy
- [x] Stroje M1–M5 × GNOME/KDE se vytvoří jedním příkazem `test-vms.ps1 create` a přihlásí se do grafického sezení
- [x] `test-vms.ps1 build` projde (build bez varování, testy bez selhání) na každém stroji; odchylky zapsané
- [x] `test-vms.ps1 verify` vytvoří zprávu s řádkem matice stroje (GNOME i KDE)
- [x] Doba přípravy, velikost a verze prostředí zapsané v `docs/test-vms.md` a T-270
- [x] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné)

## Poznámky k implementaci
Dokončeno 2026-12-01 (průběžný stav mergnutý už 2026-11-30 večer na přání uživatele):
- `tools/test-vms/providers/Incus.psm1` podle rozhraní z `docs/test-vms.md` (13 funkcí včetně
  `Test-TestVmProviderPrerequisites`, `Get-TestVmInstanceState`, `Receive-TestVmFile`); poučení z T-276 v kódu:
  `systemd-run --wait --pipe --collect` s `--uid`/`--gid` z `id` v hostu, `incus file push --mode --uid --gid`,
  `incus stop --timeout 60`, pak `--force`; program `incus` jde přes `LAYERPEEK_INCUS` nahradit (Pester).
- Pester (`tools/test-vms/test-vms.Tests.ps1`, oddíl Incus) s falešným `incus`: sestavené příkazy `exec`/`systemd-run`,
  `file push`, `init`; prošly na Linuxu i ve Windows 11.
- Prototyp `tools/test-vms/prototype/make-linux-vm.sh` odstraněný.
- První průchod: `test-vms.ps1 create -Row M5 -Desktop gnome` (stroj z prototypu smazaný) za 3 min 4 s bez zásahu
  (desktop, prerekvizity, Chromium, .NET SDK 11.0.100, PowerShell 7.6.10, Pester, autologin, snímek `provisioned`);
  `build` přes `git bundle` (`feature/linux-support` 64406a96): `dotnet build` 158 s, 0 varování; `dotnet test` 11 849
  testů, 0 selhání, 901 přeskočených (7 min); alokační testy zvlášť 58, 0 selhání. Ostatní stroje se doplní.
- `verify` na M5 GNOME našel dvě chyby, opravené:
  - nečinný stroj se po 5 min zamkl a GNOME na zamčené obrazovce vypíná rozšíření, takže hostitel trayi
    (AppIndicator) zmizel: `provision.sh` vypíná zámek, nečinnost a uspání (GNOME přes dconf, KDE přes `/etc/xdg`);
    po `test-vms.ps1 session` hostitel SNI zase běží (`(true,)`);
  - `tools/linux-verify.ps1` spuštěný mimo repozitář (`pwsh ~/LayerPeek/tools/linux-verify.ps1`) volal `dotnet test
    --solution` bez `global.json` v pracovní složce, tedy v režimu VSTest (MSB1001); kontroly teď běží v kořeni
    repozitáře (chyba skriptu z T-275, oprava jen přidává `Push-Location`).
  `linux.container` ve stroji selže (Podman ani Docker tam nejsou; kontejner patří hostiteli a CI).
- Celá matice přes `test-vms.ps1` (tabulka v `docs/test-vms.md`, „Celá matice přes test-vms.ps1“): všech 10 strojů
  znovu vytvořených příkazem `create` bez zásahu (3–16,5 min, Ubuntu s `-WithChrome`), `build` na každém: 0 varování,
  11 850 testů bez selhání, alokační testy zvlášť 58 bez selhání. `verify` na M5 GNOME a M4 KDE: zpráva s řádkem
  matice, všechny automatické kontroly kromě `linux.container` prošly. `session -Session x11` na M1 KDE: přihlášení do
  X11 s hostitelem SNI (poslední otevřený bod X11 z T-276). Zjištění pro T-270 (M4 KDE bez notifikačního serveru,
  Secret Service z gnome-keyring) zapsané tam.
- `session`, `build`, `verify` a `copy-appimage` vypnutý stroj nejdřív spustí (vypnutý je běžný stav mezi běhy).
- Velikost: svazky Incusu 6–10 GiB nad snímkem `provisioned`; verze prostředí v T-270 (z T-276).
- Nové závislosti žádné.
