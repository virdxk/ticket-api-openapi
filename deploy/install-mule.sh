#!/bin/sh
set -eu

destination=$1
parent=$(dirname "$destination")
scratch=$(mktemp -d "$parent/mule-install.XXXXXXXX")
trap 'rm -rf "$scratch"' EXIT

archive=$scratch/mule.zip
fetch -o "$archive" https://repository.mulesoft.org/nexus/content/repositories/releases/org/mule/distributions/mule-standalone/4.9.0/mule-standalone-4.9.0.zip
test "$(sha256 -q "$archive")" = 69f3e997f4305a1e3c1c7c966a48494f64f19fd3d75ea5772e5c4d32c44edf03
unzip -q "$archive" -d "$scratch"
mv "$scratch/mule-standalone-4.9.0" "$destination"
