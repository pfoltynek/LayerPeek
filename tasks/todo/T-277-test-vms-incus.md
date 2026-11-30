---
id: T-277
title: Testovací VM – poskytovatel Incus (hostitel Linux) a stroje pro celou matici T-270
status: todo
owner: qa-reviewer
priority: P3
platform: linux
depends_on: [T-276, T-271]
---

## Cíl
Poskytovatel `tools/test-vms/providers/Incus.psm1` podle rozhraní v [docs/test-vms.md](../../docs/test-vms.md) a
ověření celého průchodu společné vrstvy (T-276) na hostiteli s Incusem: pro každý řádek M1–M5 matice T-270 stroj
s GNOME i s KDE, build a testy uvnitř a běh `tools/linux-verify.ps1` v grafickém sezení stroje.

## Rozsah
- Funkce rozhraní přes `incus` (VM z `images:<distribuce>/cloud`, agent místo SSH, `incus file push`, snímky,
  `incus console --type=vga`).
- Kontrola předpokladů s návodem: `incus` v `PATH`, uživatel ve skupině `incus` (nebo `incus-admin`), KVM, `remote-viewer`.
- Všech 10 strojů (M1–M5 × GNOME/KDE) už vytvořil prototyp T-272 (`tools/test-vms/prototype/make-linux-vm.sh`, časy,
  velikosti a verze v `docs/test-vms.md`); T-277 je vytvoří znovu přes `test-vms.ps1 create` (stejná jména, předtím
  smazat) a prototyp odstraní.
- `test-vms.ps1 build` na každém stroji; `test-vms.ps1 verify` aspoň na jednom stroji GNOME a jednom KDE (zpráva
  `linux-verify.ps1` s řádkem matice stroje).
- Zjištění z T-272 ověřit: které řádky mají sezení X11 (Ubuntu 25.10+ GNOME ne, Plasma 6.8+ ne); rozšíření AppIndicator
  na Debianu a Archu zapnuté.
- Pester testy poskytovatele s falešným `incus` (jen kontrola sestavených příkazů), na všech OS.

## Akceptační kritéria
- [ ] Poskytovatel Incus podle rozhraní; Pester testy
- [ ] Stroje M1–M5 × GNOME/KDE se vytvoří jedním příkazem `test-vms.ps1 create` a přihlásí se do grafického sezení
- [ ] `test-vms.ps1 build` projde (build bez varování, testy bez selhání) na každém stroji; odchylky zapsané
- [ ] `test-vms.ps1 verify` vytvoří zprávu s řádkem matice stroje (GNOME i KDE)
- [ ] Doba přípravy, velikost a verze prostředí zapsané v `docs/test-vms.md` a T-270
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné)

## Poznámky k implementaci
(vyplní agent po dokončení)
