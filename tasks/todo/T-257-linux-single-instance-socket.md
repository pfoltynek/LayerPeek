---
id: T-257
title: Linux – jediná instance aplikace (Unix socket s kontrolou protistrany a složky)
status: todo
owner: core-dev
priority: P2
platform: linux
depends_on: [T-253, T-254]
---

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
- Umístění socketu: dnes datová složka, při příliš dlouhé cestě dočasná složka (`LayerPeek-<uid>`). Na Linuxu zvážit
  `$XDG_RUNTIME_DIR` (per-user, `0700`, tmpfs, ruší se při odhlášení) – otázka 1.
- Kód `LinuxWouldBlock` / `MacWouldBlock` (`UnixSocketInstanceTransport.cs:100`) ověřit testem na Linuxu.
- Testy v `tests/LayerPeek.App.Tests` (obdoba testů T-053): cizí UID odmítnuto, symlink místo složky odmítnut, zastaralý
  socket po pádu převezme nový start.
- Aktualizovat komentář v `InstanceTransports` a `docs/architecture.md`.

## Akceptační kritéria
- [ ] Druhý start na Linuxu aktivuje běžící instanci (příkaz „activate“, otevření okna podle T-043) a skončí s kódem 0
- [ ] Spojení od jiného UID je odmítnuté a zalogované bez citlivých údajů; složka socketu s chybným vlastníkem/právy se
      nepoužije (stejný kontrakt jako macOS T-053)
- [ ] Po pádu (zastaralý socket a zámek) nový start převezme roli první instance
- [ ] Testy pro linuxovou větev, interop bez reflexe (AOT)
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Umístění socketu na Linuxu** – (a) jako dnes (datová složka, náhradně `/tmp/LayerPeek-<uid>`); (b)
   `$XDG_RUNTIME_DIR/LayerPeek/instance.sock`, náhradně (a), pokud proměnná chybí. Ovlivní, zda jde o jednu instanci na
   uživatele, nebo na přihlášení (dvě grafická sezení téhož uživatele). **Doporučení:** (b) – jedna instance na sezení
   jako na Windows (`Local\` mutex je per sezení).

## Poznámky k implementaci
(vyplní agent po dokončení)
