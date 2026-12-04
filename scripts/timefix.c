/*
 * 32-bit glibc time() workaround for NetBSD compat_linux32.
 *
 * NetBSD does not implement the i386 Linux time64 syscalls
 * (clock_gettime64 == 403).  glibc 2.36 falls back to the old
 * clock_gettime, but its 64-bit-time wrapper ends up returning
 * EOVERFLOW from time(), so C time() returns -1.  Steam/OpenSSL then
 * believe it is 1970 and reject every TLS certificate.
 *
 * LD_PRELOAD this object into 32-bit Linux processes.
 *
 * Build: cc -m32 -O2 -shared -fPIC -nostdlib -o timefix.so timefix.c
 */

typedef long time_t;

struct timeval {
	long tv_sec;
	long tv_usec;
};

extern int gettimeofday(struct timeval *, void *);

time_t
time(time_t *tloc)
{
	struct timeval tv;

	gettimeofday(&tv, (void *)0);
	if (tloc != 0)
		*tloc = tv.tv_sec;
	return tv.tv_sec;
}
