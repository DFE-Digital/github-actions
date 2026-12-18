#!/usr/bin/env bash
# Copies postgresql-*.yml workflow templates into each repo's .github/workflows folder,
# replaces the postgres-tools stub block in each repo's Makefile, then commits and
# pushes the changes on the given branch.
# Usage: update-repos.sh -b <branch> -m <commit message>
# Repos are listed one per line in repos.csv (next to this script) and resolved as sibling
# folders of this repository, or under BASE_DIR if set.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATES_DIR="${SCRIPT_DIR}/../templates"
REPOS_FILE="${SCRIPT_DIR}/repos.csv"
STUB_FILE="${SCRIPT_DIR}/../makefile/postgres-tools-stub.tpl"
STUB_START="# start postgres-tools-stub.tpl"
STUB_END="# end postgres-tools-stub.tpl"
BASE_DIR="${BASE_DIR:-$(cd "${SCRIPT_DIR}/../../.." && pwd)}"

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
[[ -f "${STUB_FILE}" ]] || { echo "ERROR: ${STUB_FILE} not found" >&2; exit 1; }
[[ -f "${REPOS_FILE}" ]] || { echo "ERROR: ${REPOS_FILE} not found" >&2; exit 1; }

shopt -s nullglob
templates=("${TEMPLATES_DIR}"/postgresql-*.yml)
if [[ ${#templates[@]} -eq 0 ]]; then
  echo "ERROR: no postgresql-*.yml files found in ${TEMPLATES_DIR}" >&2
  exit 1
fi

# Replaces the block between the stub start/end delimiters with the contents of the stub
# file, which itself contains the delimiters. The delimiters are the start line with the
# ruler line directly above it and the end line with the ruler line directly below it;
# no other lines are removed. If neither delimiter is present the block is appended.
update_makefile() {
  local makefile="$1" tmp has_start=0 has_end=0 start_line end_line

  grep -qxF "${STUB_START}" "${makefile}" && has_start=1
  grep -qxF "${STUB_END}" "${makefile}" && has_end=1

  if [[ ${has_start} -eq 0 && ${has_end} -eq 0 ]]; then
    if [[ -s "${makefile}" ]]; then
      [[ -z "$(tail -c1 "${makefile}")" ]] || printf '\n' >> "${makefile}"
      printf '\n' >> "${makefile}"
    fi
    cat "${STUB_FILE}" >> "${makefile}"
    echo "Appended postgres-tools stub to ${makefile}"
    return 0
  fi

  if [[ ${has_start} -eq 0 || ${has_end} -eq 0 ]]; then
    echo "WARNING: only one stub delimiter found in ${makefile}, Makefile not updated" >&2
    return 1
  fi

  start_line="$(grep -nxF "${STUB_START}" "${makefile}" | head -1 | cut -d: -f1)"
  end_line="$(grep -nxF "${STUB_END}" "${makefile}" | head -1 | cut -d: -f1)"
  if [[ ${end_line} -le ${start_line} ]]; then
    echo "WARNING: stub end delimiter precedes start in ${makefile}, Makefile not updated" >&2
    return 1
  fi

  tmp="$(mktemp)"
  awk -v start="${STUB_START}" -v end="${STUB_END}" -v stub="${STUB_FILE}" '
    BEGIN { getline ruler < stub; close(stub) }
    function flush_prev() { if (have_prev) print prev; have_prev = 0 }
    check_ruler { check_ruler = 0; if ($0 == ruler) next }
    in_block {
      if ($0 == end) { in_block = 0; check_ruler = 1 }
      next
    }
    $0 == start && !done {
      if (have_prev && prev != ruler) print prev
      have_prev = 0
      while ((getline line < stub) > 0) print line
      close(stub)
      in_block = 1; done = 1
      next
    }
    { flush_prev(); prev = $0; have_prev = 1 }
    END { flush_prev() }
  ' "${makefile}" > "${tmp}"

  cat "${tmp}" > "${makefile}"
  rm -f "${tmp}"
}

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

  makefile=""
  for candidate in makefile Makefile; do
    if [[ -f "${repo_dir}/${candidate}" ]]; then
      makefile="${repo_dir}/${candidate}"
      break
    fi
  done
  if [[ -z "${makefile}" ]]; then
    echo "WARNING: no Makefile found in ${repo_dir}" >&2
  elif update_makefile "${makefile}"; then
    git -C "${repo_dir}" add -- "${makefile}"
  fi

  if git -C "${repo_dir}" diff --cached --quiet; then
    echo "No changes to commit"
    continue
  fi

  git -C "${repo_dir}" commit -m "${MESSAGE}"
  git -C "${repo_dir}" push -u origin "${BRANCH}"
done < "${REPOS_FILE}"
