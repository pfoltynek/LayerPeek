---
id: T-274
title: Linux – E2E testy a vývojářské skripty (pwsh, Pester, Playwright)
status: done
owner: qa-reviewer
priority: P3
platform: linux
depends_on: [T-255]
---

> **Rozhodnutí uživatele 2026-11-28 (T-274 otázka 1):** prohlížeč pro E2E na Linuxu = **Chromium/Chrome z distribuce přes
> kanál Playwrightu `chromium` / `chrome`** (stejný framework jako dnes, nic se nestahuje); když prohlížeč není
> nainstalovaný, testy se přeskočí.

> **Rozhodnutí uživatele 2026-11-28 (T-274 otázka 2):** linuxový ověřovací skript `tools/linux-verify.ps1` vznikne jako
> samostatný úkol **T-275**; tento úkol ho neřeší.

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
- Ověřovací skript Linuxu řeší T-275.

## Akceptační kritéria
- [x] Seznam Pester a E2E testů s výsledkem na Linuxu v poznámkách; ty, které mají na Linuxu běžet, procházejí
- [x] E2E testy proxy na Linuxu projdou s distribučním Chromium (Ubuntu/Debian/Arch – kde je k dispozici) a bez
      prohlížeče se přeskočí s důvodem (Arch a Debian 13 ověřeny; skutečné Ubuntu se snapem a Google Chrome
      → přesunuto do T-270)
- [x] Testy, které na Linuxu nedávají smysl, se přeskakují s jasným důvodem (ne selháním)
- [x] Na Windows a macOS beze změny (CI) (výběr prohlížeče tam vrací vždy Edge, test `WindowsAndMacOSUseEdge`;
      běh na Windows a macOS → T-277 / T-278)
- [x] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
**E2E prohlížeče (`tests/LayerPeek.E2E.Tests`).** Nový `Infrastructure/BrowserChoice.cs`: na Windows a macOS vždy Edge
(kanál `msedge`, beze změny), na Linuxu první nainstalovaný z: Chromium distribuce podle cesty (`/usr/bin/chromium`,
`/usr/bin/chromium-browser`), Google Chrome (kanál `chrome`), Edge (`msedge`). Kanál Playwrightu `chromium` z rozhodnutí
uživatele by ve skutečnosti spouštěl build stažený `playwright install` (v Playwrightu 1.63 kanál `chromium` = vlastní
Chromium Playwrightu), proto se Chromium distribuce spouští přes `ExecutablePath` – nic se nestahuje, v duchu rozhodnutí.
Chromium, které vede do snapu (odkaz do `/snap/` nebo skript s `/snap/bin/`, Ubuntu 24.04 `chromium-browser`
2:1snap1), se nepoužije; bez jiného prohlížeče skip „Only the snap of Chromium is installed …“, bez prohlížeče vůbec
„No Chromium, Google Chrome or Microsoft Edge is installed …“. `EdgeLauncher` bere kanál/cestu z `BrowserChoice`,
důvod přeskočení jmenuje prohlížeč; test procesů sdíleného prohlížeče hledá název procesu podle volby (`chrom` / `edge`).
Nové testy: `WindowsAndMacOSUseEdge`, `LinuxPrefersTheDistributionChromiumThenChromeThenEdge`,
`LinuxSkipsASnapChromiumAndSaysWhy`, `UbuntuTransitionalChromiumScriptIsASnapWrapper`, `LinkIntoSnapIsASnap`.
Žádný nový balíček.

Výsledky E2E (27 testů):
| Prostředí | Prohlížeč | Výsledek |
|---|---|---|
| CachyOS (Arch), hostitel | Chromium 158.0.8127.88 (`/usr/bin/chromium`, ELF spouštěč) | 25 prošlo, 2 přeskočené (macOS `ps`, Windows/macOS Edge) |
| Debian 13 trixie, kontejner (root) | Chromium 156.0.8078.114 (`/usr/bin/chromium`, skript) | 25 / 0 / 2 |
| Ubuntu 24.04, kontejner, bez prohlížeče | – | 9 prošlo, 18 přeskočených s důvodem |
| Ubuntu 24.04, kontejner, `chromium-browser` (obal snapu) | snap se nepoužije | 9 prošlo, 18 přeskočených s důvodem snapu |
Skutečné Ubuntu se snapem a s Google Chrome (kanál `chrome`) → T-270 (kontejner snap nespustí, Chrome se nestahoval).
CI se nemění: linuxové joby (T-265) E2E projekt vynechávají jako Windows a macOS.

**Pester na Linuxu** (pwsh 7.6.10, Pester 6.2.0; běží i v `dotnet test` přes `ScriptPesterTestsPass`):
| Soubor | Prošlo | Selhalo | Přeskočeno (důvod) |
|---|---|---|---|
| `build/FFmpeg.Tests.ps1` | 3 | 0 | 22 (výběr a toolchain FFmpeg Windows / ARM64, MSYS2) |
| `build/update-ffmpeg.Tests.ps1` | 38 | 0 | 0 |
| `scripts/ReleaseTools/ReleaseOrchestrator.Tests.ps1` | 78 | 0 | 53 (orchestrace `release.ps1` / `release-upload.ps1` odmítá Linux, T-255; `-SignOnly` jen Windows/macOS) |
| `scripts/ReleaseTools/ReleaseTools.Tests.ps1` | 352 | 0 | 26 (Windows/macOS: podpisový klíč, codesign/DMG, ikony Swift, win-arm64, registrace HKCU, `-CleanEnvironment` macOS; CHANGELOG s datem) |
| `scripts/ReleaseTools/ReleaseWinget.Tests.ps1` | 45 | 0 | 0 |
| `tools/migrate-from-prusatraydiagnostic.Tests.ps1` | 45 | 0 | 5 (Správce pověření, HKCU, zamčené soubory Windows) |
| `tools/profile-snapshot.Tests.ps1` | 27 | 0 | 1 (místa bundle identifikátoru macOS) |
| `tools/RunE2E.Results.Tests.ps1` | 22 | 0 | 3 (odkazy a zamčené soubory Windows) |
| `tools/VerifyTools.Tests.ps1` | 110 | 0 | 2 (`macos-verify` / `windows-verify` na svém OS) |
| `tools/windows-verify.Tests.ps1` | 3 | 0 | 5 (interaktivní běh Windows) |
Žádný nepadal, opravy nebyly potřeba (cesty a `$IsWindows` ošetřily už T-255/T-266). Pester `-Skip:` důvod nevypisuje,
podmínka (`-not $IsWindows` / `-not $IsMacOS`) je u každého testu přímo v kódu.

**`tools/profile-snapshot.ps1` na Linuxu** (kontrola „systémových změn“ po testech; obdoba z rozsahu): sleduje
`$XDG_DATA_HOME|CONFIG_HOME|STATE_HOME|CACHE_HOME/LayerPeek`, celé `$XDG_CONFIG_HOME/autostart`, soubory `LayerPeek*`
v `$XDG_DATA_HOME/applications` a `icons/hicolor` (`Get-FolderState -Filter`) a atributy `account` položek Secret
Service se `service=LayerPeek` (`Get-LinuxSecretServiceItems`: `gdbus` jen `NameHasOwner` – bez běžící služby nic
nespustí a hlásí „not checked“ –, `SearchItems`, vlastnost `Attributes`; tajemství nikdy). Proměnné XDG jen absolutní
(`Get-XdgBaseDirectory`, jinak výchozí). Ověřeno naostro na CachyOS: `-Save` a `-Compare` bez změny (kód 0).

**`tools/run-e2e.ps1` a `RunE2E.SystemChanges.psm1`** (E2E skutečné aplikace přes FlaUI, zásahy do registru, tapety,
DPI…): na Linuxu vynechány – projekt `LayerPeek.App.E2E.Tests` je `net11.0-windows`. Skript na Linuxu odmítne běh
s odkazem na `dotnet test` (prohlížeč) a `LAYERPEEK_E2E=1` (`LinuxUpdateE2ETests`, T-266). Linuxový ověřovací skript
řeší T-275.

Dokumentace: `docs/prerequisites.md` (řádek Chromium v tabulce Linuxu), `docs/architecture.md` („Kontrola před/po“
a „Prohlížeč E2E testů“), `CLAUDE.md` (popis projektu E2E).
