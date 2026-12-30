BIN := .build/touchvault
SOURCES := $(wildcard Sources/*.swift)

$(BIN): $(SOURCES)
	mkdir -p .build
	swiftc -O $(SOURCES) -o $@
	codesign -f -s - --options runtime --identifier io.github.jkrenge.touchvault $@

install: $(BIN)
	mkdir -p ~/.local/bin
	install -m 755 $(BIN) ~/.local/bin/touchvault

test: $(BIN)
	bash Tests/smoke.sh

.PHONY: install test

.build/keychain-test: Tests/Keychain.swift Sources/Vault.swift
	mkdir -p .build
	swiftc $^ -o $@
	codesign -f -s - --options runtime $@

test-keychain: .build/keychain-test
	$<

test-touchid: .build/keychain-test
	$< --interactive

.PHONY: test-keychain test-touchid
