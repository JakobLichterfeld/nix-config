PREFIX ?= /usr/local

OBJCFLAGS = -fobjc-arc -O2 -Wall -Wextra -Isrc
LDLIBS = -framework Foundation

# Everything except the entry point, so the tests link the same code as the executable
library = src/SECoreServicesStore.m src/SEError.m src/SEPaths.m src/SESync.m
headers = $(wildcard src/*.h)

spotlight-exclude: src/main.m $(library) $(headers)
	$(CC) $(OBJCFLAGS) src/main.m $(library) $(LDLIBS) -o $@

run-tests: tests/Tests.m $(library) $(headers)
	$(CC) $(OBJCFLAGS) tests/Tests.m $(library) $(LDLIBS) -o $@

# The tests use an in-memory list and temporary directories, never the live Search Privacy list
.PHONY: check
check: run-tests
	./run-tests

.PHONY: install
install: spotlight-exclude
	mkdir -p $(DESTDIR)$(PREFIX)/bin
	install -m 755 spotlight-exclude $(DESTDIR)$(PREFIX)/bin/spotlight-exclude
