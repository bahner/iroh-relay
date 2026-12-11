# iroh-relay Debian packaging

Builds a Debian package of the upstream [`iroh-relay`][crate] server from
crates.io. The upstream version is pinned in the `Makefile` together with the
sha256 of the crates.io tarball.

The `Makefile` downloads and verifies the crate tarball and builds the crate's
own `iroh-relay` binary with the `server` feature. No wrapper crate is used:
Cargo cannot build a binary target of a dependency, and copying the upstream
CLI into a wrapper would just duplicate upstream code.

[crate]: https://crates.io/crates/iroh-relay

## Layout

```
.
├── Makefile                     build, test and package targets
├── debian/                      Debian control files and maintainer scripts
├── packaging/
│   ├── config/relay.toml        default configuration
│   └── systemd/iroh-relay.service
└── .github/workflows/ci.yml     checks, package artifact and tagged releases
```

## Requirements

- Debian or Ubuntu with `dpkg-deb`, `dpkg-shlibdeps`, `strip`, `curl` and
  `python3`
- Rust 1.91 (pinned in `rust-toolchain.toml`) with `rustfmt` and `clippy`
- `cargo-audit`
- Optional: `shellcheck` and `lintian`

## Usage

```sh
make test    # cargo fmt, clippy, cargo audit, config and maintainer-script checks
make deb     # builds dist/iroh-relay_1.7.0-2_<arch>.deb
```

Install and enable:

```sh
sudo apt install ./dist/iroh-relay_1.7.0-2_amd64.deb
sudo systemctl enable --now iroh-relay.service
sudoedit /etc/iroh/relay.toml
sudo systemctl restart iroh-relay.service
```

The service is installed but not enabled or started automatically. The
default configuration listens on port 80 without TLS; configure the `[tls]`
section before exposing the relay to the internet.

Package contents:

- `/usr/bin/iroh-relay`
- `/usr/lib/systemd/system/iroh-relay.service`
- `/etc/iroh/relay.toml` (conffile)
- `/usr/share/doc/iroh-relay/`

## Updating the upstream version

```sh
make latest
```

prints the newest version and checksum from crates.io. Set `VERSION` and
`SRC_SHA256` in the `Makefile` (or pass them on the command line), then build:

```sh
make deb VERSION=1.8.0 SRC_SHA256=<checksum>
```

## Notes

- The package version is upstream version plus a Debian revision
  (`1.7.0-2`). Bump `DEB_REVISION` for packaging-only changes.
- Build on the oldest Debian release you intend to support. `dpkg-shlibdeps`
  records the libc requirement of the build host in the package metadata.
- The CI pipeline runs `make test` and `make deb`, checks the package with
  `lintian`, and uploads the `.deb` as an artifact. Pushing a `v*` tag also
  attaches the package to a GitHub release.

## License

This project is licensed under either of

- Apache License, Version 2.0 ([LICENSE-APACHE](LICENSE-APACHE))
- MIT license ([LICENSE-MIT](LICENSE-MIT))

at your option. This is the same license as upstream iroh.

The packaged upstream `iroh-relay` source is Copyright 2025 N0, INC.
