---
id: T-261
title: Linux – zabezpečení socketu jediné instance (`SO_PEERCRED`, soukromá složka socketu)
status: todo
owner: core-dev
priority: P2
platform: linux
depends_on: [T-255]
---

> Plán a rozhodnutí uživatele 2026-11-29: T-254. Protějšek: T-053 (macOS, L2 – kontrola peera a složky socketu),
> T-244 (stabilita testu kontroly peera).

## Cíl
Jediná instance (T-043) na Linuxu přijme zprávu jen od procesu stejného uživatele a socket leží ve složce, kterou nemůže
podvrhnout jiný uživatel – stejná úroveň ochrany jako na macOS od T-053.

## Rozsah
- **Dnes:** `src/LayerPeek.App/SingleInstance/UnixSocketInstanceTransport.cs` + `InstanceTransports.cs:83` na Linuxu
  běží bez kontroly peera a složky („Linux (not a supported platform) keeps the unchecked…“).
- **Kontrola peera:** `getsockopt(fd, SOL_SOCKET, SO_PEERCRED, struct ucred)` přes `[LibraryImport("libc")]` na
  přijatém socketu (server) i na připojeném (klient kontroluje, že server patří stejnému uživateli); `uid` musí být
  `geteuid()`. Hodnoty konstant pro Linux (`SOL_SOCKET = 1`, `SO_PEERCRED = 17`) – ověřit v hlavičkách glibc pro
  x86-64 i aarch64. Cizí peer = spojení zavřít, záznam do logu (bez obsahu zprávy).
- **Složka socketu** (rozhodnuto 2026-11-29): `$XDG_RUNTIME_DIR/LayerPeek/` (podle XDG Base Directory vlastní
  uživatel, práva `0700`, mizí po odhlášení); když `XDG_RUNTIME_DIR` chybí nebo je neplatná, **náhrada = dnešní složka
  podle uživatele v dočasné složce** (`InstanceTransports`, varianta s `userId`). V obou případech kontrola vlastníka
  a práv složky (`lstat`, ne symlink) jako na macOS. Abstraktní jmenný prostor socketů se nepoužije. Ve Flatpaku je `XDG_RUNTIME_DIR` sandboxu jiný než mimo něj – dvě instance (Flatpak +
  AppImage) se neuvidí; zapsat jako známé omezení.
- **Testy:** `InstanceTransportTests` na Linuxu: peer jiného uživatele nejde v testu snadno vytvořit – test kontroly
  přes vstřikovaný zdroj přihlašovacích údajů (jako macOS), skutečné `SO_PEERCRED` s vlastním uid; složka s cizími
  právy / symlink = odmítnutí. Úklid socketů i po pádu.
- **Dokumentace:** `docs/architecture.md` (jediná instance na Linuxu), komentáře v kódu.

## Akceptační kritéria
- [ ] Server i klient na Linuxu ověří uid peera přes `SO_PEERCRED`; cizí uid = odmítnutí (test se vstřikovaným zdrojem)
- [ ] Socket v `$XDG_RUNTIME_DIR/LayerPeek/`, bez `XDG_RUNTIME_DIR` v dnešní složce podle uživatele v dočasné složce;
      kontrola vlastníka, práv a symlinku v obou případech (testy)
- [ ] Druhé spuštění aplikace na Linuxu vytáhne otevřené okno / pošle příkaz první instanci (ručně → T-270)
- [ ] Windows a macOS beze změny chování (stávající testy zelené)
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. ~~Umístění socketu~~ → `$XDG_RUNTIME_DIR/LayerPeek/` (náhrada: dnešní složka podle uživatele v dočasné složce)
   + kontrola `SO_PEERCRED` (rozhodnuto 2026-11-29).

## Poznámky k implementaci
(vyplní agent po dokončení)
