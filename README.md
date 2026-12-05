<p align="center">
  <img src=".github/assets/logo.svg" alt="ci-cd-functions: We write the score, you pick the orchestra." width="520">
</p>

# ci-cd-functions

Ready-to-use [mise](https://mise.jdx.dev) tasks, grouped into **stacks**, that behave the same locally and in any CI.

Tasks **check** that the tools they need are present (and recent enough), but **never install** them. Each stack also has a Docker image holding its tools and tasks, and a **golden** image holds every stack.

> Status: POC. Five stacks (`jvm`, `node`, `release`, `container`, `sast`), with `maven:build`, `npm:build`, `git:next-version`, `git:changelog`, `docker:build`, `k8s:deploy`, `k8s:deploy-with-kustomize`, `k8s:deploy-with-helm` and `sonar:scan`.

## Stacks

| Stack | Tasks | Checked tools | Image tools |
|---|---|---|---|
| `jvm` | `maven:build` | java >= 17, mvn >= 3.9.0 (`./mvnw` as a fallback) | temurin 25, maven 3.10 |
| `node` | `npm:build` | node >= 22, npm >= 10 | node 24 (with its npm) |
| `release` | `git:next-version`, `git:changelog` | git >= 2.30; uv + python >= 3.11 | uv 0.13, python 3.14 |
| `container` | `docker:build`, `k8s:deploy`, `k8s:deploy-with-kustomize`, `k8s:deploy-with-helm` | buildx >= 0.20 (`docker buildx`, or a standalone buildx); kubectl >= 1.28; helm 3 (>= 3.12, < 4) | docker-cli 29, buildx 0.39, kubectl 1.37, helm 3.22 |
| `sast` | `sonar:scan` | sonar-scanner >= 6.0 | sonar-scanner-cli 8.5 (with its own JRE) |

A stack is the unit you include; a task's prefix is the tool it drives (`maven:`, `npm:`). Every stack also has a **`<stack>-tools`** task (`jvm-tools`, `node-tools`, `release-tools`, `container-tools`, `sast-tools`) that prints the mise tools it needs (see [below](#stack-tools)).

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
  "git::https://github.com/nzuguem/ci-cd-functions.git//stacks/release?ref=main",
  "git::https://github.com/nzuguem/ci-cd-functions.git//stacks/container?ref=main",
  "git::https://github.com/nzuguem/ci-cd-functions.git//stacks/sast?ref=main",
]
```

```sh
mise run maven:build                                  # mvn -B package
mise run maven:build --goals "clean verify" -P ci
mise run maven:build --skip-tests --dry-run
mise run npm:build                                    # npm install (npm ci in CI) + npm run build
mise run npm:build --script test --dir frontend
mise run git:next-version                             # e.g. 1.4.0, from the last tag and the commits since
mise run git:changelog --from v1.2.0 --to v1.3.0       # Markdown changelog of a range
mise run docker:build --tag app:dev                   # docker buildx build --load .
mise run docker:build --tag registry.example/app:1.0.0 --push
mise run k8s:deploy --file k8s/ --namespace web         # kubectl apply -f k8s/ + rollout status
mise run k8s:deploy-with-kustomize --dir overlays/prod # kubectl apply -k overlays/prod + rollout status
mise run k8s:deploy-with-helm --release web --chart ./chart --values values-prod.yaml
mise run sonar:scan --host-url https://sonar.example --project-key app  # analysis + Quality Gate
```

### `<stack>-tools`

Without the images, the project has to provide the tools itself. `mise run <stack>-tools` prints them in `mise.toml` format, with the versions installed and tested in the stack's image (`images/<stack>/mise.toml`, printed as is):

```sh
mise run jvm-tools
# mise tools of the ci-cd-functions jvm stack (versions of its image)
# [tools]
# java = "temurin-25"
# maven = "3.10"

mise run release-tools >> mise.toml   # then fix duplicate [tools] tables, and mise install
```

These are known good versions, not the only ones that work: the tasks only check the minimum versions listed in the table above. Tools that come from the system rather than mise, such as `git` for the `release` stack, are not listed.

Always pin a **tag or SHA**, never a branch.

### Example project

[`examples/consumer`](examples/consumer) is a small Maven project that builds with the `jvm` image in three ways, all running `mise run maven:build --goals verify`:

| File | How |
|---|---|
| [`.github/workflows/ci.yml`](examples/consumer/.github/workflows/ci.yml) | GitHub Actions: one job in the `jvm` image |
| [`.gitlab-ci.yml`](examples/consumer/.gitlab-ci.yml) | GitLab CI: one job in the `jvm` image |
| [`dagger.json`](examples/consumer/dagger.json) + [`.dagger/`](examples/consumer/.dagger) | Dagger module written in Java: the build runs in the `jvm` image |

```sh
cd examples/consumer
dagger call build stdout                     # maven:build in the jvm image
dagger call build --goals "clean verify" stdout
dagger call target export --path target      # brings back target/ (the jar)
```

The Dagger pipeline is a Dagger **module** (`dagger init --sdk=java`), not a standalone program, because the Dagger Java SDK is not published on Maven Central: Dagger builds it inside its Java modules. Each `@Function` of [`ConsumerCi.java`](examples/consumer/.dagger/src/main/java/io/dagger/modules/consumerci/ConsumerCi.java) takes the project folder (by default `.`), the Maven goals and the image (`--image ghcr.io/nzuguem/ci-cd-functions/golden:latest` works too). The Maven repository is kept between runs in a Dagger cache volume.

### `maven:build`

| Flag | Default | Effect |
|---|---|---|
| `-f, --file <pom>` | `pom.xml` | `--file` passed to Maven |
| `-g, --goals <goals>` | `package` | Space-separated goals/phases |
| `-P, --profiles <list>` | | `--activate-profiles` |
| `--skip-tests` | | `-DskipTests` |
| `--maven-opts-append <opts>` | | Appended to `MAVEN_OPTS` (JVM options, e.g. `-Xmx2g`) |
| `--maven-args-append <args>` | | Appended to `MAVEN_ARGS` (Maven arguments, e.g. `-T 1C`) |
| `--ca-certs <paths>` | | CA certificate files or folders to trust (see below), env `CICDFN_CA_CERTS` |
| `--dry-run` | | Print the command only, env `CICDFN_DRY_RUN` |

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
| `--ca-certs <paths>` | | CA certificate files or folders to trust (see below), env `CICDFN_CA_CERTS` |
| `--dry-run` | | Print the commands only, env `CICDFN_DRY_RUN` |

With `--install auto`, the task runs `npm ci` in CI (`CI=true`, set by GitHub Actions and GitLab CI) and `npm install` otherwise. `npm ci` needs a committed lockfile (`package-lock.json` or `npm-shrinkwrap.json`): without one, the task fails with code 2 before running anything. Locally the lockfile is optional, and `npm install` creates or updates it. Both run with `--no-audit --no-fund`.

```sh
mise run npm:build --install-args-append='--legacy-peer-deps --prefer-offline'
mise run npm:build --script-args='--mode production'     # npm run build -- --mode production
```

As with Maven, values starting with `-` must be given with `=`. They are split on spaces (no quoting inside a value), and, unlike the Maven `-append` flags, they are **printed** with the command: give secrets (registry tokens...) through `.npmrc` or `NPM_CONFIG_*` variables, never through these flags. `--install-args-append` is ignored with `--install skip`.

`--ca-certs` / `CICDFN_CA_CERTS` take the same files and folders as for Maven (PEM, bundles included, or DER). They are gathered in a temporary PEM bundle (in `RUNNER_TEMP` or `TMPDIR`, deleted when the task ends) passed to node, and so to npm, through `NODE_EXTRA_CA_CERTS`. A `NODE_EXTRA_CA_CERTS` already set by the caller is kept in the bundle.

### `git:next-version`

| Flag | Default | Effect |
|---|---|---|
| `--tag-prefix <prefix>` | `v` | Prefix of the version tags (`--tag-prefix ""` for bare `1.2.3` tags) |
| `--initial <version>` | `0.1.0` | Version printed when no version tag exists yet (`X.Y.Z`) |

Prints the next version on **stdout** (logs stay on stderr), so `version="$(mise run git:next-version)"` works. The last version is the highest `<prefix>X.Y.Z` tag merged into `HEAD` (pre-release tags such as `v2.0.0-rc1` are ignored). The bump comes from the [Conventional Commits](https://www.conventionalcommits.org) made since that tag; the highest one wins:

| Commits since the tag | Bump |
|---|---|
| `type!: ...`, or a `BREAKING CHANGE:` footer | major |
| `feat: ...` | minor |
| `fix: ...`, `perf: ...` | patch |
| anything else (or no commit) | none: the last version is printed again |

Each commit since the tag is logged on stderr with the bump it causes, newest first, so you can see why the version moves:

```
[cicdfn] 3 commit(s) since v1.2.3: major bump
[cicdfn]   minor  bb2cb52 feat(api): new flag
[cicdfn]   -      707ba7d chore: deps
[cicdfn]   major  5d20816 refactor: config (BREAKING CHANGE footer)
[cicdfn] OK git:next-version 1.2.3 -> 2.0.0
```

The task also hands `version`, `previous` and `bump` (`major`, `minor`, `patch`, `none` or `initial`) to the next steps or jobs, as [task outputs](#task-outputs): step outputs on GitHub Actions, a `dotenv` report on GitLab CI. On a shallow clone it warns, since tags and commits may be missing: use `actions/checkout` with `fetch-depth: 0`. The task only reads the repository; it never creates a tag.

```yaml
- uses: actions/checkout@v4
  with: { fetch-depth: 0 }
- id: version
  run: mise run git:next-version
- run: echo "next release is ${{ steps.version.outputs.version }}"
```

```yaml
# GitLab CI: version, previous and bump become variables of the later jobs
version:
  image: ghcr.io/nzuguem/ci-cd-functions/release:latest
  variables: { GIT_DEPTH: 0 }   # full history, as fetch-depth: 0
  script:
    - mise run git:next-version
  artifacts:
    reports:
      dotenv: cicdfn.env
release:
  needs: [version]
  script:
    - echo "next release is $version"
```

This task is written in **Python** (see [Python tasks](#python-tasks)).

### `git:changelog`

| Flag | Default | Effect |
|---|---|---|
| `--from <ref>` | last version tag before `--to` | Start of the range, excluded (tag, SHA, branch) |
| `--to <ref>` | `HEAD` | End of the range, included |
| `--tag-prefix <prefix>` | `v` | Prefix of the version tags |
| `--title <title>` | version of `--to`, or `Unreleased` | Title of the changelog section |
| `-o, --output <file>` | | Write to this file (overwritten) instead of stdout |

Prints a Markdown changelog of the Conventional Commits in `<from>..<to>`, with the same rules as `git:next-version`. Without `--from`, the range starts at the highest `<prefix>X.Y.Z` tag merged into `--to`, other than a tag on `--to` itself. So `--to v1.3.0` alone gives the changes of 1.3.0, and no flag at all gives the unreleased changes. With no such tag, the whole history is used. An unknown ref fails with code 2.

```md
## 2.0.0 (2026-12-02)

### ⚠ Breaking changes
- **config:** the config file moved (837aae7)

### Features
- **api:** new flag (729087c)

### Bug fixes
- null check (3521df5)
```

- Title: `--title`, otherwise the version of `--to` when it is a version tag, otherwise `Unreleased`. The date is the date of the `--to` commit.
- Sections, each left out when empty: *Breaking changes* (`type!:`, or the text of the `BREAKING CHANGE:` footer), *Features* (`feat`), *Bug fixes* (`fix`), *Performance* (`perf`). A breaking commit appears in both its section and *Breaking changes*.
- Other types (`chore`, `docs`, `ci`...) are left out of the changelog. They are only counted in the summary logged on stderr.
- The task never writes to the repository unless `--output` is given (no tag, no commit).

This task is written in **Python** (see [Python tasks](#python-tasks)).

### `docker:build`

| Flag | Default | Effect |
|---|---|---|
| `-C, --context <dir>` | `.` | Build context folder |
| `-f, --file <Dockerfile>` | `<context>/Dockerfile` | `--file` passed to buildx |
| `-t, --tag <tags>` | | Space-separated tags, one `--tag` each |
| `--build-args <args>` | | Space-separated `KEY=VALUE`, one `--build-arg` each |
| `--target <stage>` | | Stage of the Dockerfile to build |
| `--platform <list>` | | Comma-separated platforms (`linux/amd64,linux/arm64`) |
| `--push` | | Push to the registry instead of loading into the daemon (needs a `--tag`) |
| `--buildx-args-append <args>` | | Appended to `buildx build` (e.g. `--cache-from type=gha`) |
| `--dry-run` | | Print the command only, env `CICDFN_DRY_RUN` |

The image is built with [buildx](https://github.com/docker/buildx) (BuildKit). By default it is loaded into the daemon (`--load`), so `docker run` or `docker push` can use it next. With `--push` it goes straight to its registry, which a multi-platform build needs (unless the daemon uses the containerd image store). The task never logs in: run `docker login` first (buildx reads the same `~/.docker/config.json`).

buildx is looked for in this order: the docker CLI plugin (`docker buildx`, as with Docker Desktop or the GitHub runners), then a standalone buildx binary in `PATH` (`docker-buildx`, `buildx`, or `docker-cli-plugin-docker-buildx`, the name `mise use aqua:docker/buildx` installs). The first one >= 0.20 wins. buildx run standalone works the same, and talks to the daemon itself.

The images hold no Docker daemon: the CI provides one, through `DOCKER_HOST` or a mounted `/var/run/docker.sock`.

```yaml
# GitLab CI: a docker:dind service
image:
  image: ghcr.io/nzuguem/ci-cd-functions/container:latest
  services: [docker:29-dind]
  variables:
    DOCKER_HOST: tcp://docker:2376
    DOCKER_TLS_CERTDIR: /certs
    DOCKER_CERT_PATH: /certs/client
    DOCKER_TLS_VERIFY: "1"
  script:
    - echo "$CI_REGISTRY_PASSWORD" | docker login -u "$CI_REGISTRY_USER" --password-stdin "$CI_REGISTRY"
    - mise run docker:build --tag "$CI_REGISTRY_IMAGE:$CI_COMMIT_SHORT_SHA" --push
```

```yaml
# GitHub Actions: the runner's daemon, through its socket
jobs:
  image:
    runs-on: ubuntu-latest
    container:
      image: ghcr.io/nzuguem/ci-cd-functions/container:latest
      volumes: ["/var/run/docker.sock:/var/run/docker.sock"]
    steps:
      - uses: actions/checkout@v4
      - run: mise run docker:build --tag app:${{ github.sha }}
```

As with the other tasks, values starting with `-` must be given with `=` (`--buildx-args-append='--cache-from type=gha'`). Lists are split on spaces (no quoting inside a value), and build arguments are **printed** with the command: give secrets to the build with buildx `--secret` (through `--buildx-args-append`), never with `--build-args`.

### `k8s:deploy`, `k8s:deploy-with-kustomize`, `k8s:deploy-with-helm`

Three ways to deploy to Kubernetes. Each one waits by default for what it deployed to be ready, so a failed rollout fails the CI job.

The tasks never log in and never create a kubeconfig. They use the one the CI provides: `KUBECONFIG`, or `~/.kube/config`. Examples: a GitLab agent for Kubernetes, a kubeconfig file from a CI secret, or `aws eks update-kubeconfig` run before the task.

Flags shared by the three tasks:

| Flag | Default | Effect |
|---|---|---|
| `-n, --namespace <ns>` | the context's | Namespace of the objects that set none (`kubectl`), or of the release (`helm`) |
| `--kube-context <name>` | the current one | kubeconfig context |
| `--timeout <duration>` | `5m` | How long to wait (for each workload with kubectl, for the release with Helm) |
| `--no-wait` | | Don't wait |
| `--dry-run` | | Print the commands only, env `CICDFN_DRY_RUN` |

#### `k8s:deploy` and `k8s:deploy-with-kustomize`

| Flag | Default | Effect |
|---|---|---|
| `-f, --file <paths>` (`k8s:deploy`, required) | | Space-separated manifest files, folders or URLs, one `-f` each |
| `-R, --recursive` (`k8s:deploy`) | | Also apply the sub-folders |
| `-k, --dir <dir>` (`k8s:deploy-with-kustomize`) | `.` | Folder holding the `kustomization.yaml` |
| `--server-side` | | Server-side apply |
| `--kubectl-args-append <args>` | | Appended to `kubectl apply` (e.g. `--prune --selector app=web`) |

Both tasks run `kubectl apply` (`-f`, or `-k` with the kustomize built into kubectl, so no other tool is needed) and log each object applied. Then they run `kubectl rollout status` for every Deployment, StatefulSet and DaemonSet among them, in its own namespace. A rollout that doesn't finish within `--timeout` fails the task (code 1).

#### `k8s:deploy-with-helm`

| Flag | Default | Effect |
|---|---|---|
| `-r, --release <name>` | (required) | Release name |
| `-c, --chart <chart>` | (required) | Local folder or `.tgz`, `repo/chart`, or `oci://registry/chart` |
| `--chart-version <version>` | the latest | Chart version |
| `--create-namespace` | | Create the namespace if missing |
| `--values <files>` | | Space-separated values files, one `--values` each (the later ones win) |
| `--set <values>` | | Space-separated `KEY=VALUE`, one `--set` each |
| `--atomic` | | Roll the release back if the upgrade fails |
| `--post-renderer <exe>` | | Helm post-renderer: an executable that reads the rendered manifests on stdin and writes them on stdout |
| `--post-renderer-args <args>` | | Space-separated arguments of `--post-renderer` |
| `--post-render-kustomize <dir>` | | Built-in post-renderer: the kustomization of `<dir>` is applied to the rendered manifests |
| `--helm-args-append <args>` | | Appended to `helm upgrade` (e.g. `--history-max 5`) |

The task runs `helm upgrade --install`, with `--wait --wait-for-jobs` unless `--no-wait` is given. It needs **Helm 3**. Helm 4 is refused (code 3) because it changed post-renderers into plugins and renamed `--atomic`.

The post-renderer lets you change a chart you don't own, such as a third-party chart, without forking it. With `--post-render-kustomize <dir>`, Helm's output is saved as `<dir>/helm-output.yaml`, the folder is built with `kubectl kustomize`, and the file is removed afterwards (one that was already there is put back). The kustomization lists that file in its resources:

```yaml
# deploy/post-render/kustomization.yaml
resources: [helm-output.yaml]
labels:
  - pairs: {team: web}
patches:
  - target: {kind: Deployment, name: web}
    patch: |-
      - op: add
        path: /spec/template/spec/priorityClassName
        value: high
```

```sh
mise run k8s:deploy-with-helm --release web --chart oci://registry.example/charts/web \
  --chart-version 1.4.0 --namespace web --values deploy/values-prod.yaml \
  --post-render-kustomize deploy/post-render
```

Add `helm-output.yaml` to your `.gitignore`. `--post-render-kustomize` can't be combined with `--post-renderer`, because Helm runs a single post-renderer.

```yaml
# GitLab CI: kubeconfig from a "File" CI variable
deploy:
  image: ghcr.io/nzuguem/ci-cd-functions/container:latest
  variables:
    KUBECONFIG: $KUBECONFIG_PROD
  script:
    - mise run k8s:deploy-with-helm --release web --chart ./chart --namespace web --set "image.tag=$CI_COMMIT_SHORT_SHA"
```

```yaml
# GitHub Actions: kubeconfig from a secret
jobs:
  deploy:
    runs-on: ubuntu-latest
    container: ghcr.io/nzuguem/ci-cd-functions/container:latest
    steps:
      - uses: actions/checkout@v4
      - run: printf '%s' "$KUBECONFIG_DATA" > "$RUNNER_TEMP/kubeconfig"
        env: {KUBECONFIG_DATA: "${{ secrets.KUBECONFIG }}"}
      - run: mise run k8s:deploy-with-kustomize --dir overlays/prod
        env: {KUBECONFIG: "${{ runner.temp }}/kubeconfig"}
```

`--set` values are **printed** with the command, like `--build-args`. Secrets go in a values file or a Kubernetes Secret, never in `--set`.

### `sonar:scan`

| Flag | Default | Effect |
|---|---|---|
| `-C, --dir <dir>` | `.` | Project base folder (`sonar.projectBaseDir`) |
| `--host-url <url>` | SonarCloud | SonarQube URL (`sonar.host.url`), env `SONAR_HOST_URL` |
| `--region <region>` | | SonarQube Cloud region (`sonar.region`, e.g. `us`), env `SONAR_REGION` |
| `--user-home <dir>` | `~/.sonar` | Scanner cache folder (`sonar.userHome`), env `SONAR_USER_HOME` |
| `-k, --project-key <key>` | (required unless in `sonar-project.properties`) | `sonar.projectKey` |
| `--project-name <name>` | the key | Project name shown by SonarQube (`sonar.projectName`) |
| `--organization <org>` | | `sonar.organization` (SonarCloud) |
| `--sources <paths>` | the scanner's | Comma-separated source folders (`sonar.sources`) |
| `--project-version <version>` | | `sonar.projectVersion` (e.g. the output of `git:next-version`) |
| `--properties <props>` | | Space-separated `KEY=VALUE` analysis properties, one `-D` each |
| `--timeout <seconds>` | `300` | How long to wait for the Quality Gate (`sonar.qualitygate.timeout`) |
| `--no-wait` | | Don't wait for the Quality Gate |
| `--skip-jre-provisioning <bool>` | `true` | `false` lets the scanner download the JRE of the server (`sonar.scanner.skipJreProvisioning`), env `SONAR_SCANNER_SKIP_JRE_PROVISIONING` |
| `--scanner-java-opts-append <opts>` | | Appended to `SONAR_SCANNER_JAVA_OPTS` (JVM options of the scanner engine, e.g. `-Xmx2g`) |
| `--scanner-args-append <args>` | | Appended to `sonar-scanner` (e.g. `-X` for debug logs) |
| `--dry-run` | | Print the command only, env `CICDFN_DRY_RUN` |

The task runs the [SonarScanner CLI](https://docs.sonarsource.com/sonarqube-server/analyzing-source-code/scanners/sonarscanner) for any kind of project, against SonarQube Server or SonarQube Cloud. By default it waits for the **Quality Gate** (`sonar.qualitygate.wait=true`): a failed gate, like a failed analysis, fails the task (code 1). With `--no-wait`, the analysis is only sent to the server.

The project key is **required**: `--project-key`, unless `sonar.projectKey` is set in `sonar-project.properties`. The task itself reads no properties file. The scanner reads `sonar-project.properties` (in `--dir`) on its own, and the flags, passed as `-D`, win over it. Other settings (sources, exclusions, coverage reports...) can stay in that file. With no key anywhere, the scanner fails (code 1).

- **Token**: there is no flag for it. The scanner reads `SONAR_TOKEN` itself, so the token never appears on the command line or in the logs. Give it as a masked CI variable, or with fnox (`fnox exec -- mise run sonar:scan`). Without it the task warns, and the analysis runs without authentication.
- **Nothing installed at run time** (by default): the task passes `sonar.scanner.skipJreProvisioning=true`, so the scanner uses the JRE it ships with instead of downloading one from the server. `--skip-jre-provisioning=false` (or `SONAR_SCANNER_SKIP_JRE_PROVISIONING=false`) lets it download the JRE of the server (SonarQube Server 10.6+ and Cloud), cached in `--user-home`: a deliberate exception to the rule. The scanner engine itself always comes from the server, as with any scanner, and is cached in `--user-home` / `SONAR_USER_HOME` (default `~/.sonar`, under a writable `HOME`, see [Images](#images)). Cache that folder between jobs to skip the download.
- **JVM options**: `--scanner-java-opts-append` adds to the caller's `SONAR_SCANNER_JAVA_OPTS`, never replacing it, and is not printed (it can carry secrets). These options apply when the engine runs in its own JVM, as with SonarQube Server 10.6+ and SonarQube Cloud. With an older server, the engine runs in the JVM of the CLI, which takes its options from `SONAR_SCANNER_OPTS`.
- **Java projects**: the CLI doesn't compile. Build first (e.g. `maven:build`), then give the bytecode with `--properties sonar.java.binaries=target/classes`. You can also run `mvn sonar:sonar` through `maven:build --goals`.
- **History**: SonarQube uses the git history (blame, new code). Clone the full history: `fetch-depth: 0` on GitHub Actions, `GIT_DEPTH: 0` on GitLab CI.
- **Branches and pull requests**: the scanner detects them by itself on GitHub Actions and GitLab CI, when the SonarQube edition supports them.

```yaml
# GitLab CI: SONAR_TOKEN and SONAR_HOST_URL are CI variables (the token masked)
sonar:
  image: ghcr.io/nzuguem/ci-cd-functions/sast:latest
  variables:
    GIT_DEPTH: 0
    SONAR_USER_HOME: $CI_PROJECT_DIR/.sonar
  cache:
    key: sonar
    paths: [.sonar/cache]
  script:
    - mise run sonar:scan --project-key app
```

```yaml
# GitHub Actions
jobs:
  sonar:
    runs-on: ubuntu-latest
    container: ghcr.io/nzuguem/ci-cd-functions/sast:latest
    steps:
      - uses: actions/checkout@v4
        with: { fetch-depth: 0 }
      - run: mise run sonar:scan --project-key app
        env:
          SONAR_TOKEN: ${{ secrets.SONAR_TOKEN }}
          SONAR_HOST_URL: ${{ vars.SONAR_HOST_URL }}
```

As with the other tasks, values starting with `-` must be given with `=` (`--scanner-args-append=-X`). `--properties` values are split on spaces and **printed** with the command: never put a secret there.

Behind a company CA (an internal SonarQube), the scanner's JRE has to trust it. `--ca-certs` is not supported yet: give a ready-made truststore with `--properties "sonar.scanner.truststorePath=<file> sonar.scanner.truststorePassword=<password>"`, or through `SONAR_SCANNER_OPTS`.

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

The images work with a non-root user: the mise state and the mise and uv caches go to `/tmp`. They also contain `git`, and [fnox](https://fnox.jdx.dev) to load secrets (`fnox exec -- mise run maven:build`); the tools of every image are in `images/common/mise.toml`.

A user id with no home in the image (e.g. `docker run --user 1000:1000`) gets `HOME=/`, which it can't write to, while Maven needs `~/.m2` and npm `~/.npm`. So `maven:build` and `npm:build` check `HOME` first: when it isn't writable, they move it to `<RUNNER_TEMP or TMPDIR>/cicdfn-home-<uid>` and log it (`[cicdfn] HOME (/) is not writable: using /tmp/cicdfn-home-1000`). A writable `HOME`, such as the one GitHub Actions sets in `container:` jobs, is never changed. To keep the Maven repository or the npm cache between jobs, give a `HOME` (or `-Dmaven.repo.local`, `npm_config_cache`) that your CI caches.

## Task conventions

- **Exit codes**: `0` success, `1` error from the called tool, `2` invalid argument, `3` tool missing or too old.
- **Environment**: a flag with an environment variable alternative declares it with mise's `env=` (shown by `mise run <task> --help`), e.g. `CICDFN_DRY_RUN=true` for `--dry-run`. The flag wins over the variable. mise resolves it, so the variable only works through `mise run`, not when the script is run directly.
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
- **Languages**: tasks are written in bash or Python, nothing else. `lib/common.sh` and `lib/cicdfn.py` follow the same contract, checked by `tests/contract`.

### Task outputs

A task hands values to the next steps or jobs with `cicdfn_set_output <name> <value>` (bash) or `cicdfn.set_output(name, value)` (Python):

| Where | Written to |
|---|---|
| `GITHUB_OUTPUT` set (GitHub Actions) | appended to it: `steps.<id>.outputs.<name>` |
| `GITLAB_CI=true` (GitLab CI) | appended to `cicdfn.env` in the working directory, to declare as `artifacts:reports:dotenv` |
| `CICDFN_DOTENV=<file>` (any CI, or locally) | appended to that file instead of `cicdfn.env` |
| anywhere else | nothing |

The dotenv file follows GitLab's rules: one `name=value` per line, no quoting. An empty value is left out of it (the variable is then unset in the later jobs). A multiline value is written nowhere, with a warning. Outputs never replace stdout: a task still prints its result there.

### Python tasks

A task can also be a Python script, started by [uv](https://docs.astral.sh/uv/) through its shebang:

```python
#!/usr/bin/env -S uv run --script --quiet --offline --no-python-downloads
#MISE description="..."
#MISE dir="{{cwd}}"
#USAGE flag "--my-flag <value>" default="..."
# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
```

- `#MISE` / `#USAGE` headers work as in bash, and flags arrive the same way, as `usage_*` environment variables.
- `lib/cicdfn.py` is the Python port of `lib/common.sh` (same logs, colors, annotations, exit codes, `run()` with dry-run, `require_tool()`). Tasks import it from `lib/`, relative to their own path.
- `--offline --no-python-downloads` keep the golden rule: uv installs nothing, uses the `python` found in `PATH`, and refuses one older than `requires-python`. So Python tasks use the **standard library only**.
- Limit: if `uv` itself is missing, the shebang fails with code `127` (`env: uv: No such file or directory`), not with the usual code `3`.

## Layout

```
lib/common.sh               shared helpers (cicdfn_log_*, cicdfn_run, cicdfn_require_tool, cicdfn_set_output, cicdfn_ensure_home, cicdfn_ca_files)
lib/<stack>.sh              helpers of one stack, when it needs some (jvm.sh: truststore, node.sh: CA bundle, container.sh: buildx lookup, kubectl apply + rollout)
lib/cicdfn.py               Python port of common.sh, for the Python tasks
lib/helm-post-render-kustomize.sh  Helm post-renderer of k8s:deploy-with-helm --post-render-kustomize
stacks/<stack>/<ns>/<task>  executable task files -> <ns>:<task>
stacks/<stack>/<stack>-tools  prints the stack's mise tools (same script in every stack)
images/Dockerfile           single Dockerfile for stack and golden images
images/common/             tools of every image (mise.toml, e.g. fnox) and their smoke tests
images/<stack>/             everything about one domain's image:
  mise.toml                   tools installed in the image (mise [tools])
  <element>.smoke.sh          one smoke test per element (e.g. java, maven)
images/assemble.sh          selects the stacks and generates the image's mise config
images/verify.sh            checks an image: tasks, tools, smoke tests
tests/                      bats tests (stubbed tools, isolated PATH)
tests/contract/             same scenarios against common.sh and cicdfn.py
examples/consumer/          sample consumer project (GitHub Actions, GitLab CI, Dagger Java module)
```

## Development

```sh
mise install      # shellcheck, shfmt, bats, uv, python, ruff
mise run lint
mise run test
mise run image:build jvm        # -> ci-cd-functions/jvm:dev
mise run image:verify golden    # build + check -> ci-cd-functions/golden:dev
```

Adding a task: create an executable file in `stacks/<stack>/<ns>/` with `#MISE` / `#USAGE` headers, source `lib/common.sh`, call `cicdfn_require_tool <tool> <min>`, then add bats tests. For a Python task, use the uv shebang above, `import cicdfn` and `cicdfn.require_tool(...)`; `mise run lint` checks it with ruff. Remember the executable bit in git (`git add --chmod=+x`).

Changing the library: make the same change in `lib/common.sh` and `lib/cicdfn.py`, and cover it in `tests/contract/lib_contract.bats` (through `helpers/task.bash` and `helpers/task.py`).

Adding a stack: create `stacks/<stack>/`, `images/<stack>/mise.toml` with its tools, and `stacks/<stack>/<stack>-tools` (a copy of an existing one, executable). Tests check that both exist. Add one `images/<stack>/<element>.smoke.sh` per tool or task family. `image:verify` runs each smoke test in its own empty folder. The golden image picks it up automatically.

## POC status

Validated (mise 2026.11.15 locally, 2026.12.0 in the images):

- **Naming**: including `//stacks/jvm` over git exposes `maven:build` (sub-folder -> `:`).
- **Shared lib**: tasks find `lib/common.sh` in the git checkout cached by mise (path relative to `BASH_SOURCE`).
- **Working directory**: `#MISE dir="{{cwd}}"` makes the remote task run in the consumer project (checked with [`examples/consumer`](examples/consumer): `mise run maven:build` produces its jar).
- **Image config**: mise merges `[tools]` across `/etc/mise/conf.d/*.toml` but not `task_config.includes` (the last file wins), hence the single generated `/etc/mise/config.toml`.
- **Project includes in an image**: `MISE_IGNORED_CONFIG_PATHS="$PWD/mise.toml"` makes only the image's tasks load.
- **Non-root**: the images work with `--user 1000:1000`, with or without a writable `HOME` (see [Images](#images)).

Still open:

1. **Minimum mise version** to require on the consumer side.
2. **Image size**: about 770 MB uncompressed for `jvm` (JDK 350 MB, mise binary 170 MB, Debian + git 220 MB). Possible savings: a JRE-less slim JDK, no git, a smaller base.
3. **Versioning**: images are published as `latest` only; no `v0.1.0` git tag or versioned image tags yet.

## License

[MIT](LICENSE)
