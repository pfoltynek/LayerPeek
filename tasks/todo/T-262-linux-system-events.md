---
id: T-262
title: Linux – systémové události: probuzení ze spánku, zamčení a vypnutý displej (pauza kamery, obnovení sledování)
status: todo
owner: ui-dev
priority: P3
platform: linux
depends_on: [T-254, T-255, T-256]
---

> Plán a rozhodnutí uživatele 2026-11-29: T-254. Protějšky: T-186 (Windows – pauza streamu při zamčení a vypnutém
> displeji), T-187 (macOS), T-096 / T-099 (macOS bez displeje). V `AppServices` dnes Linux nemá `IDisplayActivityService`
> ani `ISystemResumeEvents` (náhradní implementace bez událostí, `CreateDisplayActivity` / `CreateSystemResumeEvents`).

## Cíl
Na Linuxu dostává aplikace stejné systémové události jako na Windows a macOS: po probuzení ze spánku hned obnoví
sledování tiskáren a kameru; při zamčení obrazovky / vypnutém displeji pozastaví streamy kamery, které nikdo nevidí
(výkon), a po odemčení je obnoví.

## Rozsah
- **Probuzení:** systemd-logind `org.freedesktop.login1.Manager.PrepareForSleep(bool)` na systémové sběrnici
  (https://www.freedesktop.org/software/systemd/man/latest/org.freedesktop.login1.html); `false` = po probuzení →
  `ISystemResumeEvents`. Bez logind (vzácné) žádné události, jako dnes.
- **Zamčení / displej:** `org.freedesktop.login1.Session` vlastnost `LockedHint` / signály `Lock` / `Unlock`,
  případně `org.freedesktop.ScreenSaver.ActiveChanged` (KDE, GNOME má `org.gnome.ScreenSaver`); vypnutí displeje (DPMS)
  na X11 přes stav spořiče, na Waylandu bez jednotného API – zapsat, co jde (otázka 1).
- **Implementace** v `src/LayerPeek.App/Platform/Linux/` za stávajícími rozhraními Core, registrace v `AppServices`;
  knihovna D-Bus podle T-254 otázka 1. Flatpak: přístup k systémové sběrnici `--system-talk-name=org.freedesktop.login1`
  (T-268).
- **Testy:** jednotkové testy převodu signálů na události (falešný D-Bus); ruční kontrola uspání a zamčení na KDE a GNOME
  → T-270.

## Akceptační kritéria
- [ ] Po probuzení ze spánku se sledování tiskáren a kamera obnoví hned (log ukáže událost)
- [ ] Při zamčení obrazovky se streamy kamery bez viditelného okna pozastaví a po odemčení obnoví (KDE, GNOME)
- [ ] Bez logind / spořiče aplikace běží jako dnes (bez událostí)
- [ ] Jednotkové testy; ruční ověření → přesunuto do T-270
- [ ] `docs/architecture.md` aktuální
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Vypnutý displej bez zamčení** (DPMS) na Waylandu nemá jednotné API: stačí na Linuxu reagovat jen na zamčení
   a spánek, nebo se má hledat řešení pro každou plochu?

## Poznámky k implementaci
(vyplní agent po dokončení)
