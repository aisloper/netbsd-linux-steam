# netbsd-linux-steam

Попытка запустить Linux-версию Steam на NetBSD 11.1/amd64 через штатную
Linux-эмуляцию (`compat_linux` / `compat_linux32`), плюс набор патчей к
NetBSD и скрипты автоматической установки окружения.

> **Статус: экспериментально, Steam полностью не работает.**
> Bootstrap Steam скачивается, обновляется и запускает клиент. С флагом
> `-overrideminos` клиент проходит проверку версии ОС, но падает с SIGSEGV
> при инициализации UI (см. `docs/FINDINGS.md`). Современный SteamRT3-клиент требует user
> namespaces (bubblewrap), которых в NetBSD нет. Игры не запускаются.

Репозиторий фиксирует всё, что удалось сделать, и автоматизирует
повторение окружения с нуля.

## Что работает

- Linux i386/amd64 бинарники (Debian 12 userspace) исполняются.
- X11-клиенты, сеть (TLS/DNS), потоки, `epoll`, `statfs64`.
- Steam bootstrap: скачивает и устанавливает клиент (~500 МБ).
- Клиент доходит до инициализации UI и загрузки ресурсов.

## Что не работает / блокеры

1. Современный клиент Steam (SteamRT3) запускается через
   `srt-client-container`/bubblewrap и требует user namespaces.
   NetBSD их не предоставляет (`bwrap: capget ... Function not implemented`).
2. 32-битный legacy-клиент (scout) стартует, но падает:
   `threadtools.cpp (3117): Failed to set thread local value`,
   `epoll_wait() failed: 9`, после чего выходит.
3. Нет аппаратного 3D: в VirtualBox отключено 3D-ускорение, остаётся
   llvmpipe (и тот требует доустановки Mesa).
4. Steam обновляет `steam.sh` при каждом апдейте, поэтому патч скрипта
   нужно накатывать повторно (это делает `start-steam.sh`).
5. 32-битный клиент удаляет TLS-ключ и затем использует его
   (`pthread_setspecific -> EINVAL`), не запускает webhelper и падает
   в UI-библиотеке (нужен `-overrideminos`, иначе exit(1) на проверке
   `/proc/version`).

Подробный разбор syscall-трейсов и точка отказа: [docs/FINDINGS.md](docs/FINDINGS.md).

## Патчи NetBSD (`patches/netbsd`)

Модули `compat_linux`/`compat_linux32` в NetBSD 11 **не входят в GENERIC**,
но поставляются как `.kmod` в `/stand/amd64/11.1/modules`. В них пришлось
исправить:

| Файл | Проблема |
|------|----------|
| `compat/linux32/common/linux32_misc.c` | `statfs64` отдавал 120-байтную amd64-структуру в 84-байтный i386-буфер (stack smashing в Steam); добавлен i386-layout и корректный учёт блоков. Реализованы `epoll_create/epoll_ctl/epoll_wait/epoll_pwait/epoll_create1` (в linux32 они были `UNIMPL`). |
| `compat/linux32/common/linux32_socket.c` | `sendmsg`/`recvmsg` не конвертировали 32-битные `msghdr`/iovec — падали X11-клиенты. |
| `compat/linux32/common/linux32_types.h` | typedef для указателя epoll-события. |
| `compat/linux32/arch/amd64/syscalls.master` | syscall-номера 254/255/256/319/329 переведены с `UNIMPL` на реализации. |
| `compat/linux/common/linux_time.c` | `CLOCK_BOOTTIME` и др. возвращали `ENOTSUP` — Steam крутился в busy-loop. Добавлен маппинг. |
| `compat/linux/common/linux_statfs.h` | `statfs64`: блоки считались в единицах `f_bsize` вместо `f_frsize` — Steam думал, что места на диске нет. |

Дополнительно в userspace:

- `scripts/timefix.c` — `LD_PRELOAD`-шим, чинящий `time()` в 32-битной
  glibc 2.36 (NetBSD не реализует `clock_gettime64`, fallback возвращает
  `EOVERFLOW`, из-за чего TLS-сертификаты «not yet valid»).
- `resolv.conf` c `options single-request` — иначе glibc-резолвер получает
  `EAI_AGAIN` на параллельных A+AAAA запросах.
- Симлинки `/usr/bin/<tool> -> ../../bin/<tool>` внутри emul-root, чтобы
  Linux-процессы не «проваливались» в одноимённые NetBSD-утилиты
  (например, `uname` отдавал `NetBSD`, и Steam отказывался стартовать).

## Быстрый старт

Требования: NetBSD 11.1/amd64, установленный набор `comp` (cc/make),
интернет, ~8 ГБ свободного места, root.

```sh
git clone https://github.com/aisloper/netbsd-linux-steam
cd netbsd-linux-steam
sudo ./scripts/setup.sh            # всё: патчи ядра + emul-root + Steam
# или по шагам:
sudo ./scripts/build-kmods.sh      # syssrc + патчи + сборка .kmod
sudo ./scripts/setup-emul.sh       # Debian 12 i386/amd64 в /emul
sudo ./scripts/install-steam.sh    # bootstrap Steam
./scripts/start-steam.sh           # запуск (нужен X/Wayland на DISPLAY)
```

`setup.sh` можно запускать повторно — шаги идемпотентны.

## Структура

```
patches/netbsd/        исправленные исходники NetBSD 11.1 (syssrc layout)
patches/steam/         патч steam.sh (отключение ложных проверок)
scripts/setup.sh       оркестратор
scripts/build-kmods.sh сборка и установка compat_linux{,32}.kmod
scripts/setup-emul.sh  сборка Debian-rootfs через debroot.py
scripts/debroot.py     загрузка/распаковка .deb с разрешением зависимостей
scripts/install-steam.sh  установка Steam bootstrap
scripts/start-steam.sh    запуск с нужным окружением и патчем steam.sh
scripts/timefix.c      LD_PRELOAD-шим для 32-битного time()
scripts/boot-setup.sh  монтирования и загрузка модулей при старте
scripts/tlsdebug.c     LD_PRELOAD-трассер pthread TLS (для отладки)
```

## Ограничения и предупреждения

- Скрипты меняют системные модули в `/stand` (с бэкапом `*.orig`) и
  создают `/emul/*`. Это экспериментальная машина, не продакшн.
- Патчи привязаны к NetBSD 11.1; для другой версии regenerated sysent
  может отличаться.
- Steam может занять 3–6 ГБ. В этой ВМ swap был ужат, а из свободного
  места создан отдельный FFS-раздел под `/emul/linux32/opt`
  (см. `docs/disk.md`).
- Anti-cheat, Proton, аппаратный OpenGL/Vulkan и большинство игр
  работать не будут.

## Лицензия

Код скриптов — MIT. Патчи NetBSD — под лицензией NetBSD (см. заголовки
файлов).
