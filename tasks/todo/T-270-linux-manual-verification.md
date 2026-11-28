---
id: T-270
title: Linux – ruční ověření (sběrný úkol: matice distribucí a prostředí, Wayland/X11, tiskárna, AppImage, vydání)
status: todo
owner: qa-reviewer
priority: P2
platform: linux
depends_on: [T-253]
---

> **Rozhodnutí uživatele 2026-11-28 (T-253 otázka 1):** sběrný ověřovací úkol pro Linux je schválený (pravidla
> v `tasks/README.md`, oddíl „Sběrný ověřovací úkol Linux“).

> **Rozhodnutí uživatele 2026-11-28 (T-270 otázka 1):** jeden sběrný úkol T-270 pro vše, bez zvláštního úkolu pro
> instalátor (obdoba T-124 / T-126 se nezakládá). Automatizaci bodů přináší `tools/linux-verify.ps1` (T-271).

## Cíl
Sběrný ověřovací úkol pro Linux, obdoba T-125 (Windows) a T-127 (macOS). Sem se přesouvají kritéria linuxových
i sdílených úkolů, která už potřebují jen ruční ověření uživatelem na Linuxu (jiná distribuce nebo prostředí,
Wayland/X11, skutečná tiskárna a kamera, AppImage a aktualizace). Přesunuté kritérium se v původním úkolu odškrtne
a označí „→ přesunuto do T-270“.

## Ověřovací matice (rozhodnutí uživatele 2026-11-28, T-253 otázka 2 a T-256 otázka 1)
Kanonický seznam pro všechny linuxové úkoly (T-256 tray, T-258 klíčenka, T-260 okna, T-261 displej, T-265 AppImage/FUSE,
T-267 CI odkazují sem). Každá distribuce ve variantě GNOME i KDE; Wayland je výchozí backend aplikace (T-256), X11 jako
volba. Verze prostředí v závorce ověřit při prvním běhu a doplnit.

| # | Distribuce | GNOME | KDE | Poznámka |
|---|---|---|---|---|
| M1 | Ubuntu 22.04 LTS / Kubuntu 22.04 | Ubuntu (GNOME 42) | Kubuntu (Plasma 5.24) | minimum: glibc 2.35; bez `libfuse2` ve výchozí instalaci; Kubuntu má výchozí sezení X11 a Plasma 5 (viz poznámka architekta) |
| M2 | Ubuntu 24.04 LTS / Kubuntu 24.04 | Ubuntu (GNOME 46) | Kubuntu (Plasma 5.27) | `libfuse2t64` |
| M3 | Ubuntu 26.04 LTS / Kubuntu 26.04 | Ubuntu | Kubuntu (Plasma 6) | |
| M4 | nejnovější ne-LTS Ubuntu / Kubuntu (k 2026-11-28: 26.10, ověřit) | Ubuntu | Kubuntu | při každém novém vydání Ubuntu se řádek posune |
| M5 | Debian stable (k 2026-11-28: 13 „trixie“) | GNOME (rozšíření AppIndicator je nutné doinstalovat) | KDE Plasma 6 | |
| M6 | Arch / CachyOS (rolling, „edge“) | GNOME + rozšíření AppIndicator | KDE Plasma 6 | vývojářský stroj CachyOS |

Ubuntu (GNOME) má rozšíření AppIndicator (`ubuntu-appindicators`) ve výchozí instalaci. Fedora podporovaná není.

**Poznámka architekta 2026-11-28:** Kubuntu 22.04 a 24.04 mají ještě KDE Plasma 5 (5.24 / 5.27), ne Plasma 6; KWin 6.7
s `xdg-toplevel-tag-v1` (T-260) je jen na M5/M6 a na nových Kubuntu. Pravidla okna KWin pro „vždy navrchu“ fungují i
v Plasma 5, KWallet s rozhraním Secret Service ale možná ne (T-258 otázka 1). Body z těchto řádků mohou mít odlišný
výsledek; zapsat ho, nevynechávat.

## Body k ověření
Každý bod: zaškrtávací pole, původní úkol a kritérium, řádky matice (M1–M6 × GNOME/KDE × Wayland/X11), krátký konkrétní
postup. Body s automatickou kontrolou (`linux.X` z T-271) se odškrtávají podle pravidla automatických kontrol
v `tasks/README.md` (obdoba `mac.X`).

- (zatím žádné – přibývají při uzavírání T-253 až T-269 a T-271)

## Akceptační kritéria
- [ ] Všechny přesunuté body ověřené a odškrtnuté; chyba nalezená při ověření = nový úkol
- [ ] Výsledky (řádek matice, prostředí a verze, backend, verze aplikace / commit) zapsané v poznámkách

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
(vyplní agent po dokončení)
