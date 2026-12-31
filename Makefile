TARGET := $(shell uname -m)-apple-macosx13.0
BIN := .build/touchvault
SOURCES := $(wildcard Sources/*.swift)

$(BIN): $(SOURCES) Sources/Audit.h Makefile
	mkdir -p .build
	swiftc -target $(TARGET) -O -import-objc-header Sources/Audit.h $(SOURCES) -lbsm -o $@
	codesign -f -s - --options runtime --identifier io.github.jkrenge.touchvault $@

install: $(BIN)
	mkdir -p ~/.local/bin
	install -m 755 $(BIN) ~/.local/bin/touchvault

test: $(BIN)
	bash Tests/skill.sh
	TARGET=$(TARGET) bash Tests/smoke.sh

.PHONY: install test

.build/keychain-test: Tests/Keychain.swift Sources/Vault.swift Sources/Credential.swift Makefile
	mkdir -p .build
	swiftc -target $(TARGET) $(filter %.swift,$^) -o $@
	codesign -f -s - --options runtime $@

test-keychain: .build/keychain-test
	$<

test-touchid: .build/keychain-test
	$< --interactive

.PHONY: test-keychain test-touchid

package:
	bash scripts/package.sh

.PHONY: package

test-desktop:
	TARGET=$(TARGET) bash Tests/desktop.sh

.PHONY: test-desktop
