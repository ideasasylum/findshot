PREFIX ?= /usr/local

.PHONY: build test app install-cli clean

build:
	swift build

test:
	swift test

app:
	./scripts/bundle-app.sh

install-cli:
	swift build -c release --product findshot
	install -m 755 "$$(swift build -c release --show-bin-path)/findshot" "$(PREFIX)/bin/findshot"

clean:
	rm -rf .build build
