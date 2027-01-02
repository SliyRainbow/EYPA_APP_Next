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

const DEFAULT_OHOS_REVISION = '97e9265ae2ab44c913d5d943ad68bec0c07a040e'

function defaultToolchains(overrides = {}) {
  return {
    android: {
      agp: '8.11.1',
      gradle: '8.14',
      kotlin: '2.2.20',
      ...(overrides.android || {}),
    },
    video_player_ohos: {
      revision: DEFAULT_OHOS_REVISION,
      ...(overrides.video_player_ohos || {}),
    },
  }
}

const DEFAULT_SETTINGS_TEXT = [
  'plugins {',
  '    id("com.android.application") version "8.11.1" apply false',
  '    id("org.jetbrains.kotlin.android") version "2.2.20" apply false',
  '}',
  '',
].join('\n')

const DEFAULT_WRAPPER_TEXT = 'distributionUrl=https\\://services.gradle.org/distributions/gradle-8.14-bin.zip\n'

const DEFAULT_PUBSPEC_TEXT = [
  'name: eypa',
  'version: 0.6.1012-alpha.1+10',
  'dependencies:',
  '  video_player_ohos:',
  '    git:',
  '      url: https://atomgit.com/CPF-Flutter/flutter_packages.git',
  '      path: packages/video_player/video_player_ohos',
  `      ref: ${DEFAULT_OHOS_REVISION}`,
  '',
].join('\n')

function withTempToolchainFiles(toolchainsObj, settingsText, wrapperText, pubspecText, fn) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'eypa-toolchain-parity-'))
  try {
    const toolchainsJsonPath = path.join(dir, 'toolchains.json')
    const androidSettingsGradlePath = path.join(dir, 'settings.gradle.kts')
    const gradleWrapperPropertiesPath = path.join(dir, 'gradle-wrapper.properties')
    const pubspecYamlPath = path.join(dir, 'pubspec.yaml')
    fs.writeFileSync(toolchainsJsonPath, JSON.stringify(toolchainsObj), 'utf8')
    fs.writeFileSync(androidSettingsGradlePath, settingsText, 'utf8')
    fs.writeFileSync(gradleWrapperPropertiesPath, wrapperText, 'utf8')
    fs.writeFileSync(pubspecYamlPath, pubspecText, 'utf8')
    return fn({
      toolchainsJsonPath,
      androidSettingsGradlePath,
      gradleWrapperPropertiesPath,
      pubspecYamlPath,
    })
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
  assert.ok(result.androidKotlin.length > 0)
  assert.ok(result.videoPlayerOhosRevision.length > 0)
})

test('verifyVersionParity handles CRLF line endings in pubspec.yaml', () => {
  withTempFiles(
    { displayVersion: '0.6.1012A', pubspecVersion: '0.6.1012-alpha.1+10', versionCode: 10 },
    DEFAULT_PUBSPEC_TEXT.replace(/\n/g, '\r\n'),
    paths => {
      const result = verifyVersionParity(paths)
      assert.equal(result.displayVersion, '0.6.1012A')
      assert.equal(result.versionCode, 10)
      assert.equal(result.videoPlayerOhosRevision, DEFAULT_OHOS_REVISION)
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

test('verifyToolchainParity accepts matching AGP, Gradle, Kotlin, and video_player_ohos pins (including CRLF and quotes)', () => {
  const pubspecWithOtherGitDep = [
    'name: eypa',
    'dependencies:',
    '  other_git_dep:',
    '    git:',
    '      url: https://example.com/other.git',
    '      ref: 0000000000000000000000000000000000000000',
    '  video_player_ohos:',
    '    git:',
    '      url: https://atomgit.com/CPF-Flutter/flutter_packages.git',
    '      path: packages/video_player/video_player_ohos',
    `      ref: '${DEFAULT_OHOS_REVISION}'`,
    '  another_git_dep:',
    '    git:',
    '      url: https://example.com/another.git',
    '      ref: 1111111111111111111111111111111111111111',
    '',
  ].join('\r\n')

  withTempToolchainFiles(
    defaultToolchains(),
    [
      'plugins {',
      '    id(\'com.android.application\') version \'8.11.1\' apply false',
      '    id(\'org.jetbrains.kotlin.android\') version \'2.2.20\' apply false',
      '}',
      '',
    ].join('\r\n'),
    'distributionUrl=https\\://services.gradle.org/distributions/gradle-8.14-bin.zip\r\n',
    pubspecWithOtherGitDep,
    paths => {
      const result = verifyToolchainParity(paths)
      assert.equal(result.androidAgp, '8.11.1')
      assert.equal(result.androidGradle, '8.14')
      assert.equal(result.androidKotlin, '2.2.20')
      assert.equal(result.videoPlayerOhosRevision, DEFAULT_OHOS_REVISION)
    },
  )
})

test('verifyToolchainParity rejects mismatched AGP version in settings.gradle.kts', () => {
  withTempToolchainFiles(
    defaultToolchains(),
    [
      'plugins {',
      '    id("com.android.application") version "9.5.3" apply false',
      '    id("org.jetbrains.kotlin.android") version "2.2.20" apply false',
      '}',
      '',
    ].join('\n'),
    DEFAULT_WRAPPER_TEXT,
    DEFAULT_PUBSPEC_TEXT,
    paths => {
      assert.throws(
        () => verifyToolchainParity(paths),
        /settings\.gradle\.kts com\.android\.application version does not match tools\/toolchains\.json/,
      )
    },
  )
})

test('verifyToolchainParity rejects mismatched Kotlin version in settings.gradle.kts', () => {
  withTempToolchainFiles(
    defaultToolchains(),
    [
      'plugins {',
      '    id("com.android.application") version "8.11.1" apply false',
      '    id("org.jetbrains.kotlin.android") version "2.2.21" apply false',
      '}',
      '',
    ].join('\n'),
    DEFAULT_WRAPPER_TEXT,
    DEFAULT_PUBSPEC_TEXT,
    paths => {
      assert.throws(
        () => verifyToolchainParity(paths),
        /settings\.gradle\.kts org\.jetbrains\.kotlin\.android version does not match tools\/toolchains\.json/,
      )
    },
  )
})

test('verifyToolchainParity rejects mismatched Gradle wrapper version in gradle-wrapper.properties', () => {
  withTempToolchainFiles(
    defaultToolchains(),
    DEFAULT_SETTINGS_TEXT,
    'distributionUrl=https\\://services.gradle.org/distributions/gradle-9.9.4-bin.zip\n',
    DEFAULT_PUBSPEC_TEXT,
    paths => {
      assert.throws(
        () => verifyToolchainParity(paths),
        /gradle-wrapper\.properties Gradle version does not match tools\/toolchains\.json/,
      )
    },
  )
})

test('verifyToolchainParity rejects mismatched or unscoped video_player_ohos ref in pubspec.yaml', () => {
  withTempToolchainFiles(
    defaultToolchains(),
    DEFAULT_SETTINGS_TEXT,
    DEFAULT_WRAPPER_TEXT,
    [
      'name: eypa',
      'dependencies:',
      '  video_player_ohos:',
      '    git:',
      '      url: https://atomgit.com/CPF-Flutter/flutter_packages.git',
      '      ref: "deadbeefdeadbeefdeadbeefdeadbeefdeadbeef"',
      '',
    ].join('\n'),
    paths => {
      assert.throws(
        () => verifyToolchainParity(paths),
        /pubspec\.yaml video_player_ohos ref does not match tools\/toolchains\.json/,
      )
    },
  )

  // Ensure an unrelated git dependency's ref does not satisfy a video_player_ohos block without ref
  withTempToolchainFiles(
    defaultToolchains(),
    DEFAULT_SETTINGS_TEXT,
    DEFAULT_WRAPPER_TEXT,
    [
      'name: eypa',
      'dependencies:',
      '  video_player_ohos:',
      '    git:',
      '      url: https://atomgit.com/CPF-Flutter/flutter_packages.git',
      '  other_git_dep:',
      '    git:',
      '      url: https://example.com/other.git',
      `      ref: ${DEFAULT_OHOS_REVISION}`,
      '',
    ].join('\n'),
    paths => {
      assert.throws(
        () => verifyToolchainParity(paths),
        /pubspec\.yaml video_player_ohos ref does not match tools\/toolchains\.json/,
      )
    },
  )
})

test('verifyToolchainParity rejects missing or unsafe manifest fields in toolchains.json', () => {
  withTempToolchainFiles(
    { android: { agp: '8.11.1', gradle: '8.14' }, video_player_ohos: { revision: DEFAULT_OHOS_REVISION } },
    DEFAULT_SETTINGS_TEXT,
    DEFAULT_WRAPPER_TEXT,
    DEFAULT_PUBSPEC_TEXT,
    paths => {
      assert.throws(() => verifyToolchainParity(paths), /Invalid android\.kotlin/)
    },
  )

  withTempToolchainFiles(
    { android: { agp: '8.11.1', gradle: '8.14', kotlin: '2.2.20' } },
    DEFAULT_SETTINGS_TEXT,
    DEFAULT_WRAPPER_TEXT,
    DEFAULT_PUBSPEC_TEXT,
    paths => {
      assert.throws(() => verifyToolchainParity(paths), /Invalid video_player_ohos\.revision/)
    },
  )

  withTempToolchainFiles(
    defaultToolchains({ android: { kotlin: '2.2.20\nmalicious' } }),
    DEFAULT_SETTINGS_TEXT,
    DEFAULT_WRAPPER_TEXT,
    DEFAULT_PUBSPEC_TEXT,
    paths => {
      assert.throws(() => verifyToolchainParity(paths), /Invalid android\.kotlin/)
    },
  )
})

test('verifyVersionParity fails when Android toolchain drifts from tools/toolchains.json', () => {
  withTempFiles(
    { displayVersion: '0.6.1012A', pubspecVersion: '0.6.1012-alpha.1+10', versionCode: 10 },
    DEFAULT_PUBSPEC_TEXT,
    versionPaths => {
      withTempToolchainFiles(
        defaultToolchains(),
        [
          'plugins {',
          '    id("com.android.application") version "9.5.3" apply false',
          '    id("org.jetbrains.kotlin.android") version "2.2.20" apply false',
          '}',
          '',
        ].join('\n'),
        DEFAULT_WRAPPER_TEXT,
        DEFAULT_PUBSPEC_TEXT,
        toolchainPaths => {
          assert.throws(
            () => verifyVersionParity({ ...toolchainPaths, ...versionPaths }),
            /com\.android\.application version does not match/,
          )
        },
      )
    },
  )
})
