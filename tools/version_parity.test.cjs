'use strict'

const test = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const { verifyVersionParity } = require('./check_version_parity.cjs')

function withTempFiles(versionObj, pubspecText, fn) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'eypa-version-parity-'))
  try {
    const versionJsonPath = path.join(dir, 'version.json')
    const pubspecYamlPath = path.join(dir, 'pubspec.yaml')
    fs.writeFileSync(versionJsonPath, JSON.stringify(versionObj), 'utf8')
    fs.writeFileSync(pubspecYamlPath, pubspecText, 'utf8')
    return fn({ versionJsonPath, pubspecYamlPath })
  } finally {
    fs.rmSync(dir, { recursive: true, force: true })
  }
}

test('verifyVersionParity passes against repository files', () => {
  const result = verifyVersionParity()
  assert.ok(result.displayVersion.length > 0)
  assert.ok(result.pubspecVersion.length > 0)
  assert.ok(Number.isInteger(result.versionCode) && result.versionCode > 0)
})

test('verifyVersionParity handles CRLF line endings in pubspec.yaml', () => {
  withTempFiles(
    { displayVersion: '0.6.1012A', pubspecVersion: '0.6.1012-alpha.1+10', versionCode: 10 },
    'name: eypa\r\nversion: 0.6.1012-alpha.1+10\r\n',
    paths => {
      const result = verifyVersionParity(paths)
      assert.equal(result.displayVersion, '0.6.1012A')
      assert.equal(result.versionCode, 10)
    },
  )
})

test('verifyVersionParity rejects mismatched pubspec.yaml version', () => {
  withTempFiles(
    { displayVersion: '0.6.1012A', pubspecVersion: '0.6.1012-alpha.1+10', versionCode: 10 },
    'name: eypa\nversion: 0.6.1012-alpha.1+9\n',
    paths => {
      assert.throws(() => verifyVersionParity(paths), /does not match/)
    },
  )
})

test('verifyVersionParity rejects invalid versionCode and unsafe characters', () => {
  withTempFiles(
    { displayVersion: '0.6.1012A', pubspecVersion: '0.6.1012-alpha.1+10', versionCode: 0 },
    'name: eypa\nversion: 0.6.1012-alpha.1+10\n',
    paths => {
      assert.throws(() => verifyVersionParity(paths), /Invalid versionCode/)
    },
  )

  withTempFiles(
    { displayVersion: '0.6.1012A\nmalicious=1', pubspecVersion: '0.6.1012-alpha.1+10', versionCode: 10 },
    'name: eypa\nversion: 0.6.1012-alpha.1+10\n',
    paths => {
      assert.throws(() => verifyVersionParity(paths), /Invalid displayVersion/)
    },
  )
})
