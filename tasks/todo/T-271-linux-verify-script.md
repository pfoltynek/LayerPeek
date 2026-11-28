---
id: T-271
title: Linux ověření – skript `tools/linux-verify.ps1` (kontroly vázané na body T-270, zpráva v `artifacts/verify/`)
status: todo
owner: qa-reviewer
priority: P2
platform: linux
depends_on: [T-270, T-265, T-266]
---

> **Rozhodnutí uživatele 2026-11-28 (T-268 otázka 2):** linuxový ověřovací skript vznikne jako samostatný úkol (tento),
> obdoba `tools/windows-verify.ps1` / `tools/macos-verify.ps1`: spouští ho uživatel, kontroly jsou vázané na kritéria
> T-270 (`-ListChecks`), druhy Auto / Permission / Manual, zpráva v `artifacts/verify/<čas>/`.

> **Rozhodnutí uživatele 2026-11-28 (upřesnění T-253 otázky 2):** Ubuntu 22.04 se nepodporuje; sdílený buildovací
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
    ≤ 2.39 publikované binárky (T-264), informace o prostředí (distribuce, `XDG_CURRENT_DESKTOP`, `XDG_SESSION_TYPE`,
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
- [ ] `pwsh tools/linux-verify.ps1 -ListChecks` vypíše kontroly s vazbou na body T-270
- [ ] Běh bez parametrů na vývojářském stroji (M5) vytvoří zprávu v `artifacts/verify/<čas>/` s informací o prostředí
      a výsledky; `-Unattended` přeskočí Permission a Manual s důvodem
- [ ] Kontroly typu Permission po sobě uklidí (klíčenka, autostart, nabídka aplikací, složky XDG) – ověřeno během
      i `-RestoreOnly` po přerušení
- [ ] Pester testy `tools/linux-verify.Tests.ps1` procházejí; `-SelfTest` projde na Windows, macOS i Linuxu
- [ ] `docs/linux-manual-testing.md` a pravidlo odškrtávání `linux.X` v `tasks/README.md`
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné)

## Poznámky k implementaci
(vyplní agent po dokončení)
