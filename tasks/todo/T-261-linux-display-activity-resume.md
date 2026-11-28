---
id: T-261
title: Linux – zamčení obrazovky a probuzení ze spánku (systemd-logind)
status: todo
owner: ui-dev
priority: P3
platform: linux
depends_on: [T-256, T-258]
---

> **Rozhodnutí uživatele 2026-11-28 (T-261 otázka 2):** zamčení a probuzení ze spánku vyžadují systemd-logind; bez logind
> je funkce vypnutá (dnešní chování „vždy viditelné“, žádné události probuzení). Knihovna D-Bus `Tmds.DBus.Protocol`
> podle T-258.

> **Rozhodnutí uživatele 2026-11-28 (T-261 otázka 1):** jen zamčení a probuzení ze spánku (přes systemd-logind); bez
> DPMS a bez `org.freedesktop.ScreenSaver`. Vypnutí displeje a zakrytí okna se na Linuxu nesleduje.

## Cíl
Na Windows a macOS se stream kamery pozastaví při zamčení, vypnutí displeje a zakrytí okna (T-186, T-187, T-252,
`IDisplayActivityService`) a aplikace reaguje na probuzení ze spánku (`ISystemResumeEvents`, T-151). Na Linuxu dnes
`AppServices` (řádky ~973–980) dává „vždy viditelné / žádné události“: kamera dekóduje i při zamčené obrazovce a po
probuzení se nic neobnoví dřív než při dalším pollingu.

## Rozsah
- `ISystemResumeEvents` na Linuxu: signál `PrepareForSleep(false)` z `org.freedesktop.login1.Manager` (systemd-logind,
  https://www.freedesktop.org/software/systemd/man/latest/org.freedesktop.login1.html); bez logind (jiný init) žádné události.
- `IDisplayActivityService` na Linuxu:
  - zamčení: jen `org.freedesktop.login1.Session` (vlastnost `LockedHint` / signály `Lock`/`Unlock`); bez
    `org.freedesktop.ScreenSaver` / `org.gnome.ScreenSaver`;
  - vypnutí displeje: nesleduje se (rozhodnutí 2026-11-28, bez DPMS a `org.freedesktop.ScreenSaver`);
  - zakrytí / minimalizace okna: nesleduje se (na Waylandu se o zakrytí aplikace stejně nedozví).
- Vzdálené relace (RDP/VNC, obdoba T-252): zapsat chování, neopravovat bez rozhodnutí.
- Testy s falešným zdrojem signálů; knihovna D-Bus a sdílené připojení k system/session bus ze T-258.

## Akceptační kritéria
- [ ] Po probuzení ze spánku se sledování tiskáren a stream kamery obnoví hned (stejně jako T-151 na Windows/macOS)
- [ ] Při zamčení obrazovky se stream okna kamery pozastaví a po odemčení obnoví (kombinace matice z T-270)
- [ ] Vypnutí displeje a zakrytí okna se na Linuxu nesledují (stream běží dál), zdokumentováno v `docs/architecture.md`
- [ ] Bez systemd-logind / bez D-Bus je funkce vypnutá: aplikace běží s dnešním chováním („vždy viditelné“) a zapíše
      jeden řádek do logu (test)
- [ ] Testy pro linuxové implementace, bez reflexe (AOT)
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
(vyplní agent po dokončení)
