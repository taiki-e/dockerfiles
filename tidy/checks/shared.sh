#!/bin/false
# SPDX-License-Identifier: Apache-2.0 OR MIT
# shellcheck shell=bash # not executable

error() {
  if [[ -n "${GITHUB_ACTIONS:-}" ]]; then
    printf '::error::%s\n' "$*"
  else
    printf >&2 'error: %s\n' "$*"
  fi
  should_fail=1
}
info() {
  printf >&2 'info: %s\n' "$*"
}
print_fenced() {
  printf '=======================================\n'
  printf '%s' "$*"
  printf '=======================================\n\n'
}
check_diff() {
  # Compare the union of this stage's paths against the host index.
  if [[ $# -eq 0 ]]; then
    set -- .
  fi
  printf '%s\0' "$@" >>/.tidy-diff
}
check_config() {
  if [[ ! -e "$1" ]]; then
    error "could not found $1 in the repository root${2:-}"
  fi
}
check_unused() {
  local kind="$1"
  shift
  local res
  res=$(ls_files "$@")
  if [[ -n "${res}" ]]; then
    error "the following files are unused because there is no ${kind}; consider removing them"
    print_fenced "${res}"$'\n'
  fi
}
check_alt() {
  local recommended=$1
  local not_recommended=$2
  if [[ -n "$3" ]]; then
    error "please use ${recommended} instead of ${not_recommended} for consistency"
    print_fenced "$3"$'\n'
  fi
}
check_hidden() {
  for file in "$@"; do
    check_alt ".${file}" "${file}" "$(LC_ALL=C comm -23 <(ls_files "*${file}") <(ls_files "*.${file}"))"
  done
}
sed_rhs_escape() {
  sed -E 's/\\/\\\\/g; s/\&/\\\&/g; s/\//\\\//g' <<<"$1"
}

# shellcheck disable=SC2034
should_fail=''

LC_ALL=C mapfile -d '' -t tracked_files </.tidy-files
ls_files() {
  local path pattern include_symlink=''
  if [[ "${1:-}" == '--include-symlink' ]]; then
    include_symlink=1
    shift
  fi
  if [[ $# -eq 0 ]]; then
    set -- '*'
  fi
  for path in "${tracked_files[@]}"; do
    for pattern in "$@"; do
      # shellcheck disable=SC2053 # Match the caller's glob.
      [[ "${path}" == ${pattern} ]] || continue
      if [[ -z "${include_symlink}" ]] && [[ -L "${path}" ]]; then
        break
      fi
      if [[ "${path}" == -* ]]; then
        path="./${path}"
      fi
      printf '%s\n' "${path}"
      break
    done
  done | LC_ALL=C sort -u
}
