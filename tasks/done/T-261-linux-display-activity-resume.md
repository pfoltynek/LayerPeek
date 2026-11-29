---
id: T-261
title: Linux – zamčení obrazovky a probuzení ze spánku (systemd-logind)
status: done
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
- [x] Po probuzení ze spánku se sledování tiskáren a stream kamery obnoví hned (stejně jako T-151 na Windows/macOS) –
      `PrepareForSleep(false)` → `ISystemResumeEvents.Resumed` (test s falešným logind); skutečné uspání → přesunuto do T-270
- [x] Při zamčení obrazovky se stream okna kamery pozastaví a po odemčení obnoví (kombinace matice z T-270) –
      `IsScreenVisible` z `LockedHint` / `Active` (test s falešným logind); stream s kamerou a matice → přesunuto do T-270
- [x] Vypnutí displeje a zakrytí okna se na Linuxu nesledují (stream běží dál), zdokumentováno v `docs/architecture.md`
- [x] Bez systemd-logind / bez D-Bus je funkce vypnutá: aplikace běží s dnešním chováním („vždy viditelné“) a zapíše
      jeden řádek do logu (test)
- [x] Testy pro linuxové implementace, bez reflexe (AOT)
- [x] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
- `Platform/Linux/LogindMonitor` implementuje `ISystemResumeEvents` i `IDisplayActivityService` (jeden singleton
  v `AppServices`, obě rozhraní na něj ukazují; `Start` z `CameraWindowAutoVisibilityObserver.Attach` po startu UI a
  z `CreateCameraViewModel`, co přijde dřív; jednou, na pozadí, nikdy nevyhodí). Systémová sběrnice přes
  `Tmds.DBus.Protocol` (nová závislost žádná, MIT z T-256/T-258), vlastní spojení.
- **Sezení:** `XDG_SESSION_ID`, jinak `GetSession("auto")`. `GetSessionByPID` nejde: aplikace spuštěná z plochy (i tento
  terminál na CachyOS) neběží v rozsahu sezení (`PID … does not belong to any known session`), `auto` vrátí grafické
  sezení uživatele (ověřeno: `/org/freedesktop/login1/session/_32`, systemd 262).
- **Viditelnost:** `!LockedHint && Active` (`LogindSessionState`). `Active` navíc oproti zadání: přepnutí na jiného
  uživatele (rychlé přepínání) obrazovku taky skryje – obdoba Windows, kde odpojená relace stream pozastaví. Počáteční stav
  `Properties.GetAll`, změny `PropertiesChanged` (odběr před prvním čtením, aby se nic neztratilo). Signály `Lock` /
  `Unlock` logind jsou žádosti o zamčení, ne stav – nepoužívají se.
- **Probuzení:** `PrepareForSleep(false)` → `Resumed` (jako T-151: znovu spustí lhůty automatického zavření / otevření
  oken kamery; sledování tiskáren a stream mají vlastní opakování a obnoví se samy, stejně jako na Windows/macOS).
- **Bezpečnost:** odběry jen se `Sender = org.freedesktop.login1` (Tmds převede na unikátní jméno), takže cizí proces na
  sběrnici zamčení ani probuzení nepodvrhne (test).
- **Bez logind / sběrnice:** jeden řádek `systemd-logind is not available (…); screen lock and resume from sleep are not
  followed.` a chování „vždy viditelné, žádné probuzení“ (testy: žádná adresa, neexistující sběrnice, sběrnice bez logind).
- **Vzdálené relace (obdoba T-252):** `LockedHint` / `Active` hlásí jen sezení, ke kterému aplikace patří; VNC do téhož
  sezení se zamčenou lokální obrazovkou stream pozastaví. Zapsáno v `docs/architecture.md`, ověření v T-270, bez opravy.
- **Testy:** `LogindMonitorTests` – stav, signály, bez logind (log jednou), a celá cesta proti falešnému logind na
  soukromém `dbus-daemon` (`IPathMethodHandler` z Tmds: `GetSession`, `GetAll`, `PropertiesChanged`, `PrepareForSleep`,
  podvržené signály jiného odesílatele); přeskočí se bez `/usr/bin/dbus-daemon`. `AppServicesTests` – na Linuxu jeden
  `LogindMonitor` pro obě rozhraní, nespuštěný resolvováním.
- **Buildovací kontejner:** `build/linux/Containerfile` dostal balíček `dbus-daemon` (jen soukromá sběrnice testů), takže
  integrační testy logind běží i v kontejneru a v CI (T-267); bez něj se přeskočí. `docs/prerequisites.md` doplněn.
- **Ověřeno naživo (CachyOS, KDE Plasma 6.8.3, Wayland):** připojení k logind, sezení `_32`, `screen visible: True`;
  automatické zamčení při nepřítomnosti (16:27 `Screen visible: False`), odemčení, ruční zamčení a odemčení (17:16:05
  `True`, 17:16:32 `False`, 17:16:43 `True`). Uspání při tom nenastalo (bez `resumed`), to je v T-270.
- **Přesunuto do T-270:** zamčení se streamem kamery (vyžaduje T-262), skutečné uspání, matice M1–M5, vypnutý displej,
  VNC / RDP.
