---
id: T-270
title: Linux – ruční ověření (sběrný úkol: prostředí, Wayland/X11, skutečná tiskárna, instalátor, vydání)
status: todo
owner: qa-reviewer
priority: P2
platform: linux
depends_on: [T-253]
---

## Cíl
Sběrný ověřovací úkol pro Linux, obdoba T-125 (Windows) a T-127 (macOS) podle pravidel v `tasks/README.md` (oddíl
„Sběrné ověřovací úkoly“). Sem se přesouvají kritéria linuxových i sdílených úkolů, která už potřebují jen ruční ověření
uživatelem na Linuxu (jiné prostředí, Wayland/X11, skutečná tiskárna a kamera, instalace a aktualizace, druhá
distribuce). Přesunuté kritérium se v původním úkolu odškrtne a označí „→ přesunuto do T-270“.

Pravidla tohoto úkolu (zda vůbec, a zda zvlášť instalátor jako T-124/T-126) potvrdí uživatel – T-253 otázka 1 a
otázka 1 níže.

## Body k ověření
Každý bod: zaškrtávací pole, původní úkol a kritérium, krátký konkrétní postup (prostředí, X11/Wayland, kroky).

- (zatím žádné – přibývají při uzavírání T-253 až T-269)

## Akceptační kritéria
- [ ] Všechny přesunuté body ověřené a odškrtnuté; chyba nalezená při ověření = nový úkol
- [ ] Výsledky (prostředí, distribuce, verze aplikace / commit) zapsané v poznámkách

## Otevřené otázky
1. **Jeden, nebo dva sběrné úkoly** – (a) jeden T-270 pro vše; (b) zvlášť instalátor (obdoba T-124 / T-126) a zbytek.
   **Doporučení:** (a), dokud je bodů málo.

## Poznámky k implementaci
(vyplní agent po dokončení)
