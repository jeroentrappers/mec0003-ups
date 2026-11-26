/*
 * LD_PRELOAD shim that makes NUT's nutdrv_qx (krauler subdriver) work
 * reliably with the MEC0003 USB bridge (USB 0001:0000).
 *
 * It wraps libusb_control_transfer() and, for that device only:
 *
 *  1. Enforces a minimum gap between control transfers (default 500 ms,
 *     MEC0003_GAP_MS overrides). A request that arrives while the bridge is
 *     still talking to the UPS can lock the bridge up until it is replugged,
 *     and nutdrv_qx sends several requests back to back during start-up.
 *
 *  2. Limits wLength of string-descriptor requests to 0x66. The bridge only
 *     refreshes its data from the UPS when asked with that length (which is
 *     what the vendor software uses); NUT asks with 510 bytes and would get
 *     the same cached reply forever.
 *
 * MEC0003_DEBUG=1 logs every request to stderr.
 *
 * Build: gcc -O2 -shared -fPIC -o libmec0003-pace.so mec0003-pace.c -ldl
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <libusb-1.0/libusb.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

#define MEC_VID 0x0001
#define MEC_PID 0x0000
#define MEC_STRING_LEN 0x66

typedef int (*ctrl_fn)(libusb_device_handle *, uint8_t, uint8_t, uint16_t,
                       uint16_t, unsigned char *, uint16_t, unsigned int);
typedef libusb_device *(*getdev_fn)(libusb_device_handle *);
typedef int (*getdesc_fn)(libusb_device *, struct libusb_device_descriptor *);

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static struct timespec last;
static long gap_ns = -1;
static int debug;

static long ts_diff_ns(const struct timespec *a, const struct timespec *b)
{
	return (a->tv_sec - b->tv_sec) * 1000000000L + (a->tv_nsec - b->tv_nsec);
}

static int is_mec0003(libusb_device_handle *h)
{
	static getdev_fn get_device;
	static getdesc_fn get_desc;
	struct libusb_device_descriptor dd;
	libusb_device *dev;

	if (!get_device)
		get_device = (getdev_fn)dlsym(RTLD_DEFAULT, "libusb_get_device");
	if (!get_desc)
		get_desc = (getdesc_fn)dlsym(RTLD_DEFAULT, "libusb_get_device_descriptor");
	if (!h || !get_device || !get_desc)
		return 0;
	dev = get_device(h);
	if (!dev || get_desc(dev, &dd) != 0)
		return 0;
	return dd.idVendor == MEC_VID && dd.idProduct == MEC_PID;
}

int libusb_control_transfer(libusb_device_handle *h, uint8_t bmRequestType,
                            uint8_t bRequest, uint16_t wValue, uint16_t wIndex,
                            unsigned char *data, uint16_t wLength,
                            unsigned int timeout)
{
	static ctrl_fn real;
	struct timespec now;
	uint16_t len = wLength;
	int ret;

	if (!real)
		real = (ctrl_fn)dlsym(RTLD_NEXT, "libusb_control_transfer");

	if (!is_mec0003(h))
		return real(h, bmRequestType, bRequest, wValue, wIndex, data, wLength, timeout);

	pthread_mutex_lock(&lock);
	if (gap_ns < 0) {
		const char *e = getenv("MEC0003_GAP_MS");
		gap_ns = (e ? atol(e) : 500) * 1000000L;
		debug = getenv("MEC0003_DEBUG") != NULL;
	}

	/* GET_DESCRIPTOR(STRING, index != 0) */
	if (bmRequestType == 0x80 && bRequest == LIBUSB_REQUEST_GET_DESCRIPTOR &&
	    (wValue >> 8) == LIBUSB_DT_STRING && (wValue & 0xff) != 0 &&
	    len > MEC_STRING_LEN)
		len = MEC_STRING_LEN;

	clock_gettime(CLOCK_MONOTONIC, &now);
	if (last.tv_sec || last.tv_nsec) {
		long wait = gap_ns - ts_diff_ns(&now, &last);
		if (wait > 0) {
			struct timespec d = { wait / 1000000000L, wait % 1000000000L };
			nanosleep(&d, NULL);
		}
	}
	ret = real(h, bmRequestType, bRequest, wValue, wIndex, data, len, timeout);
	clock_gettime(CLOCK_MONOTONIC, &last);
	pthread_mutex_unlock(&lock);

	if (debug)
		fprintf(stderr, "mec0003: req %02x/%02x wValue=%04x wLength=%u->%u ret=%d\n",
		        bmRequestType, bRequest, wValue, wLength, len, ret);
	return ret;
}
