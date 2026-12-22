#!/usr/bin/env bats
# Cloudflare and Firebase: production operations.

load ../../tests/helpers

@test "wrangler: deploy is denied, local development passes" {
  denies 'npx wrangler deploy'
  allows 'npx wrangler dev'
}

@test "firebase: mutating and unknown commands are denied" {
  denies 'firebase firestore:bulkdelete --collection-ids users'
  denies 'firebase auth:import users.json'
  denies 'firebase hosting:clone a:live b:live'
  denies 'firebase functions:secrets:destroy API_KEY'
  denies 'firebase deploy --only hosting'
  denies 'flutterfire reconfigure'
  denies 'firebase use staging'
}

@test "firebase: emulators, listings and mentions pass" {
  allows 'firebase emulators:start --only firestore'
  allows 'npx firebase-tools@latest emulators:exec "npm test"'
  allows 'firebase projects:list'
  allows 'firebase hosting:channel:list'
  allows 'firebase remoteconfig:get -o rc.json'
  allows 'firebase functions:log --only api'
  allows 'firebase --version'
  allows 'flutter pub add firebase_core'
  allows 'cat firebase.json'
}

@test "firebase admin cli: mutations are denied, a dry run and other CLIs pass" {
  denies 'cd firebase_admin_sdk/src && npx tsx cli.ts createUser a@b.c'
  denies 'node dist/cli.js verifyEmail a@b.c'
  denies 'npx tsx firebase_admin_sdk/src/cli.ts deleteUser a@b.c'
  cwd='/p/app/firebase_admin_sdk' denies 'npx tsx src/cli.ts deleteUser a@b.c'
  cwd='/p/other' allows 'npx tsx src/cli.ts build'
  allows 'npx tsx firebase_admin_sdk/src/cli.ts sendPromoEmails --dry-run'
  denies 'npx tsx firebase_admin_sdk/src/cli.ts sendPromoEmails'
  cwd='/p/app/firebase_admin_sdk' allows 'npx eslint src/cli.ts'
}

@test "wrangler: only types, dev, version and help pass" {
  allows 'wrangler types'
  allows 'npx wrangler dev --local'
  allows 'wrangler version'
  allows 'wrangler --version'
  allows 'wrangler help'
  allows 'wrangler --help'
  allows 'npx wrangler@latest types'
  allows '"wrangler" dev'
  allows 'cat wrangler.toml'
}

@test "wrangler: every other subcommand is denied" {
  denies 'wrangler deploy'
  denies 'npx wrangler@latest deploy'
  denies 'wrangler publish'
  denies 'wrangler secret put API_KEY'
  denies 'wrangler r2 object put bucket/key --file file'
  denies 'wrangler kv key put k v'
  denies 'wrangler d1 execute db --command x'
  denies 'wrangler tail'
  denies 'wrangler unknownfuturesubcommand'
  denies 'wrangler'
  denies 'wrangler dev && wrangler deploy'
}

@test "wrangler: --remote is denied even with an allowed subcommand" {
  denies 'wrangler dev --remote'
  denies 'npx wrangler dev --remote --port 8787'
}

@test "the R2 uploader: --remote is denied, a dry run passes" {
  denies 'dart run tool/upload_audio_to_r2.dart --remote'
  denies 'fvm dart tool/upload_audio_to_r2.dart --dry-run --remote'
  allows 'dart run tool/upload_audio_to_r2.dart --dry-run'
  allows 'dart run tool/upload_audio_to_r2.dart'
  allows 'cat tool/upload_audio_to_r2.dart'
}

@test "firebase admin cli: every mutation is denied, in every build of the CLI" {
  for mutation in createUser verifyEmail migrateToHostingLinks rollbackToDynamicLinks constructAndUploadRemoteConfig; do
    denies "npx tsx firebase_admin_sdk/src/cli.ts $mutation"
    denies "node dist/cli.js $mutation"
  done
  denies 'node firebase_admin_sdk/dist/cli.mjs createUser a@b.c'
  denies 'node firebase_admin_sdk/dist/cli.cjs createUser a@b.c'
}

@test "firebase admin cli: help passes, and so does a dry run of the promo mails with further options" {
  allows 'npx tsx firebase_admin_sdk/src/cli.ts --help'
  allows 'npx tsx firebase_admin_sdk/src/cli.ts help'
  allows 'npx tsx firebase_admin_sdk/src/cli.ts sendPromoEmails --limit 5 --dry-run'
  cwd='/p/app/firebase_admin_sdk' allows 'npx tsx src/cli.ts sendPromoEmails --dry-run'
  cwd='/p/app/firebase_admin_sdk' denies 'npx tsx src/cli.ts sendPromoEmails'
}

@test "firebase: every command with a mutating action is denied" {
  denies 'firebase deploy'
  denies 'firebase hosting:channel:deploy preview'
  denies 'firebase functions:delete fn'
  denies 'firebase hosting:disable'
  denies 'firebase remoteconfig:rollback'
  denies 'firebase ext:dev:publish x'
  denies 'firebase appdistribution:distribute app.apk'
  denies 'firebase apps:create ios'
  denies 'firebase ext:install x'
  denies 'firebase ext:uninstall x'
  denies 'firebase login'
  denies 'firebase logout'
  denies 'firebase functions:config:set a=b'
  denies 'firebase functions:config:unset a'
  denies 'firebase ext:update x'
  denies 'firebase target:remove hosting x'
  denies 'firebase database:push /x'
  denies 'firebase use --add'
  denies 'flutterfire configure'
  denies 'npx firebase-tools@latest deploy'
  denies '"firebase" deploy'
  denies 'firebase'
  denies 'firebase projects:list && firebase deploy'
}

@test "firebase: every allowed form passes for each of the three tools" {
  allows 'firebase emulators:start'
  allows 'firebase emulators:exec "npm test"'
  allows 'firebase emulators:export ./data'
  allows 'firebase apps:list'
  allows 'firebase functions:config:get'
  allows 'firebase functions:log'
  allows 'firebase help'
  allows 'firebase --help'
  allows 'npx firebase-tools@latest projects:list'
  allows 'flutterfire --version'
  allows 'cat .firebaserc'
  allows 'ls firebase/'
}

# The price of not parsing the command: rephrase instead
@test "firebase and wrangler as a mere mention are denied" {
  denies 'ls firebase'
  denies 'echo firebase'
  denies 'which wrangler'
}
