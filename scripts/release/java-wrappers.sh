#!/usr/bin/env bash
# Generates and builds the Web3j wrappers of the contracts (D166) from dist/java, prepared by
# `release.py package`. Runs on the GitHub runner (Java 21 and Maven are preinstalled).
#
#   bash scripts/release/java-wrappers.sh package   # pull request: generate and compile, nothing published
#   bash scripts/release/java-wrappers.sh deploy    # release: also publish to GitHub Packages (Maven)
#
# deploy needs GITHUB_TOKEN, GITHUB_ACTOR and REPOSITORY (owner/name) in the environment.
set -euo pipefail

mode="${1:?usage: java-wrappers.sh package|deploy}"
root="$PWD/dist/java"
export JAVA_HOME="${JAVA_HOME_21_X64:-${JAVA_HOME:-}}"
export PATH="$JAVA_HOME/bin:$PATH"
java -version 2>&1 | head -1

# 1. Resolve org.web3j:codegen (pinned in tools/pom.xml) and generate one wrapper per contract.
mvn -B -q -f "$root/tools/pom.xml" org.apache.maven.plugins:maven-dependency-plugin:3.8.1:copy-dependencies \
  -DoutputDirectory="$root/tools/lib"
while read -r name; do
  [ -n "$name" ] || continue
  java -cp "$root/tools/lib/*" org.web3j.codegen.SolidityFunctionWrapperGenerator \
    -a "$root/abi/$name.abi" -o "$root/wrappers/src/main/java" -p br.com.smartescrow.contracts
done < "$root/contracts.txt"
find "$root/wrappers/src/main/java" -name '*.java' | sort

# 2. Compile and package (classes and sources jars); publish on release.
if [ "$mode" = "deploy" ]; then
  printf '%s\n' '<settings><servers><server><id>github</id>' \
    '<username>${env.GITHUB_ACTOR}</username><password>${env.GITHUB_TOKEN}</password>' \
    '</server></servers></settings>' > "$root/settings.xml"
  mvn -B -s "$root/settings.xml" -f "$root/wrappers/pom.xml" deploy \
    -DaltDeploymentRepository="github::https://maven.pkg.github.com/${REPOSITORY:?}"
else
  mvn -B -f "$root/wrappers/pom.xml" package
fi
ls -l "$root/wrappers/target"/*.jar
