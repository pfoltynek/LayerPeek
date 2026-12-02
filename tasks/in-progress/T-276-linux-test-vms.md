---
id: T-276
title: Linux – virtuální stroje pro ruční ověření (matice T-270) na hostitelích Linux, Windows i macOS – průzkum a návrh
status: in-progress
owner: qa-reviewer
priority: P2
platform: all
depends_on: [T-255]
---

> **Rozhodnutí uživatele 2026-11-28:** pro ruční testy aplikace na Linuxu (grafika, oznamovací oblast, okna, notifikace,
> klíčenka, AppImage) vzniknou virtuální stroje pro celou matici T-270. Musí je jít vytvořit na **všech třech
> hostitelských platformách** (Linux, Windows, macOS), protože vývojáři mají různé stroje (správce projektu Mac
> a Windows, druhý vývojář jen Linux). Nástroj nemusí být na všech hostitelích stejný. **Dodržení GPL má přednost**:
> přednost mají svobodné nástroje s licencí slučitelnou s GPL; Vagrant (od 2023 BSL 1.1, ne open source) se nepoužije.

> **Rozhodnutí uživatele 2026-11-30:** na hostiteli Linux **Incus**, na hostiteli Windows **Hyper-V**; vytvoření stroje
> je vlastní pro každý hypervisor, instalace prerekvizit a „git clone → build → test“ je **společná vrstva**, kterou
> později použije i macOS. Testovací VM s **Windows 11** jde vytvořit automaticky i na Linuxu: edice **Windows 11 Pro**
> ze standardního ISO (upřesněno téhož dne místo Enterprise Evaluation, která je za formulářem), účel build a testy na Windows a ruční ověření aplikace (ne hostitel Hyper-V). Úkol zůstává otevřený, dokud
> nebudou připravené všechny potřebné VM.

## Cíl
Kontejnery (T-255, `build/linux/Containerfile`) pokryjí build, automatické testy a UI snímky (headless Avalonia), ale ne
skutečný desktop: tray přes StatusNotifierItem na GNOME/KDE, Wayland a X11, notifikace, Secret Service, autostart,
AppImage s FUSE a ruční ovládání. Na to jsou potřeba virtuální stroje s desktopem pro každý řádek matice T-270 (Ubuntu
a Kubuntu LTS 24.04 a 26.04 a poslední ne-LTS, Debian stable, Arch/CachyOS; GNOME i KDE Plasma). Úkol vybere nástroje
pro každého hostitele, navrhne sdílený popis matice a rozpadne implementaci do navazujících úkolů.

Úkol je `platform: all`, protože jde o průzkum a návrh (dokumenty), ne o kód jedné platformy; implementace pro jednotlivé
hostitele (Linux / Windows / macOS) budou samostatné úkoly s vlastní `platform`.

## Rozsah
- **Průzkum nástrojů podle hostitele** (licence, automatizace bez klikání, podpora desktopových image, sdílení složky
  nebo přenos AppImage do stroje, snímky stavu):
  - Linux: Incus (Apache-2.0, VM z image linuxcontainers.org), libvirt + `virt-install` / virt-manager (LGPL/GPL),
    Quickemu (MIT);
  - Windows: Hyper-V (součást Windows; žádná distribuovaná závislost), VirtualBox (základ GPLv3 od 7.0, ověřit Extension
    Pack – ten svobodný není a nesmí být potřeba), QEMU pro Windows (GPL);
  - macOS (Apple Silicon): UTM (Apache-2.0, QEMU nebo Apple Virtualization), Lima (Apache-2.0); Tart je „fair source“,
    ne open source – nepoužít.
- **x64 na Apple Silicon:** podporujeme jen `linux-x64`, ale Mac s Apple Silicon spouští nativně jen arm64 hosty.
  Zjistit a porovnat: emulace x64 (QEMU TCG – rychlost pro desktop?), arm64 host s Rosettou pro Linux (Apple
  Virtualization; poběží x64 AppImage s FUSE, Avalonií a FFmpeg?), nebo `linux-arm64` (dnes nepodporováno, T-255
  otázka 3) – výsledek jako otevřená otázka pro uživatele.
- **Image s desktopem:** jak se automaticky dostat k instalaci s GNOME a s KDE pro každý řádek matice (cloud image +
  `ubuntu-desktop-minimal` / `kubuntu-desktop` / `task-gnome-desktop` / `task-kde-desktop` přes cloud-init, autoinstall
  Ubuntu, `archinstall` s profilem…), přihlášení do grafického sezení (Wayland i X11), velikost a doba přípravy.
- **Sdílený popis matice:** jeden datový soubor v repozitáři (např. `tools/test-vms/matrix.json`, umístění zdůvodnit),
  ze kterého čtou skripty všech hostitelů, aby se matice T-270 neudržovala na více místech.
- **Návrh skriptů:** názvy a umístění (např. `tools/test-vms/`), jazyk (PowerShell jako ostatní nástroje v `tools/`, nebo
  shell podle hostitele), příkazy „vytvořit / spustit / nakopírovat build nebo AppImage / snímek / smazat“, bez tajných
  údajů v repozitáři (hesla uživatele VM generovat nebo zadat lokálně).
- **Rozpad:** navazující úkoly pro implementaci na každém hostiteli (Linux `platform: linux`, Windows `windows`, macOS
  `macos`), zapsat do `tasks/` a `tasks/README.md`.
- Dokument s výsledkem průzkumu v `docs/` (česky), odkaz z `docs/prerequisites.md`.

## Akceptační kritéria
- [ ] Pro každého hostitele (Linux, Windows, macOS) je vybraný nástroj s ověřenou licencí (svobodná, slučitelná s GPL;
      vyhovuje rozhodnutí uživatele) a zdůvodněním; Vagrant ani Tart se nepoužívají
- [x] Postup pro image s GNOME i KDE pro každý řádek matice T-270 je popsaný a aspoň na jednom hostiteli vyzkoušený
      (jedna distribuce, obě prostředí)
- [ ] Varianta pro x64 na Apple Silicon je prozkoumaná a předložená uživateli jako otevřená otázka (s měřením nebo
      zdroji)
- [x] Sdílený popis matice a návrh skriptů jsou zapsané v `docs/`
- [x] Navazující úkoly pro jednotlivé hostitele jsou založené (`tasks/` + `tasks/README.md`), s vazbou na T-270 a T-275
- [x] `dotnet build` a `dotnet test` bez chyb a varování (beze změny kódu jen kontrola)

## Otevřené otázky
- x64 na Apple Silicon (emulace / Rosetta / `linux-arm64`) – předloží průzkum.
- Mají stroje běžet i bez grafického výstupu hostitele (vzdáleně přes SPICE/RDP/VNC), nebo stačí okno na hostiteli?

## Poznámky k implementaci
Průběžný stav 2026-11-30 (úkol zůstává v `in-progress` na přání uživatele):
- Návrh v `docs/test-vms.md`, odkazy z `docs/prerequisites.md`, `docs/linux-manual-testing.md` a `docs/architecture.md`.
- `tools/test-vms/matrix.json`: všech 10 strojů M1–M5 × GNOME/KDE se zdroji image pro Incus, Hyper-V (`cloudImage.x64`)
  a macOS (`cloudImage.x64` / `.arm64`; Arch arm64 nemá), ověřené URL a kontrolní součty; `windowsGuests` / `W1`.
- Prototyp společné vrstvy v hostu `tools/test-vms/guest/` (`provision.sh`, `build-and-test.sh`; Windows:
  `windows/autounattend.xml`, `provision.ps1`, `build-and-test.ps1`) a prototypy pro hostitele Linux
  `tools/test-vms/prototype/make-linux-vm.sh`, `make-windows-vm.sh`.
- Vyzkoušeno v Incusu 7.6 na CachyOS: všech **10 linuxových strojů** vytvořených, automatické přihlášení do Waylandu,
  hostitel SNI ve všech; X11 ověřené přihlášením na M1 GNOME, M2/M3/M4 KDE a M4 GNOME. Na M1 GNOME i KDE `git bundle`
  → `dotnet build` (0 varování) → `dotnet test` (11 907 testů, 0 selhání). Výsledky a poučení (paměť 10 GiB,
  `systemd-run`, UUID rozšíření AppIndicator, Kubuntu 26.04+, zrcadla Archu) v `docs/test-vms.md`.
- Stroje `layerpeek-m{1..5}-{gnome,kde}` zůstávají v Incusu vypnuté (asi 90 GB); heslo uživatele `tester` jen v
  `~/.local/state/LayerPeek/test-vms/<stroj>.password`.
- Navazující úkoly: T-280 (společná vrstva, `all`), T-281 (Incus, `linux`), T-282 (Hyper-V, `windows`), T-283 (macOS,
  otázka 1 o x64 na Apple Silicon), T-284 (Windows 11 Pro v Incusu, `linux`).
- VM s Windows 11 Pro (`layerpeek-w1`, prototyp `make-windows-vm.sh`) vyzkoušená 2026-11-30 na anglickém ISO 25H2
  (build 26300): instalace se dvěma ručními zásahy (výběr země v OOBE, firewall pro SSH; obojí opravené ve skriptech),
  `dotnet build` 0 varování, `dotnet test` v přihlášeném sezení bez elevace 12 429 testů s jen dvěma alokačními
  selháními, alokační testy zvlášť 58/0. Podrobně v `docs/test-vms.md` („Zkouška W1“); instalace bez zásahu → T-284.
  Prototyp `windows-build-and-test.sh` spouští testy jako naplánovanou úlohu v přihlášeném sezení (sezení SSH nemá
  úložiště přihlašovacích údajů).
- Zbývá: rozhodnutí o macOS (T-283 otázka 1), případné další VM podle uživatele; teprve pak výběr nástroje pro macOS a
  uzavření. Na přání uživatele 2026-11-30 (večer) mergnuté do `feature/linux-support` už v tomto stavu, aby šlo ráno
  zkusit Hyper-V (T-282) z naklonovaného repozitáře.
- Licence nástrojů: Incus Apache-2.0, cdrtools (`mkisofs`) GPL-2.0/CDDL, 7-Zip LGPL-2.1+, virt-viewer GPL-2.0+, QEMU/`qemu-img` GPL-2.0, Lima a
  UTM Apache-2.0, virtio-win GPL-2.0/BSD; Hyper-V je součást Windows. Nic z toho se s aplikací nedistribuuje.
