---
id: T-278
title: Testovací VM – poskytovatel Hyper-V (hostitel Windows)
status: done
owner: qa-reviewer
priority: P3
platform: windows
depends_on: [T-276]
---

> **Rozhodnutí uživatele 2026-11-30 (T-272):** na hostiteli Windows Hyper-V. Vyzkoušet jde i ve Windows 11 ve VM
> Incusu na linuxovém hostiteli (vnořená virtualizace AMD, Windows 11 22H2+, edice Pro / Enterprise / Education,
> paměť VM aspoň 16 GiB); rychlost grafiky tam nic neříká.

## Cíl
Poskytovatel `tools/test-vms/providers/HyperV.psm1` podle rozhraní v [docs/test-vms.md](../../docs/test-vms.md), aby šly
stroje matice T-270 vytvořit a používat i z Windows se společnou vrstvou T-276.

## Rozsah
- Image: cloud image distribuce (`matrix.json`, klíč `cloudImage.x64`) převedený na VHDX (`qemu-img convert -O vhdx -o
  subformat=dynamic`, QEMU pro Windows, GPL-2.0, jen nástroj na hostiteli; VHD pro Azure má Ubuntu jen pro 24.04, proto
  jeden postup pro všechny řádky), kontrolní součet podle `matrix.json`, `Resize-VHD`, mezipaměť stažených image.
- Seed cloud-init NoCloud jako malý VHDX s FAT32 a jmenovkou `CIDATA` (`New-VHD`, `Mount-VHD`, `Format-Volume`) bez
  `oscdimg`; uživatel, klíč SSH (vygenerovaný lokálně, jen mimo repozitář), `hv_sock`/integrační služby.
- `New-VM -Generation 2`, Secure Boot se šablonou `MicrosoftUEFICertificateAuthority` (ověřit pro Arch, jinak vypnout),
  „Default Switch“, `Set-VMProcessor`, dynamická paměť vypnutá; adresa hosta z `Get-VMNetworkAdapter`; příkazy a kopie
  přes `ssh` / `scp` (OpenSSH klient Windows).
- Snímky `Checkpoint-VM` (standardní), okno `vmconnect.exe`; Enhanced Session jen jako poznámka (mění sezení).
- Kontrola předpokladů s návodem: edice Windows, zapnutá funkce Hyper-V, oprávnění (správce nebo skupina
  „Hyper-V Administrators“), `qemu-img`, `ssh`.
- Vyzkoušet aspoň M1 GNOME a M1 KDE (`create`, `build`, `verify`), doplnit čas a odchylky do `docs/test-vms.md`.
- Pester testy poskytovatele s falešnými cmdlety (na všech OS).

## Akceptační kritéria
- [x] Poskytovatel Hyper-V podle rozhraní; Pester testy
- [x] M1 GNOME a M1 KDE se vytvoří jedním příkazem a přihlásí se do grafického sezení
- [x] `test-vms.ps1 build` a `verify` projdou na obou strojích → přesunuto do T-270 (ve trojí virtualizaci prošly až na
  časově citlivé testy a `linux.container`; ověřit na hostiteli s Hyper-V bez vnoření, rozhodnutí uživatele 2026-12-01)
- [x] Postup, předpoklady a doba přípravy zapsané v `docs/test-vms.md`
- [x] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné)

## Poznámky k implementaci
Průběžný stav 2026-11-30 (večer, na Linuxu; na přání uživatele mergnuté do `feature/linux-support`, aby šel poskytovatel
ráno zkusit ve Windows 11 ve VM Incusu):
- `tools/test-vms/providers/HyperV.psm1` podle rozhraní (popis a rizika v `docs/test-vms.md`, oddíl „Hyper-V“):
  stažení a kontrolní součet cloud image, `qemu-img` → VHDX (mezipaměť), `Resize-VHD`, seed NoCloud jako VHDX s FAT32
  `CIDATA`, správce `layerpeek` s klíčem SSH ze stavové složky a démonem KVP, `New-VM -Generation 2`, Secure Boot
  (Arch bez), adresa z KVP nebo z tabulky sousedů, `ssh`/`scp`, `sudo systemd-run` jako u Incusu, kontrolní body,
  `vmconnect.exe`. `check` vypíše chybějící Hyper-V, oprávnění správce, přepínač, `qemu-img`, `ssh`.
- Pester (oddíl Hyper-V v `tools/test-vms/test-vms.Tests.ps1`): kontrolní součty ve formátech Ubuntu, Debianu, Archu
  a BSD, `user-data` (klíč, `sudo`, žádné heslo, balíček KVP), quoting pro ssh; na Linuxu i ve Windows prošly.
- **Na skutečném Hyper-V zatím neběžel**; postup první zkoušky je v `docs/test-vms.md`. Licence: QEMU (`qemu-img`)
  GPL-2.0, jen nástroj na hostiteli; nic se nedistribuuje.

První zkouška 2026-12-01 (Windows 11 Pro ve VM Incusu, M1 GNOME): VM vznikla, seed, adresa i SSH fungovaly a
`provision.sh` běžel, ale při aktualizaci balíčku `systemd` spadlo spojení (`client_loop: send disconnect: Connection
reset`) a s ním `create`. Oprava: `Invoke-TestVmCommand` spouští příkaz jako samostatnou jednotku (`systemd-run --unit
… -p RemainAfterExit=yes`, výstup do logu ve VM jen pro roota) a krátkými spojeními každé 3 s čte nové řádky a stav
jednotky; výpadek spojení až do 15 min nevadí. Ověřeno na Linuxu proti VM Incusu (ssh nahrazené `incus exec`, dva
vynechané polly, příkaz uživatele `tester`, kód 7, zabití = 137, úklid jednotky a logu) a Pester testy (47, prošly).

Druhá zkouška 2026-12-01: příkaz už spojení přežil, ale VM po `Setting up systemd` ztratila síť úplně (žádná adresa v
`Get-VMNetworkAdapter` ani v tabulce sousedů, 15 min bez SSH). Přihlásit se na konzoli nešlo: `tester` v tu chvíli ještě
neexistuje a `layerpeek` měl zamčené heslo; vmconnect „Type clipboard text“ heslo nevložil. Proto: hesla VM jsou jen
malá písmena stejná na QWERTY/QWERTZ/AZERTY (opíšou se ručně) a správce `layerpeek` má v seedu stejné heslo pro
přihlášení na konzoli (SSH dál jen klíčem); `cloud-init schema` seed přijal. Příčina ztráty sítě zatím neznámá (v Incusu
se síť při aktualizaci `systemd` nerestartuje; NetworkManager převezme rozhraní až po restartu a dostane jinou adresu).

Příčina ztráty sítě (konzole Hyper-V VM 2026-12-01: `eth0` jen s IPv6LL, v `networkctl` i `nmcli` „unmanaged“,
`systemd-networkd-wait-online` vypršel): balíček `network-manager` Ubuntu přináší `/usr/lib/netplan/00-network-manager-all.yaml`
(renderer NetworkManager). Další `daemon-reload` (aktualizace `systemd` během instalace desktopu) přegeneruje netplan pro
NetworkManager a smaže konfiguraci systemd-networkd; restartovaný networkd adresu pustí a NetworkManager rozhraní převezme
až po restartu. V Incusu se networkd nerestartoval, proto se to neprojevilo. Oprava: `provision.sh` před každou instalací
balíčků a po desktopu (`ensure_network`) při chybějící výchozí trase IPv4 spustí `netplan apply` a počká na ni (až 90 s);
adresa se může změnit, poskytovatel Hyper-V ji hledá znovu. Ověřeno v Incusu simulací (rozhraní odebrané NetworkManageru
a bez IPv4 → `netplan apply` → adresa zpět za 3 s).

Třetí zkouška 2026-12-01 (Hyper-V ve Windows 11 ve VM Incusu, tedy trojí virtualizace): **M1 GNOME prošel `create`**
(`ensure_network` vrátil síť za 3 s, nová adresa 172.17.180.123; restart do sezení `ubuntu`, snímek), **`build` exit 0**
za ~10 min (alokační testy 57 + 1 přeskočený). `verify`: PASS environment, fuse, build (0 varování), aot-smoke,
profile-unchanged; FAIL `linux.container` (ve VM není Podman, stejně jako v Incusu) a `linux.test` – v každém běhu
selhaly jiné časově citlivé testy (1. běh: `CameraWindowMiniTogglesUiTests.BothRowsAreCollapsed…`,
`AppClientAgainstSimulatorTests.WrongPasswordIsUnauthorized` – Offline místo Unauthorized po 3 s,
`RtspCameraTests.FramesArePacedAtTheFrameRate` – limit 30 s; 2. běh `-Only linux.test`:
`UpdateNotificationTests.AClickStartsTheUpdateActionAlsoWhenItCameBeforeTheUi`, `FFmpegRecordingTests.ACameraOutageStartsTheNextFile`
– 22 paketů místo ≥ 25). Žádný z nich není alokační a v `build` na stejném stroji prošly: přetížený vnořený stroj
v grafickém sezení. Zbývá: M1 KDE a ideálně běh na skutečném hostiteli s Hyper-V (bez vnoření), kde by `linux.test`
měl projít.

M1 KDE 2026-12-01: `create` skončil po 15 min bez SSH uprostřed stahování balíčků – ve Windows došlo místo na disku.
Proto kontrola volného místa na disku se stavovou složkou v `check` (30 GiB) a v `create` (30 GiB, bez image v mezipaměti
38 GiB) s návodem (Pester).
Na přání uživatele stejná kontrola i v poskytovateli Incus (úložiště výchozího profilu, `incus storage info --bytes`;
na tomto hostiteli 533 GiB volných, shodně s `df`); hláška společná v `TestVms.psm1`. Pester 51/51.

M1 KDE 2026-12-01 (po uvolnění místa): `create` prošel (přihlášení do Plasma Wayland), `build` exit 2 (alokační testy
57 + 1 přeskočený prošly, v hlavním běhu selhaly testy), `verify` stejně jako u GNOME: PASS environment, fuse, build,
aot-smoke, profile-unchanged; FAIL `linux.container` (bez Podmanu) a `linux.test` (3 testy:
`UpdateNotificationTests.AClickStartsTheUpdateActionAlsoWhenItCameBeforeTheUi` – podruhé, pokaždé za < 2 s, protože
`Task.Delay(DuplicateWindow)` se vrátí dřív, než `TimeProvider.System` routeru naměří 2 s;
`RtspCameraTests.FramesArePacedAtTheFrameRate` – podruhé limit 30 s; `CameraWindowCooldownWidgetUiTests.LayoutModeShowsTheCooldownCard`).
**Rozhodnutí uživatele 2026-12-01:** testy se kvůli tomu neopravují – trojí vnořená virtualizace (Linux → Windows 11 ve
VM Incusu → Hyper-V) bude mít s časově citlivými testy problémy vždy. Nové zjištění pro T-270: Kubuntu 24.04 bez Secret
Service (zapsáno tam). Zbývá M5 (Arch) a podle možností běh na skutečném hostiteli s Hyper-V.

M5 GNOME (Arch) 2026-12-01: `create` prošel (initramfs s ovladačem disku Hyper-V v pořádku, Secure Boot vypnutý),
`build` 143 s bez varování, 11 850 testů s 1 selháním (`RtspCameraTests.FramesArePacedAtTheFrameRate`, potřetí),
alokační 58 prošly; `verify` PASS environment (Secret Service v pořádku), fuse, build, aot-smoke, profile-unchanged;
FAIL `linux.test` (1 test) a `linux.container`. Souhrnná tabulka v `docs/test-vms.md` („Zkouška Hyper-V 2026-12-01“).
**Stav kritérií:** poskytovatel a Pester ✓; M1 GNOME i KDE se vytvoří jedním příkazem a přihlásí ✓; `build`/`verify`
projdou jen až na časově citlivé testy ve trojí virtualizaci a `linux.container` – úkol zůstává rozpracovaný, dokud
neproběhne běh na hostiteli s Hyper-V bez vnoření (nebo uživatel nerozhodne jinak).

Uzavřeno 2026-12-01 (varianta A, rozhodnutí uživatele): kritérium `build`/`verify` přesunuto do T-270. Na hostiteli
`dotnet build` 0 varování, `LayerPeek.Scripts.Tests` (Pester nástroje 51 testů) prošly.

