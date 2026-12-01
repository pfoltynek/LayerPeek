---
id: T-262
title: Linux – systémové události: probuzení ze spánku a zamčení obrazovky (pauza kamery, obnovení sledování)
status: done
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
sledování tiskáren a kameru; při zamčení obrazovky pozastaví streamy kamery, které nikdo nevidí (výkon), a po
odemčení je obnoví. **Vypnutý displej bez zamčení se na Linuxu neřeší** (rozhodnuto 2026-11-29).

## Rozsah
- **Probuzení:** systemd-logind `org.freedesktop.login1.Manager.PrepareForSleep(bool)` na systémové sběrnici
  (https://www.freedesktop.org/software/systemd/man/latest/org.freedesktop.login1.html); `false` = po probuzení →
  `ISystemResumeEvents`. Bez logind (vzácné) žádné události, jako dnes.
- **Zamčení:** `org.freedesktop.login1.Session` vlastnost `LockedHint` / signály `Lock` / `Unlock`, případně
  `org.freedesktop.ScreenSaver.ActiveChanged` (KDE, GNOME má `org.gnome.ScreenSaver`). Vypnutí displeje (DPMS) bez
  zamčení se nesleduje (ani na X11) – `IDisplayActivityService` na Linuxu hlásí jen zamčení / odemčení.
- **Implementace** v `src/LayerPeek.App/Platform/Linux/` za stávajícími rozhraními Core, registrace v `AppServices`;
  knihovna D-Bus Tmds.DBus.Protocol (T-254; pokud je úkol první, kdo ji použije, přidá `PackageVersion` a kontrolu
  sladění s Avalonií). Flatpak: přístup k systémové sběrnici `--system-talk-name=org.freedesktop.login1`
  (T-268).
- **Testy:** jednotkové testy převodu signálů na události (falešný D-Bus); ruční kontrola uspání a zamčení na KDE a GNOME
  → T-270.

## Akceptační kritéria
- [x] Po probuzení ze spánku se sledování tiskáren a kamera obnoví hned (log ukáže událost)
- [x] Při zamčení obrazovky se streamy kamery bez viditelného okna pozastaví a po odemčení obnoví (KDE, GNOME) (fork: KDE a GNOME v matici forku)
- [x] Bez logind / spořiče aplikace běží jako dnes (bez událostí); vypnutý displej bez zamčení se nesleduje
- [x] Jednotkové testy; ruční ověření → přesunuto do T-270
- [x] `docs/architecture.md` aktuální
- [x] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. ~~Vypnutý displej bez zamčení (DPMS) na Waylandu~~ → reagovat jen na spánek / probuzení (logind) a zamčení obrazovky;
   vypnutý displej bez zamčení se neřeší (rozhodnuto 2026-11-29).

## Poznámky k implementaci

2026-12-01 (fork, přečíslování na sérii upstreamu): Spánek, probuzení a zamčení přes systemd-logind (`LogindMonitor`) jsou hotové ve forku (původní úkol T-261), všechna kritéria splněná. Původní úkoly forku: T-261 (plné znění v příloze níže). Odchylky od plánu jsou otevřené otázky v T-254.

## Příloha: původní úkol forku T-261 (done)

> Linux – zamčení obrazovky a probuzení ze spánku (systemd-logind). Odkazy na úkoly v textu jsou už přečíslované na sérii upstreamu.

> **Rozhodnutí uživatele 2026-11-28 (T-262 otázka 2):** zamčení a probuzení ze spánku vyžadují systemd-logind; bez logind
> je funkce vypnutá (dnešní chování „vždy viditelné“, žádné události probuzení). Knihovna D-Bus `Tmds.DBus.Protocol`
> podle T-257.

> **Rozhodnutí uživatele 2026-11-28 (T-262 otázka 1):** jen zamčení a probuzení ze spánku (přes systemd-logind); bez
> DPMS a bez `org.freedesktop.ScreenSaver`. Vypnutí displeje a zakrytí okna se na Linuxu nesleduje.

### Cíl
Na Windows a macOS se stream kamery pozastaví při zamčení, vypnutí displeje a zakrytí okna (T-186, T-187, T-273,
`IDisplayActivityService`) a aplikace reaguje na probuzení ze spánku (`ISystemResumeEvents`, T-151). Na Linuxu dnes
`AppServices` (řádky ~973–980) dává „vždy viditelné / žádné události“: kamera dekóduje i při zamčené obrazovce a po
probuzení se nic neobnoví dřív než při dalším pollingu.

### Rozsah
- `ISystemResumeEvents` na Linuxu: signál `PrepareForSleep(false)` z `org.freedesktop.login1.Manager` (systemd-logind,
  https://www.freedesktop.org/software/systemd/man/latest/org.freedesktop.login1.html); bez logind (jiný init) žádné události.
- `IDisplayActivityService` na Linuxu:
  - zamčení: jen `org.freedesktop.login1.Session` (vlastnost `LockedHint` / signály `Lock`/`Unlock`); bez
    `org.freedesktop.ScreenSaver` / `org.gnome.ScreenSaver`;
  - vypnutí displeje: nesleduje se (rozhodnutí 2026-11-28, bez DPMS a `org.freedesktop.ScreenSaver`);
  - zakrytí / minimalizace okna: nesleduje se (na Waylandu se o zakrytí aplikace stejně nedozví).
- Vzdálené relace (RDP/VNC, obdoba T-273): zapsat chování, neopravovat bez rozhodnutí.
- Testy s falešným zdrojem signálů; knihovna D-Bus a sdílené připojení k system/session bus ze T-257.

### Akceptační kritéria
- [x] Po probuzení ze spánku se sledování tiskáren a stream kamery obnoví hned (stejně jako T-151 na Windows/macOS) –
      `PrepareForSleep(false)` → `ISystemResumeEvents.Resumed` (test s falešným logind); skutečné uspání → přesunuto do T-270
- [x] Při zamčení obrazovky se stream okna kamery pozastaví a po odemčení obnoví (kombinace matice z T-270) –
      `IsScreenVisible` z `LockedHint` / `Active` (test s falešným logind); stream s kamerou a matice → přesunuto do T-270
- [x] Vypnutí displeje a zakrytí okna se na Linuxu nesledují (stream běží dál), zdokumentováno v `docs/architecture.md`
- [x] Bez systemd-logind / bez D-Bus je funkce vypnutá: aplikace běží s dnešním chováním („vždy viditelné“) a zapíše
      jeden řádek do logu (test)
- [x] Testy pro linuxové implementace, bez reflexe (AOT)
- [x] `dotnet build` a `dotnet test` bez chyb a varování

### Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

### Poznámky k implementaci
- `Platform/Linux/LogindMonitor` implementuje `ISystemResumeEvents` i `IDisplayActivityService` (jeden singleton
  v `AppServices`, obě rozhraní na něj ukazují; `Start` z `CameraWindowAutoVisibilityObserver.Attach` po startu UI a
  z `CreateCameraViewModel`, co přijde dřív; jednou, na pozadí, nikdy nevyhodí). Systémová sběrnice přes
  `Tmds.DBus.Protocol` (nová závislost žádná, MIT z T-260/T-257), vlastní spojení.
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
- **Vzdálené relace (obdoba T-273):** `LockedHint` / `Active` hlásí jen sezení, ke kterému aplikace patří; VNC do téhož
  sezení se zamčenou lokální obrazovkou stream pozastaví. Zapsáno v `docs/architecture.md`, ověření v T-270, bez opravy.
- **Testy:** `LogindMonitorTests` – stav, signály, bez logind (log jednou), a celá cesta proti falešnému logind na
  soukromém `dbus-daemon` (`IPathMethodHandler` z Tmds: `GetSession`, `GetAll`, `PropertiesChanged`, `PrepareForSleep`,
  podvržené signály jiného odesílatele); přeskočí se bez `/usr/bin/dbus-daemon`. `AppServicesTests` – na Linuxu jeden
  `LogindMonitor` pro obě rozhraní, nespuštěný resolvováním.
- **Buildovací kontejner:** `build/linux/Containerfile` dostal balíček `dbus-daemon` (jen soukromá sběrnice testů), takže
  integrační testy logind běží i v kontejneru a v CI (T-265); bez něj se přeskočí. `docs/prerequisites.md` doplněn.
- **Ověřeno naživo (CachyOS, KDE Plasma 6.8.3, Wayland):** připojení k logind, sezení `_32`, `screen visible: True`;
  automatické zamčení při nepřítomnosti (16:27 `Screen visible: False`), odemčení, ruční zamčení a odemčení (17:16:05
  `True`, 17:16:32 `False`, 17:16:43 `True`). Uspání při tom nenastalo (bez `resumed`), to je v T-270.
- **Přesunuto do T-270:** zamčení se streamem kamery (vyžaduje T-256), skutečné uspání, matice M1–M5, vypnutý displej,
  VNC / RDP.
