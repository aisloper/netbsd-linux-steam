# Disk space notes

Steam needs several gigabytes.  On the reference VM the virtual disk was
20 GB, but NetBSD was installed with:

```
GPT 1: FFS   start 64      size 22581248   (~11.5 GB)
GPT 2: swap  start 22581312 size 19359744   (~9.9 GB)
```

Swap was absurdly large for a 9.4 GB RAM VM, so ~10 GB sat unused.  We
shrank swap to 2 GB and created a third partition for Steam, then mounted
it at `/emul/linux32/opt`.

**This is optional.**  If you already have enough space on `/`, skip it.

## Procedure (single-user, nothing mounted rw)

Boot the bootloader menu (`Space` to stop the countdown, then `2` for
single user), press Enter at the shell prompt, then:

```sh
mount -u /
swapctl -d /dev/dk1            # may fail in single user; harmless
gpt resize -i 2 -s 4194304 wd0 # shrink swap to 2 GiB (start unchanged)
gpt add -i 3 -b 26775616 -s 15165440 -t ffs wd0
gpt show wd0
reboot
```

After reboot:

```sh
newfs /dev/rdk2
mkdir -p /mnt/new
mount /dev/dk2 /mnt/new
mv /emul/linux32/opt/steam /mnt/new/
mv /emul/linux32/opt/steamcmd /mnt/new/ 2>/dev/null
mv /emul/linux32/opt/timefix*.so /mnt/new/ 2>/dev/null
sync
umount /mnt/new
mount /dev/dk2 /emul/linux32/opt
echo "/dev/dk2 /emul/linux32/opt ffs rw 0 0" >> /etc/fstab
```

Adjust the sector numbers if your layout differs (`gpt show wd0`).

## Recovery

- The original kernel modules are saved as `compat_linux*.kmod.orig`
  next to the rebuilt ones in `/stand/$(uname -m)/$(uname -r)/modules/`.
- If the GPT edit goes wrong, `gpt backup`/`gpt restore` from a rescue
  shell is the safest route.  Do not touch partition 1 (root) start LBA.
