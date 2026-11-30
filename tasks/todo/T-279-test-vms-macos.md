---
id: T-279
title: Testovací VM – poskytovatel pro macOS (Apple Silicon; UTM nebo Lima, x64 nebo arm64)
status: todo
owner: qa-reviewer
priority: P3
platform: macos
depends_on: [T-276]
---

> **Nelze začít před rozhodnutím otázky 1** (x64 na Apple Silicon, podklady v [docs/test-vms.md](../../docs/test-vms.md),
> oddíl „macOS“).

## Cíl
Poskytovatel `tools/test-vms/providers/<nástroj>.psm1` podle rozhraní v `docs/test-vms.md`, aby šly stroje matice T-270
vytvořit a používat i z Macu se společnou vrstvou T-276.

## Rozsah
- Podle rozhodnutí otázky 1: Lima (Apache-2.0; ovladač `vz` s Rosettou, nebo `qemu` s emulací x64; cloud-init a SSH má
  vestavěné) nebo UTM (Apache-2.0; `utmctl`, automatizace slabší). Tart ne (rozhodnutí 2026-11-28).
- Změřit dobu přípravy a použitelnost desktopu na M1 GNOME a M1 KDE; při Rosettě ověřit AppImage (runtime x64, FUSE,
  Avalonia, FFmpeg, Mesa x64 v arm64 hostu) a `dotnet test` x64 vs. arm64 SDK.
- Pester testy poskytovatele s falešným nástrojem.

## Akceptační kritéria
- [ ] Rozhodnutí otázky 1 zapsané v tomto úkolu
- [ ] Poskytovatel podle rozhraní; Pester testy
- [ ] M1 GNOME a M1 KDE: `create`, `build` a `verify` projdou (nebo zapsané omezení podle rozhodnutí)
- [ ] Postup, předpoklady a měření zapsané v `docs/test-vms.md`
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. x64 na Apple Silicon: (a) emulace celého x64 stroje v QEMU (pomalé, ale stejné binárky jako vydání), (b) arm64
   host s Rosettou pro Linux (rychlé, ale x64 knihovny desktopu a Mesa v arm64 hostu přes multiarch; Rosetta pro
   Linux VM zůstane i po macOS 27), (c) arm64 host a `linux-arm64` build (dnes nepodporovaný, T-253 otázka 3). Předloženo
   uživateli v T-272.

## Poznámky k implementaci
(vyplní agent po dokončení)
