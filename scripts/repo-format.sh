#!/usr/bin/env bash
set -euo pipefail

case "${1:-}" in
--check) check=true ;;
--write) check=false ;;
*)
    printf 'Usage: %s --check|--write\n' "$0" >&2
    exit 2
    ;;
esac

cd "$(git rev-parse --show-toplevel)"
nix_files=()
python_files=()
shell_files=()
rust_files=()
markup_files=()
toml_files=()

while IFS= read -r -d '' path; do
    [[ -f "$path" && ! -L "$path" ]] || continue
    case "$path" in
    secrets | secrets/*) continue ;;
    *.nix) nix_files+=("$path") ;;
    *.py) python_files+=("$path") ;;
    *.sh) shell_files+=("$path") ;;
    *.rs) rust_files+=("$path") ;;
    *.md | *.yaml | *.yml | *.json) markup_files+=("$path") ;;
    *.toml) toml_files+=("$path") ;;
    esac
done < <(git ls-files --cached --others --exclude-standard -z | sort -zu)

status=0
run() {
    "$@" || status=1
}

if "$check"; then
    if (("${#nix_files[@]}")); then run nixfmt --check "${nix_files[@]}"; fi
    if (("${#python_files[@]}")); then run ruff format --check "${python_files[@]}"; fi
    if (("${#shell_files[@]}")); then run shfmt -d "${shell_files[@]}"; fi
    if (("${#rust_files[@]}")); then run rustfmt --edition 2021 --check "${rust_files[@]}"; fi
    if (("${#markup_files[@]}")); then run prettier --log-level warn --check "${markup_files[@]}"; fi
    if (("${#toml_files[@]}")); then run taplo format --check "${toml_files[@]}"; fi
else
    if (("${#nix_files[@]}")); then run nixfmt "${nix_files[@]}"; fi
    if (("${#python_files[@]}")); then run ruff format "${python_files[@]}"; fi
    if (("${#shell_files[@]}")); then run shfmt -w "${shell_files[@]}"; fi
    if (("${#rust_files[@]}")); then run rustfmt --edition 2021 "${rust_files[@]}"; fi
    if (("${#markup_files[@]}")); then run prettier --log-level warn --write "${markup_files[@]}"; fi
    if (("${#toml_files[@]}")); then run taplo format "${toml_files[@]}"; fi
fi

printf 'Checked scope: %d Nix, %d Python, %d shell, %d Rust, %d Markdown/YAML/JSON, %d TOML files\n' \
    "${#nix_files[@]}" "${#python_files[@]}" "${#shell_files[@]}" "${#rust_files[@]}" "${#markup_files[@]}" "${#toml_files[@]}"
exit "$status"
