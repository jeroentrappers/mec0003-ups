PREFIX ?= /usr/local
CFLAGS ?= -O2 -Wall

libmec0003-pace.so: mec0003-pace.c
	$(CC) $(CFLAGS) -shared -fPIC -o $@ $< -ldl

install: libmec0003-pace.so
	install -D -m 0644 libmec0003-pace.so $(DESTDIR)$(PREFIX)/lib/nut/libmec0003-pace.so
	install -D -m 0644 nut-driver-pace.conf $(DESTDIR)/etc/systemd/system/nut-driver@.service.d/mec0003-pace.conf

clean:
	rm -f libmec0003-pace.so

.PHONY: install clean
