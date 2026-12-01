---
id: T-261
title: Linux – jediná instance aplikace (Unix socket s kontrolou protistrany a složky)
status: done
owner: core-dev
priority: P2
platform: linux
depends_on: [T-255, T-255]
---

> **Rozhodnutí uživatele 2026-11-28 (T-261 otázka 1):** socket jediné instance je v `$XDG_RUNTIME_DIR`
> (`$XDG_RUNTIME_DIR/LayerPeek/instance.sock`) – jedna instance na přihlášené sezení jako na Windows. Bez
> `$XDG_RUNTIME_DIR` náhradně dnešní umístění (datová složka, při dlouhé cestě soukromá dočasná složka `LayerPeek-<uid>`).

> **Rozhodnutí uživatele 2026-11-29 (řádné ukončení):** v tomto úkolu se řeší i ukončení signálem: `SIGTERM`
> (odhlášení, vypnutí, `kill`), `SIGINT` a `SIGHUP` ukončí aplikaci jako položka Quit, ne okamžitým koncem procesu.

## Cíl
Druhý start aplikace na Linuxu má (stejně jako na Windows a macOS, T-043 / T-053) předat příkaz běžící instanci a skončit,
a socket nesmí přijmout příkaz od jiného uživatele.

Stav (`src/LayerPeek.App/SingleInstance/InstanceTransports.cs:84`): Linux používá `UnixSocketInstanceTransport` bez
kontrol z T-053 – komentář: „Linux (not a supported platform) keeps the unchecked T-043 behaviour; its counterparts would
be SO_PEERCRED and its own struct stat layout“. `MacUnixCredentials` (`UnixCredentials.cs`) volá `geteuid`, `getpeereid`
a `lstat` s rozložením `struct stat` macOS.

## Rozsah
- Linuxová implementace přihlašovacích údajů protistrany: `SO_PEERCRED` (`struct ucred`, přes
  `Socket.GetRawSocketOption` nebo `[LibraryImport]` `getsockopt`) a kontrola vlastníka a práv složky socketu (`lstat`
  s rozložením `struct stat` pro glibc x64 – nebo `statx`, které má stabilní rozložení napříč architekturami; volbu
  zdůvodnit v poznámkách). Jen `[LibraryImport]`, žádné nové balíčky.
- Umístění socketu a zámku: `$XDG_RUNTIME_DIR/LayerPeek/` (per-user, `0700`, tmpfs, ruší se při odhlášení) s kontrolou
  vlastníka a práv; bez proměnné (nebo s neplatnou hodnotou podle specifikace XDG) náhradně dnešní umístění.
- Kód `LinuxWouldBlock` / `MacWouldBlock` (`UnixSocketInstanceTransport.cs:100`) ověřit testem na Linuxu.
- Testy v `tests/LayerPeek.App.Tests` (obdoba testů T-053): cizí UID odmítnuto, symlink místo složky odmítnut, zastaralý
  socket po pádu převezme nový start.
- Aktualizovat komentář v `InstanceTransports` a `docs/architecture.md`.

## Akceptační kritéria
- [x] Druhý start na Linuxu aktivuje běžící instanci (příkaz „activate“, otevření okna podle T-043) a skončí s kódem 0
- [x] Spojení od jiného UID je odmítnuté a zalogované bez citlivých údajů; složka socketu s chybným vlastníkem/právy se
      nepoužije (stejný kontrakt jako macOS T-053) – testy se simulovanou protistranou a se skutečnými kontrolami složky;
      skutečný druhý účet → přesunuto do T-270
- [x] Socket a zámek jsou v `$XDG_RUNTIME_DIR/LayerPeek/`, náhrada bez proměnné pokrytá testem
- [x] Po pádu (zastaralý socket a zámek) nový start převezme roli první instance
- [x] Testy pro linuxovou větev, interop bez reflexe (AOT)
- [x] `SIGTERM`, `SIGINT` a `SIGHUP` ukončí aplikaci jako položka Quit (zastavení monitoringu a nahrávání, uložení
      stavu oken, odstranění socketu, zápis logu); druhý signál během ukončování proces ukončí hned (rozhodnutí 2026-11-29)
- [x] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
- **Umístění** (`InstanceTransports.LinuxPaths`, čistá funkce): `$XDG_RUNTIME_DIR/LayerPeek/instance{suffix}.lock` a
  `.sock`, složka soukromá (vytvořená `0700`, přijatá jen jako přesně `0700` a vlastník = efektivní uživatel). Bez
  proměnné, s prázdnou nebo relativní hodnotou (specifikace XDG ji velí ignorovat) nebo s cestou delší než 107 bajtů
  (`sun_path` Linuxu) platí `UnixPaths` jako na macOS: datová složka, při dlouhé cestě soukromá `LayerPeek-<uid>`
  v dočasné složce. **Testovací režim** (`LAYERPEEK_TEST_DATA_DIR`) má zámek a socket dál v testovací složce (jako macOS):
  testy s náhodnými příponami tak nezanechávají soubory v `$XDG_RUNTIME_DIR` sezení uživatele.
- **Přihlašovací údaje** (`LinuxUnixCredentials` v `UnixCredentials.cs`, společný vstup `UnixCredentials.ForCurrentPlatform`):
  - protistrana: `SO_PEERCRED` přes `Socket.GetRawSocketOption(SOL_SOCKET=1, SO_PEERCRED=17)` – `struct ucred`
    (`pid_t`, `uid_t`, `gid_t`, tři 32bitové hodnoty) má stejné rozložení na všech architekturách Linuxu, takže žádné
    nativní volání; chyba nebo krátká odpověď = neznámý uživatel = odmítnuto;
  - vlastník a druh složky: **`statx`**, ne `lstat` (`Platform/Linux/LinuxUnixNative.cs`): `struct statx` má jedno
    zdokumentované rozložení na všech architekturách (glibc 2.28+, jádro 4.11+; minimum projektu glibc 2.39), kdežto
    `struct stat` glibc se liší mezi x64, arm64 a 32bitovými cíli. `AT_SYMLINK_NOFOLLOW` (symlink se nesleduje), maska
    `STATX_TYPE | STATX_MODE | STATX_UID` – když ji souborový systém nevrátí celou, složce se nevěří. Převod `st_mode`
    sdílí s macOS `UnixEntry.FromStatMode`.
  - `geteuid` a `statx` jako `[LibraryImport("libc.so.6")]` s `DefaultDllImportSearchPaths(SafeDirectories)`: knihovna
    se nehledá ve složce aplikace a glibc je v procesu už načtená. Žádné nové balíčky.
- **Kód zámku:** `LinuxWouldBlock` = 11 ověřený testem `LockHeldByAnotherProcessIsContentionOnThisOS` (skutečný `flock`).
- **Testy:** dosavadní testy T-053 se skutečnými kontrolami (složka jiného uživatele, symlink místo složky, složka
  otevřená ostatním, soubor místo soukromé složky, `0700` soukromé složky, skutečná protistrana, skutečné položky
  včetně `/usr` roota) běží nově i na Linuxu (`HasRealChecks`); nové testy `LinuxPaths` (runtime složka, bez proměnné /
  prázdná / relativní, dlouhá datová složka, příliš dlouhá runtime složka) a dvouprocesový test
  `SecondStartOfTheMacOrLinuxAppForwardsActivateAndExitsWithZero` se skutečnou aplikací (krátká i dlouhá datová složka).
- **Ruční ověření v produkčním režimu** (AOT `linux-x64`, XDG datové složky přesměrované, skutečný `$XDG_RUNTIME_DIR`,
  CachyOS 2026-11-29): `/run/user/1000/LayerPeek` `drwx------`, `instance.lock` a `instance.sock`; druhý start poslal
  „activate“ a skončil s kódem 0; po `kill -9` první instance převzal nový start roli první instance (zastaralý socket
  nahrazen) a další druhý start opět předal „activate“. AOT publish bez varování.
- **Ukončení signálem** (`Platform/Linux/TerminationSignals`, rozhodnutí 2026-11-29): dřív `SIGTERM` proces ukončil
  hned – bez zastavení monitoringu a nahrávání kamery, bez uložení stavu oken, se zbylým socketem a bez vyprázdnění logu
  (opětovné spuštění to nebránilo: `flock` uvolní jádro a zastaralý socket nová první instance nahradí). Nyní
  `PosixSignalRegistration` pro `SIGTERM`, `SIGINT` a `SIGHUP` (registrované v `AfterSetup`, kdy existuje dispečer UI):
  první signál zruší výchozí ukončení a na vlákně UI spustí `App.QuitForSignal` = stejné ukončení jako položka Quit
  (`QuitCoordinator`, limity 3 s + 2 s); během startu, kdy hostitel ještě neběží, ukončí životní cyklus a hostitele
  zastaví `StartHost`. Druhý signál během ukončování proces ukončí hned (výchozí akce), takže zaseknuté ukončení jde vždy
  ukončit. Ověřeno s AOT binárkou v produkčním režimu: `SIGTERM`, `SIGINT` i `SIGHUP` → kód 0, záznam `Received SIGxxx;
  quitting …` v logu, socket v `$XDG_RUNTIME_DIR/LayerPeek` odstraněný. Pozor při ručním testu: neinteraktivní shell
  spouští procesy na pozadí (`&`) s ignorovaným `SIGINT`. Testy `TerminationSignalsTests`.
- **Build a testy:** hostitel CachyOS i kontejner Ubuntu 24.04 – `dotnet build` 0 chyb / 0 varování, `dotnet test`
  11 721 celkem, 10 685 prošlo,
  0 selhalo, 1 036 přeskočeno.
- **Opravený nestabilní test** (na žádost uživatele 2026-11-29, mimo rozsah úkolu):
  `TimelapseFromRecordingFolderTests.TheRecordingBeingReadIsNotRotatedAwayAndTheTimelapseCountsAfterwards` (T-164) občas
  selhal na `Assert.True(File.Exists(made.OutputFiles[0]))`: rotace smazala i nový časosběr. Příčina v testu:
  `ScriptedRecordings.Add` nahrávku znovu zapíše, takže ztratí čas zápisu „před 2 dny“, který jí test nastavil. Nahrávka
  a časosběr mají v názvu stejný začátek (`2026-11-02_08-00-00_Benchy…`), rozhoduje tedy čas zápisu – a na souborovém
  systému s hrubými hodinami (tmpfs na Linuxu: dva hned po sobě zapsané soubory měly stejný čas v 1000 z 1000 pokusů)
  byl stejný, takže rotace vzala jako první kterýkoli z nich (na tmpfs v pořadí výpisu složky, novější první). Oprava:
  `File.SetLastWriteTimeUtc` po `Add`. Ověřeno: 0 selhání v 10 celých bězích `LayerPeek.Core.Tests` a 30 bězích třídy
  (dřív 2 ze 3 celých běhů). Produkční kód se nemění: skutečná nahrávka je při vytváření časosběru dávno dopsaná.
  V jednom z těch 10 běhů selhal jiný test, `LayerChangeDetectorTests.ASampleAllocatesNothing` (měření alokací, obdoba
  T-220) – zapsáno uživateli, neopravováno.
