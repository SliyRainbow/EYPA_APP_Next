'use strict'

const test = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const { verifyVersionParity, verifyToolchainParity } = require('./check_version_parity.cjs')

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

function withTempToolchainFiles(toolchainsObj, settingsText, wrapperText, fn) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'eypa-toolchain-parity-'))
  try {
    const toolchainsJsonPath = path.join(dir, 'toolchains.json')
    const androidSettingsGradlePath = path.join(dir, 'settings.gradle.kts')
    const gradleWrapperPropertiesPath = path.join(dir, 'gradle-wrapper.properties')
    fs.writeFileSync(toolchainsJsonPath, JSON.stringify(toolchainsObj), 'utf8')
    fs.writeFileSync(androidSettingsGradlePath, settingsText, 'utf8')
    fs.writeFileSync(gradleWrapperPropertiesPath, wrapperText, 'utf8')
    return fn({ toolchainsJsonPath, androidSettingsGradlePath, gradleWrapperPropertiesPath })
  } finally {
    fs.rmSync(dir, { recursive: true, force: true })
  }
}

test('verifyVersionParity passes against repository files', () => {
  const result = verifyVersionParity()
  assert.ok(result.displayVersion.length > 0)
  assert.ok(result.pubspecVersion.length > 0)
  assert.ok(Number.isInteger(result.versionCode) && result.versionCode > 0)
  assert.ok(result.androidAgp.length > 0)
  assert.ok(result.androidGradle.length > 0)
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

test('verifyToolchainParity accepts matching AGP and Gradle pins (including CRLF)', () => {
  withTempToolchainFiles(
    { android: { agp: '8.11.1', gradle: '8.14' } },
    'plugins {\r\n    id("com.android.application") version "8.11.1" apply false\r\n}\r\n',
    'distributionUrl=https\\://services.gradle.org/distributions/gradle-8.14-bin.zip\r\n',
    paths => {
      const result = verifyToolchainParity(paths)
      assert.equal(result.androidAgp, '8.11.1')
      assert.equal(result.androidGradle, '8.14')
    },
  )
})

test('verifyToolchainParity rejects mismatched AGP version in settings.gradle.kts', () => {
  withTempToolchainFiles(
    { android: { agp: '8.11.1', gradle: '8.14' } },
    'plugins {\n    id("com.android.application") version "9.5.3" apply false\n}\n',
    'distributionUrl=https\\://services.gradle.org/distributions/gradle-8.14-bin.zip\n',
    paths => {
      assert.throws(
        () => verifyToolchainParity(paths),
        /settings\.gradle\.kts com\.android\.application version does not match tools\/toolchains\.json/,
      )
    },
  )
})

test('verifyToolchainParity rejects mismatched Gradle wrapper version in gradle-wrapper.properties', () => {
  withTempToolchainFiles(
    { android: { agp: '8.11.1', gradle: '8.14' } },
    'plugins {\n    id("com.android.application") version "8.11.1" apply false\n}\n',
    'distributionUrl=https\\://services.gradle.org/distributions/gradle-9.9.4-bin.zip\n',
    paths => {
      assert.throws(
        () => verifyToolchainParity(paths),
        /gradle-wrapper\.properties Gradle version does not match tools\/toolchains\.json/,
      )
    },
  )
})

test('verifyVersionParity fails when Android toolchain drifts from tools/toolchains.json', () => {
  withTempFiles(
    { displayVersion: '0.6.1012A', pubspecVersion: '0.6.1012-alpha.1+10', versionCode: 10 },
    'name: eypa\nversion: 0.6.1012-alpha.1+10\n',
    versionPaths => {
      withTempToolchainFiles(
        { android: { agp: '8.11.1', gradle: '8.14' } },
        'plugins {\n    id("com.android.application") version "9.5.3" apply false\n}\n',
        'distributionUrl=https\\://services.gradle.org/distributions/gradle-8.14-bin.zip\n',
        toolchainPaths => {
          assert.throws(
            () => verifyVersionParity({ ...versionPaths, ...toolchainPaths }),
            /com\.android\.application version does not match/,
          )
        },
      )
    },
  )
})
