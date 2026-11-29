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
(spouštěč v menu, ikona, `/usr/bin/layerpeek`), deklarují běhové závislosti a čistě se odinstalují; v AUR je PKGBUILD,
který instaluje totéž na Archu.

## Rozsah
- **Obsah balíčku:** `/usr/lib/layerpeek/` (binárka, `.so` FFmpeg, licence), `/usr/bin/layerpeek` (symlink),
  `/usr/share/applications/<app-id>.desktop`, ikony `/usr/share/icons/hicolor/<velikost>/apps/<app-id>.png` + SVG,
  AppStream `/usr/share/metainfo/<app-id>.metainfo.xml`, licence `/usr/share/doc/layerpeek/`. Značka kanálu pro
  rozpoznání aktualizací (T-264).
- **Závislosti** podle `ldd` z T-255 / T-256 (glibc ≥ 2.35, ICU, fontconfig, knihovny X11 pro Avalonia, `libsecret-1`
  podle T-257, `libva2` podle T-263) – názvy balíčků pro Debian / Ubuntu, Fedoru a openSUSE se liší (`libicu72` vs.
  `libicu`, `Recommends` vs. `Requires`); ověřit instalaci na čistých systémech referenční sady.
- **Nástroj balení (otázka 1):** `dpkg-deb` + `rpmbuild` přímo, nebo nfpm (https://nfpm.goreleaser.com/, MIT) – jeden
  popis pro oba formáty. Volá ho `release-build.ps1` (T-266) po AOT publish; soubory přidá do `SHA256SUMS-linux.txt`.
- **Podpis balíčků (otázka 2):** bez podpisu (GitHub vydání + kontrolní součty), nebo GPG podpis (`dpkg-sig` /
  `rpm --addsign`) s veřejným klíčem v repozitáři.
- **Autostart:** podle T-259 otázka 1 (případně `/etc/xdg/autostart`); `postinst` / `%post` jen `update-desktop-database`
  a `gtk-update-icon-cache`, žádné zásahy do profilu uživatele.
- **AUR:** PKGBUILD + `.SRCINFO` v repozitáři (např. `build/linux/aur/`); varianta podle otázky 3; aktualizace verze
  a kontrolních součtů skriptem při vydání. Nahrání do AUR (git push na `aur.archlinux.org` s SSH klíčem účtu AUR)
  dělá uživatel – vlastní krok v `docs/release.md`.
- **Testy:** Pester test, že balíček obsahuje očekávané soubory a závislosti (`dpkg-deb -c` / `-I`, `rpm -qlp` /
  `-qRp`); `namcap` pro PKGBUILD, pokud je k dispozici; `desktop-file-validate`, `appstreamcli validate`.
- **Dokumentace:** `docs/release.md`, `docs/prerequisites.md` (nástroje balení), příručky (instalace přes deb/rpm/AUR,
  předá T-269).

## Akceptační kritéria
- [ ] `release-build.ps1` vytvoří `.deb` a `.rpm` pro `x86_64` a `aarch64`; obsah a závislosti ověřuje test
- [ ] Instalace, spuštění z menu a odinstalace bez zbytků na Debian 13, Ubuntu 24.04, Fedora, openSUSE Tumbleweed
      a Raspberry Pi OS 64bit (ručně → T-270; openSUSE best effort)
- [ ] PKGBUILD + `.SRCINFO` v repozitáři, `makepkg` na Archu projde (ručně → T-270), postup nahrání do AUR
      v `docs/release.md`
- [ ] Podpis podle odpovědi na otázku 2
- [ ] `docs/release.md` a `docs/prerequisites.md` aktuální
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Nástroj pro deb/rpm:** nfpm (MIT, jeden YAML pro oba formáty, nová vývojová závislost – připnutá verze a SHA-256),
   nebo `dpkg-deb` + `rpmbuild` (rpmbuild na Ubuntu z balíčku `rpm`)?
2. **Podpis deb/rpm:** bez podpisu (jako dnes ad-hoc podpis na macOS a nepodepsaný Windows), nebo GPG klíč (kde ho
   uchovávat, rotace, publikace veřejného klíče)?
3. **AUR balíček:** `layerpeek-bin` (hotový AOT build z GitHub vydání – rychlé, ale AUR doporučuje u `-bin` uvádět
   původ), `layerpeek` (build ze zdrojů na počítači uživatele – vyžaduje .NET SDK 11 a toolchain FFmpeg), nebo oba?
   Kdo bude AUR balíček spravovat (účet AUR uživatele)?
4. **Název balíčku a binárky:** `layerpeek` (malými písmeny, zvyklost distribucí)?

## Poznámky k implementaci
(vyplní agent po dokončení)
