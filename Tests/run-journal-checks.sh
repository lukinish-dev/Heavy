#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
command -v swift >/dev/null || { echo "Swift is required to run the journal checks." >&2; exit 127; }

# Run the app's Foundation-only models without linking the iOS UI.
{
    awk '/^import Foundation$/ { model = 1 } /^struct JournalFile:/ { exit } model' Podhod/PodhodApp.swift
    printf '\n'
    sed -n '1,$p' Tests/JournalChecks.swift
} | swift -
