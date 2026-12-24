#!/usr/bin/env bash
# Sourced by publish_mihomo_update.sh under set -euo pipefail.
check_proposal() {
  local commit="$1" parent="$2" paths
  if [[ "$(git show -s --format=%P "$commit")" != "$parent" ||
        "$(git show -s --format=%ae "$commit")" != 'github-actions[bot]@users.noreply.github.com' ||
        "$(git show -s --format=%s "$commit")" != "chore: update mihomo core to $LATEST_TAG" ||
        "$(git rev-parse "$commit:core/Clash.Meta")" != "$LATEST_SHA" ]]; then
    echo "::error::提案含人工提交、合并提交或内核版本已改变，保留原分支。" >&2
    return 1
  fi
  paths="$(git diff --name-only --no-renames "$parent" "$commit")"
  if ! grep -Fxq core/Clash.Meta <<<"$paths" ||
     grep -Evq '^core/(Clash\.Meta|go\.mod|go\.sum)$' <<<"$paths"; then
    echo "::error::内核提案混入其他文件，停止发布。" >&2
    return 1
  fi
}

guard_mihomo_update() {
  local refs current previous_base
  [[ "$BRANCH" == "codex/mihomo-core-$LATEST_TAG" ]] || return 1
  check_proposal "$HEAD_SHA" "$BETA_SHA"
  refs="$(git ls-remote --heads origin refs/heads/beta "refs/heads/$BRANCH" \
    "refs/heads/fix/mihomo-$LATEST_TAG" refs/heads/codex/mihomo-upstream-alignment)"
  current="$(awk '$2 == "refs/heads/beta" {print $1}' <<<"$refs")"
  if [[ "$current" != "$BETA_SHA" ]]; then
    echo "::error::验证期间 beta 已变化，请基于最新提交重新评估。" >&2
    return 1
  fi
  if grep -Eq 'refs/heads/(fix/mihomo-|codex/mihomo-upstream-alignment)' <<<"$refs"; then
    echo "::error::发现人工内核适配分支，暂停刷新机器人提案。" >&2
    return 1
  fi
  EXPECTED_HEAD="$(awk -v ref="refs/heads/$BRANCH" '$2 == ref {print $1}' <<<"$refs")"
  if [[ -n "$EXPECTED_HEAD" ]]; then
    # Checkout fetched all branches. If the branch changed mid-run and its
    # object is missing, fail closed instead of refreshing our lease.
    previous_base="$(git rev-parse "$EXPECTED_HEAD^")"
    if ! git merge-base --is-ancestor "$previous_base" "$BETA_SHA"; then
      echo "::error::旧提案与 beta 历史分叉，需人工核对，不覆盖旧分支。" >&2
      return 1
    fi
    check_proposal "$EXPECTED_HEAD" "$previous_base"
  fi
}
