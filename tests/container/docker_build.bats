#!/usr/bin/env bats
# Tests for docker:build

bats_require_minimum_version 1.5.0

load helpers/sandbox

setup() {
  setup_sandbox
  stub_docker 0.39.1
}

# --- Command ------------------------------------------------------------------

@test "by default: docker buildx build of ./Dockerfile, loaded into the daemon" {
  run "$STACK/docker/build"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "docker buildx build --file ./Dockerfile --load ." ]
  [[ "$output" == *"using docker buildx 0.39.1"* ]]
  [[ "$output" == *"building ./Dockerfile (no tag)"* ]]
  [[ "$output" == *"[cicdfn] OK docker:build finished"* ]]
}

@test "tags, build args, target, platform, file, context and extra options" {
  mkdir -p app
  echo 'FROM scratch' >app/prod.Dockerfile
  run env usage_context=app usage_file=app/prod.Dockerfile usage_tag="app:1.2.0 app:latest" \
    usage_build_args="A=1 B=two" usage_target=runtime usage_platform=linux/amd64,linux/arm64 \
    usage_buildx_args_append="--cache-from type=gha --pull" "$STACK/docker/build"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "docker buildx build --file app/prod.Dockerfile --tag app:1.2.0 --tag app:latest --build-arg A=1 --build-arg B=two --target runtime --platform linux/amd64,linux/arm64 --load --cache-from type=gha --pull app" ]
  [[ "$output" == *"building app/prod.Dockerfile as: app:1.2.0 app:latest"* ]]
}

@test "the Dockerfile defaults to the one of the context" {
  mkdir -p app
  echo 'FROM scratch' >app/Dockerfile
  run env usage_context=app "$STACK/docker/build"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "docker buildx build --file app/Dockerfile --load app" ]
}

@test "--push pushes instead of loading, and needs a tag (code 2)" {
  run env usage_push=true "$STACK/docker/build"
  [ "$status" -eq 2 ]
  [[ "$output" == *"--push needs at least one --tag"* ]]
  [ -z "$(calls)" ]

  run env usage_push=true usage_tag=registry.example/app:1 "$STACK/docker/build"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "docker buildx build --file ./Dockerfile --tag registry.example/app:1 --push ." ]
  [[ "$output" == *"OK docker:build finished, pushed: registry.example/app:1"* ]]
}

@test "--dry-run prints the command without running it" {
  run env usage_dry_run=true usage_tag=app:1 "$STACK/docker/build"
  [ "$status" -eq 0 ]
  [[ "$output" == *"+ docker buildx build --file ./Dockerfile --tag app:1 --load ."* ]]
  [[ "$output" == *"dry-run: command not executed"* ]]
  [ -z "$(calls)" ]
}

# --- buildx -------------------------------------------------------------------

@test "without the docker plugin, a standalone buildx in PATH is used" {
  stub_docker none
  stub_buildx_standalone docker-cli-plugin-docker-buildx 0.39.1
  run "$STACK/docker/build"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "docker-cli-plugin-docker-buildx build --file ./Dockerfile --load ." ]
  [[ "$output" == *"using standalone buildx (docker-cli-plugin-docker-buildx) 0.39.1"* ]]
}

@test "a docker plugin too old falls back to a recent standalone buildx" {
  stub_docker 0.12.0
  stub_buildx_standalone buildx 0.39.1
  run "$STACK/docker/build"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "buildx build --file ./Dockerfile --load ." ]
}

@test "fails with code 3 when buildx is missing or too old" {
  stub_docker none
  run "$STACK/docker/build"
  [ "$status" -eq 3 ]
  [[ "$output" == *"buildx >= 0.20 is required but was not found"* ]]

  stub_docker 0.12.0
  run "$STACK/docker/build"
  [ "$status" -eq 3 ]
  [[ "$output" == *"buildx found (docker buildx 0.12.0), but the minimum supported version is 0.20."* ]]
  [ -z "$(calls)" ]
}

# --- Errors -------------------------------------------------------------------

@test "fails with code 2 when the context or the Dockerfile is missing" {
  run env usage_context=nowhere "$STACK/docker/build"
  [ "$status" -eq 2 ]
  [[ "$output" == *"build context folder not found: nowhere"* ]]

  run env usage_file=missing.Dockerfile "$STACK/docker/build"
  [ "$status" -eq 2 ]
  [[ "$output" == *"Dockerfile not found: missing.Dockerfile"* ]]
  [ -z "$(calls)" ]
}
