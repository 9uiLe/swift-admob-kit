#!/usr/bin/env bash
# Run the repo SwiftLint check, then prove the free-function rule rejects a sample
# and still accepts methods and operator declarations.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SWIFTLINT="${SWIFTLINT:-swiftlint}"

if [[ -z "${LINUX_SOURCEKIT_LIB_PATH:-}" ]] && command -v swift >/dev/null 2>&1; then
  swift_lib="$(cd "$(dirname "$(command -v swift)")/../lib" && pwd)"
  if [[ -f "$swift_lib/libsourcekitdInProc.so" ]]; then
    export LINUX_SOURCEKIT_LIB_PATH="$swift_lib/libsourcekitdInProc.so"
    export LD_LIBRARY_PATH="$swift_lib:${LD_LIBRARY_PATH:-}"
  fi
fi

if [[ -z "${LINUX_SOURCEKIT_LIB_PATH:-}" ]]; then
  for candidate in /opt/swift-*/usr/lib/libsourcekitdInProc.so; do
    if [[ -f "$candidate" ]]; then
      export LINUX_SOURCEKIT_LIB_PATH="$candidate"
      export LD_LIBRARY_PATH="$(dirname "$candidate"):${LD_LIBRARY_PATH:-}"
      break
    fi
  done
fi

if ! command -v "$SWIFTLINT" >/dev/null 2>&1; then
  echo "swiftlint is not on PATH. Set SWIFTLINT to the binary." >&2
  exit 1
fi

echo "SwiftLint on the repository"
"$SWIFTLINT" lint --strict --config "$ROOT/.swiftlint.yml" "$ROOT"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat >"$TMP/Violation.swift" <<'EOF'
public func topLevelIsForbidden() {}

enum Box {
    static func allowed() {}
}
EOF

cat >"$TMP/Allowed.swift" <<'EOF'
enum Gate {
    static func open() {}
    func close() {}
    static func == (lhs: Gate, rhs: Gate) -> Bool { true }
}

extension Gate {
    func reopen() {}
    public func status() -> String { "closed" }
}

infix operator ???
EOF

echo "SwiftLint should reject a top-level function"
set +e
violation_output="$("$SWIFTLINT" lint --strict --config "$ROOT/.swiftlint.yml" "$TMP/Violation.swift" 2>&1)"
violation_status=$?
set -e
printf '%s\n' "$violation_output"
if [[ "$violation_status" -eq 0 ]]; then
  echo "expected SwiftLint to fail on a top-level function" >&2
  exit 1
fi
if ! printf '%s\n' "$violation_output" | grep -q "no_top_level_function"; then
  echo "expected the no_top_level_function rule to report the sample" >&2
  exit 1
fi

echo "SwiftLint should allow methods, extensions, and operators"
"$SWIFTLINT" lint --strict --config "$ROOT/.swiftlint.yml" "$TMP/Allowed.swift"

echo "SwiftLint rule check passed"
