---
id: T-275
title: Linux ověření – skript `tools/linux-verify.ps1` (kontroly vázané na body T-270, zpráva v `artifacts/verify/`)
status: done
owner: qa-reviewer
priority: P2
platform: linux
depends_on: [T-270, T-266, T-259]
---

> **Rozhodnutí uživatele 2026-11-28 (T-274 otázka 2):** linuxový ověřovací skript vznikne jako samostatný úkol (tento),
> obdoba `tools/windows-verify.ps1` / `tools/macos-verify.ps1`: spouští ho uživatel, kontroly jsou vázané na kritéria
> T-270 (`-ListChecks`), druhy Auto / Permission / Manual, zpráva v `artifacts/verify/<čas>/`.

> **Rozhodnutí uživatele 2026-11-28 (upřesnění T-255 otázky 2):** Ubuntu 22.04 se nepodporuje; sdílený buildovací
> kontejner je Ubuntu 24.04 (glibc 2.39). Důvod: standardní podpora 22.04 končí v dubnu 2027 a první vydání pro Linux vyjde
> až po celém rozpadu.

## Cíl
Zrychlit ruční ověřování na Linuxu (T-270) stejným nástrojem jako na Windows (T-105) a macOS (T-208): jeden příkaz
projde automatické kontroly, požádá o povolení u kontrol se zásahem do systému uživatele a u ručních kontrol se zeptá;
výsledek je jedna zpráva s důkazy.

## Rozsah
- `tools/linux-verify.ps1` (pwsh 7.2+) nad sdíleným `tools/VerifyTools.psm1` (stejný engine: druhy `Auto`,
  `Permission`, `Manual`; parametry `-Unattended`, `-Only`, `-Skip`, `-ListChecks`, `-SelfTest`, `-OutputRoot`, případně
  `-Preset` jako macOS T-208 a `-RestoreOnly`); výsledky PASS / FAIL / SKIP / MANUAL, kódy ukončení jako ostatní skripty.
- Identifikátory kontrol `linux.<název>`; každá kontrola uvádí bod T-270 / původní úkol a kritérium, které uzavírá.
- Minimální sada kontrol (podle bodů, které v T-270 v době implementace jsou; doplnit):
  - Auto: build a testy v buildovacím kontejneru a na hostiteli, AOT smoke (`scripts/aot-smoke.ps1`), kontrola glibc
    ≤ 2.39 publikované binárky (T-255), informace o prostředí (distribuce, `XDG_CURRENT_DESKTOP`, `XDG_SESSION_TYPE`,
    verze Plasma/GNOME) do zprávy, přítomnost hostitele SNI a služby Secret Service a `org.freedesktop.Notifications`
    na session bus (zjištění, ne změna);
  - Permission: spuštění AppImage a aktualizace přes testovací feed ve složce v profilu uživatele, zápis/čtení/smazání
    testovací položky v klíčence (s testovacím prefixem, úklid), autostart s testovacím souborem; vše s úklidem a
    obnovou stavu jako `win.install` (záloha `~/.config|.local/share|.local/state|.cache/LayerPeek`, žurnál);
  - Manual: ikona a menu v panelu, notifikace a klik, pravidlo okna KWin pro malý náhled, autostart po skutečném
    přihlášení, skutečná tiskárna a kamera.
- Zpráva obsahuje řádek matice T-270 (M1–M5 × GNOME/KDE × Wayland/X11), aby šlo body odškrtávat podle pravidla
  automatických kontrol (obdoba `mac.X`, `tasks/README.md`).
- Pester testy `tools/linux-verify.Tests.ps1` (vzor `tools/windows-verify.Tests.ps1`): seznam kontrol je platný, každá
  kontrola má vazbu na úkol, `-Unattended` nic nemění, `-SelfTest` projde na všech OS (CI Windows/macOS i Linux).
- Dokumentace: `docs/linux-manual-testing.md` (obdoba `docs/windows-manual-testing.md` / `docs/macos-manual-testing.md`),
  odkaz z T-270 a `tasks/README.md` (pravidlo odškrtávání automatických kontrol pro `linux.X`).

## Akceptační kritéria
- [x] `pwsh tools/linux-verify.ps1 -ListChecks` vypíše kontroly s vazbou na body T-270
- [x] Běh bez parametrů na vývojářském stroji (M5) vytvoří zprávu v `artifacts/verify/<čas>/` s informací o prostředí
      a výsledky; `-Unattended` přeskočí Permission a Manual s důvodem
- [x] Kontroly typu Permission po sobě uklidí (klíčenka, autostart, nabídka aplikací, složky XDG) – ověřeno během
      i `-RestoreOnly` po přerušení (Pester testy v sandboxu se skutečnou obnovou; naostro na M5 → přesunuto do T-270)
- [x] Pester testy `tools/linux-verify.Tests.ps1` procházejí; `-SelfTest` projde na Windows, macOS i Linuxu (Linux
      ověřeno; Windows a macOS v `dotnet test` přes `LayerPeek.Scripts.Tests` → T-277 / T-278)
- [x] `docs/linux-manual-testing.md` a pravidlo odškrtávání `linux.X` v `tasks/README.md`
- [x] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné)

## Poznámky k implementaci
**`tools/linux-verify.ps1`** nad sdíleným `tools/VerifyTools.psm1` (stejný engine, parametry `-Unattended`, `-Only`,
`-Skip`, `-ListChecks`, `-SelfTest`, `-RestoreOnly`, `-OutputRoot`; `-Preset` není – vše automatické dá `-Unattended`).
17 kontrol `linux.*`, každá s vazbou na úkol a bod T-270:
- Auto: `linux.environment` (distribuce, jádro, glibc, desktop, sezení, Plasma / KWin / KDE Frameworks (`kded6`) /
  GNOME, hostitel SNI, Secret Service s procesem, server notifikací, FUSE; jen čte přes `gdbus`, bez D-Bus aktivace),
  `linux.fuse`, `linux.build`, `linux.test`, `linux.container` (`container.sh -- bash build/linux/ci.sh minimum`),
  `linux.aot-smoke`, `linux.glibc` (publish vydání), `linux.profile-unchanged` (na konci, `tools/profile-snapshot.ps1`,
  snímek v systémovém temp mimo repozitář jako u macOS);
- Permission: `linux.keyring` (`SecretServiceIntegrationTests` s `LAYERPEEK_SECRET_SERVICE_TESTS=1`, jen kolekce
  `session`), `linux.update-e2e` (`LinuxUpdateE2ETests`, `LAYERPEEK_E2E=1`), `linux.install`, `linux.uninstall`;
- Manual: `linux.first-start` (kontrola `Exec`/`TryExec`/značky souborů `.desktop` a autostartu, ikony),
  `linux.notification` (simulátor), `linux.mini-preview` (KDE pravidlo z příručky 5.2 / GNOME / X11 podle sezení),
  `linux.real-printer`, `linux.autostart-login` (start procesu vůči `plasmashell` / `gnome-shell`, proměnná `APPIMAGE`
  procesu z `/proc/<pid>/environ`).
Ověřovací AppImage v `~/Applications/LayerPeek-verify`: složky XDG odsune `Backup-SmokeProfile` s vlastním žurnálem
(`~/.local/share/LayerPeek.verify-install-journal.json`), položky nabídky, ikony a autostart (obsah base64) a seznam
položek klíčenky `service=LayerPeek` jdou do `…verify-install-state.json`; obnova smaže soubory běhu, vrátí původní,
smaže nové položky klíčenky (`org.freedesktop.Secret.Item.Delete`) a složku AppImage (jen s názvem
`LayerPeek-verify`).

**Zpráva:** `Get-VerifyRunInfo` doplněné o `MatrixRow` a `Environment`; `ConvertTo-VerifyMarkdown` je vypíše
(„Matrix row (T-270)“, „Environment“), jen když jsou (Windows / macOS beze změny). Čisté pomocné funkce
v `VerifyTools.psm1`: `ConvertFrom-VerifyOsRelease`, `Get-VerifyLinuxMatrixRow`, `ConvertFrom-VerifyGdbusBoolean`,
`ConvertTo-VerifyDesktopExecArgument` (stejné uvozování jako `QuoteExecArgument`), `Get-VerifyDesktopEntryValues`,
`Get-VerifyDesktopEntryProblems`.

**Testy:** `tools/linux-verify.Tests.ps1` (17 + 1 přeskočený mimo Linux): čisté funkce na všech OS, hlavní běh se
zástupnými kontrolami v sandboxu (interaktivní odpovědi, `-Unattended`, instalace mezi běhy, tvrdé přerušení
a `-RestoreOnly` se skutečnou obnovou), na jiném OS kód 2. `tools/VerifyTools.Tests.ps1`: `-ListChecks` a `-SelfTest`
i pro `linux-verify.ps1`, odmítnutí na jiném OS pro všechny tři skripty, neznámé id. `LayerPeek.Scripts.Tests`
(`PesterScriptTests`) spouští nový soubor v `dotnet test`.

**Běh na M5 (CachyOS, KDE Plasma 6.8.3, Wayland) 2026-11-30:** `pwsh tools/linux-verify.ps1` bez parametrů, všechny
otázky „n“: `artifacts/verify/20261130-134116/` – PASS 8 (environment `M5 KDE Wayland (CachyOS)`, fuse, build,
test 11 907 / 0 selhání, container (glibc 2.38), aot-smoke, glibc 2.38, profile-unchanged), SKIP 9 s důvodem
(odmítnuto / bez ověřovacího AppImage / bez tiskárny). `-Only linux.update-e2e` s „y“: PASS. `-Unattended`: Permission
a Manual SKIP s důvodem. `linux.keyring` a ověřovací AppImage naostro jsem nespouštěl (zápis do klíčenky a profilu
uživatele) → bod v T-270.

**Dokumentace:** `docs/linux-manual-testing.md` (nový), pravidlo odškrtávání `linux.X` v `tasks/README.md` (oddíl
„Sběrný ověřovací úkol Linux“), přehled kontrol a nový bod v T-270, `docs/architecture.md` (ověřovací skripty).
Žádný nový balíček.
