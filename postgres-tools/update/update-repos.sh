#!/usr/bin/env bash
# Copies postgresql-*.yml workflow templates into each repo's .github/workflows folder,
# then commits and pushes the changes on the given branch.
# Usage: update-repos.sh -b <branch> -m <commit message>
# Repos are listed one per line in templates/repos.csv and resolved as sibling
# folders of this repository, or under BASE_DIR if set.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATES_DIR="${SCRIPT_DIR}/templates"
REPOS_FILE="${SCRIPT_DIR}/repos.csv"
BASE_DIR="${BASE_DIR:-$(cd "${SCRIPT_DIR}/../.." && pwd)}"

usage() {
  echo "Usage: $0 -b <branch> -m <commit message>" >&2
  exit 1
}

BRANCH=""
MESSAGE=""
while getopts "b:m:" opt; do
  case "${opt}" in
    b) BRANCH="${OPTARG}" ;;
    m) MESSAGE="${OPTARG}" ;;
    *) usage ;;
  esac
done

[[ -n "${BRANCH}" && -n "${MESSAGE}" ]] || usage
[[ -f "${REPOS_FILE}" ]] || { echo "ERROR: ${REPOS_FILE} not found" >&2; exit 1; }

shopt -s nullglob
templates=("${TEMPLATES_DIR}"/postgresql-*.yml)
if [[ ${#templates[@]} -eq 0 ]]; then
  echo "ERROR: no postgresql-*.yml files found in ${TEMPLATES_DIR}" >&2
  exit 1
fi

# "|| [[ -n ${repo} ]]" handles a final line without a trailing newline
while IFS= read -r repo || [[ -n "${repo}" ]]; do
  repo="${repo%%,*}"
  repo="${repo//[$'\r ']/}"
  [[ -n "${repo}" ]] || continue

  repo_dir="${BASE_DIR}/${repo}"
  if [[ ! -d "${repo_dir}/.git" ]]; then
    echo "WARNING: ${repo_dir} is not a git repository, skipping" >&2
    continue
  fi

  echo "==> ${repo}"

  current="$(git -C "${repo_dir}" rev-parse --abbrev-ref HEAD)"
  if [[ "${current}" != "${BRANCH}" ]]; then
    git -C "${repo_dir}" fetch origin
    if git -C "${repo_dir}" show-ref --verify --quiet "refs/heads/${BRANCH}"; then
      git -C "${repo_dir}" checkout "${BRANCH}"
    elif git -C "${repo_dir}" show-ref --verify --quiet "refs/remotes/origin/${BRANCH}"; then
      git -C "${repo_dir}" checkout -b "${BRANCH}" --track "origin/${BRANCH}"
    else
      git -C "${repo_dir}" checkout -b "${BRANCH}"
    fi
  fi

  target="${repo_dir}/.github/workflows"
  mkdir -p "${target}"
  cp -v "${templates[@]}" "${target}/"

  git -C "${repo_dir}" add -- ".github/workflows/postgresql-*.yml"
  if git -C "${repo_dir}" diff --cached --quiet; then
    echo "No changes to commit"
    continue
  fi

  git -C "${repo_dir}" commit -m "${MESSAGE}"
  git -C "${repo_dir}" push -u origin "${BRANCH}"
done < "${REPOS_FILE}"
