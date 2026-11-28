---
id: T-272
title: Linux – virtuální stroje pro ruční ověření (matice T-270) na hostitelích Linux, Windows i macOS – průzkum a návrh
status: todo
owner: qa-reviewer
priority: P2
platform: all
depends_on: [T-253]
---

> **Rozhodnutí uživatele 2026-11-28:** pro ruční testy aplikace na Linuxu (grafika, oznamovací oblast, okna, notifikace,
> klíčenka, AppImage) vzniknou virtuální stroje pro celou matici T-270. Musí je jít vytvořit na **všech třech
> hostitelských platformách** (Linux, Windows, macOS), protože vývojáři mají různé stroje (správce projektu Mac
> a Windows, druhý vývojář jen Linux). Nástroj nemusí být na všech hostitelích stejný. **Dodržení GPL má přednost**:
> přednost mají svobodné nástroje s licencí slučitelnou s GPL; Vagrant (od 2023 BSL 1.1, ne open source) se nepoužije.

## Cíl
Kontejnery (T-253, `build/linux/Containerfile`) pokryjí build, automatické testy a UI snímky (headless Avalonia), ale ne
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
  Virtualization; poběží x64 AppImage s FUSE, Avalonií a FFmpeg?), nebo `linux-arm64` (dnes nepodporováno, T-253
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
- [ ] Postup pro image s GNOME i KDE pro každý řádek matice T-270 je popsaný a aspoň na jednom hostiteli vyzkoušený
      (jedna distribuce, obě prostředí)
- [ ] Varianta pro x64 na Apple Silicon je prozkoumaná a předložená uživateli jako otevřená otázka (s měřením nebo
      zdroji)
- [ ] Sdílený popis matice a návrh skriptů jsou zapsané v `docs/`
- [ ] Navazující úkoly pro jednotlivé hostitele jsou založené (`tasks/` + `tasks/README.md`), s vazbou na T-270 a T-271
- [ ] `dotnet build` a `dotnet test` bez chyb a varování (beze změny kódu jen kontrola)

## Otevřené otázky
- x64 na Apple Silicon (emulace / Rosetta / `linux-arm64`) – předloží průzkum.
- Mají stroje běžet i bez grafického výstupu hostitele (vzdáleně přes SPICE/RDP/VNC), nebo stačí okno na hostiteli?

## Poznámky k implementaci
(vyplní agent po dokončení)
