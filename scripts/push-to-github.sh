#!/usr/bin/env bash
# push-to-github.sh — Create GitHub repository and push project to it
#
# Usage:
#   sh scripts/push-to-github.sh <github-username> [repo-name] [private|public]
#
# Requires one of the two:
#   a) gh CLI installed and authenticated -> creates repository automatically
#   b) Empty repository created manually   -> connects and pushes

set -euo pipefail

USER="${1:-}"
REPO="${2:-apex-ai-lab}"
VIS="${3:-private}"

if [ -z "$USER" ]; then
  echo "Usage: sh scripts/push-to-github.sh <github-username> [repo-name] [private|public]"
  echo "Example : sh scripts/push-to-github.sh myname apex-ai-lab private"
  exit 1
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

echo "──────────────────────────────────────────────"
echo " Push to GitHub"
echo "  User       : $USER"
echo "  Repository : $REPO"
echo "  Visibility : $VIS"
echo "──────────────────────────────────────────────"

# ── Pre-push security check ────────────────────────
echo
echo "▶ Security check..."
if git ls-files | grep -iE 'env\.local|credential|\.pem$|\.key$|wallet|\.netrc'; then
  echo "❌ Sensitive tracked file found. Remove it before pushing:"
  echo "   git rm --cached <file>"
  exit 1
fi
echo "  ✅ No sensitive files"

# ── Verify commits exist ───────────────────────────
if ! git rev-parse HEAD > /dev/null 2>&1; then
  echo "❌ No commits found. Run: git add -A && git commit -m 'initial'"
  exit 1
fi

git branch -M main

# ── Path A: gh CLI ─────────────────────────────────
if command -v gh > /dev/null 2>&1 && gh auth status > /dev/null 2>&1; then
  echo
  echo "▶ Using gh CLI..."
  gh repo create "$USER/$REPO" \
    --"$VIS" \
    --source=. \
    --remote=origin \
    --description "Oracle APEX AI Engineering Lab — APEX 26.1 + APEXlang + multi-role AI pipeline" \
    --push
  echo
  echo "✅ Done. Repository: https://github.com/$USER/$REPO"
  exit 0
fi

# ── Path B: Manual ─────────────────────────────────
echo
echo "⚠️  gh CLI is unavailable or not authenticated."
echo
echo "Create the empty repository manually first:"
echo "  1. Open https://github.com/new"
echo "  2. Name: $REPO"
echo "  3. Visibility: $VIS"
echo "  4. ❗ Do not add README, .gitignore, or LICENSE (leave it completely empty)"
echo "  5. Create repository"
echo
read -r -p "Did you create the empty repository? [y/N] " ans
[[ "$ans" == "y" || "$ans" == "Y" ]] || { echo "Cancelled."; exit 1; }

if git remote get-url origin > /dev/null 2>&1; then
  git remote set-url origin "https://github.com/$USER/$REPO.git"
else
  git remote add origin "https://github.com/$USER/$REPO.git"
fi

echo
echo "▶ Pushing..."
echo "  When prompted for password, use a Personal Access Token (not account password)."
echo "  Create one from: https://github.com/settings/tokens  (scope: repo)"
echo

git push -u origin main

echo
echo "✅ Done. Repository: https://github.com/$USER/$REPO"
