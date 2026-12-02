---
id: T-267
title: Linux – balíčky `.deb` a `.rpm` u GitHub vydání a AUR PKGBUILD
status: todo
owner: qa-reviewer
priority: P3
platform: linux
depends_on: [T-259, T-266]
---

> Plán a rozhodnutí uživatele 2026-11-29: T-254 – `.deb` a `.rpm` jako soubory GitHub vydání (bez vlastního repozitáře
> apt / dnf), Arch přes AUR. Distribuce: Debian 12 / 13 a odvozené (Ubuntu, Mint, Pop!_OS), Fedora a odvozené, openSUSE
> Tumbleweed, Raspberry Pi OS 64bit (`arm64`).

## Cíl
Ke každému vydání patří `.deb` a `.rpm` pro `x86_64` i `aarch64`, které nainstalují AOT build z T-266 do systému
(spouštěč v menu, ikona, `/usr/bin/layerpeek`), deklarují běhové závislosti a čistě se odinstalují; v AUR je balíček
`layerpeek-bin`, který na Archu přebalí vydaný `.tar.gz` (T-266).

> **Rozhodnutí uživatele 2026-11-29:** nfpm, deb / rpm bez GPG podpisu, AUR `layerpeek-bin` z vydaného `.tar.gz`
> spravovaný z účtu AUR uživatele (PKGBUILD generuje skript vydání), název balíčku a binárky `layerpeek`, ID aplikace
> `io.github.pfoltynek.LayerPeek`.

## Rozsah
- **Název balíčku a binárky:** `layerpeek` (rozhodnuto 2026-11-29).
- **Obsah balíčku:** `/usr/lib/layerpeek/` (binárka, `.so` FFmpeg, licence), `/usr/bin/layerpeek` (symlink),
  `/usr/share/applications/io.github.pfoltynek.LayerPeek.desktop`, ikony
  `/usr/share/icons/hicolor/<velikost>/apps/io.github.pfoltynek.LayerPeek.png` + SVG, AppStream
  `/usr/share/metainfo/io.github.pfoltynek.LayerPeek.metainfo.xml`, licence `/usr/share/doc/layerpeek/`. Značka kanálu pro
  rozpoznání aktualizací (T-264).
- **Závislosti** podle `ldd` z T-255 / T-256 (glibc ≥ 2.35, ICU, fontconfig, knihovny X11 pro Avalonia, bez
  `libsecret` – T-257 jde přímo přes D-Bus – a ve fázi 1 bez libva; po kroku 2 T-263 přibude závislost na libva – Debian / Ubuntu
  `libva2`, `libva-drm2`, Fedora / openSUSE `libva` / `libva2`, Arch `libva`, rozhodnuto 2026-11-29) – názvy balíčků pro Debian /
  Ubuntu, Fedoru a openSUSE se liší (`libicu72` vs. `libicu`, `Recommends` vs. `Requires`); ověřit instalaci na čistých systémech referenční sady.
- **Nástroj balení** (rozhodnuto 2026-11-29): **nfpm** (https://nfpm.goreleaser.com/, licence MIT –
  https://github.com/goreleaser/nfpm/blob/main/LICENSE.md) – jeden popis (`build/linux/nfpm.yaml`) pro deb i rpm.
  Je to **jen nástroj buildu** v kontejneru vydání (T-266, připnutá verze a SHA-256 staženého binárního souboru), do
  aplikace ani balíčků se nepřibaluje; licenci a tuto skutečnost uvést v poznámkách a v `docs/prerequisites.md`. Volá
  ho `release-build.ps1` (T-266) po AOT publish; soubory přidá do `SHA256SUMS-linux.txt`.
- **Bez podpisu balíčků** (rozhodnuto 2026-11-29): deb / rpm se GPG nepodepisují; ověření přes `SHA256SUMS-linux.txt`
  u GitHub vydání (popsat v příručce, T-269).
- **Autostart:** jen pro uživatele, aplikace ho zapne při prvním spuštění (T-259); balíček **nezapisuje**
  `/etc/xdg/autostart`. `postinst` / `%post` jen `update-desktop-database` a `gtk-update-icon-cache`, žádné zásahy do
  profilu uživatele.
- **AUR** (rozhodnuto 2026-11-29): balíček **`layerpeek-bin`**, který stáhne vydaný `LayerPeek-<verze>-linux-<arch>.tar.gz`
  (T-266) pro `x86_64` i `aarch64` a nainstaluje ho do stejného rozložení jako deb / rpm (`/usr/lib/layerpeek/`,
  `/usr/bin/layerpeek`, `.desktop`, ikony, metainfo, značka kanálu pro T-264 – kanál „balíček“, ne „`.tar.gz`“);
  `provides=(layerpeek)`, `conflicts=(layerpeek)`. **PKGBUILD a `.SRCINFO` generuje skript vydání** (verze
  a `sha256sums` z vydaných souborů) do `build/linux/aur/`; šablona v repozitáři. Balíček se spravuje z **vlastního
  účtu AUR uživatele**; nahrání (git push na `aur.archlinux.org` s SSH klíčem účtu AUR) dělá uživatel – vlastní krok
  v `docs/release.md`. Balíček ze zdrojů (`layerpeek`) se nedělá.
- **Testy:** Pester test, že balíček obsahuje očekávané soubory a závislosti (`dpkg-deb -c` / `-I`, `rpm -qlp` /
  `-qRp`); `namcap` pro PKGBUILD, pokud je k dispozici; `desktop-file-validate`, `appstreamcli validate`.
- **Dokumentace:** `docs/release.md`, `docs/prerequisites.md` (nástroje balení), příručky (instalace přes deb/rpm/AUR,
  předá T-269).

## Akceptační kritéria
- [ ] `release-build.ps1` vytvoří `.deb` a `.rpm` pro `x86_64` a `aarch64`; obsah a závislosti ověřuje test
- [ ] Instalace, spuštění z menu a odinstalace bez zbytků na Debian 13, Ubuntu 24.04, Fedora, openSUSE Tumbleweed
      a Raspberry Pi OS 64bit (ručně → T-270; openSUSE best effort)
- [ ] Balíčky se jmenují `layerpeek`, obsahují `/usr/bin/layerpeek` a soubory s ID `io.github.pfoltynek.LayerPeek`;
      nezapisují `/etc/xdg/autostart` (test obsahu)
- [ ] Skript vydání vygeneruje PKGBUILD + `.SRCINFO` pro `layerpeek-bin` z vydaného `.tar.gz` (test), `makepkg` na Archu
      projde (ručně → T-270), postup nahrání z účtu AUR uživatele v `docs/release.md`
- [ ] deb / rpm bez GPG podpisu, ověření přes `SHA256SUMS-linux.txt` popsané pro příručku (T-269)
- [ ] nfpm připnutý (verze + SHA-256), licence MIT a „jen nástroj buildu, nepřibaluje se“ v poznámkách
      a v `docs/prerequisites.md`
- [ ] `docs/release.md` a `docs/prerequisites.md` aktuální
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. ~~Nástroj pro deb/rpm~~ → nfpm (MIT, jen nástroj buildu, nepřibaluje se) (rozhodnuto 2026-11-29).
2. ~~Podpis deb/rpm~~ → bez GPG podpisu, ověření přes `SHA256SUMS-linux.txt` (rozhodnuto 2026-11-29).
3. ~~AUR balíček a jeho správce~~ → `layerpeek-bin` přebalující vydaný `.tar.gz`, spravovaný z vlastního účtu AUR
   uživatele; PKGBUILD generuje skript vydání (rozhodnuto 2026-11-29).
4. ~~Název balíčku a binárky~~ → `layerpeek` (rozhodnuto 2026-11-29).

## Poznámky k implementaci

2026-12-01 (fork, přečíslování na sérii upstreamu): Fork balíčky `.deb` / `.rpm` ani AUR nemá; balení je otevřená otázka v T-254 otázka 6. Původní úkoly forku: –. Odchylky od plánu jsou otevřené otázky v T-254.
