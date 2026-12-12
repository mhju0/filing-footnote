#!/usr/bin/env bash
# Invoked inside the verification command's heavy xcode slot.
set -euo pipefail
run=$1
edition="$PWD/.local/ff-release-20261205/verified/footnote.sqlite"
shasum -a 256 --quiet -c "$(dirname "$edition")/pins.sha256"
echo "238b5a6c1968ff8392b1b2a4df17f1b7572e3544b134313669f4e66e601c4be1  $edition" | shasum -a 256 -c -
(
  cd backend
  ../.venv/bin/python -m app.build.verify "$edition" --release --pinned ../.local/ff03-rebuild/pinned
  ../.venv/bin/python -m app.build.faithfulness eval --show
  PYTHONPATH=. ../.venv/bin/python ../scripts/check-edition.py "$edition"
)
swift test --package-path ios/FootnoteKit --enable-code-coverage --scratch-path "$run/kit" > "$run/kit.log" 2>&1
grep -E "Test run with [0-9]+ tests .* passed" "$run/kit.log"
cp "$(find "$run/kit" -name FootnoteKit.json -print -quit)" "$run/kit.json"
bash scripts/remediation-parity.sh "$run" ios/FootnoteKit/Tests/FootnoteKitTests/Fixtures/footnote.sqlite \
  dist/footnote.sqlite .memory/audit/scale10.sqlite .memory/audit/scale100.sqlite "$edition"
swiftc -O -whole-module-optimization ios/FootnoteKit/Sources/FootnoteKit/*.swift .memory/audit/main.swift -o "$run/bench"
/usr/bin/time -l "$run/bench" ios/FootnoteKit/Tests/FootnoteKitTests/Fixtures/footnote.sqlite \
  dist/footnote.sqlite .memory/audit/scale10.sqlite .memory/audit/scale100.sqlite "$edition" > "$run/profile.log" 2>&1
.venv/bin/python scripts/check-remediation-profile.py "$run/profile.log"
id=
cleanup() {
  if [[ -n "$id" ]]; then
    xcrun simctl shutdown "$id" || true
    xcrun simctl delete "$id"
    id=
  fi
}
trap cleanup EXIT
suite() {
  local tag=$1 scheme=$2 destination=$3
  shift 3
  mkdir "$run/$tag-shots"
  TEST_RUNNER_FOOTNOTE_EARLIER_SHOTS="$run/$tag-shots" xcodebuild test \
    -project ios/Footnote.xcodeproj -scheme "$scheme" -destination "$destination" \
    -derivedDataPath "$run/build" -parallel-testing-enabled NO -enableCodeCoverage YES \
    -resultBundlePath "$run/$tag.xcresult" CODE_SIGNING_ALLOWED=NO "$@" > "$run/$tag.log" 2>&1
  grep -F '** TEST SUCCEEDED **' "$run/$tag.log"
  if [[ $tag != mac ]]; then
    for appearance in light dark ax; do
      compgen -G "$run/$tag-shots/*-earlier-$appearance.png" > /dev/null
    done
  fi
  xcrun xccov view --report --json "$run/$tag.xcresult" > "$run/$tag.json"
}
suite mac Footnote platform=macOS "FOOTNOTE_BUNDLE=$edition"
cmp "$edition" "$run/build/Build/Products/Debug/Footnote.app/Contents/Resources/footnote.sqlite"
for tag in mini phone tablet; do
  case "$tag" in
    mini) device=iPhone-13-mini ;;
    phone) device=iPhone-17-Pro ;;
    tablet) device=iPad-Pro-11-inch-M5-12GB ;;
  esac
  id=$(xcrun simctl create "FootnoteCheck-$tag-$$" "com.apple.CoreSimulator.SimDeviceType.$device" com.apple.CoreSimulator.SimRuntime.iOS-27-2)
  xcrun simctl bootstatus "$id" -b
  dest="platform=iOS Simulator,id=$id"
  core=FootnoteUITests/CoreFlowUITests
  if [[ $tag == mini ]]; then
    suite mini FootnoteUITests "$dest" "-only-testing:$core/testEarlierNoticesOpenFromTheFullList" \
      "-only-testing:$core/testEarlierSectionLight" "-only-testing:$core/testEarlierSectionDark" \
      "-only-testing:$core/testEarlierSectionAccessibilitySize"
  else
    suite "$tag" FootnoteUITests "$dest"
    grep -E "Test Case .*testBrowseFilingsMovesVoiceOverToTheQuarter.* passed" "$run/$tag.log"
    grep -E "Test Case .*testEarlierNoticesOpenFromTheFullList.* passed" "$run/$tag.log"
    allowed_skips='WalkthroughUITests'
    if [[ $tag == phone ]]; then
      allowed_skips+='|testPortrait(OpensWithCompanyList|SearchOpensTheSelectedFiling)'
    else
      for portrait in testPortraitOpensWithCompanyList testPortraitSearchOpensTheSelectedFiling; do
        grep -E "Test Case .*$portrait.* passed" "$run/$tag.log"
      done
    fi
    if grep -E 'Test Case .* skipped' "$run/$tag.log" | grep -Ev "$allowed_skips"; then
      exit 1
    fi
    grep -E 'Executed ([5-9][6-9]|[6-9][0-9]|[1-9][0-9]{2,}) tests, .*0 failures' "$run/$tag.log"
  fi
  cleanup
done
rm -rf "$run/build" "$run/kit"
