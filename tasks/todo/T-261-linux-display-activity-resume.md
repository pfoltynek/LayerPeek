---
id: T-261
title: Linux – zamčení obrazovky, vypnutí displeje, zakrytí okna a probuzení ze spánku
status: todo
owner: ui-dev
priority: P3
platform: linux
depends_on: [T-256, T-258]
---

> **Rozhodnutí uživatele 2026-11-28 (T-261 otázka 2):** zamčení a probuzení ze spánku vyžadují systemd-logind; bez logind
> je funkce vypnutá (dnešní chování „vždy viditelné“, žádné události probuzení). Knihovna D-Bus `Tmds.DBus.Protocol`
> podle T-258.

## Cíl
Na Windows a macOS se stream kamery pozastaví při zamčení, vypnutí displeje a zakrytí okna (T-186, T-187, T-252,
`IDisplayActivityService`) a aplikace reaguje na probuzení ze spánku (`ISystemResumeEvents`, T-151). Na Linuxu dnes
`AppServices` (řádky ~973–980) dává „vždy viditelné / žádné události“: kamera dekóduje i při zamčené obrazovce a po
probuzení se nic neobnoví dřív než při dalším pollingu.

## Rozsah
- `ISystemResumeEvents` na Linuxu: signál `PrepareForSleep(false)` z `org.freedesktop.login1.Manager` (systemd-logind,
  https://www.freedesktop.org/software/systemd/man/latest/org.freedesktop.login1.html); bez logind (jiný init) žádné události.
- `IDisplayActivityService` na Linuxu:
  - zamčení: `org.freedesktop.login1.Session` vlastnost `LockedHint` / signály `Lock`/`Unlock`, případně
    `org.freedesktop.ScreenSaver.ActiveChanged` (KDE, GNOME má `org.gnome.ScreenSaver`);
  - vypnutí displeje: DPMS na X11 (bez nové nativní závislosti?) / Wayland bez obecného rozhraní – otázka 1;
  - zakrytí / minimalizace okna: co hlásí Avalonia (`WindowState`, viditelnost) – na Waylandu (výchozí backend, T-256)
    se aplikace o zakrytí nedozví; zapsat.
- Vzdálené relace (RDP/VNC, obdoba T-252): zapsat chování, neopravovat bez rozhodnutí.
- Testy s falešným zdrojem signálů; knihovna D-Bus a sdílené připojení k system/session bus ze T-258.

## Akceptační kritéria
- [ ] Po probuzení ze spánku se sledování tiskáren a stream kamery obnoví hned (stejně jako T-151 na Windows/macOS)
- [ ] Při zamčení obrazovky se stream okna kamery pozastaví a po odemčení obnoví (kombinace matice z T-270)
- [ ] Vypnutí displeje a zakrytí okna podle rozhodnutí (otázka 1), odchylky zdokumentované
- [ ] Bez systemd-logind / bez D-Bus je funkce vypnutá: aplikace běží s dnešním chováním („vždy viditelné“) a zapíše
      jeden řádek do logu (test)
- [ ] Testy pro linuxové implementace, bez reflexe (AOT)
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Rozsah detekce** – (a) jen zamčení + probuzení přes logind (spolehlivé na systemd distribucích); (b) navíc DPMS na
   X11 a `org.freedesktop.ScreenSaver` (víc kódu, Wayland stejně nepokryje vypnutí displeje). **Doporučení:** (a) pro
   tento úkol, (b) jen pokud měření ukáže, že dekódování při vypnutém displeji vadí. Od rozhodnutí 2026-11-28 je výchozí
   backend Wayland (T-256), takže DPMS by pokrylo jen volbu X11. (Otázka zůstala v kole 2026-11-28 nezodpovězená;
   blokuje jen část „vypnutí displeje“, ne zamčení a probuzení.)

## Poznámky k implementaci
(vyplní agent po dokončení)
