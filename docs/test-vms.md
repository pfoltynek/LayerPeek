# Testovací virtuální stroje s Linuxem (matice T-270)

Výsledek průzkumu a návrh z úkolu [T-272](../tasks/done/T-272-linux-test-vms.md). Implementace je rozdělená do
navazujících úkolů (oddíl [Rozpad](#rozpad)). Virtuální stroje slouží k ručnímu ověření T-270 a k běhu
`tools/linux-verify.ps1` (T-271, [linux-manual-testing.md](linux-manual-testing.md)) na řádcích matice, které vývojář nemá
nainstalované. Kontejnery (`build/linux/Containerfile`) zůstávají pro build, CI a UI snímky.

> Stav: sepsáno 2026-11-30 (T-272). Zkouška proběhla na hostiteli CachyOS s Incusem 7.6 (oddíl [Zkouška](#zkouška-2026-11-30)).

## Rozhodnutí

**Rozhodnutí uživatele 2026-11-30:**
- na hostiteli **Linux Incus**, na hostiteli **Windows Hyper-V**;
- vytvoření stroje je pro každý hypervisor vlastní (**poskytovatel**);
- instalace prerekvizit a postup „git clone → build → test“ je **společná vrstva**, kterou později použije i poskytovatel
  pro macOS.

Starší rozhodnutí (2026-11-28, v T-272): svobodné nástroje s licencí slučitelnou s GPL, žádný Vagrant (BSL 1.1) ani Tart
(„fair source“).

| Hostitel | Nástroj | Licence | Proč |
|---|---|---|---|
| Linux | **Incus** (VM, ne kontejner) | Apache-2.0 | už používaný; image `images:` s cloud-init a agentem (`incus exec`, `incus file push`) bez SSH a bez sítě do hosta; snímky (`incus snapshot`); okno přes SPICE (`incus console --type=vga`, `remote-viewer` z virt-viewer, GPL-2.0+). Alternativy libvirt (LGPL-2.1+) a Quickemu (MIT) by vyžadovaly vlastní cloud-init seed a SSH; nepotřebné |
| Windows | **Hyper-V** | součást Windows 10/11 Pro, Enterprise, Education (ne Home); nic se nedistribuuje | cmdlety `New-VM`, `Checkpoint-VM`; disky VHDX; přepínač „Default Switch“ s NAT. VirtualBox (základ GPL-3.0, Extension Pack ne) neběží spolu se zapnutým Hyper-V/WSL2 rozumně, proto ne jako hlavní |
| macOS | otevřené (UTM nebo Lima, obě Apache-2.0) | – | závisí na otázce x64 na Apple Silicon (oddíl [macOS](#macos-otevřená-otázka)) |

## Architektura

```
tools/test-vms/
  matrix.json             sdílený popis matice (řádky, desktopy, sezení, zdroj image)
  TestVms.psm1            společná vrstva na hostiteli (pwsh 7): čtení matice, jména strojů, heslo, git bundle, kroky (T-276)
  test-vms.ps1            vstupní bod: test-vms.ps1 <příkaz> -Row M1 -Desktop kde [-Session x11] (T-276)
  test-vms.Tests.ps1      Pester: matice, kroky s falešným poskytovatelem, Incus s falešným incus, čisté části Hyper-V
  providers/
    Incus.psm1            poskytovatel Linux (T-277)
    HyperV.psm1           poskytovatel Windows (T-278)
    Lima.psm1 nebo Utm.psm1  poskytovatel macOS (T-279, až po rozhodnutí)
  guest/
    provision.sh          společná vrstva v hostu (bash, root): desktop buňky, prerekvizity, uživatel s autologinem, .NET SDK,
                          PowerShell 7 a Pester, prohlížeč pro E2E; --switch-session jen přepne autologin
    build-and-test.sh     společná vrstva v hostu (bash, uživatel): clone z bundle, dotnet build, dotnet test jako CI
                          (alokační testy zvlášť)
    run-in-session.sh     příkaz uživatele v jeho grafickém sezení (prostředí z systemctl --user show-environment)
    windows/              host Windows 11 (T-280): autounattend.xml (šablona), provision.ps1, build-and-test.ps1
```
Prototypy z T-272 (`prototype/make-linux-vm.sh`, `make-windows-vm.sh`, `windows-build-and-test.sh`) nahradil
`test-vms.ps1` (T-277, T-280) a jsou smazané.

**Proč takto:**
- Host potřebuje jen `pwsh` (jako všechny skripty v `tools/`), na všech třech OS stejně. Pester testy společné vrstvy
  běží s falešným poskytovatelem v `dotnet test` (`LayerPeek.Scripts.Tests`, jako `linux-verify.Tests.ps1`).
- V čerstvém hostu `pwsh` ještě není, proto je společná vrstva v hostu v bashi. Je to jediné místo, kde se instalují
  balíčky distribucí (podle `docs/prerequisites.md`), a stejný skript běží pod každým hypervisorem.
- Zdrojový kód se do hostu dostává jako **`git bundle`** vytvořený na hostiteli z pracovní kopie (`git bundle create …
  <větev>`). Host tak nepotřebuje přístup ke GitHubu ani přihlašovací údaje a zkoušet jde i nepushnuté commity.
  Necommitnuté změny se nepřenáší (vědomě: build ve VM má odpovídat commitu ve zprávě `linux-verify.ps1`).
- Image je u všech hypervisorů **cloud image distribuce** s cloud-init; desktop instaluje až `provision.sh`. Image
  s desktopem od `images:` (jen Ubuntu GNOME) by fungovaly jen v Incusu a jen pro polovinu matice.

### Rozhraní poskytovatele

Každý poskytovatel je modul s těmito funkcemi (společná vrstva nic jiného nevolá; `Import-TestVmProvider` odmítne modul,
kterému některá chybí). Navíc oproti prvnímu návrhu: `Test-TestVmProviderPrerequisites` (příkaz `check`, seznam
problémů s návodem), `Get-TestVmInstanceState` (`list`, stav nebo nic) a `Receive-TestVmFile` (zpráva `verify` zpět).
Všechny dostávají `-StateDirectory` (soukromá složka stroje: klíč SSH, `known_hosts`, disky Hyper-V);
`Invoke-TestVmCommand` bere příkaz jako pole argumentů (`-Arguments`, Incus je předá beze změny, Hyper-V je pro ssh
uzavře do apostrofů) a vrací kód ukončení, výstup jde na konzoli a s `-LogPath` do logu.

| Funkce | Incus | Hyper-V |
|---|---|---|
| `New-TestVmInstance -Name -Image -Cpu -MemoryGiB -DiskGiB` | `incus init images:<image> <jméno> --vm -c limits.cpu … -c security.secureboot=false -d root,size=…` | stáhnout cloud image, `qemu-img convert -O vhdx` (VHD pro Azure má Ubuntu jen pro 24.04, proto ne), `Resize-VHD`, `New-VM -Generation 2`, Secure Boot se šablonou `MicrosoftUEFICertificateAuthority`, seed cloud-init jako malý VHDX s FAT32 a jmenovkou `CIDATA` (`New-VHD`, `Format-Volume`; `oscdimg` z ADK není potřeba) |
| `Start-TestVmInstance`, `Stop-TestVmInstance` | `incus start`; `incus stop --timeout 60`, pak `--force` (Kubuntu 24.04 se ve zkoušce řádně nevypnulo ani za 5 min) | `Start-VM`; `Stop-VM`, pak `-TurnOff` |
| `Wait-TestVmReady` | `incus exec … -- cloud-init status --wait` | SSH dostupné na adrese z `Get-VMNetworkAdapter` (klíč vygenerovaný lokálně, předaný přes seed) |
| `Invoke-TestVmCommand -Name -User -Command` | `incus exec … -- systemd-run --wait --pipe --collect --uid … --gid …` (uid a gid z `id` v hostu; vlastní jednotka, ne cgroup `incus-agent`: OOM v testech jinak ukončí agenta i spojení) | `ssh` (OpenSSH klient je součástí Windows): `sudo systemd-run --unit … -p RemainAfterExit=yes` s logem ve VM, oddělené od spojení; krátká spojení každé 3 s čtou nové řádky a stav jednotky (spadlé spojení příkaz neukončí) |
| `Copy-TestVmFile -Name -Path -Destination` | `incus file push --mode … --uid … --gid …` (bez nich soubor patří rootovi s právy jen pro něj) | `scp` |
| `Checkpoint-TestVmInstance`, `Restore-TestVmInstance -Snapshot` | `incus snapshot create/restore` | `Checkpoint-VM`, `Restore-VMCheckpoint` (standardní kontrolní bod, ne produkční: zachová běžící sezení) |
| `Show-TestVmConsole` | `incus console --type=vga` (SPICE) | `vmconnect.exe localhost <jméno>`; Enhanced Session (xrdp v hostu) jen volitelně, mění sezení a není to Wayland |
| `Remove-TestVmInstance` | `incus delete --force` | `Remove-VM`, smazat VHDX |

### Příkazy `test-vms.ps1`

| Příkaz | Co udělá |
|---|---|
| `check` | co hostitel pro poskytovatele ještě potřebuje (s návodem) |
| `list` | buňky matice (`M1-gnome-wayland` …) a stav jejich strojů |
| `create` | `New-TestVmInstance`, start, `provision.sh` s desktopem a sezením buňky, restart do grafického sezení, snímek `provisioned`; `-WithChrome` na Ubuntu nainstaluje Google Chrome pro E2E |
| `session` | přepne autologin hotového stroje na `-Session` (`provision.sh --switch-session`) a restartuje ho |
| `build` | `git bundle` větve `-Ref` (výchozí aktuální) → host, `build-and-test.sh` (clone/fetch, `dotnet build`, `dotnet test` jako CI); kód ukončení testů |
| `stop` / `start` | vypne / spustí stroj |
| `copy-appimage` | AppImage z `artifacts/release/<verze>/dist/` do `~/Applications` hosta (pro `linux.install` z T-271) |
| `verify` | `pwsh tools/linux-verify.ps1 -Unattended` v grafickém sezení hosta (po `build`, který tam dal repozitář); zprávu zkopíruje zpět do stavové složky stroje (`<stav>/verify/`). Interaktivní běh s ručními body spustí uživatel v okně stroje (`console`) |
| `console` | okno stroje |
| `snapshot` / `restore` | snímek a návrat (výchozí `provisioned`) |
| `delete` | smaže stroj |

Jméno stroje: `layerpeek-<řádek>-<desktop>` (např. `layerpeek-m1-kde`); sezení (Wayland/X11) se přepíná v rámci jednoho
stroje (`provision.sh --session` jen přepíše autologin), takže na buňku matice nevzniká zvláštní stroj.

**Heslo uživatele VM** se vygeneruje při `create` (náhodné, 20 malých písmen
bez `a m q w y z`, asi 86 bitů: písmena, která jsou na stejných klávesách v rozložení QWERTY, QWERTZ i AZERTY, bez číslic,
protože česká klávesnice na číselné řadě píše `ěščř…`; heslo se tak dá opsat do okna VM, které nezobrazuje psané znaky
a může mít jiné rozložení než hostitel; existující soubor se při novém `create` ponechá) a uloží jen na hostiteli mimo repozitář do
stavové složky stroje: `~/.local/state/LayerPeek/test-vms/<jméno>/password` (Linux, podle `XDG_STATE_HOME`),
`%LOCALAPPDATA%\LayerPeek\test-vms\<jméno>\` (Windows), `~/Library/Application Support/LayerPeek/test-vms/<jméno>/`
(macOS), s právy jen pro uživatele (složka 0700, soubor 0600); tam jsou i logy (`provision.log`, `build-*.log`). Do hosta jde jako
soubor, který `provision.sh` po použití smaže; v příkazové řádce ani v logu se neobjeví. Stejně klíč SSH pro Hyper-V.

## Sdílený popis matice `tools/test-vms/matrix.json`

Umístění u skriptů, které ho čtou (ne v `tasks/`: úkoly jsou text pro lidi, matice v T-270 zůstává kanonická a JSON se
s ní drží ručně; Pester test zkontroluje, že řádky M1–M5 v JSON odpovídají tabulce T-270 a `Get-VerifyLinuxMatrixRow`).

Soubor je už v repozitáři (všech 10 strojů, T-272); zdroje image ověřené 2026-11-30 (HTTP 200, včetně souborů
kontrolních součtů). Úplný seznam strojů a co který hostitel použije:

| Stroj | Řádek | Incus (Linux) | Hyper-V (Windows): `cloudImage.x64` → VHDX | macOS: `cloudImage.x64` (emulace) / `.arm64` | Sezení |
|---|---|---|---|---|---|
| `layerpeek-m1-gnome` | M1 | `ubuntu/24.04/cloud` | `noble-server-cloudimg-amd64.img` | ano / ano | Wayland, X11 |
| `layerpeek-m1-kde` | M1 | `ubuntu/24.04/cloud` | stejně | ano / ano | Wayland (`plasmawayland`), X11 |
| `layerpeek-m2-gnome` | M2 | `ubuntu/26.04/cloud` | `resolute-server-cloudimg-amd64.img` | ano / ano | Wayland |
| `layerpeek-m2-kde` | M2 | `ubuntu/26.04/cloud` | stejně | ano / ano | Wayland, X11 (`plasma-session-x11`) |
| `layerpeek-m3-gnome` | M3 | `ubuntu/26.10/cloud` | `stonking-server-cloudimg-amd64.img` | ano / ano | Wayland |
| `layerpeek-m3-kde` | M3 | `ubuntu/26.10/cloud` | stejně | ano / ano | Wayland, X11 (`plasma-session-x11`) |
| `layerpeek-m4-gnome` | M4 | `debian/13/cloud` | `debian-13-genericcloud-amd64.qcow2` | ano / ano | Wayland, X11 |
| `layerpeek-m4-kde` | M4 | `debian/13/cloud` | stejně | ano / ano | Wayland, X11 |
| `layerpeek-m5-gnome` | M5 | `archlinux/cloud` | `Arch-Linux-x86_64-cloudimg.qcow2` (arch-boxes) | ano / **ne** | Wayland |
| `layerpeek-m5-kde` | M5 | `archlinux/cloud` | stejně | ano / **ne** | Wayland |

Arch Linux nevydává oficiálně arm64 (Arch Linux ARM je samostatný projekt bez cloud image), takže varianta (b) i (c)
pro macOS by M5 neměla. Pro Hyper-V se používá jen převod `qemu-img` z `cloudImage.x64`: VHD pro Azure má Ubuntu jen
pro 24.04 (`…-azure.vhd.tar.gz` pro 26.04 neexistuje), společný postup je jednodušší. Balíčky desktopu podle rodiny
distribuce (`family`) zná `provision.sh`, ne JSON. Sezení, které distribuce nemá, v matici chybí; `test-vms.ps1` ho
odmítne s vysvětlením.

**Zjištění pro matici T-270 (X11):** Ubuntu od 25.10 (GNOME 49/50) sezení „Ubuntu on Xorg“ nemá, takže M2 a M3 GNOME
jsou jen Wayland ([Ubuntu Discourse](https://discourse.ubuntu.com/t/ubuntu-25-10-drops-support-for-gnome-on-xorg/62538)).
KDE Plasma 6.8 (říjen 2026) přihlašovací sezení X11 odstranila
([D. Edmundson, KDE](https://planet.kde.org/david-edmundson-2026-06-02-ex-11-prepping-for-plasmas-last-x11-supported-release/)),
takže M5 KDE (Plasma 6.8.3) je jen Wayland. Ověřeno na strojích 2026-11-30: sezení X11 mají M1 GNOME i KDE, M2 a M3
KDE (Plasma 6.6 / 6.7; Kubuntu 26.04+ se přihlašuje jen do Waylandu, X11 je v balíčku `plasma-session-x11`, který
`provision.sh` doinstaluje) a M4 GNOME i KDE; nemají ho M2, M3 a M5 GNOME a M5 KDE. Tam „X11“ znamená volbu aplikace
(`--x11`, XWayland). Zapsáno do T-270.

## Image s desktopem pro každý řádek matice

| Řádek | Image (Incus / ostatní) | GNOME | KDE |
|---|---|---|---|
| M1 | `ubuntu/24.04/cloud` / `noble-server-cloudimg-amd64.img` | `ubuntu-desktop-minimal` (obsahuje `gnome-shell-extension-appindicator`, zapnuté jako `ubuntu-appindicators@ubuntu.com`) | `kubuntu-desktop` + `plasma-workspace-wayland` (bez něj Kubuntu 24.04 nemá sezení Wayland, jen `plasma.desktop` X11) |
| M2 | `ubuntu/26.04/cloud` / `resolute-…` | `ubuntu-desktop-minimal` | `kubuntu-desktop` |
| M3 | `ubuntu/26.10/cloud` / `stonking-…` | `ubuntu-desktop-minimal` | `kubuntu-desktop` |
| M4 | `debian/13/cloud` / `debian-13-genericcloud-amd64.qcow2` | `task-gnome-desktop` + `gnome-shell-extension-appindicator` | `task-kde-desktop` |
| M5 | `archlinux/cloud` / `Arch-Linux-x86_64-cloudimg.qcow2` (arch-boxes) | `gnome` + `gnome-shell-extension-appindicator` | `plasma-meta` |

CachyOS nemá cloud image; jako M5 stačí Arch (stejné balíčky, CachyOS je vývojářský stroj, ne VM). Autologin: GDM
(`/etc/gdm3/custom.conf` nebo `/etc/gdm/custom.conf`, sezení v AccountsService), SDDM (`/etc/sddm.conf.d/autologin.conf`).
Rozšíření AppIndicator se na Debianu a Archu musí i zapnout (`gnome-extensions enable appindicatorsupport@rgcjonas.gmail.com`
v sezení uživatele, nebo klíč `enabled-extensions` v dconf). Na GNOME záměrně nevypínat, bod „GNOME bez rozšíření“
z T-270 se dělá ručně vypnutím.

## Zkouška 2026-11-30

Hostitel CachyOS (Ryzen 7 PRO 7840U, 16 vláken, 54 GB RAM), Incus 7.6, úložiště btrfs. Řádek **M1** (Ubuntu 24.04 GNOME
a Kubuntu 24.04), dva stroje vedle sebe z `images:ubuntu/24.04/cloud`, 4 vCPU, 40 GiB disk, prototyp
`tools/test-vms/guest/` (ručně přes `incus file push` a `incus exec`, bez `test-vms.ps1`).

| Krok | GNOME | KDE |
|---|---|---|
| `incus init` + start až po běžícího agenta | 32 s (oba, image 330 MB stažený poprvé) | |
| `provision.sh` (desktop, prerekvizity, uživatel, .NET SDK) | 11 min | 14 min |
| disk po `dotnet test` | 13 GB | 15 GB |
| prostředí | GNOME Shell 46.0, rozšíření `ubuntu-appindicators@ubuntu.com` zapnuté | Plasma 5.27.12, KWin 5.27.11, KDE Frameworks 5.115 |
| přihlášení po restartu | automaticky, Wayland; po `provision.sh --session x11` (7 s) X11 | automaticky, Wayland (s `plasma-workspace-wayland`) |
| hostitel SNI (`org.kde.StatusNotifierWatcher`) | ano | ano |
| `git bundle` větve (69 MB) → clone, `dotnet build` | 3 min, 0 varování | 3 min, 0 varování |
| `dotnet test` | 6 min 18 s, 11 907 testů, 0 selhání, 933 přeskočeno | 6 min 26 s, stejně |

Přeskočeno je o 31 testů víc než na hostiteli CachyOS: 16 E2E testů prohlížeče (na Ubuntu je Chromium jen jako snap,
Google Chrome prototyp neinstaluje, `prerequisites.md`) a 15 testů skriptů bez `pwsh` (prototyp ho zatím neinstaluje,
T-276 ano). Ostatní přeskočené jsou testy Windows a macOS jako všude.

**Poučení zapsaná do návrhu:**
- **Paměť 6 GiB nestačí.** `dotnet test` (paralelní testovací projekty) spolu s desktopem vyčerpal paměť, OOM killer
  ukončil testovací proces, na KDE i `plasmashell`. Výchozí hodnota je proto 10 GiB (s 10 GiB obě VM prošly).
- **Dlouhé příkazy ve vlastní jednotce systemd.** Proces spuštěný `incus exec` patří do cgroup `incus-agent.service`.
  OOM v testech tak ukončil i agenta a `incus exec` skončil chybou „Lost connection to the event listener“. Proto
  `systemd-run --wait --pipe --collect`, který dá úloze vlastní cgroup.
- **Kubuntu 24.04 nemá sezení Wayland** bez `plasma-workspace-wayland`: `kubuntu-desktop` instaluje jen `plasma.desktop`
  pro X11. `provision.sh` balíček doinstaluje a skončí chybou, když zvolené sezení neexistuje (jinak by se přihlásil do
  jiného sezení bez varování).
- **Skupina uživatele není 1001.** Cloud image má výchozího uživatele `ubuntu` s uid a gid 1000 a skupinu `ubuntu`
  s gid 1001. Poskytovatel proto čte uid a gid přes `id`, nepočítá je.
- **Řádné vypnutí může viset.** `incus stop` na Kubuntu 24.04 skončil po 5 minutách chybou, proto `--timeout`, pak
  `--force`.
- **Soubory od `incus file push` patří rootovi** a mají práva jen pro něj; skripty pro uživatele potřebují
  `--mode`/`--uid`/`--gid`.
- **Sezení se přepíná bez reinstalace.** Druhý běh `provision.sh` s jiným `--session` trvá vteřiny (balíčky už jsou
  nainstalované), takže jeden stroj pokryje Wayland i X11 svého řádku matice.

### Celá matice (2026-11-30)

Po zkoušce M1 vzniklo zbylých 8 strojů prototypem `make-linux-vm.sh` (dnes nahrazený `test-vms.ps1 create`; tři najednou, 4 vCPU,
10 GiB, 40 GiB). Každý se přihlásil automaticky do Waylandu a hostitel SNI (`org.kde.StatusNotifierWatcher`) běžel ve
všech deseti. Build a testy se spouštěly jen na M1 (v ostatních až T-277).

| Stroj | Distribuce | Prostředí | Příprava | Disk | Sezení ověřená přihlášením |
|---|---|---|---|---|---|
| `layerpeek-m1-gnome` | Ubuntu 24.04 | GNOME Shell 46.0 | 11 min | 13 GB (po testech) | Wayland, X11 |
| `layerpeek-m1-kde` | Kubuntu 24.04 | Plasma 5.27.12, KWin 5.27.11, Frameworks 5.115 | 14 min | 15 GB (po testech) | Wayland |
| `layerpeek-m2-gnome` | Ubuntu 26.04.1 LTS | GNOME Shell 50.1 | 15 min | 6,7 GB | Wayland |
| `layerpeek-m2-kde` | Kubuntu 26.04.1 LTS | KWin 6.6.7 | 21 min | 9,5 GB | Wayland, X11 |
| `layerpeek-m3-gnome` | Ubuntu 26.10 | GNOME Shell 51.0 | 21 min | 7,0 GB | Wayland |
| `layerpeek-m3-kde` | Kubuntu 26.10 | KWin 6.7.5 | 22 min | 9,8 GB | Wayland, X11 |
| `layerpeek-m4-gnome` | Debian 13 | GNOME Shell 48.7 | 16 min | 7,1 GB | Wayland, X11 |
| `layerpeek-m4-kde` | Debian 13 | KWin 6.3.6 | 21 min | 9,3 GB | Wayland, X11 |
| `layerpeek-m5-gnome` | Arch Linux | GNOME Shell 51.1 | 3 min | 6,3 GB | Wayland |
| `layerpeek-m5-kde` | Arch Linux | Plasma 6.8.3, KWin 6.8.3 | 4 min | 6,7 GB | Wayland |

Doby přípravy jsou se třemi stroji najednou na jedné lince a s M2 až M4 jsou dané hlavně stahováním balíčků Ubuntu
a Debianu (snapy Ubuntu). Arch s geo-zrcadlem je nejrychlejší.

**Další poučení (opraveno v `provision.sh`):**
- **Kubuntu 26.04+:** `plasma-workspace-wayland` už neexistuje (Wayland je v `plasma-workspace`), ale `apt-cache show` pro
  něj uspěje, protože se na něj odkazuje jiný balíček. Kontrola proto přes kandidáta v `apt-cache policy`. Sezení X11
  doinstaluje `plasma-session-x11` + `kwin-x11`.
- **Debian:** rozšíření AppIndicator má UUID `ubuntu-appindicators@ubuntu.com` jako na Ubuntu, ne
  `appindicatorsupport@rgcjonas.gmail.com` jako na Archu. UUID se proto čte z nainstalované složky, jinak se rozšíření
  nezapne a hostitel SNI chybí. Konfigurace GDM je na Debianu `/etc/gdm3/daemon.conf`.
- **Arch:** `/etc/os-release` nemá `VERSION_ID`. Cloud image má jediné zrcadlo `mirrors.kernel.org`, které ve zkoušce
  dvakrát přestalo odpovídat; `provision.sh` dá na první místo `geo.mirror.pkgbuild.com` a instalaci balíčků zkusí
  třikrát. SDDM není závislostí `plasma-meta`, instaluje se zvlášť.

Okno stroje: `incus console layerpeek-m1-kde --type=vga`.

### Celá matice přes `test-vms.ps1` (2026-12-01, T-277)

Stroje z prototypu smazané a vytvořené znovu příkazem `test-vms.ps1 create` (Ubuntu s `-WithChrome`), dva najednou, pak
`test-vms.ps1 build -Ref feature/linux-support`. Všechny bez zásahu:

| Stroj | `create` | `build` (build / testy / alokační) | Výsledek testů |
|---|---|---|---|
| M1 GNOME | 14 min 28 s | 163 s / 484 s / 21 s | 11 850, 0 selhání, 901 přeskočených; 58 alokačních, 0 selhání |
| M1 KDE | 12 min 36 s | 153 s / 474 s / 22 s | stejně |
| M2 GNOME | 11 min 43 s | 162 s / 458 s / 21 s | stejně |
| M2 KDE | 15 min 6 s | 218 s / 448 s / 20 s | stejně |
| M3 GNOME | 11 min 52 s | 182 s / 405 s / 18 s | stejně |
| M3 KDE | 16 min 30 s | 200 s / 440 s / 18 s | stejně |
| M4 GNOME | 12 min 5 s | 184 s / 421 s / 18 s | stejně |
| M4 KDE | 13 min 18 s | 181 s / 429 s / 17 s | stejně |
| M5 GNOME | 3 min 4 s | 158 s / 415 s / 18 s | 11 849 (starší commit), 0 selhání; 58 alokačních, 0 selhání |
| M5 KDE | 3 min 41 s | 211 s / 521 s / 21 s | 11 850, 0 selhání; 58 alokačních, 0 selhání |

`build` 0 varování všude. Přeskočené testy jsou testy jen pro Windows a macOS; E2E testy prohlížeče běží všude (Ubuntu
s Google Chrome, Debian a Arch s Chromiem), testy skriptů s `pwsh` a Pesterem také. Svazky Incusu po buildu 6–10 GiB
(bez snímku `provisioned`).

`verify` (`linux-verify.ps1 -Unattended` v grafickém sezení): M5 GNOME a M4 KDE, všechny automatické kontroly (prostředí,
FUSE, build, test 11 908 / 0 selhání, AOT smoke, nezměněný profil) prošly, `linux.container` selže (ve stroji není
Podman ani Docker; kontejner je pro hostitele a CI). První běh našel dvě chyby, opravené:
- nečinný stroj s GNOME se po 5 min zamkl a GNOME na zamčené obrazovce vypíná rozšíření, takže hostitel trayi zmizel;
  `provision.sh` vypíná zámek, nečinnost a uspání (GNOME dconf, KDE `/etc/xdg`);
- `linux-verify.ps1` spuštěný mimo repozitář volal `dotnet test --solution` v režimu VSTest (bez `global.json`
  v pracovní složce); kontroly teď běží v kořeni repozitáře.

`session -Session x11` na M1 KDE: přihlášení do X11 (`loginctl` Type=x11), hostitel SNI běží; zpět `session` (Wayland).
Na M4 KDE hlásí `linux.environment` „no notification server“ a Secret Service z `gnome-keyring-daemon` (zapsané do T-270
k ručnímu ověření).

## Hyper-V (hostitel Windows, T-278)

Poskytovatel `tools/test-vms/providers/HyperV.psm1` (napsaný 2026-11-30 na Linuxu, vyzkoušený 2026-12-01 na Hyper-V
ve Windows 11 ve VM Incusu, výsledky níže; jeho čisté části mají Pester testy). Postup:
1. Cloud image řádku (`cloudImage.x64`) se stáhne do `%LOCALAPPDATA%\LayerPeek\test-vms\images\`, ověří se kontrolní
   součet ze souboru distribuce a `qemu-img convert -O vhdx -o subformat=dynamic` ho jednou převede na VHDX (mezipaměť).
2. Kopie VHDX pro stroj, `Resize-VHD` na velikost disku z matice.
3. Seed cloud-init NoCloud: 64 MB VHDX s FAT32 a jmenovkou `CIDATA` (`New-VHD`, `Mount-VHD`, `Format-Volume`) s
   `user-data` (správce `layerpeek` s `sudo` bez hesla a klíčem SSH ze stavové složky; heslem ze souboru `password`
   stavové složky, stejným jako má `tester`, se přihlásí jen na konzoli VM, přes SSH ne: jediná cesta dovnitř, když VM
   ztratí síť, protože `tester` vzniká až v `provision.sh` po instalaci desktopu, balíček démona KVP Hyper-V:
   Ubuntu `linux-cloud-tools-virtual`, Debian `hyperv-daemons`, Arch `hyperv`) a `meta-data`.
4. `New-VM -Generation 2` ve stavové složce stroje, přepínač „Default Switch“ (`LAYERPEEK_HYPERV_SWITCH` ho změní),
   pevná paměť, Secure Boot se šablonou `MicrosoftUEFICertificateAuthority` (Arch bez Secure Boot), standardní
   kontrolní body, systémový disk první v pořadí zavádění.
5. Adresa: z `Get-VMNetworkAdapter` (KVP), než démon běží, z tabulky sousedů hostitele podle MAC (`Get-NetNeighbor`).
6. Příkazy přes `ssh layerpeek@<adresa> sudo -n systemd-run --unit layerpeek-<id> …` (stejně jako v Incusu vlastní
   jednotka; příkaz uživatele `tester` s `--uid`/`--gid`), ale **bez `--wait --pipe`**: výstup jde do logu
   `/var/lib/layerpeek-test-vms/<jednotka>.log` (jen pro roota), `RemainAfterExit=yes` drží kód ukončení i po úspěchu.
   Hostitel každé 3 s krátkým spojením přečte nové řádky a stav jednotky (`SubState`, `ExecMainCode`,
   `ExecMainStatus`; zabití signálem = 128 + signál), řádky vypíše a připíše do logu; nakonec jednotku a log ve VM
   uklidí. Spadlé spojení příkaz neukončí, poll se znovu připojí (i na novou adresu) a vzdá to až po 15 min bez spojení.
   Důvod: první zkouška 2026-12-01 skončila při `provision.sh` během aktualizace balíčku `systemd` hláškou
   `client_loop: send disconnect: Connection reset`. Soubory přes `scp` do `/tmp` a `sudo install` s právy a vlastníkem.

**Místo na disku:** VM po buildu a testech zabere 15–20 GB dynamického VHDX, kontrolní bod `provisioned` roste s
dalšími změnami, stažení a převod image potřebují image dvakrát. `check` a `create` proto chtějí na disku se stavovou
složkou aspoň 30 GiB volných (`create` bez image v mezipaměti 38 GiB) a jinak hned skončí s návodem (u Incusu totéž
pro úložiště výchozího profilu podle `incus storage info <pool> --bytes`; společná funkce `Get-TestVmFreeSpaceProblem`); při zkoušce
2026-12-01 plný disk hostitele odřízl VM uprostřed `provision.sh` a `create` skončil až po 15 min bez SSH.

**Síť Ubuntu během `provision.sh`:** balíček `network-manager` přináší `/usr/lib/netplan/00-network-manager-all.yaml`
(renderer NetworkManager); po aktualizaci `systemd` v instalaci desktopu ztratil stroj na Hyper-V adresu (networkd bez
konfigurace, NetworkManager rozhraní ještě nespravuje). `provision.sh` (`ensure_network`) proto při chybějící výchozí
trase IPv4 spustí `netplan apply`; adresa se tím může změnit.

**Rizika k ověření:** obava, že jádro image Archu nemá v initramfs ovladač disku Hyper-V (`hv_storvsc`), se
nepotvrdila (M5 nastartoval i se síťí). Zbývá: cesta k adrese přes tabulku sousedů funguje, jen když hostitel s VM už
komunikoval; KVP démon Debianu se jmenuje `hyperv-daemons.hv-kvp-daemon` (seed zkouší všechna tři jména; M4 nezkoušen).

**Postup první zkoušky (Windows 11 Pro ve VM Incusu `win11vm` na tomto hostiteli):**
1. Na linuxovém hostiteli: vnořená virtualizace je zapnutá (`/sys/module/kvm_amd/parameters/nested` = 1). VM s
   Hyper-V potřebuje víc paměti a procesorů než host v ní (výchozí 10 GiB): vypnout `win11vm` a
   `incus config set win11vm limits.memory=24GiB limits.cpu=8` (dnes 8 GiB a 4 vCPU).
2. Ve Windows (Pro, Enterprise nebo Education) jako správce:
   `Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V -All`, restart.
3. Nástroje: PowerShell 7 (`winget install --id Microsoft.PowerShell --exact`), Git
   (`winget install --id Git.Git --exact`), QEMU pro `qemu-img` (`winget install --id SoftwareFreedomConservancy.QEMU
   --exact`, instaluje se do `C:\Program Files\qemu`, poskytovatel ho tam najde); klient OpenSSH je ve Windows.
4. `git clone --branch feature/linux-support https://github.com/vkantos/LayerPeek.git`
5. V PowerShellu 7 spuštěném **jako správce** v kořeni repozitáře:
   ```powershell
   pwsh tools/test-vms/test-vms.ps1 check
   pwsh tools/test-vms/test-vms.ps1 delete -Row M1 -Desktop gnome   # jen po nepovedeném create
   pwsh tools/test-vms/test-vms.ps1 create -Row M1 -Desktop gnome
   pwsh tools/test-vms/test-vms.ps1 console -Row M1 -Desktop gnome
   pwsh tools/test-vms/test-vms.ps1 build -Row M1 -Desktop gnome
   pwsh tools/test-vms/test-vms.ps1 verify -Row M1 -Desktop gnome
   ```
   Logy a heslo uživatele `tester` jsou v `%LOCALAPPDATA%\LayerPeek\test-vms\layerpeek-m1-gnome\`. Při chybě pomůže
   okno stroje (`console`) a `provision.log`.

### Zkouška Hyper-V 2026-12-01

Windows 11 Pro ve VM Incusu (24 GiB, 8 vCPU) s Hyper-V, tedy trojí virtualizace (Linux → Windows → Hyper-V → host).
Opravy během zkoušky: příkazy jako oddělené jednotky (spadlé SSH je neukončí), `ensure_network` v `provision.sh`
(NetworkManager na Ubuntu), přihlášení správce na konzoli, hesla jen z malých písmen, kontrola volného místa.

| Stroj | `create` | `build` | `verify` |
|---|---|---|---|
| M1 GNOME (Ubuntu 24.04) | prošel, síť po desktopu vrácena `netplan apply` za 3 s | exit 0, ~10 min | PASS environment, fuse, build, aot-smoke, profile-unchanged; FAIL `linux.test` (2–3 časově citlivé testy, pokaždé jiné), `linux.container` (bez Podmanu) |
| M1 KDE (Kubuntu 24.04) | prošel (první pokus spadl na plný disk hostitele) | exit 2 (selhal hlavní běh testů; alokační 57 + 1 přeskočený prošly) | jako M1 GNOME; navíc „no Secret Service“ (→ T-270) |
| M5 GNOME (Arch) | prošel (initramfs s ovladači Hyper-V v pořádku) | build 143 s bez varování; 11 850 testů, 1 selhal (`RtspCameraTests.FramesArePacedAtTheFrameRate`, limit 30 s); alokační 58 prošly | jako M1 GNOME, `linux.test` 1 selhání |

`linux.container` dává od 2026-12-01 ve strojích bez Podmanu a Dockeru SKIP místo FAIL (rozhodnutí uživatele:
kontejner dává všude stejný výsledek, stačí ho ověřit na jednom stroji, který ho má).

**Rozhodnutí uživatele 2026-12-01:** časově citlivé testy, které ve trojí virtualizaci selhávají
(`UpdateNotificationTests.AClickStartsTheUpdateActionAlsoWhenItCameBeforeTheUi`, `RtspCameraTests.FramesArePacedAtTheFrameRate`
a další, pokaždé jiné), se neopravují; vnořená virtualizace bude mít problémy vždy. Plné výsledky `linux.test` dá až
hostitel s Hyper-V bez vnoření.

## Host Windows 11 (W1)

**Rozhodnutí uživatele 2026-11-30:** testovací VM s Windows 11 jde vytvořit automaticky i na Linuxu (Incus). Edice
**Windows 11 Pro** ze standardního ISO (Enterprise Evaluation je za formulářem, rozhodnutí uživatele téhož dne),
instalované s obecným instalačním klíčem edice Pro od Microsoftu (`VK7JG-NPHTM-C97JM-9MPGT-3V66T`, veřejný, nainstaluje
edici, ale neaktivuje; neaktivované Windows omezí jen přizpůsobení vzhledu; vlastní licenci jde zadat později). Účel: build a testy na Windows
(T-273) a ruční ověření aplikace v přihlášeném sezení (`tools/windows-verify.ps1`, instalátor; T-124, T-125), ne hostitel
Hyper-V. Do matice T-270 nepatří; v `matrix.json` je jako `windowsGuests` / `W1`. Implementace a první skutečná zkouška:
[T-280](../tasks/in-progress/T-280-test-vms-windows-guest.md).

**ISO** si uživatel stáhne ručně z [microsoft.com/software-download/windows11](https://www.microsoft.com/software-download/windows11)
(„Download Windows 11 Disk Image (ISO)“; odkazy platí jen pro jedno sezení, proto skript od Microsoftu nic nestahuje)
a předá cestu. Doporučené je anglické ISO (rozhodnutí uživatele 2026-11-30): prostředí jako runner CI. Ovladače virtio jsou z ISO
`virtio-win` (Fedora, GPL-2.0/BSD; jen nástroj na hostiteli, s aplikací se nedistribuuje).

Postup (`pwsh tools/test-vms/test-vms.ps1 create -Row W1 -Iso <Windows 11 ISO> -VirtioIso <virtio-win ISO>`, jen
poskytovatel Incus; T-280 nahradil prototyp `make-windows-vm.sh` z T-272; `-Language` přepíše jazyk z ISO; předpoklady
navíc `7z` a `mkisofs` z cdrtools, `test-vms.ps1 check` je vypíše):
1. Přebalení ISO bez rootu (`distrobuilder repack-windows` root potřebuje): `7z` ISO rozbalí a `mkisofs` z cdrtools
   (`-UDF` kvůli `install.wim` nad 4 GiB, `-eltorito-platform efi`) ho zapíše znovu s `efi/microsoft/boot/efisys_noprompt.bin`
   jako zaváděcím obrazem UEFI, takže Setup startuje bez „Press any key to boot from CD“ (kolem 1 min). Ovladače se do
   instalace nevkládají: disk NVMe žádný nepotřebuje, Setup běží bez sítě a ovladače virtio nainstaluje `provision.ps1`.
   Přebalené ISO se uloží jako svazek Incusu `--type=iso`, jednou pro každé zdrojové ISO (podle hashe).
2. Heslo uživatele `tester` (jako u linuxových strojů 20 malých písmen stejných na QWERTY/QWERTZ/AZERTY; místní účet
   pracovní skupiny pravidlo složitosti nevyžaduje) a klíč SSH ed25519 se vygenerují do
   `~/.local/state/LayerPeek/test-vms/<jméno>/` (práva 0700).
3. Seed ISO (`mkisofs`, jmenovka `LPSEED`): `autounattend.xml` vyplněný ze šablony, `provision.ps1`, `seed.json`
   (verze SDK z `global.json`, verze PowerShellu), veřejný klíč. Instalátor Windows najde `autounattend.xml` sám na
   kořeni každého připojeného média.
4. `incus init --empty --vm`, disk NVMe 80 GiB (bez ovladače), vTPM, Secure Boot (výchozí v Incusu), 8 vCPU, 12 GiB
   (`matrix.json`; na 4 vCPU / 8 GiB časově citlivé testy kolísaly, 2026-12-01).
   Všechna ISO přes **USB** (`io.bus=usb`): výchozí sběrnici ISO v Incusu (virtio-scsi) Windows PE nezná a Setup by
   skončil na „A media driver your computer needs is missing“. Disk má **vyšší prioritu zavádění** než ISO
   (`boot.priority` 20 a 10): prázdný disk firmware přeskočí, po prvním restartu Setupu nabootuje Windows (ISO bez výzvy
   první v pořadí by instalovalo pořád dokola).
5. `autounattend.xml`: celý disk, jazyk v průchodu `windowsPE` i `oobeSystem` (bez `International-Core` v `oobeSystem`
   se OOBE zastaví na výběru země a klávesnice), image „Windows 11 Pro“ (`LAYERPEEK_WINDOWS_IMAGE`) s obecným klíčem, jazyk podle `sources/lang.ini` ISO
   (`LAYERPEEK_WINDOWS_LANGUAGE`; Setup přijme jen jazyk, který image má), místní účet správce bez účtu Microsoft,
   automatické přihlášení, při prvním přihlášení `provision.ps1` ze seed ISO (log `C:\layerpeek-provision.log`).
6. `provision.ps1` (Windows PowerShell 5.1) instaluje z oficiálních instalátorů (winget při prvním přihlášení čerstvé
   instalace ještě není připravený): virtio-win guest tools, OpenSSH Server s klíčem hostitele, Git for Windows,
   pravidlo firewallu SSH pro všechny profily (instalace OpenSSH ho vytvoří jen pro profil Private, síť VM je Public),
   PowerShell 7.6.10 a Pester, MSYS2 (stabilní instalátor z `repo.msys2.org`) s `make diffutils mingw-w64-x86_64-gcc
   mingw-w64-x86_64-nasm`, Build Tools for Visual Studio 2026 (`aka.ms/vs/18/stable/vs_buildtools.exe`, workload
   `VCTools` s doporučenými součástmi), .NET SDK podle `global.json` (`dotnet-install.ps1`). Na konci
   `C:\layerpeek-provision.done`. Adresy instalátorů ověřené 2026-11-30 (HTTP 200).
7. Hostitel čeká na `C:\layerpeek-provision.done` přes SSH na adrese z `incus network list-leases` (agent Incusu ve
   Windows není), pak odebere ISO s instalací a seed, seed smaže a vytvoří snímek `provisioned`. Příkazy přes SSH jdou
   jako `powershell -EncodedCommand` (bez quotingu přes ssh a cmd).
8. Build a testy (`test-vms.ps1 build -Row W1 [-Ref …]`): `git bundle` přes `scp`, potom
   `build-and-test.ps1` jako **naplánovaná úloha v přihlášeném sezení** uživatele `tester` (`LogonType Interactive`),
   ne přímo v sezení SSH: sezení z přihlášení klíčem SSH nemá úložiště přihlašovacích údajů Windows (`A specified logon
   session does not exist`), takže fixture testů Credential Manageru shodí celou sestavu `LayerPeek.App.Tests`
   (první zkouška přes SSH: 10 316 selhání). SSH jen spustí úlohu a čeká na kód ukončení; log v
   `~/.local/state/LayerPeek/test-vms/layerpeek-w1/build-<čas>.log`.
9. `test-vms.ps1 verify -Row W1` stejně spustí `tools/windows-verify.ps1 -Unattended` (po `build`, repozitář je
   v `C:\Users\tester\LayerPeek`); zpráva se vrátí do `<stavová složka>/verify/`. Ruční kontroly jdou v okně VM
   (`test-vms.ps1 console -Row W1`).

### Zkouška W1 2026-12-01 (T-280, `test-vms.ps1`, instalace načisto)

Stejné ISO a hostitel jako 30. 11.; `test-vms.ps1 create -Row W1 -Iso … -VirtioIso …` bez jediného zásahu.

| Krok | Výsledek |
|---|---|
| přebalení ISO v PowerShellu (`7z` + `mkisofs`) a import | 2 min |
| instalace Windows + `provision.ps1` | **33 min bez zásahu** (OOBE bez zastavení na výběru země, SSH přes firewall pro všechny profily) |
| `create` celkem (včetně odebrání médií, smazání seedu, snímku a restartu) | 36 min; seed svazek po instalaci neexistuje, heslo v logu `create` ani v repozitáři není |
| `build` na 4 vCPU / 8 GiB | build 0 varování (8 min první, s FFmpeg); testy 19 min, v každém běhu 1–2 jiná selhání časově citlivých testů (Pester `ReleaseWinget` přes limit 5 min, sám 5 s; `LiveLoopPlaysSmoothly`; `GeneralTabWithTheTestNotification…(fr)`); alokační 58 prošly |
| `build` na **8 vCPU / 12 GiB** (`matrix.json` od 2026-12-01) | build 94 s bez varování, testy 14 min, 1 selhání (`LogindMonitorTests…` přes limit 10 s); alokační 58 prošly |
| `verify` (`windows-verify.ps1 -Unattended` v sezení) | 15 min: PASS `win.build` (Debug a Release bez varování), **`win.test` 12 430 testů, 0 selhání**, `win.aot-smoke`; ostatní SKIP (potřebují svolení nebo člověka) |

Opravy během zkoušky: úloha v sezení se spouští až po automatickém přihlášení (hned po startu odpovídá SSH dřív a
`Start-ScheduledTask` pak tiše nic nespustí) a kontroluje, že se rozběhla; zpráva `verify` se balí přes `tar.exe`
Windows (zip z `Compress-Archive` ve Windows PowerShellu 5.1 má zpětná lomítka, na Linuxu z nich jsou názvy souborů).

### Zkouška W1 2026-11-30

Hostitel CachyOS, Incus 7.6; ISO `Windows11_Client_x64_en-us_26300_9457.iso` (anglické, build 26300; image „Windows 11 Pro“
je v `install.wim` index 6), `virtio-win-0.1.271.iso`. VM `layerpeek-w1`: 4 vCPU, 8 GiB, disk 80 GiB.

| Krok | Výsledek |
|---|---|
| přebalení ISO (`7z` + `mkisofs`, bez rootu) | 1 min; Setup startuje bez „Press any key“ |
| instalace Windows | nejdřív stála na „A media driver your computer needs is missing“ (ISO na virtio-scsi), po přepnutí ISO na USB prošla; OOBE se zastavila na výběru země a klávesnice (chyběl `International-Core` v `oobeSystem`, ručně prokliknuto) |
| `provision.ps1` | 21 min (OpenSSH Server z Windows Update 12 min, Git, PowerShell 7.6.10, MSYS2 3 min, Build Tools 2026 4 min, .NET SDK); SSH zvenku nešlo, dokud se pravidlo firewallu neotevřelo i pro profil Public (ručně) |
| disk po přípravě a třech bězích testů | 28 GiB |
| `dotnet build` | 0 varování, 0 chyb; první build (včetně FFmpeg z MSYS2) 7 min |
| `dotnet test` přes SSH | 10 316 selhání: sezení SSH (přihlášení klíčem) nemá úložiště přihlašovacích údajů, fixture `CredentialCleanupFixture` shodí celé `LayerPeek.App.Tests` |
| `dotnet test` jako naplánovaná úloha s `RunLevel Highest` | stejně: elevovaný token úlohy dostane od `CredWrite`/`CredEnumerate` chybu 1312, neelevovaný funguje |
| `dotnet test` jako úloha s `RunLevel Limited` | **12 429 testů, 2 selhání, 915 přeskočených, 14 min**; selhaly jen dva alokační testy (`CameraStreamHubAllocationTests`, cizí alokace jiných vláken) |
| alokační testy zvlášť (jako CI, T-220) | **58 testů, 0 selhání** |

Opravy jsou ve skriptech (ISO přes USB, disk první v pořadí zavádění, `International-Core` v `oobeSystem`, pravidlo
firewallu pro všechny profily, testy v přihlášeném sezení bez elevace, alokační testy zvlášť v `build-and-test.ps1`),
**instalace načisto úplně bez zásahu s nimi zatím neproběhla (T-280)**. Hodiny VM: časy v logu `provision.ps1` skočí o
hodinu (Windows s `TimeZone` UTC a hodinami Incusu v místním čase, srovná je synchronizace času); neškodí.

## macOS (otevřená otázka)

Mac s Apple Silicon spouští hardwarově jen arm64 hosty; vydáváme jen `linux-x64`. Varianty pro T-279:

| Varianta | Jak | Pro | Proti |
|---|---|---|---|
| (a) emulace x64 | Lima `vmType: qemu` + `arch: x86_64` nebo UTM v režimu emulace (QEMU TCG) | stejné image, balíčky a binárky jako na Linuxu a Windows; společná vrstva beze změny | bez hardwarové akcelerace; uživatelé UTM hlásí desktop s emulovaným x86 jako sotva použitelný a Rosetta bývá 4–5× rychlejší než QEMU ([UTM #5460](https://github.com/utmapp/UTM/issues/5460), [UTM #2533](https://www.github.com/utmapp/UTM/discussions/2533)); build a `dotnet test` v emulaci by trvaly řádově déle |
| (b) arm64 host + Rosetta pro Linux | Lima `vmType: vz` + `rosetta.enabled` (Apple Virtualization, macOS 13+), Rosetta registrovaná přes binfmt ([Apple](https://developer.apple.com/tutorials/data/documentation/virtualization/running-intel-binaries-in-linux-vms.md), [Lima](https://lima-vm.io/docs/config/multi-arch)) | téměř nativní rychlost desktopu (arm64 GNOME/KDE), x64 AppImage se spustí přes Rosettu; Apple Rosettu pro Linux VM ponechá i po macOS 27, kdy končí pro aplikace macOS ([MacRumors](https://www.macrumors.com/2025/06/10/apple-to-phase-out-rosetta-2/)) | x64 aplikace potřebuje x64 knihovny (fontconfig, Wayland, EGL/Mesa, ICU, OpenSSL) z multiarch arm64 hosta; vykreslování přes x64 Mesa pod Rosettou neověřené; .NET pod Rosettou pro Linux Microsoft výslovně nepodporuje (zdroj nenalezen, ověřit); build a testy by běžely s arm64 SDK, tedy jiná architektura než vydání |
| (c) arm64 host + `linux-arm64` | nativní arm64 build aplikace | nejrychlejší a nejjednodušší | `linux-arm64` dnes nepodporujeme (T-253 otázka 3): jiný build FFmpeg, AppImage, vydání; matici by netestoval binárku, kterou uživatelé dostanou |

Nástroj: **Lima** (Apache-2.0) má cloud-init, SSH, sdílení složek a obě varianty (a) i (b) jedním souborem YAML, takže se
na poskytovatele hodí lépe než UTM (Apache-2.0; ovládání `utmctl` je omezené, vytvoření stroje bez klikání slabší).
Desktop v Limě se zobrazí přes `video.display: "vz"` nebo `"cocoa"` (okno na hostiteli).

**Předloženo uživateli jako otázka** (T-279 otázka 1); bez Macu se nic neměřilo, měření je součástí T-279.

## Rozpad

| Úkol | Platforma | Obsah |
|---|---|---|
| [T-276](../tasks/done/T-276-test-vms-shared-layer.md) | all | společná vrstva: `matrix.json`, `guest/provision.sh` a `guest/build-and-test.sh` (z prototypu T-272), `TestVms.psm1`, `test-vms.ps1`, Pester s falešným poskytovatelem |
| [T-277](../tasks/done/T-277-test-vms-incus.md) | linux | poskytovatel Incus, všech 10 strojů matice, build, testy a `linux-verify.ps1` v nich |
| [T-278](../tasks/done/T-278-test-vms-hyperv.md) | windows | poskytovatel Hyper-V (VHDX z cloud image, seed NoCloud jako VHDX, SSH); vyzkoušet jde i ve Windows 11 ve VM Incusu |
| [T-279](../tasks/todo/T-279-test-vms-macos.md) | macos | poskytovatel pro macOS podle rozhodnutí o x64 na Apple Silicon |
| [T-280](../tasks/in-progress/T-280-test-vms-windows-guest.md) | linux | host Windows 11 Pro v Incusu: bezobslužná instalace, prerekvizity, build a testy, ruční ověření |

T-276 je `all`, aby na něm mohly záviset úkoly Windows a macOS (žádný z nich nesmí záviset na úkolu `linux`).
