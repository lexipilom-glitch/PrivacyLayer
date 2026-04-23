#!/usr/bin/env bash
# ============================================================
# PrivacyLayer — ZK Testing Pipeline (ZK-065)
# ============================================================
# Runs the complete ZK validation stack from a clean pull:
#   1. Noir ZK circuit tests
#   2. SDK ZK tests
#   3. Deterministic artifact rebuild checks
#   4. Manifest hash validation
#
# This script can be run locally by contributors to reproduce CI.
# ============================================================

set -e

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PATH="$HOME/.nargo/bin:$PATH"

# ── Prérequis ──────────────────────────────────────────────────
command -v nargo >/dev/null 2>&1 || { echo -e "\033[0;31m❌ nargo not found — install via: curl -L https://raw.githubusercontent.com/noir-lang/noirup/main/install | bash\033[0m"; exit 1; }
command -v node  >/dev/null 2>&1 || { echo -e "\033[0;31m❌ node not found\033[0m"; exit 1; }

GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m'

header() { echo -e "\n${YELLOW}══════════════════════════════${NC}"; echo -e "${YELLOW}  $1${NC}"; echo -e "${YELLOW}══════════════════════════════${NC}"; }
fail() { echo -e "${RED}❌ $1${NC}"; exit 1; }
pass() { echo -e "${GREEN}✅ $1${NC}"; }

# ──────────────────────────────────────────────────────────────
# 1. Noir Circuit Tests
# ──────────────────────────────────────────────────────────────
header "1. Noir Circuit Tests (nargo test)"
cd "$ROOT_DIR/circuits"
if nargo test; then
    pass "All circuit tests passed."
else
    fail "Circuit tests failed."
fi

# ──────────────────────────────────────────────────────────────
# 2. SDK ZK Tests
# ──────────────────────────────────────────────────────────────
header "2. SDK ZK Tests (npm test)"
if [ ! -d "$ROOT_DIR/sdk/node_modules" ]; then
    npm --prefix "$ROOT_DIR/sdk" install
fi
if npm --prefix "$ROOT_DIR/sdk" test; then
    pass "SDK ZK tests passed."
else
    fail "SDK ZK tests failed."
fi

# ──────────────────────────────────────────────────────────────
# 3. Artifact Rebuild Checks
# ──────────────────────────────────────────────────────────────
header "3. Deterministic Artifact Rebuild"
cd "$ROOT_DIR/circuits"
if nargo compile; then
    pass "Artifacts compiled successfully."
else
    fail "Artifact compilation failed."
fi

# ──────────────────────────────────────────────────────────────
# 4. Manifest Validation
# ──────────────────────────────────────────────────────────────
header "4. Manifest Hash Validation"
cd "$ROOT_DIR"

node - "$ROOT_DIR" <<'EOF'
const { createHash } = require('crypto');
const fs   = require('fs');
const path = require('path');

const ROOT_DIR   = process.argv[2];
const TARGET_DIR = path.join(ROOT_DIR, 'circuits', 'target');
const MANIFEST   = path.join(ROOT_DIR, 'artifacts', 'zk', 'manifest.json');
const ARTIFACT_EXT = ['.json'];

if (!fs.existsSync(MANIFEST)) {
  console.error(`❌ Manifest not found: ${MANIFEST}`);
  process.exit(1);
}
const expected = JSON.parse(fs.readFileSync(MANIFEST, 'utf8'));

function sha256(filePath) {
  return createHash('sha256').update(fs.readFileSync(filePath)).digest('hex');
}

function walk(d) {
  const results = [];
  for (const entry of fs.readdirSync(d, { withFileTypes: true })) {
    const full = path.join(d, entry.name);
    if (entry.isDirectory()) results.push(...walk(full));
    else if (ARTIFACT_EXT.includes(path.extname(entry.name))) results.push(full);
  }
  return results;
}

const artifacts = walk(TARGET_DIR);
let failures = 0;

for (const filePath of artifacts) {
  const name   = path.basename(filePath);
  const actual = sha256(filePath);

  if (!(name in expected)) {
    console.warn(`⚠️  No reference hash for newly generated artifact: ${name}`);
    continue;
  }
  if (actual !== expected[name]) {
    console.error(`❌ Corrupted artifact diff detected — ${name}`);
    console.error(`   expected : ${expected[name]}`);
    console.error(`   actual   : ${actual}`);
    failures++;
  } else {
    console.log(`✅ ${name} matches manifest hash.`);
  }
}

for (const name of Object.keys(expected)) {
  const found = artifacts.some(p => path.basename(p) === name);
  if (!found) {
    console.error(`❌ Expected artifact missing from target: ${name}`);
    failures++;
  }
}

if (failures > 0) {
  console.error(`\n❌ ${failures} artifact(s) failed validation!`);
  process.exit(1);
}
console.log('\n✅ All ZK artifacts correctly validated against manifest.');
EOF

pass "Manifest validation successful."

echo -e "\n${GREEN}🎉 ZK Pipeline completed successfully!${NC}"
