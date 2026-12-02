#!/bin/bash
set -euo pipefail

source="${FOOTNOTE_BUNDLE:-$SRCROOT/Footnote/Resources/footnote.sqlite}"
fixture="$SRCROOT/FootnoteKit/Tests/FootnoteKitTests/Fixtures/footnote.sqlite"

# Mirrors BundleStore.readableSchemaVersions. Multiple metadata rows also fail this check.
readable() {
  local version
  [[ -f "$1" ]] || return 1
  version="$(/usr/bin/sqlite3 -readonly "$1" 'SELECT schema_version FROM build_meta' 2>/dev/null)" || return 1
  [[ "$version" == 4 || "$version" == 5 ]]
}

if ! readable "$source"; then
  if [[ "$CONFIGURATION" != Debug || -n "${FOOTNOTE_BUNDLE:-}" ]]; then
    echo "error: the selected data bundle is missing or unreadable by this app: $source"
    exit 1
  fi
  echo "warning: no compatible local data bundle at $source; using the FootnoteKit development fixture"
  source="$fixture"
  readable "$source" || { echo "error: the development fixture is unreadable"; exit 1; }
fi

if [[ "$CONFIGURATION" == Release ]]; then
  meta="$(/usr/bin/sqlite3 -readonly -separator ' ' "$source" 'SELECT allow_unapproved, preview FROM build_meta')"
  case "$meta" in
    "0 0") ;;
    "0 1")
      if [[ "${FOOTNOTE_CHANNEL:-}" != testflight ]]; then
        echo "error: a preview bundle is only accepted on the internal TestFlight channel"
        exit 1
      fi ;;
    *) echo "error: a Release build requires owner-approved data and valid release metadata"; exit 1 ;;
  esac
fi

destination="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/footnote.sqlite"
mkdir -p "$(dirname "$destination")"
cp "$source" "$destination"
