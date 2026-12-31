'use strict'

const fs = require('node:fs')
const path = require('node:path')

const REPO_ROOT = path.resolve(__dirname, '..')
const DEFAULT_VERSION_JSON = path.join(REPO_ROOT, 'tools', 'version.json')
const DEFAULT_PUBSPEC_YAML = path.join(REPO_ROOT, 'apps', 'eypa_flutter', 'pubspec.yaml')

const SAFE_SINGLE_LINE = /^[^\r\n`$;&|<>\\]+$/

function escapeRegex(value) {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
}

function verifyVersionParity({
  versionJsonPath = DEFAULT_VERSION_JSON,
  pubspecYamlPath = DEFAULT_PUBSPEC_YAML,
} = {}) {
  const versionData = JSON.parse(fs.readFileSync(versionJsonPath, 'utf8'))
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

  return {
    displayVersion,
    pubspecVersion,
    versionCode,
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
      + `pubspecVersion=${result.pubspecVersion}, versionCode=${result.versionCode}`,
    )
  } catch (error) {
    console.error(error?.message || String(error))
    process.exitCode = 1
  }
}

module.exports = {
  verifyVersionParity,
}
