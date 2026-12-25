#!/bin/sh

set -eu

usage() {
  cat <<'EOF'
Usage:
  tools/version-history.sh --app-id <id>
  tools/version-history.sh --bundle-identifier <bundle-id>

Environment:
  IPATOOL_BIN              ipatool executable to use (default: ipatool)
  VERSION_HISTORY_DELAY    delay between metadata requests (default: 0.2)

Output:
  Tab-separated external version ID, display version, and release date.
EOF
}

selector_flag=
selector_value=

while [ "$#" -gt 0 ]; do
  case "$1" in
    -i|--app-id)
      [ "$#" -ge 2 ] || {
        echo "error: $1 requires a value" >&2
        usage >&2
        exit 2
      }
      selector_flag=--app-id
      selector_value=$2
      shift 2
      ;;
    -b|--bundle-identifier)
      [ "$#" -ge 2 ] || {
        echo "error: $1 requires a value" >&2
        usage >&2
        exit 2
      }
      selector_flag=--bundle-identifier
      selector_value=$2
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "error: unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [ -z "$selector_flag" ]; then
  echo "error: either --app-id or --bundle-identifier is required" >&2
  usage >&2
  exit 2
fi

ipatool_bin=${IPATOOL_BIN:-ipatool}
request_delay=${VERSION_HISTORY_DELAY:-0.2}

if ! command -v "$ipatool_bin" >/dev/null 2>&1; then
  echo "error: ipatool executable not found: $ipatool_bin" >&2
  exit 1
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "error: jq is required" >&2
  exit 1
fi

tmp_file=$(mktemp "${TMPDIR:-/tmp}/ipatool-version-history.XXXXXX")
trap 'rm -f "$tmp_file"' EXIT HUP INT TERM

versions_json=$(
  "$ipatool_bin" list-versions \
    "$selector_flag" "$selector_value" \
    --format json
)

printf '%s\n' "$versions_json" |
  jq -r 'select(.externalVersionIdentifiers != null) | .externalVersionIdentifiers[]' \
  >"$tmp_file"

if [ ! -s "$tmp_file" ]; then
  echo "error: no historical version identifiers were returned" >&2
  exit 1
fi

printf 'externalVersionId\tdisplayVersion\treleaseDate\n'

while IFS= read -r version_id; do
  if metadata_json=$(
    "$ipatool_bin" get-version-metadata \
      "$selector_flag" "$selector_value" \
      --external-version-id "$version_id" \
      --format json
  ); then
    row=$(
      printf '%s\n' "$metadata_json" |
        jq -r '
          select(.displayVersion != null) |
          [.externalVersionID, .displayVersion, .releaseDate] |
          @tsv
        '
    )

    if [ -n "$row" ]; then
      printf '%s\n' "$row"
    else
      printf 'warning: metadata missing for external version ID %s\n' "$version_id" >&2
    fi
  else
    printf 'warning: failed to resolve external version ID %s\n' "$version_id" >&2
  fi

  if [ "$request_delay" != "0" ]; then
    sleep "$request_delay"
  fi
done <"$tmp_file"
