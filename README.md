# ci-cd-functions

Ready-to-use [mise](https://mise.jdx.dev) tasks, grouped into **stacks**, that behave the same locally and in any CI.

Tasks **check** that the tools they need are present (and recent enough), but **never install** them. Each stack also has a Docker image holding its tools and tasks, and a **golden** image holds every stack.

> Status: POC. Two stacks (`jvm`, `node`), one task each (`maven:build`, `npm:build`).

## Stacks

| Stack | Tasks | Checked tools | Image tools |
|---|---|---|---|
| `jvm` | `maven:build` | java >= 17, mvn >= 3.9.0 (`./mvnw` as a fallback) | temurin 25, maven 3.10 |
| `node` | `npm:build` | node >= 22, npm >= 10 | node 24 (with its npm) |

A stack is the unit you include; a task's prefix is the tool it drives (`maven:`, `npm:`).

## Usage in a project

```toml
# project mise.toml
min_version = "2026.7.7"

[settings]
experimental = true            # git includes are experimental

[task_config]
includes = [
  "mise-tasks",                # includes replaces the default folders
  "git::https://github.com/nzuguem/ci-cd-functions.git//stacks/jvm?ref=main",
  "git::https://github.com/nzuguem/ci-cd-functions.git//stacks/node?ref=main",
]
```

```sh
mise run maven:build                                  # mvn -B package
mise run maven:build --goals "clean verify" -P ci
mise run maven:build --skip-tests --dry-run
mise run npm:build                                    # npm install (npm ci in CI) + npm run build
mise run npm:build --script test --dir frontend
```

Always pin a **tag or SHA**, never a branch. A full example is in [`examples/consumer`](examples/consumer).

### `maven:build`

| Flag | Default | Effect |
|---|---|---|
| `-f, --file <pom>` | `pom.xml` | `--file` passed to Maven |
| `-g, --goals <goals>` | `package` | Space-separated goals/phases |
| `-P, --profiles <list>` | | `--activate-profiles` |
| `--skip-tests` | | `-DskipTests` |
| `--maven-opts-append <opts>` | | Appended to `MAVEN_OPTS` (JVM options, e.g. `-Xmx2g`) |
| `--maven-args-append <args>` | | Appended to `MAVEN_ARGS` (Maven arguments, e.g. `-T 1C`) |
| `--ca-certs <paths>` | `$CICDFN_CA_CERTS` | CA certificate files or folders to trust (see below) |
| `--dry-run` | | Print the command only |

Maven always runs with `--batch-mode --no-transfer-progress`. The installed `mvn` (>= 3.9) is used first; the project's `./mvnw` is only used when `mvn` is missing or too old. So in the images, or behind a proxy the wrapper can't go through, nothing is downloaded. The trade-off: the Maven version pinned by the wrapper is ignored when a recent enough `mvn` is installed.

Values starting with `-` must be given with `=`, otherwise mise reads them as another flag: `--maven-args-append='-T 1C'`, `--maven-opts-append=-Xmx2g`.

The `-append` flags add to the `MAVEN_OPTS` / `MAVEN_ARGS` already set by the caller or the CI; they never replace them. Their values are not printed, since they often carry secrets. `MAVEN_ARGS` is only read by Maven 3.9 or later (watch out for a `./mvnw` pinned to an older version).

#### Trusting your own CA certificates

Behind a corporate proxy, or with an internal Nexus/Artifactory, Maven needs the company's CA, otherwise it fails with `PKIX path building failed`. Give the CAs with `--ca-certs` or `CICDFN_CA_CERTS`: files or folders (`*.crt`, `*.pem`, `*.cer` in a folder), space-separated, PEM (bundles included) or DER.

The task copies the `cacerts` of the JDK in use to a temporary file (in `RUNNER_TEMP` or `TMPDIR`), imports each certificate into it with `keytool`, and points Maven to it through `MAVEN_OPTS` (`-Djavax.net.ssl.trustStore=...`). The JDK itself is never modified, and the copy is deleted when the task ends.

```yaml
# GitLab CI: CORP_CA is a "File" variable holding the PEM bundle
build:
  image: ghcr.io/nzuguem/ci-cd-functions/jvm:latest
  variables:
    CICDFN_CA_CERTS: $CORP_CA
  script:
    - mise run maven:build
```

Limits:
- JVMs **forked** by Maven (surefire/failsafe tests) don't inherit `MAVEN_OPTS`. If your tests make HTTPS calls, pass the trustStore to them through `argLine`.
- `./mvnw` downloads Maven with `curl`/`wget` when they are available, and those use the system CAs, not this truststore.

### `npm:build`

| Flag | Default | Effect |
|---|---|---|
| `-C, --dir <dir>` | `.` | Folder holding the `package.json` |
| `-s, --script <name>` | `build` | Script run with `npm run` |
| `--install <mode>` | `auto` | `auto`, `ci`, `install` or `skip` |
| `--install-args-append <opts>` | | Appended to `npm ci` / `npm install` (e.g. `--legacy-peer-deps`) |
| `--script-args <args>` | | Passed to the script after `--` (`npm run build -- <args>`) |
| `--ca-certs <paths>` | `$CICDFN_CA_CERTS` | CA certificate files or folders to trust (see below) |
| `--dry-run` | | Print the commands only |

With `--install auto`, the task runs `npm ci` in CI (`CI=true`, set by GitHub Actions and GitLab CI) and `npm install` otherwise. `npm ci` needs a committed lockfile (`package-lock.json` or `npm-shrinkwrap.json`): without one, the task fails with code 2 before running anything. Locally the lockfile is optional, and `npm install` creates or updates it. Both run with `--no-audit --no-fund`.

```sh
mise run npm:build --install-args-append='--legacy-peer-deps --prefer-offline'
mise run npm:build --script-args='--mode production'     # npm run build -- --mode production
```

As with Maven, values starting with `-` must be given with `=`. They are split on spaces (no quoting inside a value), and, unlike the Maven `-append` flags, they are **printed** with the command: give secrets (registry tokens...) through `.npmrc` or `NPM_CONFIG_*` variables, never through these flags. `--install-args-append` is ignored with `--install skip`.

`--ca-certs` / `CICDFN_CA_CERTS` take the same files and folders as for Maven (PEM, bundles included, or DER). They are gathered in a temporary PEM bundle (in `RUNNER_TEMP` or `TMPDIR`, deleted when the task ends) passed to node, and so to npm, through `NODE_EXTRA_CA_CERTS`. A `NODE_EXTRA_CA_CERTS` already set by the caller is kept in the bundle.

## Images

| Image | Content |
|---|---|
| `ghcr.io/nzuguem/ci-cd-functions/<stack>` | mise + tools + tasks of one stack (e.g. `jvm`) |
| `ghcr.io/nzuguem/ci-cd-functions/golden` | mise + tools + tasks of **every** stack |

All images are built from the same [`images/Dockerfile`](images/Dockerfile); the `STACKS` build arg picks the stacks (`jvm`, `node`, `"jvm node"`, or `all` for golden). Only the selected stacks are copied in. Tools are installed by mise **at build time** (versions in `images/<stack>/mise.toml`), and installing at run time is disabled.

The [`images` workflow](.github/workflows/images.yml) builds every image on each push to `main`: one per stack folder, plus golden. It checks each image with `images/verify.sh`, then pushes it for `linux/amd64` and `linux/arm64`. It can also be started by hand. Tag: `latest` only, for now.

```yaml
# GitHub Actions
jobs:
  build:
    runs-on: ubuntu-latest
    container: ghcr.io/nzuguem/ci-cd-functions/jvm:latest
    steps:
      - uses: actions/checkout@v4
      - run: mise run maven:build
```

The tasks are loaded from the image's system config (`/etc/mise/config.toml`), so the project needs no include. If the project's `mise.toml` has its own `task_config.includes`, those override the image's: run with `MISE_IGNORED_CONFIG_PATHS="$PWD/mise.toml"` to use only the image's tasks.

The images work with a non-root user (the mise cache goes to `/tmp`). They also contain `git`.

## Task conventions

- **Exit codes**: `0` success, `1` error from the called tool, `2` invalid argument, `3` tool missing or too old.
- **Environment**: `CICDFN_DRY_RUN=true` is equivalent to `--dry-run`.
- **Shell namespace**: every function and variable of the library is prefixed with `cicdfn_` / `CICDFN_`.
- **Portability**: bash >= 3.2 (macOS), LF line endings. Tasks run in the directory `mise run` was started from.
- **Console output** (stderr), colored by level:

  | Function | Color | Example |
  |---|---|---|
  | `cicdfn_log_info` | blue `[cicdfn]` prefix | `[cicdfn] building pom.xml with mvn` |
  | `cicdfn_run` (command) | dimmed | `+ mvn --batch-mode ... package` |
  | `cicdfn_log_success` | green | `[cicdfn] OK maven:build finished` |
  | `cicdfn_log_warn` | yellow | `[cicdfn] WARN unable to read the mvn version` |
  | `cicdfn_log_error` | red | `[cicdfn] ERROR java >= 17 is required ...` |

  Colors are on when stderr is a terminal or `CI=true` (GitHub Actions, GitLab CI), and off when `NO_COLOR` is set. `FORCE_COLOR` forces them on; `CICDFN_COLOR=always|never` overrides everything.
- On GitHub Actions, warnings and errors are emitted as `::warning::` / `::error::` annotations (uncolored, GitHub renders them).

## Layout

```
lib/common.sh               shared helpers (cicdfn_log_*, cicdfn_run, cicdfn_require_tool, cicdfn_ca_files)
lib/<stack>.sh              helpers of one stack (jvm.sh: truststore, node.sh: CA bundle)
stacks/<stack>/<ns>/<task>  executable task files -> <ns>:<task>
images/Dockerfile           single Dockerfile for stack and golden images
images/<stack>/             everything about one domain's image:
  mise.toml                   tools installed in the image (mise [tools])
  <element>.smoke.sh          one smoke test per element (e.g. java, maven)
images/assemble.sh          selects the stacks and generates the image's mise config
images/verify.sh            checks an image: tasks, tools, smoke tests
tests/                      bats tests (stubbed tools, isolated PATH)
examples/consumer/          sample consumer project
```

## Development

```sh
mise install      # shellcheck, shfmt, bats
mise run lint
mise run test
mise run image:build jvm        # -> ci-cd-functions/jvm:dev
mise run image:verify golden    # build + check -> ci-cd-functions/golden:dev
```

Adding a task: create an executable file in `stacks/<stack>/<ns>/` with `#MISE` / `#USAGE` headers, source `lib/common.sh`, call `cicdfn_require_tool <tool> <min>`, then add bats tests. Remember the executable bit in git (`git add --chmod=+x`).

Adding a stack: create `stacks/<stack>/` and `images/<stack>/mise.toml` with its tools (required, a test checks it), plus one `images/<stack>/<element>.smoke.sh` per tool or task family. `image:verify` runs each smoke test in its own empty folder. The golden image picks it up automatically.

## POC status

Validated (mise 2026.11.15 locally, 2026.12.0 in the images):

- **Naming**: including `//stacks/jvm` over git exposes `maven:build` (sub-folder -> `:`).
- **Shared lib**: tasks find `lib/common.sh` in the git checkout cached by mise (path relative to `BASH_SOURCE`).
- **Working directory**: `#MISE dir="{{cwd}}"` makes the remote task run in the consumer project (checked with [`examples/consumer`](examples/consumer): `mise run maven:build` produces its jar).
- **Image config**: mise merges `[tools]` across `/etc/mise/conf.d/*.toml` but not `task_config.includes` (the last file wins), hence the single generated `/etc/mise/config.toml`.
- **Project includes in an image**: `MISE_IGNORED_CONFIG_PATHS="$PWD/mise.toml"` makes only the image's tasks load.
- **Non-root**: the images work with `--user 1000:1000`.

Still open:

1. **Minimum mise version** to require on the consumer side.
2. **Image size**: about 770 MB uncompressed for `jvm` (JDK 350 MB, mise binary 170 MB, Debian + git 220 MB). Possible savings: a JRE-less slim JDK, no git, a smaller base.
3. **Versioning**: images are published as `latest` only; no `v0.1.0` git tag or versioned image tags yet.

## License

[MIT](LICENSE)
