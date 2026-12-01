---
id: T-270
title: Linux – ověření na referenční sadě (sběrný úkol: Debian 13 KDE, Ubuntu 24.04 GNOME, Fedora KDE, Pop!_OS COSMIC, Raspberry Pi OS 64bit)
status: todo
owner: qa-reviewer
priority: P2
platform: linux
depends_on: [T-255, T-266]
---

> Rozhodnutí uživatele 2026-11-29 (T-254): před každým vydáním se ručně ověřuje referenční sada **Debian 13 KDE,
> Ubuntu 24.04 GNOME (s AppIndicator), Fedora KDE, Pop!_OS COSMIC, Raspberry Pi OS 64bit na Raspberry Pi 5**; ostatní
> distribuce, plochy a Raspberry Pi 4 jsou „best effort“ (chyby se opravují, netestuje se; Pi 4 rozhodnuto 2026-11-29). Obdoba T-125 (Windows) a T-127 (macOS).

## Cíl
Sběrný úkol pro kritéria úkolů `linux`, která potřebují ruční ověření uživatelem nebo běh na konkrétní distribuci,
ploše nebo na Raspberry Pi. Body se sem přesouvají podle pravidel „Sběrné ověřovací úkoly“ v `tasks/README.md`
(„→ přesunuto do T-270“); každý bod má zaškrtávací pole, původní úkol a kritérium a krátký postup.

## Rozsah
- **Prostředí** (rozhodnuto 2026-11-29): VM Hyper-V / VirtualBox na Windows pro referenční sadu `linux-x64` (Debian 13
  KDE, Ubuntu 24.04 GNOME, Fedora KDE, Pop!_OS COSMIC), VM UTM / Parallels na Macu pro `linux-arm64` a **Raspberry Pi 5
  s Raspberry Pi OS 64bit** (uživatel ho pořídí; Raspberry Pi OS zůstává v referenční sadě). Každý systém ve stavu
  „čistá instalace + aktualizace“; simulátor `tools/PrusaSimulator` dostupný v síti, pro oddíl tiskárny skutečná
  tiskárna s PrusaLink. Build vydání běží v kontejneru (T-266), ne v těchto VM.
- **Postup:** jen ruční návod `docs/linux-manual-testing.md` (rozhodnuto 2026-11-29; založí první úkol, který sem
  přesune bod; obdoba `docs/windows-manual-testing.md`). Skript `tools/linux-verify.ps1` nevzniká.
- **Pravidlo pro COSMIC** (rozhodnuto 2026-11-29): Pop!_OS COSMIC se nejdřív zkusí ve VM (Hyper-V / VirtualBox, se 3D
  akcelerací, pokud ji hypervizor nabízí). Pokud tam nepoběží použitelně (plocha se nespustí, tray nebo okna nejdou
  ověřit), **Pop!_OS COSMIC se stane „best effort“**: zapsat do T-254, `tasks/README.md`, `docs/architecture.md`
  a podkladů pro příručku (T-269) a z referenční sady ho vyřadit.
- Oddíly (body přibývají při přesunu z původních úkolů):
  1. Aplikace bez instalace (T-255, T-260, T-261, T-262): tray a menu na každé ploše, chybějící hostitel tray na GNOME
     bez rozšíření, okna kamery na XWayland, druhé spuštění, uspání a zamčení.
  2. Platformní služby (T-257, T-258, T-259): hesla, notifikace, autostart po přihlášení.
  3. Kamera (T-256, T-263): RTSP, nahrávání, dashcam, timelapse na x64 a Raspberry Pi 5 (software, měření zátěže
     CPU), po kroku 2 T-263 VAAPI na x64.
  4. Instalace a aktualizace (T-264, T-266, T-267, T-268): AppImage + aktualizace Velopackem, deb, rpm, AUR, Flathub.
  5. Vydání: zkušební vydání s Linuxem (T-266), jen s výslovným souhlasem uživatele (zapisuje na GitHub). Po průchodu
     celé referenční sady se v README a příručkách odstraní označení beta (T-269).

## Akceptační kritéria
(body se doplňují při přesunu z původních úkolů ve tvaru
`- [ ] **<oddíl><písmeno>** (T-XXX, „<kritérium>“) – <systém / plocha>: <postup>`)

## Otevřené otázky
1. ~~Automatizace~~ → jen ruční postup v `docs/linux-manual-testing.md`, bez `tools/linux-verify.ps1` (rozhodnuto
   2026-11-29).
2. ~~Prostředí pro ověřování~~ → VM Hyper-V / VirtualBox na Windows (referenční sada x64, včetně Pop!_OS COSMIC), VM
   UTM / Parallels na Macu (`linux-arm64`), Raspberry Pi 5 s Raspberry Pi OS 64bit; Raspberry Pi OS zůstává
   v referenční sadě (rozhodnuto 2026-11-29).
3. ~~Raspberry Pi 4 v referenční sadě~~ → Pi 4 je „best effort“, referenční sada má jen Raspberry Pi 5 (rozhodnuto
   2026-11-29).
4. ~~COSMIC ve VM~~ → zkusit ve VM; pokud tam nepoběží použitelně, Pop!_OS COSMIC se stane „best effort“ (rozhodnuto
   2026-11-29, pravidlo výše).

## Poznámky k implementaci

2026-12-01 (fork, přečíslování na sérii upstreamu): Fork má vlastní sběrný úkol s maticí M1–M5 (Ubuntu/Kubuntu 24.04 a 26.04, nejnovější ne-LTS, Debian stable, Arch/CachyOS; GNOME a KDE; Wayland a X11) a s body přesunutými z hotových úkolů forku. Jsou níže v příloze. Výběr matice proti referenční sadě je T-254 otázka 13. Původní úkoly forku: T-270 (plné znění v příloze níže). Odchylky od plánu jsou otevřené otázky v T-254.

## Příloha: původní úkol forku T-270 (todo)

> Linux – ruční ověření (sběrný úkol: matice distribucí a prostředí, Wayland/X11, tiskárna, AppImage, vydání). Odkazy na úkoly v textu jsou už přečíslované na sérii upstreamu.

> **Rozhodnutí uživatele 2026-11-28 (upřesnění T-255 otázky 2):** Ubuntu 22.04 se nepodporuje (standardní podpora končí
> v dubnu 2027, první vydání pro Linux vyjde až po celém rozpadu); minimum je Ubuntu 24.04, glibc 2.39. Řádek 22.04 byl
> z matice odstraněn a řádky přečíslovány.

> **Rozhodnutí uživatele 2026-11-28 (KDE Plasma 5):** KDE Plasma 5 na Kubuntu LTS (24.04: Plasma 5.27) je podporovaná
> s omezením: „vždy navrchu“ malého náhledu jen přes ručně vytvořené pravidlo okna KWin (bez `xdg-toplevel-tag-v1`, ten
> má až KWin 6.7). Oficiální prostředí zůstávají KDE Plasma (5.27+ / 6) a GNOME.

> **Rozhodnutí uživatele 2026-11-28 (T-255 otázka 1):** sběrný ověřovací úkol pro Linux je schválený (pravidla
> v `tasks/README.md`, oddíl „Sběrný ověřovací úkol Linux“).

> **Rozhodnutí uživatele 2026-11-28 (T-270 otázka 1):** jeden sběrný úkol T-270 pro vše, bez zvláštního úkolu pro
> instalátor (obdoba T-124 / T-126 se nezakládá). Automatizaci bodů přináší `tools/linux-verify.ps1` (T-275).

### Cíl
Sběrný ověřovací úkol pro Linux, obdoba T-125 (Windows) a T-127 (macOS). Sem se přesouvají kritéria linuxových
i sdílených úkolů, která už potřebují jen ruční ověření uživatelem na Linuxu (jiná distribuce nebo prostředí,
Wayland/X11, skutečná tiskárna a kamera, AppImage a aktualizace). Přesunuté kritérium se v původním úkolu odškrtne
a označí „→ přesunuto do T-270“.

### Ověřovací matice (rozhodnutí uživatele 2026-11-28, T-255 otázka 2 a T-260 otázka 1)
Kanonický seznam pro všechny linuxové úkoly (T-260 tray, T-257 klíčenka, T-260 okna, T-262 displej, T-266 AppImage/FUSE,
T-265 CI odkazují sem). Každá distribuce ve variantě GNOME i KDE; Wayland je výchozí backend aplikace (T-260), X11 jako
volba. Verze prostředí v závorce ověřit při prvním běhu a doplnit.

| # | Distribuce | GNOME | KDE | Poznámka |
|---|---|---|---|---|
| M1 | Ubuntu 24.04 LTS / Kubuntu 24.04 | Ubuntu (GNOME 46) | Kubuntu (Plasma 5.27, KDE Frameworks 5.115 – ověřit) | minimum: glibc 2.39; `libfuse2` není ve výchozí instalaci (balíček `libfuse2t64`); Plasma 5 = omezení „vždy navrchu“ (viz rozhodnutí výše) |
| M2 | Ubuntu 26.04 LTS / Kubuntu 26.04 | Ubuntu | Kubuntu (Plasma 6) | |
| M3 | nejnovější ne-LTS Ubuntu / Kubuntu (k 2026-11-28: 26.10, ověřit) | Ubuntu | Kubuntu | při každém novém vydání Ubuntu se řádek posune |
| M4 | Debian stable (k 2026-11-28: 13 „trixie“) | GNOME (rozšíření AppIndicator je nutné doinstalovat) | KDE Plasma 6 | |
| M5 | Arch / CachyOS (rolling, „edge“) | GNOME + rozšíření AppIndicator | KDE Plasma 6 | vývojářský stroj CachyOS |

Ubuntu (GNOME) má rozšíření AppIndicator (`ubuntu-appindicators`) ve výchozí instalaci. Fedora ani Ubuntu 22.04
podporované nejsou.

**Zjištění T-276 (2026-11-30), sezení X11 (ověřeno přihlášením ve virtuálních strojích):** přihlašovací sezení X11
mají M1 GNOME i KDE, M2 a M3 KDE (Kubuntu 26.04 / 26.10 až po doinstalování `plasma-session-x11`, výchozí je jen
Wayland) a M4 GNOME i KDE. Nemají ho M2, M3 a M5 GNOME (GNOME 50+) a M5 KDE (Plasma 6.8). Na nich „X11“ v bodech níže
znamená volbu aplikace (`--x11`, XWayland) ve Waylandu. Verze prostředí ze strojů: M2 GNOME 50.1 / KWin 6.6.7, M3 GNOME
51.0 / KWin 6.7.5, M4 GNOME 48.7 / KWin 6.3.6, M5 GNOME 51.1 / Plasma 6.8.3. Virtuální stroje pro všechny řádky matice:
[docs/test-vms.md](../../docs/test-vms.md) (T-280 až T-284).

**Zjištění T-281 (2026-12-01, `test-vms.ps1`):** na všech deseti strojích (M1–M5 × GNOME/KDE, vytvořených bez zásahu)
`dotnet build` bez varování a `dotnet test` bez selhání (11 850 testů + 58 alokačních zvlášť; na Ubuntu s Google Chrome,
na Debianu a Archu s Chromiem běží i E2E testy prohlížeče). `linux-verify.ps1 -Unattended` na M5 GNOME a M4 KDE: všechny
automatické kontroly kromě `linux.container` (ve VM není Podman ani Docker) prošly. M1 KDE se přihlásí i do X11
(hostitel SNI běží). **K ověření ručně:** na M4 KDE (Debian 13, Plasma 6.3.6) hlásila kontrola prostředí „no
notification server“ (`org.freedesktop.Notifications` bez vlastníka) a Secret Service tam drží `gnome-keyring-daemon`,
ne KWallet; zkontrolovat v bodech oznámení a klíčenky. Pozor: zamčená obrazovka GNOME vypíná rozšíření, takže hostitel
trayi (AppIndicator) při zámku zmizí; testovací stroje mají zámek vypnutý.
Na M1 KDE (Kubuntu 24.04, Plasma 5.27) pod Hyper-V (T-282, 2026-12-01) hlásí `linux.environment` „no Secret Service“
(KWallet 5 rozhraní `org.freedesktop.secrets` ve výchozím stavu zřejmě nenabízí): ověřit v bodu T-257 (KWallet na
Kubuntu 24.04), kam LayerPeek ukládá hesla tiskáren a co uživatel uvidí.

**Poznámka architekta 2026-11-28:** Kubuntu 24.04 (M1) má KDE Plasma 5.27, ne Plasma 6; KWin 6.7 s
`xdg-toplevel-tag-v1` (T-260) je jen na novějších Kubuntu, M4 a M5 (verzi KWin na M2–M4 ověřit). Na Plasma 5 funguje
„vždy navrchu“ malého náhledu jen přes ručně vytvořené pravidlo okna KWin (přijaté omezení). Secret Service přes KWallet
ověřit na M1 (Frameworks 5.115) i na Plasma 6 (T-257). Body z těchto řádků mohou mít odlišný výsledek; zapsat ho,
nevynechávat.

### Body k ověření
Každý bod: zaškrtávací pole, původní úkol a kritérium, řádky matice (M1–M5 × GNOME/KDE × Wayland/X11), krátký konkrétní
postup. Body s automatickou kontrolou (`linux.X` z T-275) se odškrtávají podle pravidla automatických kontrol
v `tasks/README.md` (obdoba `mac.X`).

**Kontroly `tools/linux-verify.ps1` (T-275, postup v `docs/linux-manual-testing.md`):** každá zpráva uvádí řádek matice
(„Matrix row (T-270)“). Kontroly podle bodů níže:
- T-255 (prerequisites, kontejner): `linux.build`, `linux.test`, `linux.container`;
- T-260 (ikona a menu, autostart dřív než panel): `linux.first-start`, `linux.autostart-login`; hostitel SNI zapíše
  `linux.environment`;
- T-257 (výsledek na každé distribuci, KWallet): `linux.keyring` a služba Secret Service z `linux.environment`;
- T-258 (notifikace, klik): `linux.notification`;
- T-260 (pravidlo okna KWin): `linux.mini-preview`;
- T-256 / T-263 (skutečná kamera): `linux.real-printer`;
- T-255 (smoke na distribuci, glibc): `linux.aot-smoke`, `linux.glibc`;
- T-266 (FUSE, první spuštění, odinstalace): `linux.fuse`, `linux.install`, `linux.first-start`, `linux.uninstall`;
  aktualizace přes testovací feed `linux.update-e2e`;
- T-259 (soubor autostartu, přihlášení): `linux.first-start`, `linux.autostart-login`;
- T-265 (místní běh jobu `linux-minimum`): `linux.container`;
- T-269 (příručka 2.3 a 5.2): `linux.install`, `linux.mini-preview` (ruční zbytek bodu zůstává).

#### Z T-255 (základ vývoje, 2026-11-28)
- [ ] **T-255** (krit. „`docs/prerequisites.md` má oddíl Linux … postup podle něj na čistém systému vede k úspěšnému
      `dotnet build`“, část Debian a Arch; Ubuntu 24.04 ověřené kontejnerem, CachyOS hostitelem): na čisté instalaci
      Debianu stable (M4) a Archu (M5, ne CachyOS) postupovat jen podle oddílu „Linux“ v `docs/prerequisites.md`
      (balíčky, SDK přes `dotnet-install.sh`) → `dotnet build` bez chyb a varování, `dotnet test` jen se selháními
      snímků `Snapshots/linux/` (dokud není T-260). Opravit názvy balíčků v dokumentu, pokud se liší (ICU na Debianu).
- [ ] **T-255** (krit. „Buildovací kontejner … projdou se stejným výsledkem jako na hostiteli (Podman i Docker)“, část
      Docker; Podman ověřen 2026-11-28 na CachyOS, kde je `docker` jen alias Podmanu): na stroji se skutečným Docker
      Engine (uživatel ve skupině `docker`) `LAYERPEEK_CONTAINER_ENGINE=docker build/linux/container.sh --reset dotnet test`
      → stejný výsledek jako na hostiteli (jen selhání snímků do T-260).

#### Z T-260 (Wayland, X11 a tray, 2026-11-29)
Ověřeno v T-260 na M5 KDE (CachyOS, KDE Plasma 6.8.3, Wayland i X11/XWayland): registrace ikony u hostitele SNI, celé menu
přes DBusMenu (podmenu tiskáren, zakázané položky, oddělovače, akcelerátory `_`), obrázky tiskáren v menu (`icon-data`
PNG 32 × 32), výběr backendu (`--x11`, `LAYERPEEK_X11=1`, volba v Nastavení, bez `WAYLAND_DISPLAY`, nefunkční Wayland →
X11), okno bez hostitele SNI (soukromá sběrnice `dbus-run-session`). Výsledky v poznámkách T-260.
- [ ] **T-260** (krit. „Ikona se stavem a průběhem a celé menu fungují na všech kombinacích matice z T-270 (oba backendy)“):
      na M1–M4 (GNOME i KDE) a M5 GNOME, vždy na Waylandu i s volbou X11, a na M5 KDE vizuálně s volbou X11 (Wayland
      na M5 KDE ověřen ručně v T-260): ikona je v panelu vidět a překreslí se při změně
      stavu a průběhu tisku (simulátor `--speed 20`); pravý klik otevře menu (levý klik nedělá nic, jako na Windows:
      Avalonia hlásí `ItemIsMenu=false`); podmenu tiskáren, zakázané položky, zaškrtávací položky, obrázky tiskáren
      v menu a jejich ostrost, podtržené akcelerátory (KDE je ukazuje až po Alt); šipka podmenu se po novém otevření menu
      nedotýká popisku s průběhem (při otevřeném menu se popisek prodlužuje, Plasma šířku nepřepočítá); tooltip (text ze `Title`, viz T-279); ikona se vrátí po restartu
      panelu (Plasma: `plasmashell --replace`; GNOME: vypnout a zapnout rozšíření AppIndicator). Výsledek zapsat jako
      tabulku řádek matice × backend.
- [ ] **T-260** (krit. „Ikony tiskáren v menu mají na Linuxu správnou velikost“): na obrazovce se škálováním 100 % a 200 %
      (KDE i GNOME) mají obrázky tiskáren v menu velikost ikon menu a nejsou rozmazané.
- [ ] **T-260** (sada ikon, čitelnost): barevná ikona je čitelná na světlém i tmavém panelu (KDE Breeze světlý / tmavý,
      GNOME světlý / tmavý režim) a při škálování 200 % (32px bitmapa se v panelu zvětšuje – rozmazání zapsat; případná
      větší sada ikon pro Linux = nový úkol).
- [ ] **T-260** (bez hostitele SNI): GNOME bez rozšíření AppIndicator (M4 GNOME před doinstalováním, nebo s vypnutým
      rozšířením) → po 30 s okno „LayerPeek nemá ikonu v oznamovací oblasti“, „Otevřít příručku“ otevře kapitolu „2.3 Linux“ příručky (kotva `#23-linux`, T-269), Ukončit
      i zavření okna aplikaci ukončí (log: `No tray icon host … Missing after 30 s`).
- [ ] **T-260** (autostart dřív než panel, až s T-259): přihlášení s autostartem → ikona se objeví (log: `A tray icon host
      appeared after … s`, nebo žádné čekání), žádné okno „nemá ikonu“.

#### Z T-261 (jediná instance, 2026-11-29)
- [ ] **T-261** (krit. „Spojení od jiného UID je odmítnuté …“, skutečný druhý účet; testy ho ověřují simulovanou
      protistranou): s běžící aplikací uživatele A jako uživatel B (`sudo -u B …`) zkusit `ls /run/user/<uid A>/LayerPeek`
      (odepřeno) a spojení se socketem např. `socat - UNIX-CONNECT:/run/user/<uid A>/LayerPeek/instance.sock` jako root
      (spojení přijaté jádrem, aplikace ho zavře bez čtení; v logu A `another user (uid 0…)`, žádný příkaz neproběhne).

#### Z T-257 (tajné údaje, 2026-11-29)
Ověřeno v T-257 na M5 (CachyOS, `org.freedesktop.secrets` = GNOME Keyring 51.1 vedle KWallet 6.32): integrační testy
(`LAYERPEEK_SECRET_SERVICE_TESTS=1`, kolekce `session`) – zápis, čtení, přepsání, smazání, nejdelší heslo, šifrovaná
relace; bez služby (sběrnice bez služeb) režim jen v paměti.
- [ ] **T-257** (krit. „Výsledek na každé distribuci a prostředí matice …“): na M1–M5 (GNOME i KDE) zapsat, která služba
      vlastní `org.freedesktop.secrets` (`busctl --user status org.freedesktop.secrets`) a zda bez doinstalace; heslo
      tiskárny uložit v Nastavení, restartovat aplikaci (tiskárna se připojí bez dotazu), odhlásit a přihlásit (dtto),
      přepsat, smazat tiskárnu (položka `LayerPeek/printer/<id>` zmizí ze Seahorse / KWalletManageru).
- [ ] **T-257** (krit. „Secret Service přes KWallet … Kubuntu 24.04 (Plasma 5.27, verze KDE Frameworks zapsaná) i Plasma 6“):
      na M1 KDE a M2/M4/M5 KDE, kde `org.freedesktop.secrets` vlastní `ksecretd` / `kwalletd`, stejný postup; zapsat verzi
      KDE Frameworks (`kf5-config --version` / `kinfo`). Zamčená peněženka: dialog odemčení se objeví, zrušení = tiskárna
      hlásí problém s heslem, další pokus požádá znovu.
- [ ] **T-257** (bez klíčenky): prostředí bez Secret Service (např. minimální WM bez gnome-keyring, nebo GNOME s
      odinstalovaným gnome-keyring v testovacím VM) → v Nastavení pod heslem text „Neběží žádná klíčenka …“, heslo
      funguje do ukončení aplikace, po restartu se zadá znovu; na disku nic (`grep -r <heslo> ~/.config ~/.local` nic
      nenajde).

#### Z T-258 (notifikace, 2026-11-29)
Ověřeno v T-258 na M5 KDE (CachyOS, Plasma 6.8.3, Wayland): server notifikací Plasmy (schopnosti `actions`,
`body-markup`, `body-images`, `persistence` …), notifikace „tisk zahájen“ ze simulátoru zobrazená.
- [ ] **T-258** (krit. „Notifikace všech typů se na prostředích matice z T-270 zobrazí s textem v jazyce aplikace“): na
      M1–M5 (GNOME i KDE) s jazykem aplikace čeština a angličtina: zahájení, dokončení, pauza, chyba, vychladnutí
      (simulátor `--speed 60 --print-minutes 1`), testovací notifikace z Nastavení (T-101), nová verze, selhání nahrávání,
      poplach detekce; zvuk podle volby Zvuk (KDE a GNOME přehrávají `message-new-instant` jen se zvukovým tématem).
- [ ] **T-258** (krit. „Klik na notifikaci otevře web tiskárny; tlačítko ‚Falešný poplach‘ …“): klik na notifikaci
      tiskárny otevře její web (přes proxy); klik na testovací notifikaci otevře Nastavení na záložce Obecné; u poplachu
      tlačítko „Falešný poplach“ zaznamená falešný poplach. Na serveru bez `actions` (např. `notify-osd`, `dunst` s vypnutými
      akcemi) se notifikace zobrazí bez tlačítka. Klik na notifikaci po ukončení aplikace nic neotevře (zapsat, co server
      ukáže).
- [ ] **T-258** (krit. „Obrázek poplachu se zobrazí, kde to server podporuje“): poplach detekce se snímkem z kamery
      (vyžaduje kameru T-256) – obrázek v notifikaci na KDE i GNOME; ve složce `~/.cache/LayerPeek/notification-images`
      zůstávají jen poslední snímky (`AlarmNotificationImages`).
- [ ] **T-258** (bez serveru): sezení bez serveru notifikací (minimální WM bez `dunst` / `mako`) → v logu jediná řádka
      `No notification server (org.freedesktop.Notifications) …`, aplikace běží dál, testovací notifikace v Nastavení
      hlásí neúspěch, varování „vypnuté“ se nezobrazí.
- [ ] **T-260** (krit. „Pravidlo okna KWin ‚vždy navrchu‘ ověřené na KDE Plasma 6 i Plasma 5.27 … a popsané pro T-269“):
      na M5 KDE (Plasma 6) a M1 Kubuntu (Plasma 5.27), backend Wayland: Nastavení systému → Správa oken → Pravidla oken →
      Přidat: „Třída okna (aplikace)“ = `LayerPeek.MiniPreview` (přesná shoda), vlastnost „Ponechat nad ostatními“ =
      Vynutit / Ano. Malý náhled zůstane nad jiným oknem po kliknutí do něj; normální okno kamery (app-id `LayerPeek`)
      pravidlo nezasáhne. Zapsat přesné názvy položek dialogu pro příručku (T-269). Na GNOME Waylandu (M1–M5 GNOME):
      „Vždy navrchu“ jen ručně z nabídky okna (Alt+mezerník) – malý náhled nemá titulek, ověřit, zda nabídka jde otevřít.
- [ ] **T-260** (krit. „Na X11/XWayland … ‚vždy navrchu‘ a celá obrazovka fungují“; monitor podle EDID a malý náhled
      navrchu ověřené na M5 KDE X11 2026-11-29): na M1–M5 s volbou X11 (`--x11`): okno kamery na zvoleném monitoru a rohu,
      po zavření a novém otevření na zapamatované pozici; F11 celá obrazovka na monitoru okna a zpět; malý náhled navrchu
      bez tlačítka na panelu; přepnutí „vždy navrchu“ špendlíkem; režim rozložení; editor výřezu detekce.
- [ ] **T-260** (Wayland, okno kamery): na M1–M5 (GNOME i KDE) okno kamery i malý náhled se otevřou kde kompozitor chce,
      přesun tažením obrazu malého náhledu a změna velikosti tažením okrajů fungují, výška malého náhledu dorovná poměr
      stran; Nastavení → Okno kamery ukáže vysvětlivku k Waylandu. Pozice uložená v X11 sezení se po návratu na X11 použije.
- [ ] **T-260** (krit. „Okno otevřené z menu se dostane do popředí …“; KDE Plasma 6.8 Wayland ověřeno 2026-11-29): na
      GNOME Waylandu (Mutter) a Plasma 5.27: „Přenést kameru do popředí“ a druhé „Nastavení…“ při okně schovaném za jiným
      oknem – okno se ukáže navrchu s fokusem, nebo jen upozornění „okno je připraveno“ (zapsat chování).
- [ ] **T-260** (krit. „Otevření webu tiskárny, složky logů a nahrávky funguje přes výchozí aplikace prostředí“; web
      tiskárny ověřen v T-258 na KDE): na GNOME i KDE „Otevřít PrusaLink“, Diagnostika → otevřít složku logů, „Otevřít
      složku nahrávek“ (správce souborů) a „Přehrát poslední nahrávku“ (vyžaduje kameru T-256) otevřou výchozí aplikace.
- [ ] **T-260** (dialogy souborů): „Vytvořit timelapse z nahrávky…“, obrázek tiskárny v Nastavení a výběr složky nahrávek
      na Waylandu (portál, KDE i GNOME) a X11 (portál / GTK): dialog se otevře nad oknem aplikace a filtr přípon (`.mp4`,
      obrázky) funguje.
- [ ] **T-260** (DPI): na KDE se zlomkovým škálováním 125 % a 150 % (Wayland i X11) a na GNOME s 200 %: pomocná okna,
      okno kamery a malý náhled mají ostrý text a velikost podle škálování; okno na monitoru s jiným škálováním.
- [ ] **T-260** (klávesnice): Ctrl+Tab / Ctrl+PageDown na záložkách Nastavení, přístupové klávesy (Alt + podtržené
      písmeno), Esc a F11 v okně kamery na obou backendech.
- [ ] **T-262** (krit. „Při zamčení obrazovky se stream okna kamery pozastaví a po odemčení obnoví“; vyžaduje kameru
      T-256): na M1–M5 (GNOME i KDE, oba backendy) s otevřeným oknem kamery zamknout obrazovku (Super+L / Meta+L) → v logu
      `Screen visible: False (logind …)`, stream okna se zastaví (nahrávání a detekce běží dál); po odemčení
      `Screen visible: True` a obraz znovu naběhne. Přepnutí na jiného uživatele (rychlé přepínání) se chová stejně.
- [ ] **T-262** (krit. „Po probuzení ze spánku se sledování tiskáren a stream kamery obnoví hned“): uspat a probudit
      (M1–M5) → v logu `The system resumed from sleep (logind).`, okno kamery vypnuté tiskárny se po probuzení chová jako
      na Windows (T-151: lhůty automatického zavření / otevření běží znovu), stav tiskáren se obnoví při dalším dotazu.
- [ ] **T-262** (vypnutý displej, vzdálená relace): vypnutí displeje bez zamčení (úspora energie) stream nepozastaví
      (přijaté omezení); připojení přes VNC / RDP (KDE `krdpserver`, GNOME Remote Desktop) – zapsat, co hlásí `LockedHint`
      a `Active` a zda stream běží.
- [ ] **T-256** (krit. „Okno kamery, náhled v Nastavení, snímek, nahrávání, dashcam a timelapse fungují na Linuxu proti
      simulátoru“; okno kamery, nahrávání, timelapse a přehrání ověřené 2026-11-29 na M5 KDE Wayland): na M1–M5 (GNOME i
      KDE) Nastavení → Kamera → „Otestovat kameru“ ukáže snímek 1280 × 720; „Exportovat timelapse do JPEG…“ zapíše
      snímky do zvolené složky; okno kamery a malý náhled s obrazem na obou backendech; zátěž CPU při jednom otevřeném
      okně kamery zapsat (softwarové dekódování; o VA-API rozhoduje uživatel po měření T-263).
- [ ] **T-263** (rozsah „simulátor + skutečná kamera tiskárny“; simulátor změřen 2026-11-29 na M5, `docs/hw-decoding.md`,
      oddíl „Linux – měření a podklad pro VA-API (T-263)“): se skutečnou kamerou tiskárny (Buddy3D) změřit CPU a paměť
      aplikace stejným postupem (bez okna, normální okno, malý náhled; 15 s zahřátí, 30 s měření, `/proc/<pid>/stat`
      a `smaps_rollup`) a zapsat k tabulce; na stroji s Intel nebo NVIDIA GPU a na slabším procesoru zapsat aspoň CPU
      okna kamery 720p a výstup `vainfo` (podklad, pokud se o VA-API bude rozhodovat znovu).
- [ ] **T-255** (krit. „Publikovaná binárka nastartuje na Ubuntu 24.04 i na Arch/CachyOS, smoke test projde“; CachyOS
      ověřen 2026-11-29: `release-build.ps1 -SkipFeedSignature` + ruční běh s tray, Nastavením, Diagnostikou a oknem kamery;
      Ubuntu 24.04 přesunuto sem rozhodnutím uživatele 2026-11-29, VM z T-276): publish složku
      `artifacts/release/<verze>/publish/linux-x64` z kontejneru zkopírovat na M1 (Ubuntu 24.04, glibc 2.39) a M2–M4,
      spustit `pwsh scripts/aot-smoke.ps1 -PublishDir <složka>` (nebo `./LayerPeek` ručně): aplikace běží, ikona v panelu,
      Nastavení, Diagnostika a okno kamery proti simulátoru se otevřou; v logu žádné `WRN`/`ERR` o nenačtené knihovně;
      zapsat chybějící systémové knihovny (podklad pro závislosti AppImage, T-266).

#### Z T-266 (AppImage, aktualizace, nabídka aplikací, 2026-11-29)

Ověřeno v T-266 na M5 KDE Wayland: build vydání s AppImage v kontejneru, spuštění AppImage přes FUSE (`fusermount3`),
E2E aktualizace 1.1.0 → 1.1.1 z místního feedu (`LinuxUpdateE2ETests`), integrace do nabídky jednotkovými testy.

- [ ] **T-266** (krit. „AppImage se spustí na všech distribucích matice; požadavek FUSE zjištěný pro každou“): na M1–M5
      (GNOME i KDE) čistá instalace: AppImage z `dist` uložit do `~/Applications`, `chmod +x`, spustit poklepáním i z
      terminálu; zapsat, zda je `fusermount3` / `fusermount` k dispozici bez doinstalace (runtime je statický, `libfuse2`
      nepotřebuje) a zda funguje nouzové `--appimage-extract-and-run`.
- [ ] **T-266** (krit. „První spuštění nabídne přidání do nabídky aplikací … v Nastavení jde přidání vrátit“): první start
      ukáže okno „Přidat LayerPeek do nabídky aplikací?“ jen jednou; po „Přidat do nabídky“ je LayerPeek v nabídce s ikonou
      a spustí se z ní; **okna (Nastavení, Diagnostika, okno kamery i malý náhled) mají ikonu LayerPeek v záhlaví a na
      panelu** a notifikace ikonu aplikace (GNOME i KDE, Wayland i X11); Nastavení → Spuštění a aktualizace → Nabídka
      aplikací: Odebrat / Přidat funguje hned.
- [ ] **T-266** (přesun): AppImage přesunout do jiné složky a spustit odtud → položka v nabídce spouští nové umístění.
- [ ] **T-266** (krit. „umístění bez práva zápisu je rozpoznané a vysvětlené“): AppImage spustit ze složky bez práva zápisu
      (např. `sudo cp` do `/opt/layerpeek/`) → Nastavení → Spuštění a aktualizace ukáže radu přesunout soubor; kontrola
      aktualizací jen najde novou verzi a otevře stránku vydání.
- [ ] **T-266** (krit. „Odinstalovat … po smazání souboru nezůstane v nabídce ani autostartu nic“): „Odinstalovat…“ ukáže
      cestu k AppImage, „Otevřít složku“ ji otevře ve správci souborů, „Odinstalovat a ukončit“ odebere položku a ikony
      a aplikace skončí; po smazání souboru v nabídce nic nezůstane (T-259 doplní autostart).
- [ ] **T-266** (aktualizace z GitHubu): u prvního vydání pro Linux aktualizace z předchozí verze přes skutečný feed
      `releases.linux-x64.json` na GitHub Releases (podpis T-181) na M1 a M5.

#### Z T-259 (spuštění po přihlášení, 2026-11-29)

Ověřeno v T-259 testy (formát souboru, cesty, AppImage `Exec`, testovací režim) a UI testy dialogu prvního spuštění.

- [ ] **T-259** (krit. „Zapnutí volby vytvoří platný `.desktop` soubor … po přihlášení se aplikace spustí s ikonou v panelu“):
      na M1–M5 (GNOME i KDE, Wayland i X11) v AppImage zapnout „Spouštět po přihlášení“ (v dialogu prvního spuštění nebo
      v Nastavení) → `~/.config/autostart/LayerPeek.desktop` (`desktop-file-validate` bez chyb); odhlásit a přihlásit → LayerPeek
      se spustí a ikona v panelu se objeví i když panel naběhne později (T-260, čekání 30 s); GNOME „Aplikace po spuštění“
      (Tweaks) / KDE „Automatické spouštění“ ukáže LayerPeek s ikonou; vypnutí v Nastavení soubor odstraní.
- [ ] **T-259** (přesun, odinstalace): po přesunu AppImage a spuštění z nového místa ukazuje `Exec` autostartu nové místo;
      „Odinstalovat…“ smaže i autostart; vypnutí v nástroji prostředí (`Hidden=true` / `X-GNOME-Autostart-enabled=false`)
      Nastavení ukáže jako vypnuté.

#### Z T-265 (CI, 2026-11-29)

- [ ] **T-265** (krit. „Úlohy linux-minimum a linux-edge projdou na `develop`“; ověřeno lokálně stejným příkazem): po
      sloučení do `develop` první běh `.github/workflows/ci.yml` na GitHubu – oba linuxové joby zelené, zapsat dobu běhu
      (studený a teplý), trefení cache NuGet a FFmpeg a že při selhání vzniknou artefakty `test-results-linux-*`.

#### Z T-275 (ověřovací skript, 2026-11-30)

- [ ] **T-275** (krit. „Kontroly typu Permission po sobě uklidí (klíčenka, autostart, nabídka aplikací, složky XDG) –
      ověřeno během i `-RestoreOnly` po přerušení“; ověřeno Pester testy v sandboxu, automatické kontroly naostro na M5):
      na M5 KDE (a pak na dalších řádcích matice) celý interaktivní běh `pwsh tools/linux-verify.ps1` podle
      `docs/linux-manual-testing.md` (`linux.keyring`, `linux.install` → `linux.first-start` → `linux.notification` →
      `linux.mini-preview` → odhlášení a přihlášení → `linux.autostart-login` → `linux.uninstall`); po něm
      `linux.profile-unchanged` `PASS` a v klíčence žádná nová položka `LayerPeek/…`. Jednou běh přerušit (zavřít
      terminál po `linux.first-start`), ukončit ověřovací AppImage a `-RestoreOnly` → profil, nabídka, autostart
      a klíčenka jako předtím (`tools/profile-snapshot.ps1 -Compare`).

#### Z T-269 (příručka, 2026-11-30)

- [ ] **T-269** (krit. „Postup instalace z příručky ověřený na referenční distribuci“): na M1 (Kubuntu 24.04) a M5
      (CachyOS KDE) a na jednom GNOME (Ubuntu 24.04) projít `manuals/en/manual.md` kapitolu 2.3 krok za krokem s vydaným
      AppImage: uložení do `~/Applications`, spuštění přes **Vlastnosti** správce souborů (Dolphin, Nautilus – přesný
      název volby zapsat) i `chmod +x`, chybějící FUSE (bez `fuse3` → hláška a `--appimage-extract-and-run`), okno
      „Set up LayerPeek“, ikona v panelu (KDE „vždy zobrazit“ v nastavení oznamovací oblasti; GNOME Debian/Arch balíček
      `gnome-shell-extension-appindicator` a název rozšíření v aplikaci Rozšíření), `--x11`. Kapitola 5.2: pravidlo KWin
      přes **Alt+F3 → More Actions → Configure Special Window Settings…** (Plasma 6 i 5.27; vlastnost **Keep above other
      windows** / Plasma 5 **Keep above**, potvrzení **OK** / **Apply**), GNOME **Alt+Space → Always on Top** u malého
      náhledu bez titulku. Kapitola 16: aplikace **Passwords and Keys** (Seahorse) a **KWalletManager** ukazují položky
      `LayerPeek/…`. Kapitola 14.5: `update-ca-certificates` / `trust anchor` a nový start LayerPeek → **Test connection**
      přes proxy s vlastní CA projde. Odchylky opravit ve všech 8 příručkách.

#### Z T-274 (E2E prohlížeče, 2026-11-30)

- [ ] **T-274** (krit. „E2E testy proxy … projdou s distribučním Chromium (Ubuntu/Debian/Arch – kde je k dispozici)“;
      Arch a Debian 13 ověřeny, Ubuntu 24.04 v kontejneru jen přeskočení): na skutečném Ubuntu 24.04 (M1/M2, VM z T-276)
      se snapovým Chromiem `dotnet test --project tests/LayerPeek.E2E.Tests` → 18 testů přeskočených s důvodem „Only the
      snap of Chromium is installed…“; po instalaci Google Chrome z `.deb` → testy běží s kanálem `chrome` a projdou.
      Volitelně zkusit, zda by snapové Chromium s Playwrightem fungovalo (`ExecutablePath = /snap/bin/chromium`, profil
      v `/tmp`); výsledek zapsat do `docs/architecture.md` („Prohlížeč E2E testů“).

#### Z T-282 (testovací VM pod Hyper-V, 2026-12-01)

- [ ] **T-282** (krit. „`test-vms.ps1 build` a `verify` projdou na obou strojích“): na hostiteli s Windows a Hyper-V
      **bez vnořené virtualizace** `pwsh tools/test-vms/test-vms.ps1 create/build/verify -Row M1 -Desktop gnome` a totéž
      s `-Desktop kde`; `build` exit 0, `verify` bez FAIL (`linux.container` bez Podmanu dává SKIP). Ve trojí
      virtualizaci (2026-12-01) selhávaly pokaždé jiné časově citlivé testy (`docs/test-vms.md`, „Zkouška Hyper-V
      2026-12-01“). Zapsat časy `create` a `build` do `docs/test-vms.md`.

### Akceptační kritéria
- [ ] Všechny přesunuté body ověřené a odškrtnuté; chyba nalezená při ověření = nový úkol
- [ ] Výsledky (řádek matice, prostředí a verze, backend, verze aplikace / commit) zapsané v poznámkách

### Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

### Poznámky k implementaci
(vyplní agent po dokončení)
