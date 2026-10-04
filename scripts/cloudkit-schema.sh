#!/bin/bash
# Compares IronPath's CloudKit schema between the development and production environments.
#
#   scripts/cloudkit-schema.sh            diff production against development (exit 1 if they differ)
#   scripts/cloudkit-schema.sh export ENV print the schema for development or production
#
# Needs a CloudKit management token: CloudKit Console > Settings > Tokens & Keys, then
#   xcrun cktool save-token --type management
set -euo pipefail

TEAM_ID="WN5AK2E86G"
CONTAINER_ID="iCloud.com.kotrs.IronPath"

export_schema() {
    xcrun cktool export-schema --team-id "$TEAM_ID" --container-id "$CONTAINER_ID" --environment "$1" --output-file "$2"
}

if ! xcrun cktool get-teams >/dev/null 2>&1; then
    echo "No CloudKit management token found." >&2
    echo "Create one in CloudKit Console > Settings > Tokens & Keys, then run:" >&2
    echo "  xcrun cktool save-token --type management" >&2
    exit 2
fi

case "${1:-diff}" in
    export)
        env="${2:?usage: $0 export development|production}"
        out="$(mktemp)"
        export_schema "$env" "$out"
        cat "$out"
        rm -f "$out"
        ;;
    diff)
        dir="$(mktemp -d)"
        trap 'rm -rf "$dir"' EXIT
        export_schema development "$dir/development.ckdb"
        export_schema production "$dir/production.ckdb"
        if diff -u "$dir/production.ckdb" "$dir/development.ckdb"; then
            echo "Production schema matches development."
        else
            echo
            echo "Production is missing the changes above. Deploy them in CloudKit Console >"
            echo "$CONTAINER_ID > Schema > Deploy Schema Changes."
            exit 1
        fi
        ;;
    *)
        echo "usage: $0 [diff | export development|production]" >&2
        exit 64
        ;;
esac
