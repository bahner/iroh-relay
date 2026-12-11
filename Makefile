# Build a Debian package for the upstream iroh-relay server.
#
# The source is the published crate tarball from crates.io, pinned by version
# and sha256. Cargo builds the crate's own `iroh-relay` binary; no wrapper
# crate is needed (Cargo cannot build a dependency's binary from a wrapper).

NAME         := iroh-relay
VERSION      ?= 1.7.0
DEB_REVISION ?= 2
DEB_VERSION  := $(VERSION)-$(DEB_REVISION)
ARCH         ?= $(shell dpkg --print-architecture)

CRATE_URL    := https://crates.io/api/v1/crates/iroh-relay/$(VERSION)/download
USER_AGENT   := iroh-relay-debian-packaging
SRC_SHA256   ?= 36c6094088fb626a7019c419a4fff6ee53d99aeab06146d3df173ec2c5e962aa

MAINTAINER   ?= $(shell git config user.name 2>/dev/null || echo "Iroh Relay Packagers") <$(shell git config user.email 2>/dev/null || echo "iroh-relay@localhost")>

BUILD_DIR    := build
DIST_DIR     := dist
SRC_ARCHIVE  := $(BUILD_DIR)/$(NAME)-$(VERSION).crate
SRC_DIR      := $(BUILD_DIR)/$(NAME)-$(VERSION)
SRC_STAMP    := $(SRC_DIR)/.extracted
BIN          := $(BUILD_DIR)/$(NAME)

PKGROOT      := $(BUILD_DIR)/pkgroot
DEBIAN_DIR   := $(PKGROOT)/DEBIAN
DOC_DIR      := $(PKGROOT)/usr/share/doc/$(NAME)
DEB          := $(DIST_DIR)/$(NAME)_$(DEB_VERSION)_$(ARCH).deb

CARGO        ?= cargo
CARGO_FLAGS  ?= --locked --release --features server

SOURCE_DATE_EPOCH ?= $(shell git log -1 --format=%ct 2>/dev/null || date +%s)
export SOURCE_DATE_EPOCH

.PHONY: all help fetch verify-source build test fmt lint audit shellcheck check-config stage deb clean distclean latest

all: deb

help:
	@printf '%s\n' \
	  'Targets:' \
	  '  make test     Run fmt, clippy, cargo audit and packaging checks' \
	  '  make deb      Build $(DEB)' \
	  '  make build    Build the upstream binary' \
	  '  make latest   Show the newest iroh-relay version and sha256 on crates.io' \
	  '  make clean    Remove build/ and dist/' \
	  '' \
	  'Overridable variables: VERSION, DEB_REVISION, ARCH, MAINTAINER, SRC_SHA256'

latest:
	@curl -fsSL -A '$(USER_AGENT)' https://crates.io/api/v1/crates/iroh-relay | \
	  python3 -c 'import json, sys; v = json.load(sys.stdin)["versions"][0]; print("VERSION=" + v["num"]); print("SRC_SHA256=" + v["checksum"])'

fetch: $(SRC_STAMP)

verify-source: $(SRC_ARCHIVE)
	@echo '$(SRC_SHA256)  $(SRC_ARCHIVE)' | sha256sum -c -

$(SRC_ARCHIVE):
	@mkdir -p $(BUILD_DIR)
	curl -fsSL -A '$(USER_AGENT)' --retry 3 -o '$@.tmp' '$(CRATE_URL)'
	echo '$(SRC_SHA256)  $@.tmp' | sha256sum -c -
	mv '$@.tmp' '$@'

$(SRC_STAMP): $(SRC_ARCHIVE)
	@mkdir -p $(SRC_DIR)
	tar -xzf '$<' -C $(BUILD_DIR)
	@test -f '$(SRC_DIR)/Cargo.toml' || { echo 'unexpected crate layout' >&2; exit 1; }
	@touch '$@'

build: $(BIN)

$(BIN): verify-source $(SRC_STAMP)
	cd $(SRC_DIR) && $(CARGO) build $(CARGO_FLAGS)
	install -Dm0755 '$(SRC_DIR)/target/release/$(NAME)' '$@'

fmt: verify-source $(SRC_STAMP)
	cd $(SRC_DIR) && $(CARGO) fmt --all -- --check

lint: verify-source $(SRC_STAMP)
	cd $(SRC_DIR) && $(CARGO) clippy $(CARGO_FLAGS) --all-targets -- -D warnings

audit: verify-source $(SRC_STAMP)
	cd $(SRC_DIR) && $(CARGO) audit

shellcheck:
	@if command -v shellcheck >/dev/null 2>&1; then \
	  shellcheck debian/postinst debian/prerm; \
	else \
	  echo 'shellcheck not installed; skipping'; \
	fi

check-config:
	python3 -c 'import sys, tomllib; tomllib.load(open(sys.argv[1], "rb"))' packaging/config/relay.toml

test: fmt lint audit shellcheck check-config

stage: build
	rm -rf '$(PKGROOT)'
	install -Dm0755 '$(BIN)' '$(PKGROOT)/usr/bin/$(NAME)'
	strip --strip-unneeded '$(PKGROOT)/usr/bin/$(NAME)'
	install -Dm0644 packaging/systemd/iroh-relay.service '$(PKGROOT)/usr/lib/systemd/system/iroh-relay.service'
	install -Dm0644 packaging/config/relay.toml '$(PKGROOT)/etc/iroh/relay.toml'
	install -Dm0644 debian/copyright '$(DOC_DIR)/copyright'
	install -Dm0644 '$(SRC_DIR)/LICENSE-BSD3' '$(DOC_DIR)/LICENSE-BSD3'
	install -Dm0644 LICENSE-MIT '$(DOC_DIR)/LICENSE-MIT'
	install -Dm0644 LICENSE-APACHE '$(DOC_DIR)/LICENSE-APACHE'
	install -Dm0755 debian/postinst '$(DEBIAN_DIR)/postinst'
	install -Dm0755 debian/prerm '$(DEBIAN_DIR)/prerm'
	printf '%s\n' /etc/iroh/relay.toml > '$(DEBIAN_DIR)/conffiles'
	{ \
	  echo '$(NAME) ($(DEB_VERSION)) unstable; urgency=medium'; \
	  echo; \
	  echo '  * Package iroh-relay $(VERSION) from crates.io.'; \
	  echo; \
	  echo " -- $(MAINTAINER)  $$(date -u -R -d @$(SOURCE_DATE_EPOCH))"; \
	} | gzip -9n > '$(DOC_DIR)/changelog.Debian.gz'
	chmod 0644 '$(DOC_DIR)/changelog.Debian.gz'
	@shlibs=$$(dpkg-shlibdeps -O '$(PKGROOT)/usr/bin/$(NAME)' 2>/dev/null | sed -n 's/^shlibs:Depends=//p'); \
	if [ -z "$$shlibs" ]; then \
	  echo 'warning: dpkg-shlibdeps failed, using libc6, libgcc-s1' >&2; \
	  shlibs='libc6, libgcc-s1'; \
	fi; \
	installed_size=$$(du -sk --exclude=DEBIAN '$(PKGROOT)' | cut -f1); \
	sed -n '/^Package:/,$$p' debian/control | sed \
	  -e 's|@PACKAGE@|$(NAME)|g' \
	  -e 's|@VERSION@|$(DEB_VERSION)|g' \
	  -e 's|@ARCH@|$(ARCH)|g' \
	  -e 's|@MAINTAINER@|$(MAINTAINER)|g' \
	  -e "s|@SHLIBS@|$$shlibs|g" \
	  -e "s|@INSTALLED_SIZE@|$$installed_size|g" \
	  > '$(DEBIAN_DIR)/control'
	chmod 0644 '$(DEBIAN_DIR)/control'

deb: stage
	@mkdir -p '$(DIST_DIR)'
	dpkg-deb --build --root-owner-group '$(PKGROOT)' '$(DEB)'
	@echo "Built $(DEB)"

clean:
	rm -rf '$(BUILD_DIR)' '$(DIST_DIR)'

distclean: clean
