#!/usr/bin/env bash

# Input directory (default to current dir if not provided)
ROOT_DIR="${1:-.}"

# Output file
OUTPUT_FILE="./.github/dependabot.yml"

# Clear output file (or comment this out if you want to append)
> "$OUTPUT_FILE"

# Optional: write header if needed
cat <<EOF >> "$OUTPUT_FILE"
# To get started with Dependabot version updates, you'll need to specify which
# package ecosystems to update and where the package manifests are located.
# Please see the documentation for all configuration options:
# https://docs.github.com/github/administering-a-repository/configuration-options-for-dependency-updates

version: 2
updates:
  - package-ecosystem: github-actions
    directory: "/"
    schedule:
      interval: "weekly"
      day: "monday"
    cooldown:
      default-days: 3
    open-pull-requests-limit: 5
    commit-message:
      prefix: "Dependabot (repo and reusable workflows): "
    labels:
      - "DevOps"
      - "dependencies"

EOF

# Loop through all subdirectories
for dir in "$ROOT_DIR"/*/; do
    # Remove trailing slash and extract folder name

    # Skip if not a directory
    [ -d "$dir" ] || continue

    dir_name="$(basename "$dir")"

    # Append template block
    cat <<EOF >> "$OUTPUT_FILE"
  - package-ecosystem: github-actions
    directory: "/$dir_name"
    schedule:
      interval: "weekly"
      day: "monday"
    cooldown:
      default-days: 3
    open-pull-requests-limit: 5
    commit-message:
      prefix: "Dependabot ($dir_name): "
    labels:
      - "DevOps"
      - "dependencies"

EOF

done

echo "Dependabot config generated in $OUTPUT_FILE"
