# php-embed

Prebuilt, thread-safe PHP for embedding in a Go or Rust server on [Laravel Cloud](https://cloud.laravel.com). Each release is one archive per PHP version:

- `lib/libphp.a` and every static library it needs, so the server binary needs only the system C and C++ runtimes (glibc, libstdc++), which every Ubuntu has
- `include/` (PHP's headers), `bin/php-config`
- `bin/php`, a matching CLI for Composer and other build steps
- `php-embed.env`, the compiler and linker flags
- `manifest.json` (version, extensions, build inputs) and `licenses/`

It's what the Laravel strangler-fig setup uses to run a Laravel PHP app inside a Laravel for Go app, but nothing in it is specific to Go: the smoke tests link every build into a Go program (through FrankenPHP) and into a Rust program (through PHP's embed API).

## What's built

| | |
| --- | --- |
| PHP | 8.4 and 8.5 ([`versions.txt`](versions.txt)). Upgrade an app to 8.4 first. 8.6 follows once APCu, msgpack, igbinary, phpredis, imagick and grpc release versions that compile against it. |
| Platform | Linux arm64, built on Ubuntu 24.04, which is what Laravel Cloud runs (AWS Graviton). Needs glibc 2.39 or later. |
| Extensions | Laravel Cloud's PHP runtime set, except `pspell`, `imap` and the SQL Server drivers ([`craft.yml`](craft.yml) says why). |
| Thread safety | ZTS, as a multi-threaded server needs. |

Nothing else is published: other platforms and extension sets are a fork away (see below).

## Using a build

Pin a release and its checksum in your build script:

```bash
PHP_EMBED=php-embed-8.5.13-linux-aarch64
PHP_EMBED_SHA256=68a0156364c9fde3ca416d3d96b17141145609c48d406534432f6cb6c43f35ec   # from the release notes or the .sha256 asset
PHP_EMBED_URL=${PHP_EMBED_URL:-https://github.com/laravel-recipes/php-embed/releases/download}

curl -fsSL -o /tmp/php.tgz "$PHP_EMBED_URL/php-8.5.13/$PHP_EMBED.tar.gz"
echo "$PHP_EMBED_SHA256  /tmp/php.tgz" | sha256sum -c -
tar -xzf /tmp/php.tgz -C .php --strip-components=1

export PHP_EMBED_ROOT=$PWD/.php
. .php/php-embed.env
export CGO_ENABLED=1 CGO_CFLAGS=$(eval echo "$PHP_EMBED_CFLAGS") CGO_LDFLAGS=$(eval echo "$PHP_EMBED_LDFLAGS")
go build -tags nowatcher,nomercure -o app .
```

For Rust, pass `PHP_EMBED_LDFLAGS` to rustc from `build.rs`, as [`smoke/rust/build.rs`](smoke/rust/build.rs) does.

Each release's provenance is attested by GitHub Actions: `gh attestation verify php.tgz --repo laravel-recipes/php-embed`.

## Releases

Tags are `php-<version>`, and `php-<version>-r2`, `-r3`... when the same PHP version is rebuilt because `craft.yml` or `build.sh` changed. A daily job checks php.net and builds new patch releases, including security releases, without anyone pushing anything. Every release names its inputs hash, which is how the job knows what's already built.

## Building your own

You need your own build when your app needs an extension that isn't here, or when you deploy somewhere other than Laravel Cloud.

1. Fork this repository and keep the fork public: apps download releases anonymously, and attestations on private repositories need GitHub Enterprise Cloud. GitHub disables Actions in a new fork, so enable them in the Actions tab, then enable the Build workflow so its daily schedule runs.
2. Edit [`craft.yml`](craft.yml): add or remove extensions (any [static-php-cli extension](https://static-php.dev/en/guide/extensions.html) that is thread-safe). The [`recipes/custom-php-embed-build`](https://github.com/laravel-recipes/php-embed/compare/main...recipes/custom-php-embed-build) branch adds `yaml` as an example. Edit [`versions.txt`](versions.txt) for other PHP versions; `8.6 -apcu` leaves an extension out of one version. For another platform, change `runs-on` in the workflow to a runner with the OS you deploy to, because the build links against that runner's glibc.
3. Push. Your fork's Actions build, smoke-test and release, and keep doing so for every new PHP patch release.
4. Point your app's build at your releases: `PHP_EMBED_URL=https://github.com/<you>/php-embed/releases/download`, plus the `PHP_EMBED_TAG` and `PHP_EMBED_SHA256` of the release.

To build locally instead, on the OS you deploy to: `./build.sh 8.5`, then `smoke/run.sh dist/php-embed-*.tar.gz` (needs Go and Rust). `EXTENSIONS=ctype,mbstring,opcache ./build.sh 8.5` replaces the whole extension list, which is only good for a quick test: Laravel won't boot without extensions such as `filter`. A full build takes about 45 minutes on GitHub's 4-core arm64 runners, mostly grpc, imagick and their libraries.

Builds use [static-php-cli](https://github.com/crazywhalecc/static-php-cli), pinned in `build.sh`, which builds PHP and each library from source.

## License

The build scripts are MIT. Each archive's `licenses/` holds the licenses of PHP and the libraries built into it.
