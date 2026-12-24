#!/bin/bash
# Runs Type4Test.java against AndroidSource/Java/GMNFCType4.java on this computer.  JAVA_HOME=<a JDK> bash tests/android/type4_test.sh
set -e; cd "$(dirname "$0")/../.."
T=$(mktemp -d); J="${JAVA_HOME:+$JAVA_HOME/bin/}"
grep -v '^package ' source/GMNFC_gml/extensions/GMNFC/AndroidSource/Java/GMNFCType4.java > "$T/GMNFCType4.java"
cp tests/android/Type4Test.java "$T/"
"${J}javac" -d "$T" "$T/GMNFCType4.java" "$T/Type4Test.java" && "${J}java" -cp "$T" Type4Test
