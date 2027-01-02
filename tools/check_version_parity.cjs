'use strict'

const fs = require('node:fs')
const path = require('node:path')

const REPO_ROOT = path.resolve(__dirname, '..')
const DEFAULT_VERSION_JSON = path.join(REPO_ROOT, 'tools', 'version.json')
const DEFAULT_PUBSPEC_YAML = path.join(REPO_ROOT, 'apps', 'eypa_flutter', 'pubspec.yaml')
const DEFAULT_TOOLCHAINS_JSON = path.join(REPO_ROOT, 'tools', 'toolchains.json')
const DEFAULT_ANDROID_SETTINGS_GRADLE = path.join(REPO_ROOT, 'apps', 'eypa_flutter', 'android', 'settings.gradle.kts')
const DEFAULT_GRADLE_WRAPPER_PROPERTIES = path.join(
  REPO_ROOT,
  'apps',
  'eypa_flutter',
  'android',
  'gradle',
  'wrapper',
  'gradle-wrapper.properties',
)

const SAFE_SINGLE_LINE = /^[^\r\n`$;&|<>\\]+$/

function escapeRegex(value) {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
}

function readJsonFile(filePath) {
  return JSON.parse(fs.readFileSync(filePath, 'utf8').replace(/^\uFEFF/, ''))
}

function extractPubspecGitRef(pubspecContent, packageName) {
  const lines = pubspecContent.split('\n')
  const packagePattern = new RegExp(`^([ \\t]*)${escapeRegex(packageName)}:\\s*(?:#.*)?$`)

  for (let i = 0; i < lines.length; i++) {
    const pkgMatch = lines[i].match(packagePattern)
    if (!pkgMatch) {
      continue
    }
    const baseIndent = pkgMatch[1].length
    for (let j = i + 1; j < lines.length; j++) {
      const line = lines[j]
      if (/^\s*$/.test(line) || /^\s*#/.test(line)) {
        continue
      }
      const indentMatch = line.match(/^([ \t]*)/)
      const indent = indentMatch ? indentMatch[1].length : 0
      if (indent <= baseIndent) {
        break
      }
      const refMatch = line.match(/^\s+ref:\s*(?:"([^"\r\n]+)"|'([^'\r\n]+)'|([^\s#]+))\s*(?:#.*)?$/)
      if (refMatch) {
        return refMatch[1] ?? refMatch[2] ?? refMatch[3]
      }
    }
    return null
  }

  return null
}

function verifyToolchainParity({
  toolchainsJsonPath = DEFAULT_TOOLCHAINS_JSON,
  androidSettingsGradlePath = DEFAULT_ANDROID_SETTINGS_GRADLE,
  gradleWrapperPropertiesPath = DEFAULT_GRADLE_WRAPPER_PROPERTIES,
  pubspecYamlPath = DEFAULT_PUBSPEC_YAML,
} = {}) {
  const toolchainsData = readJsonFile(toolchainsJsonPath)
  const androidAgp = toolchainsData?.android?.agp
  const androidGradle = toolchainsData?.android?.gradle
  const androidKotlin = toolchainsData?.android?.kotlin
  const videoPlayerOhosRevision = toolchainsData?.video_player_ohos?.revision

  if (typeof androidAgp !== 'string' || !androidAgp.trim() || !SAFE_SINGLE_LINE.test(androidAgp)) {
    throw new Error(`Invalid android.agp in ${toolchainsJsonPath}: ${JSON.stringify(androidAgp)}`)
  }
  if (typeof androidGradle !== 'string' || !androidGradle.trim() || !SAFE_SINGLE_LINE.test(androidGradle)) {
    throw new Error(`Invalid android.gradle in ${toolchainsJsonPath}: ${JSON.stringify(androidGradle)}`)
  }
  if (typeof androidKotlin !== 'string' || !androidKotlin.trim() || !SAFE_SINGLE_LINE.test(androidKotlin)) {
    throw new Error(`Invalid android.kotlin in ${toolchainsJsonPath}: ${JSON.stringify(androidKotlin)}`)
  }
  if (
    typeof videoPlayerOhosRevision !== 'string'
    || !videoPlayerOhosRevision.trim()
    || !SAFE_SINGLE_LINE.test(videoPlayerOhosRevision)
  ) {
    throw new Error(
      `Invalid video_player_ohos.revision in ${toolchainsJsonPath}: ${JSON.stringify(videoPlayerOhosRevision)}`,
    )
  }

  const settingsContent = fs.readFileSync(androidSettingsGradlePath, 'utf8').replace(/\r\n/g, '\n')
  const agpMatch = settingsContent.match(
    /^\s*id\(\s*["']com\.android\.application["']\s*\)\s+version\s+["']([^"']+)["']/m,
  )
  const actualAgp = agpMatch ? agpMatch[1] : '<missing>'
  if (actualAgp !== androidAgp) {
    throw new Error(
      `settings.gradle.kts com.android.application version does not match tools/toolchains.json `
      + `(expected ${JSON.stringify(androidAgp)}, found ${JSON.stringify(actualAgp)})`,
    )
  }

  const kotlinMatch = settingsContent.match(
    /^\s*id\(\s*["']org\.jetbrains\.kotlin\.android["']\s*\)\s+version\s+["']([^"']+)["']/m,
  )
  const actualKotlin = kotlinMatch ? kotlinMatch[1] : '<missing>'
  if (actualKotlin !== androidKotlin) {
    throw new Error(
      `settings.gradle.kts org.jetbrains.kotlin.android version does not match tools/toolchains.json `
      + `(expected ${JSON.stringify(androidKotlin)}, found ${JSON.stringify(actualKotlin)})`,
    )
  }

  const wrapperContent = fs.readFileSync(gradleWrapperPropertiesPath, 'utf8').replace(/\r\n/g, '\n')
  const distributionUrlMatch = wrapperContent.match(/^distributionUrl=(.*)$/m)
  const distributionUrl = distributionUrlMatch ? distributionUrlMatch[1].trim() : ''
  const gradleVersionMatch = distributionUrl.match(/\/gradle-(.+?)-(?:bin|all)\.zip$/)
  const actualGradle = gradleVersionMatch ? gradleVersionMatch[1] : '<missing>'
  if (actualGradle !== androidGradle) {
    throw new Error(
      `gradle-wrapper.properties Gradle version does not match tools/toolchains.json `
      + `(expected ${JSON.stringify(androidGradle)}, found ${JSON.stringify(actualGradle)})`,
    )
  }

  const pubspecContent = fs.readFileSync(pubspecYamlPath, 'utf8').replace(/\r\n/g, '\n')
  const actualVideoPlayerOhosRevision = extractPubspecGitRef(pubspecContent, 'video_player_ohos') ?? '<missing>'
  if (actualVideoPlayerOhosRevision !== videoPlayerOhosRevision) {
    throw new Error(
      `pubspec.yaml video_player_ohos ref does not match tools/toolchains.json `
      + `(expected ${JSON.stringify(videoPlayerOhosRevision)}, found ${JSON.stringify(actualVideoPlayerOhosRevision)})`,
    )
  }

  return {
    androidAgp,
    androidGradle,
    androidKotlin,
    videoPlayerOhosRevision,
  }
}

function verifyVersionParity({
  versionJsonPath = DEFAULT_VERSION_JSON,
  pubspecYamlPath = DEFAULT_PUBSPEC_YAML,
  toolchainsJsonPath = DEFAULT_TOOLCHAINS_JSON,
  androidSettingsGradlePath = DEFAULT_ANDROID_SETTINGS_GRADLE,
  gradleWrapperPropertiesPath = DEFAULT_GRADLE_WRAPPER_PROPERTIES,
} = {}) {
  const versionData = readJsonFile(versionJsonPath)
  const { displayVersion, pubspecVersion, versionCode } = versionData

  if (typeof displayVersion !== 'string' || !displayVersion.trim() || !SAFE_SINGLE_LINE.test(displayVersion)) {
    throw new Error(`Invalid displayVersion in ${versionJsonPath}: ${JSON.stringify(displayVersion)}`)
  }
  if (typeof pubspecVersion !== 'string' || !pubspecVersion.trim() || !SAFE_SINGLE_LINE.test(pubspecVersion)) {
    throw new Error(`Invalid pubspecVersion in ${versionJsonPath}: ${JSON.stringify(pubspecVersion)}`)
  }
  if (!Number.isInteger(versionCode) || versionCode <= 0) {
    throw new Error(`Invalid versionCode in ${versionJsonPath}: expected positive integer, got ${JSON.stringify(versionCode)}`)
  }

  const pubspecContent = fs.readFileSync(pubspecYamlPath, 'utf8').replace(/\r\n/g, '\n')
  const expectedLine = new RegExp(`^version: ${escapeRegex(pubspecVersion)}\\s*$`, 'm')
  if (!expectedLine.test(pubspecContent)) {
    const actualMatch = pubspecContent.match(/^version:.*$/m)
    throw new Error(
      `pubspec.yaml version does not match tools/version.json `
      + `(expected "version: ${pubspecVersion}", found ${JSON.stringify(actualMatch ? actualMatch[0] : '<missing>')})`,
    )
  }

  const {
    androidAgp,
    androidGradle,
    androidKotlin,
    videoPlayerOhosRevision,
  } = verifyToolchainParity({
    toolchainsJsonPath,
    androidSettingsGradlePath,
    gradleWrapperPropertiesPath,
    pubspecYamlPath,
  })

  return {
    displayVersion,
    pubspecVersion,
    versionCode,
    androidAgp,
    androidGradle,
    androidKotlin,
    videoPlayerOhosRevision,
  }
}

if (require.main === module) {
  try {
    const result = verifyVersionParity()
    if (process.env.GITHUB_OUTPUT) {
      fs.appendFileSync(
        process.env.GITHUB_OUTPUT,
        `display_version=${result.displayVersion}\nversion_code=${result.versionCode}\n`,
        'utf8',
      )
    }
    console.log(
      `Version parity OK: displayVersion=${result.displayVersion}, `
      + `pubspecVersion=${result.pubspecVersion}, versionCode=${result.versionCode}, `
      + `androidAgp=${result.androidAgp}, androidGradle=${result.androidGradle}, `
      + `androidKotlin=${result.androidKotlin}, videoPlayerOhosRevision=${result.videoPlayerOhosRevision}`,
    )
  } catch (error) {
    console.error(error?.message || String(error))
    process.exitCode = 1
  }
}

module.exports = {
  verifyVersionParity,
  verifyToolchainParity,
}
