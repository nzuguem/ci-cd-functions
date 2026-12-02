#!/usr/bin/env bash
# Smoke test of java in the "jvm" image, run by images/verify.sh from an empty
# temporary folder: compile and run a class with the installed JDK.
set -euo pipefail

java -version
cat >Hello.java <<'EOF'
public class Hello {
  public static void main(String[] args) { System.out.println("hello from java"); }
}
EOF
javac Hello.java
[[ "$(java -cp . Hello)" == "hello from java" ]]
