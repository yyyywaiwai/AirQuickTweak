#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p .build/tests
"${THEOS:-$HOME/theos}/bin/logos.pl" diagnostics/Tweak.x > .build/tests/AQDiagnostics.inc
clang -fobjc-arc -fblocks -Wno-unused-function -Wno-deprecated-declarations \
  -I .build/tests -I diagnostics -framework Foundation tests/diagnostics/main.m diagnostics/Filter.m diagnostics/Capability.m -o .build/tests/diagnostics
.build/tests/diagnostics
clang -fobjc-arc -fblocks -Wall -Wextra -framework Foundation tests/diagnostics/capability.m -o .build/tests/diagnostic-capability
.build/tests/diagnostic-capability
clang -fobjc-arc -fblocks -Wall -Wextra -framework Foundation diagnostics/Filter.m tests/diagnostics/filter.m -o .build/tests/diagnostic-filter
.build/tests/diagnostic-filter
clang -DAQ_REPORT_TEST -fobjc-arc -fblocks -Wno-unused-function -framework Foundation tests/diagnostics/logger.m diagnostics/Filter.m diagnostics/Report.m -o .build/tests/diagnostic-logger
.build/tests/diagnostic-logger
clang -DAQ_REPORT_TEST -fobjc-arc -fblocks -Wall -Wextra -framework Foundation diagnostics/Report.m tests/diagnostics/report.m -o .build/tests/diagnostic-report
.build/tests/diagnostic-report
python3 -m unittest discover -s tests/diagnostics -p 'test_*.py' -v
