---
id: T-270
title: Linux – ruční ověření (sběrný úkol: matice distribucí a prostředí, Wayland/X11, tiskárna, AppImage, vydání)
status: todo
owner: qa-reviewer
priority: P2
platform: linux
depends_on: [T-253]
---

> **Rozhodnutí uživatele 2026-11-28 (upřesnění T-253 otázky 2):** Ubuntu 22.04 se nepodporuje (standardní podpora končí
> v dubnu 2027, první vydání pro Linux vyjde až po celém rozpadu); minimum je Ubuntu 24.04, glibc 2.39. Řádek 22.04 byl
> z matice odstraněn a řádky přečíslovány.

> **Rozhodnutí uživatele 2026-11-28 (KDE Plasma 5):** KDE Plasma 5 na Kubuntu LTS (24.04: Plasma 5.27) je podporovaná
> s omezením: „vždy navrchu“ malého náhledu jen přes ručně vytvořené pravidlo okna KWin (bez `xdg-toplevel-tag-v1`, ten
> má až KWin 6.7). Oficiální prostředí zůstávají KDE Plasma (5.27+ / 6) a GNOME.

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
| M1 | Ubuntu 24.04 LTS / Kubuntu 24.04 | Ubuntu (GNOME 46) | Kubuntu (Plasma 5.27, KDE Frameworks 5.115 – ověřit) | minimum: glibc 2.39; `libfuse2` není ve výchozí instalaci (balíček `libfuse2t64`); Plasma 5 = omezení „vždy navrchu“ (viz rozhodnutí výše) |
| M2 | Ubuntu 26.04 LTS / Kubuntu 26.04 | Ubuntu | Kubuntu (Plasma 6) | |
| M3 | nejnovější ne-LTS Ubuntu / Kubuntu (k 2026-11-28: 26.10, ověřit) | Ubuntu | Kubuntu | při každém novém vydání Ubuntu se řádek posune |
| M4 | Debian stable (k 2026-11-28: 13 „trixie“) | GNOME (rozšíření AppIndicator je nutné doinstalovat) | KDE Plasma 6 | |
| M5 | Arch / CachyOS (rolling, „edge“) | GNOME + rozšíření AppIndicator | KDE Plasma 6 | vývojářský stroj CachyOS |

Ubuntu (GNOME) má rozšíření AppIndicator (`ubuntu-appindicators`) ve výchozí instalaci. Fedora ani Ubuntu 22.04
podporované nejsou.

**Poznámka architekta 2026-11-28:** Kubuntu 24.04 (M1) má KDE Plasma 5.27, ne Plasma 6; KWin 6.7 s
`xdg-toplevel-tag-v1` (T-260) je jen na novějších Kubuntu, M4 a M5 (verzi KWin na M2–M4 ověřit). Na Plasma 5 funguje
„vždy navrchu“ malého náhledu jen přes ručně vytvořené pravidlo okna KWin (přijaté omezení). Secret Service přes KWallet
ověřit na M1 (Frameworks 5.115) i na Plasma 6 (T-258). Body z těchto řádků mohou mít odlišný výsledek; zapsat ho,
nevynechávat.

## Body k ověření
Každý bod: zaškrtávací pole, původní úkol a kritérium, řádky matice (M1–M5 × GNOME/KDE × Wayland/X11), krátký konkrétní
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
