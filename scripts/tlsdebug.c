/*
 * LD_PRELOAD tracer for 32-bit Linux (i386) processes under
 * NetBSD compat_linux32.  Logs pthread TLS key creation and
 * setspecific failures to stderr.
 *
 * Build: cc -m32 -O2 -shared -fPIC -nostdlib -o tlsdebug.so tlsdebug.c
 */

typedef unsigned int pthread_key_t;
typedef unsigned int size_t_u;

extern void *dlsym(void *, const char *);
extern int dprintf(int, const char *, ...);
extern int *__errno_location(void);
extern void *pthread_self(void);
extern char *strstr(const char *, const char *);

struct dl_phdr_info_min {
	unsigned int dlpi_addr;
	const char *dlpi_name;
};
extern int dl_iterate_phdr(int (*)(struct dl_phdr_info_min *, unsigned int,
    void *), void *);

static int
dump_cb(struct dl_phdr_info_min *info, unsigned int sz, void *data)
{
	const char *n = info->dlpi_name;

	(void)sz; (void)data;
	if (n != 0 && (strstr(n, "libc.so") != 0 || strstr(n, "libpthread") != 0 ||
	    strstr(n, "steamui") != 0))
		dprintf(2, "[tlsdbg] loaded %08x %s\n", info->dlpi_addr, n);
	return 0;
}

static int all_cb(struct dl_phdr_info_min *, unsigned int, void *);
static void
dump_libs(void)
{
	dl_iterate_phdr(all_cb, 0);
}
extern int gettid(void);
extern int getpid(void);

#define RTLD_NEXT ((void *)-1)

typedef int (*key_create_fn)(pthread_key_t *, void (*)(void *));
typedef int (*setspecific_fn)(pthread_key_t, const void *);
typedef int (*getspecific_fn)(pthread_key_t);
typedef int (*create_fn)(unsigned *, const void *, void *(*)(void *), void *);

int
pthread_key_create(pthread_key_t *key, void (*destructor)(void *))
{
	static key_create_fn real;
	int r;

	if (real == 0)
		real = (key_create_fn)dlsym(RTLD_NEXT, "pthread_key_create");
	r = real(key, destructor);
	dprintf(2, "[tlsdbg] pid=%d key_create -> %d key=%u\n", getpid(), r, *key);
	return r;
}

int
pthread_setspecific(pthread_key_t key, const void *value)
{
	static setspecific_fn real;
	int r;

	if (real == 0)
		real = (setspecific_fn)dlsym(RTLD_NEXT, "pthread_setspecific");
	r = real(key, value);
	if (r != 0)
		dprintf(2, "[tlsdbg] pid=%d tid=%d setspecific key=%u value=%p -> %d errno=%d self=%p\n",
		    getpid(), gettid(), key, value, r,
		    __errno_location() ? *__errno_location() : -1, pthread_self());
		dump_libs();
	return r;
}

void *
pthread_getspecific(pthread_key_t key)
{
	static void *(*real)(pthread_key_t);
	void *r;

	if (real == 0)
		real = (void *(*)(pthread_key_t))dlsym(RTLD_NEXT, "pthread_getspecific");
	r = real(key);
	return r;
}

int
pthread_create(unsigned *thread, const void *attr, void *(*start)(void *),
    void *arg)
{
	static create_fn real;
	int r;

	if (real == 0)
		real = (create_fn)dlsym(RTLD_NEXT, "pthread_create");
	r = real(thread, attr, start, arg);
	if (r != 0)
		dprintf(2, "[tlsdbg] pthread_create -> %d\n", r);
	return r;
}

int
__pthread_key_create(pthread_key_t *key, void (*destructor)(void *))
{
	static key_create_fn real;
	int r;

	if (real == 0)
		real = (key_create_fn)dlsym(RTLD_NEXT, "__pthread_key_create");
	r = real(key, destructor);
	dprintf(2, "[tlsdbg] __key_create -> %d key=%u\n", r, *key);
	return r;
}

int
__pthread_setspecific(pthread_key_t key, const void *value)
{
	static setspecific_fn real;
	int r;

	if (real == 0)
		real = (setspecific_fn)dlsym(RTLD_NEXT, "__pthread_setspecific");
	r = real(key, value);
	if (r != 0)
		dprintf(2, "[tlsdbg] __setspecific key=%u -> %d\n", key, r);
	return r;
}

int
pthread_key_delete(pthread_key_t key)
{
	static int (*real)(pthread_key_t);
	int r;

	if (real == 0)
		real = (int (*)(pthread_key_t))dlsym(RTLD_NEXT,
		    "pthread_key_delete");
	r = real(key);
	dprintf(2, "[tlsdbg] pid=%d key_delete key=%u -> %d\n",
	    getpid(), key, r);
	return r;
}

static int
all_cb(struct dl_phdr_info_min *info, unsigned int sz, void *data)
{
	(void)sz; (void)data;
	dprintf(2, "[tlsdbg] BASE %08x %s\n", info->dlpi_addr,
	    info->dlpi_name != 0 ? info->dlpi_name : "(main)");
	return 0;
}

__attribute__((constructor))
static void
dump_all_libs(void)
{
	dl_iterate_phdr(all_cb, 0);
}

extern unsigned int alarm(unsigned int);
extern void (*signal(int, void (*)(int)))(int);

static void
alarm_handler(int sig)
{
	(void)sig;
	dprintf(2, "[tlsdbg] === snapshot ===\n");
	dump_libs();
	alarm(1);
}

__attribute__((constructor))
static void
start_snapshots(void)
{
	signal(14 /* SIGALRM */, alarm_handler);
	alarm(1);
}
