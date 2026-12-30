#!/usr/bin/env bash
# No credentials, real project or deployment. The emulator configuration binds to loopback.
set -euo pipefail
cd "$(dirname "$0")/../.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cp firebase.json firestore.indexes.json firestore.rules storage.rules Tests/Firebase/rules.mjs "$work/"
cp Tests/Firebase/server.cjs Tests/Firebase/passkeys.cjs Tests/Firebase/account.cjs "$work/"
mkdir "$work/functions"
cp functions/*.js "$work/functions/"
cd "$work"
npm install --prefix "$work" --ignore-scripts --no-save --no-audit --no-fund \
  firebase-tools@14.27.0 firebase@12.19.0 @firebase/rules-unit-testing@5.0.2 firebase-admin@13 firebase-functions@6 @simplewebauthn/server@14 nodemailer@7
CI=1 ./node_modules/.bin/firebase emulators:exec --project demo-trendy \
  --only firestore,storage 'node rules.mjs && node server.cjs && node passkeys.cjs && node account.cjs'
