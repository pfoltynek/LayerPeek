---
id: T-268
title: Linux – E2E testy a vývojářské skripty (pwsh, Pester, Playwright)
status: todo
owner: qa-reviewer
priority: P3
platform: linux
depends_on: [T-253]
---

> **Rozhodnutí uživatele 2026-11-28 (T-268 otázka 1):** prohlížeč pro E2E na Linuxu = **Chromium/Chrome z distribuce přes
> kanál Playwrightu `chromium` / `chrome`** (stejný framework jako dnes, nic se nestahuje); když prohlížeč není
> nainstalovaný, testy se přeskočí.

> **Rozhodnutí uživatele 2026-11-28 (T-268 otázka 2):** linuxový ověřovací skript `tools/linux-verify.ps1` vznikne jako
> samostatný úkol **T-271**; tento úkol ho neřeší.

## Cíl
`tools/run-e2e.ps1`, `LayerPeek.E2E.Tests` (Playwright + nainstalovaný Edge, T-030) a Pester testy skriptů předpokládají
Windows (případně macOS). Zjistit a opravit, co z toho má smysl spouštět na Linuxu, aby šlo vyvíjet a ověřovat i bez
Windows stroje.

## Rozsah
- Pester testy (`build/*.Tests.ps1`, `tools/*.Tests.ps1`, `scripts/ReleaseTools`) s pwsh 7 na Linuxu: které projdou,
  které selžou kvůli cestám (`\`), `$env:LOCALAPPDATA`, Windows-only cmdletům; opravy, které nemění chování na Windows/macOS.
- `LayerPeek.E2E.Tests`: na Linuxu Playwright s kanálem `chromium` (distribuční Chromium) nebo `chrome` (Google Chrome),
  cesta / kanál podle nainstalovaného prohlížeče; žádné stahování prohlížečů Playwrightu (`playwright install` se
  nevolá); bez prohlížeče skip s důvodem jako dnes bez Edge. Testy proxy webu tiskárny (T-028, T-051) proti simulátoru.
  Na Windows/macOS zůstává Edge. Pozor: Ubuntu od 20.04 dodává Chromium jen jako snap (`/snap/bin/chromium`, omezení
  sandboxu snapu pro profil a ladicí port) – ověřit, zda s ním Playwright funguje; jinak na Ubuntu kanál `chrome`
  (Google Chrome z `.deb`) nebo skip. Výsledek zapsat.
- `tools/run-e2e.ps1` a `RunE2E.SystemChanges.psm1`: kontrola „systémových změn“ po E2E (Windows registry, Start menu…) –
  linuxová obdoba (`~/.config/autostart`, klíčenka, `~/.local/share/applications`) nebo vynechat.
- Ověřovací skript Linuxu řeší T-271.

## Akceptační kritéria
- [ ] Seznam Pester a E2E testů s výsledkem na Linuxu v poznámkách; ty, které mají na Linuxu běžet, procházejí
- [ ] E2E testy proxy na Linuxu projdou s distribučním Chromium (Ubuntu/Debian/Arch – kde je k dispozici) a bez
      prohlížeče se přeskočí s důvodem
- [ ] Testy, které na Linuxu nedávají smysl, se přeskakují s jasným důvodem (ne selháním)
- [ ] Na Windows a macOS beze změny (CI)
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
(vyplní agent po dokončení)
