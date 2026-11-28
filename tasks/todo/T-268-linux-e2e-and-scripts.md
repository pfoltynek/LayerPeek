---
id: T-268
title: Linux – E2E testy a vývojářské skripty (pwsh, Pester, Playwright)
status: todo
owner: qa-reviewer
priority: P3
platform: linux
depends_on: [T-253]
---

## Cíl
`tools/run-e2e.ps1`, `LayerPeek.E2E.Tests` (Playwright + nainstalovaný Edge, T-030) a Pester testy skriptů předpokládají
Windows (případně macOS). Zjistit a opravit, co z toho má smysl spouštět na Linuxu, aby šlo vyvíjet a ověřovat i bez
Windows stroje.

## Rozsah
- Pester testy (`build/*.Tests.ps1`, `tools/*.Tests.ps1`, `scripts/ReleaseTools`) s pwsh 7 na Linuxu: které projdou,
  které selžou kvůli cestám (`\`), `$env:LOCALAPPDATA`, Windows-only cmdletům; opravy, které nemění chování na Windows/macOS.
- `LayerPeek.E2E.Tests`: na Linuxu existuje Microsoft Edge (balíček `microsoft-edge-stable`) i Chromium – rozhodnout
  prohlížeč (otázka 1); testy proxy webu tiskárny (T-028, T-051) proti simulátoru.
- `tools/run-e2e.ps1` a `RunE2E.SystemChanges.psm1`: kontrola „systémových změn“ po E2E (Windows registry, Start menu…) –
  linuxová obdoba (`~/.config/autostart`, klíčenka, `~/.local/share/applications`) nebo vynechat.
- Ověřovací skript Linuxu (obdoba `tools/windows-verify.ps1` / `tools/macos-verify.ps1`) – jen pokud uživatel chce
  (otázka 2).

## Akceptační kritéria
- [ ] Seznam Pester a E2E testů s výsledkem na Linuxu v poznámkách; ty, které mají na Linuxu běžet, procházejí
- [ ] Testy, které na Linuxu nedávají smysl, se přeskakují s jasným důvodem (ne selháním)
- [ ] Na Windows a macOS beze změny (CI)
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Prohlížeč pro E2E na Linuxu** – (a) Edge pro Linux (stejný jako Windows, nutná instalace z repozitáře Microsoftu);
   (b) Chromium z Playwrightu (stažení prohlížeče = síť při přípravě, ne v testech); (c) E2E na Linuxu nespouštět.
   **Doporučení:** (a), náhradně (c).
2. **`tools/linux-verify.ps1`** – vytvořit linuxový ověřovací skript (automatizace bodů T-270), nebo ruční ověření stačí?
   **Doporučení:** zatím ne; rozhodnout až podle počtu bodů v T-270.

## Poznámky k implementaci
(vyplní agent po dokončení)
