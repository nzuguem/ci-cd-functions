#!/usr/bin/env bash
# Smoke test of maven in the "jvm" image, run by images/verify.sh from an
# empty temporary folder: a real build of a minimal project with maven:build.
set -euo pipefail

cat >pom.xml <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<project xmlns="http://maven.apache.org/POM/4.0.0">
  <modelVersion>4.0.0</modelVersion>
  <groupId>dev.cicdfn</groupId>
  <artifactId>smoke</artifactId>
  <version>1.0.0</version>
  <properties>
    <maven.compiler.release>17</maven.compiler.release>
    <project.build.sourceEncoding>UTF-8</project.build.sourceEncoding>
  </properties>
</project>
EOF
mkdir -p src/main/java/smoke
printf 'package smoke;\npublic class App {}\n' >src/main/java/smoke/App.java

mise run maven:build
[[ -f target/smoke-1.0.0.jar ]]
