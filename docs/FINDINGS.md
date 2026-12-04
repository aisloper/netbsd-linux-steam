# Результаты отладки (декабрь 2026)

Ниже — что именно выяснено про запуск Steam в NetBSD 11.1/amd64 и где
именно клиент останавливается. Всё воспроизводимо на референсной ВМ.

## Как отлаживали

- `ktrace`/`kdump` по PID клиента (файл трассы держите на корневой ФС:
  `/tmp` — tmpfs, легко получить `ENOSPC` и пустой ktrace).
- Собственный `LD_PRELOAD`-трассер `scripts/tlsdebug.c` для 32-битного
  Linux: перехватывает `pthread_key_create`, `pthread_setspecific`,
  `pthread_key_delete`, `pthread_create`, печатает pid/tid/self и список
  загруженных libc/steamui.
- Проверка `ldd`/`dlopen` отдельных модулей (так найден, например,
  отсутствующий `libopenal.so.1` у `vgui2_s.so`).

## Что починили в ядре (см. `patches/netbsd`)

1. `statfs64` для i386: размер структуры и единицы блоков.
2. `CLOCK_BOOTTIME`/`MONOTONIC_RAW`/`COARSE` в `linux_to_native_clockid`.
3. `sendmsg`/`recvmsg` для linux32: конверсия 32-битных `msghdr`/iovec.
4. `epoll` (254/255/256/319/329) для linux32 через нативный NetBSD epoll.

После этого Steam:
- скачивает и устанавливает клиент (~500 МБ);
- запускает 32-битный клиент `ubuntu12_32/steam`;
- клиент доходит до `Steam logging initialized` и загружает ресурсы.

## Текущая точка отказа

Сразу после инициализации клиент пишет:

```
../tier0/threadtools.cpp (2526) : Assertion Failed: Permission denied
XOpenIM() failed, LANG = C.UTF-8
epoll_wait() failed: 9
../tier0/threadtools.cpp (3117) : Failed to set thread local value
CFrameFunctionMgr::~CFrameFunctionMgr: ... still registered
```

и завершается (иногда висит в `clock_nanosleep` до ~30 с).

### TLS

Трассер показал точную последовательность:

```
key_create -> 0 key=61
...
key_delete key=62 -> 0
key_delete key=61 -> 0
setspecific key=61 -> 22 (EINVAL)
```

`pthread_setspecific` в glibc возвращает `EINVAL`, если
`__pthread_keys[key].seq == 0`, то есть ключ удалён. В процессе ровно
одна копия libc (проверено через `dl_iterate_phdr`), ключ 61 создаётся и
затем удаляется, а позже Steam пытается его использовать. На «настоящем»
Linux эта же последовательность, вероятно, не возникает из-за другого
порядка инициализации/выгрузки модулей, но это надо проверять.

Кандидаты для дальнейшего копания:

- кто именно вызывает `pthread_key_delete` (вернуть адрес возврата в
  `tlsdebug.c`, сопоставить с загруженными модулями);
- не виноват ли `dlmopen()` (Steam грузит `steamui.so` через `dlmopen`),
  и не пересекаются ли таблицы ключей;
- `epoll_wait: EBADF` — проверить жизненный цикл epoll-fd в
  completion-port менеджере Steam (кто закрывает fd).

### waitid (исправлено)

Клиент в цикле делал `kill(pid,0)` + `waitid()` и получал `ENOSYS`
(в linux32 syscall 284 был `UNIMPL`), после чего писал
`threadtools.cpp (1357): Function not implemented`. `waitid` реализован в
патче (`linux32_misc.c`, syscall 284), теперь возвращает 0.

### Проверка версии ОС

Клиент читает `/proc/version`. В NetBSD procfs_linux он отдаёт

```
NetBSD version 11.1 (... ) NetBSD 11.1 (GENERIC)
```

Steam считает ОС неподдерживаемой и делает `exit(1)` (диалог
«no longer supported on your operating system version»). Обходной путь,
предусмотренный самим Steam: флаг **`-overrideminos`**.

С ним клиент идёт дальше, но падает с SIGSEGV:

```
#0  0xfb8b6d83: call *0x8(%edx)   (edx битый/NULL)
```

Адрес лежит в одной из UI-библиотек, загружаемых позже
(`vgui2_s.so`/`steamui.so`/`chromehtml.so`); webhelper так и не
запускается.

### Webhelper

Скрипт `ubuntu12_64/steamwebhelper.sh` в этой сборке вообще не
вызывается — клиент умирает раньше. Поэтому обход pressure-vessel
(подмена скрипта на прямой запуск `steamrt64/steamwebhelper`) проблему
не решает. Сохраняйте `ubuntu12_64/steamwebhelper.sh.orig`, если будете
экспериментировать.

### SteamRT3

Современный клиент (`steamrt64/steam`) требует user namespaces:

```
srt-client-container: Failed to set parent-death signal
bwrap: capget (for uid == 0) failed: Function not implemented
```

В NetBSD их нет, поэтому ветка по умолчанию нерабочая; sentinel-файл
`.steam-disable-steamrt64-client` переключает launcher на scout-клиент,
но он падает по причинам выше.

## Недостающие syscalls (не фатальные, но полезные)

В трассе встречаются `ENOSYS` на:

- `statx` (383), `clock_gettime64` (403), `faccessat2` (439),
  `getrandom` (355), `rseq` (386), `clone3` (435), `prctl` (172),
  `sigaltstack` (186).

glibc в основном умеет откатываться, но реализация `clone3` и time64
может убрать часть странностей (и ускорить работу). Это следующие
кандидаты на патчи в `compat_linux32`.

## Вывод

Полноценный Steam на NetBSD через compat_linux пока не запускается:
оставшиеся проблемы — не «мелочь в одном syscall», а комбинация
TLS/жизненного цикла модулей в 32-битном клиенте и отсутствия user
namespaces для современного SteamRT3. Наиболее практичный путь —
Linux-ВМ (qemu/nvmm) или Steam Link с другой машины.
