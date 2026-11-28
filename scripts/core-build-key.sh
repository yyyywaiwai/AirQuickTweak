#!/bin/bash
# Bind a reusable framework to the package version, Core sources and pinned SDK.
set -euo pipefail
cd "$(dirname "$0")/.."
export LC_ALL=C
{
  printf '%s\0' control scripts/build-package.sh \
    AirQuickCore/project.yml AirQuickCore/scripts/{build-framework,resolve-packages,prepare-nearby-sdk}.sh \
    AirQuickCore/vendor/google-nearby/{Package.resolved,source-files.sha256,source-symlinks.tsv,patches/*.patch}
  find AirQuickCore/Sources/AirQuickCore -type f -name '*.swift' -print0
} | sort -z | xargs -0 shasum -a 256 | shasum -a 256 | cut -d ' ' -f 1
