---
id: T-253
title: Linux – základ vývoje (platforma `linux`, prerekvizity, build a testy na Linuxu)
status: todo
owner: qa-reviewer
priority: P2
platform: linux
depends_on: []
---

## Cíl
Umožnit vývoj LayerPeeku na Linuxu: `dotnet build` a `dotnet test` celého řešení na Linuxu bez chyb (kromě referenčních
snímků UI testů, které řeší T-255), zdokumentované prerekvizity a nová hodnota `platform: linux` v backlogu. Je to první
úkol rozpadu podpory Linuxu (T-253 až T-270); ostatní linuxové úkoly na něm závisí.

Výchozí stav (ověřeno 2026-11-28 na CachyOS x64, SDK 11.0.100 v `~/.dotnet`): `dotnet build -p:LayerPeekFFmpegEnabled=false`
projde s 0 chybami / 0 varováními; `dotnet test -p:LayerPeekFFmpegEnabled=false` má 11 629 testů, 158 selhává – 156 snímků
v `LayerPeek.App.UiTests` (chybí sada `Snapshots/linux/`, T-255) a 2 v `LayerPeek.App.Tests` `ThirdPartyLicensesTests`.
Bez FFmpeg na Linuxu je kamera vypnutá (`build/FFmpeg.targets` nemá větev pro Linux, T-262).

## Rozsah
- `tasks/README.md`: hodnota `platform: linux` je už popsaná v oddílu „Formát“ (architekt 2026-11-28, jen dokumentace);
  tento úkol ji po potvrzení pravidel uživatelem (otázka 1) převezme jako závaznou a doplní případné úpravy. Návrh změn
  CLAUDE.md (pracovní postup, krok 1 a 6) předá hlavnímu agentovi – CLAUDE.md agent sám nemění.
- `docs/prerequisites.md`: nový oddíl „Linux“ – instalace .NET SDK podle `global.json` (balíček distribuce bývá starší;
  per-user instalace přes `dotnet-install.sh` do `~/.dotnet` a `PATH`/`DOTNET_ROOT`), build bez FFmpeg
  (`-p:LayerPeekFFmpegEnabled=false`, dokud není T-262), co je potřeba pro běh Avalonie (X11/XWayland knihovny, fontconfig,
  D-Bus sezení) a odkaz na T-264 pro Native AOT (clang, zlib dev). Seznam balíčků uvést pro distribuce podle otázky 2.
- `ThirdPartyLicensesTests` (2 selhání): test bere sadu RID balíčků podle posledního restore hostitele. Opravit tak, aby
  prošel na Linuxu – doporučeno přidat `linux-x64` mezi publikované RID v `ThirdPartyLicenses` a testu (záznam licence
  pro `runtime.linux-x64.Microsoft.DotNet.ILCompiler`), protože T-264 RID zavede; nebo dočasně vyhodnocovat jen RID
  hostitele. Volbu zapsat do poznámek.
- Projít testy, které na Linuxu jen tiše přeskakují nebo předpokládají Windows/macOS (FFmpeg, E2E, Pester), a zapsat do
  poznámek, co se na Linuxu nespouští a proč (podklad pro T-262, T-268).
- Ověřit, že aplikace na Linuxu vůbec nastartuje (`dotnet run --project src/LayerPeek.App` v testovacím režimu proti
  simulátoru `tools/PrusaSimulator` na 127.0.0.1) a zapsat pozorování (ikona v oznamovací oblasti, okna, chyby v logu) jako
  vstup pro T-256 až T-261. Nic z toho se v tomto úkolu neopravuje.

## Akceptační kritéria
- [ ] `docs/prerequisites.md` má oddíl Linux; postup podle něj na čistém systému vede k úspěšnému `dotnet build`
- [ ] `dotnet build -p:LayerPeekFFmpegEnabled=false` na Linuxu bez chyb a varování
- [ ] `dotnet test -p:LayerPeekFFmpegEnabled=false` na Linuxu: jediná selhání jsou chybějící referenční snímky
      `Snapshots/linux/` (T-255); `ThirdPartyLicensesTests` projde na Linuxu i na Windows a macOS (CI)
- [ ] Poznámky obsahují seznam testů/oblastí, které se na Linuxu přeskakují, a pozorování prvního startu aplikace
- [ ] Pravidla pro `platform: linux` v `tasks/README.md` potvrzená uživatelem (otázka 1)
- [ ] `dotnet build` a `dotnet test` na Windows bez chyb a varování (CI)

## Otevřené otázky
1. **Pravidla pro `platform: linux`** (blokuje jen kritérium o pravidlech, ne zbytek úkolu). Návrh architekta (zapsaný
   v `tasks/README.md`): úkoly `linux` se implementují a ověřují jen na Linuxu, žádný úkol `all`/`windows`/`macos` na nich
   nezávisí; sdílené úkoly `all` se smí implementovat i na Linuxu; ruční ověření a kontroly na Linuxu se přesouvají do
   sběrného úkolu T-270 (obdoba T-125/T-127). Souhlasí uživatel?
2. **Podporované distribuce** – vliv na seznam balíčků v prerekvizitách, na základ glibc (T-264) a na balení (T-265).
   Možnosti: (a) jen „moderní“ distribuce se systemd a D-Bus, ověřeno na Arch/CachyOS + Ubuntu LTS + Fedora;
   (b) jen jedna referenční distribuce (např. Ubuntu LTS), ostatní bez záruky; (c) bez oficiálního seznamu.
   **Doporučení:** (a) s Ubuntu 24.04 LTS jako referencí pro CI a vývojářským strojem CachyOS.
3. **Architektury** – jen `linux-x64`, nebo i `linux-arm64` (např. Raspberry Pi 5 vedle tiskárny)? **Doporučení:** nejdřív
   jen `linux-x64`; `linux-arm64` jako samostatný pozdější úkol (FFmpeg a AOT by se musely sestavit/ověřit zvlášť).

## Poznámky k implementaci
(vyplní agent po dokončení)
