#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
SWIFTC="${SWIFTC:-swiftc}"
SWIFT_FORMAT="${SWIFT_FORMAT:-swift-format}"
TASK_TEMP="$(mktemp -d "${TMPDIR:-/tmp}/glassifai-ui-check.XXXXXX")"
trap 'rm -rf "$TASK_TEMP"' EXIT

APP_SOURCES=()
while IFS= read -r path; do APP_SOURCES+=("$path"); done < <(find ios/GlassifAI ios/GlassifAITests -name '*.swift' -type f | sort)
"$SWIFTC" -frontend -parse -swift-version 5 "${APP_SOURCES[@]}"
echo "PASS: Swift syntax parsed (no Apple SDK type checking or iOS build)."

"$SWIFTC" -swift-version 5 -module-cache-path "$TASK_TEMP/module-cache" \
  ios/GlassifAI/Runtime/ConversationPresentation.swift \
  ios/GlassifAI/Settings/CaptureSource.swift \
  ios/GlassifAI/Runtime/CameraControls.swift \
  ios/GlassifAI/Runtime/PhoneAudioOutput.swift \
  ios/GlassifAITests/CameraControlTests.swift \
  ios/GlassifAITests/ConversationPresentationTests.swift \
  scripts/validation/PresentationTestRunner.swift \
  -o "$TASK_TEMP/presentation-tests"
"$TASK_TEMP/presentation-tests"

python3 scripts/validation/check-project.py

git diff --check
if command -v "$SWIFT_FORMAT" >/dev/null 2>&1; then
  CHANGED_SWIFT=()
  while IFS= read -r path; do CHANGED_SWIFT+=("$path"); done < <(python3 scripts/validation/check-project.py --list-swift)
  "$SWIFT_FORMAT" lint --strict "${CHANGED_SWIFT[@]}"
else
  echo "SKIP: swift-format is not installed."
fi
echo "PASS: Linux UI checks. Apple build, rendering and device checks remain pending."
