import path from 'path'
import fs from 'fs'
import crypto from 'crypto'
import { spawnSync } from 'child_process'
import { injectNativeModules } from 'flutter-hvigor-plugin'
const { prepareOhosPlugins, withOhosLock } = require('./flutter_plugins.cjs')

// Hvigor requires real module paths on the project's drive. SDKs stay in their
// shared installation; only SDK-hosted native plugin sources need a local copy.
const nativeRoot = fs.realpathSync.native(__dirname)
const flutterRoot = path.dirname(nativeRoot)
const manifestPath = path.join(flutterRoot, '.flutter-plugins-dependencies')

function readLocalProperty(name: string) {
  const propertiesPath = path.join(nativeRoot, 'local.properties')
  if (!fs.existsSync(propertiesPath)) return undefined
  for (const line of fs.readFileSync(propertiesPath, 'utf8').split(/\r?\n/)) {
    const match = /^([^#=]+)=?(.*)$/.exec(line)
    if (match?.[1].trim() !== name) continue
    return match[2].trim().replace(/^['"]|['"]$/g, '').replace(/\\\\/g, '\\')
  }
  return undefined
}

function resolveOhosFlutterSdk() {
  const candidates = [
    readLocalProperty('flutter.sdk'),
    process.env.EYPA_FLUTTER_OHOS_SDK,
    process.env.FLUTTER_OHOS_SDK,
    process.env.USERPROFILE ? path.join(process.env.USERPROFILE, 'flutter-ohos') : undefined,
  ]
  for (const candidate of candidates) {
    if (!candidate) continue
    const resolved = path.resolve(candidate)
    if (fs.existsSync(path.join(resolved, 'bin', 'flutter.bat'))) return resolved
  }
  return undefined
}

function ensureDevEcoEnvironment() {
  const sdkHome = readLocalProperty('hwsdk.dir')
  if (sdkHome && fs.existsSync(sdkHome)) {
    if (!process.env.DEVECO_SDK_HOME || !fs.existsSync(process.env.DEVECO_SDK_HOME)) {
      process.env.DEVECO_SDK_HOME = sdkHome
    }
    if (!process.env.HOS_SDK_HOME || !fs.existsSync(process.env.HOS_SDK_HOME)) {
      process.env.HOS_SDK_HOME = sdkHome
    }
    const baseSdkHome = path.join(sdkHome, 'default')
    if (fs.existsSync(baseSdkHome) &&
        (!process.env.OHOS_BASE_SDK_HOME || !fs.existsSync(process.env.OHOS_BASE_SDK_HOME))) {
      process.env.OHOS_BASE_SDK_HOME = baseSdkHome
    }
  }
  const nodeHome = readLocalProperty('nodejs.dir')
  if (nodeHome && fs.existsSync(nodeHome) &&
      (!process.env.NODE_HOME || !fs.existsSync(process.env.NODE_HOME))) {
    process.env.NODE_HOME = nodeHome
  }
}

// DevEco can invoke Hvigor immediately after an Android build. In that case
// the official Flutter SDK has replaced package_config.json and the generated
// plugin manifest. Restore the OHOS dependency graph before native modules are
// injected so the manual DevEco build uses the same lockfile as the CLI build.
function syncOhosPackages(ohosSdk: string) {
  const flutterCommand = path.join(ohosSdk, 'bin', 'flutter.bat')
  withOhosLock(flutterRoot, () => {
    const pubCache = path.resolve(flutterRoot, '..', '..', '.cache', 'pub-ohos')
    const result = spawnSync(flutterCommand, ['pub', 'get', '--enforce-lockfile'], {
      cwd: flutterRoot,
      env: {
        ...process.env,
        PUB_CACHE: pubCache,
        GIT_CONFIG_COUNT: '1',
        GIT_CONFIG_KEY_0: 'core.longpaths',
        GIT_CONFIG_VALUE_0: 'true',
        GIT_LFS_SKIP_SMUDGE: '1',
        PATH: `${path.join(ohosSdk, 'bin')}${path.delimiter}${process.env.PATH ?? ''}`,
      },
      encoding: 'utf8',
      shell: true,
    })
    if (result.status !== 0) {
      const details = `${result.stdout ?? ''}${result.stderr ?? ''}`.trim()
      throw new Error(`OHOS Flutter dependency synchronization failed${details ? `\n${details}` : ''}`)
    }
  })
}

ensureDevEcoEnvironment()
const ohosSdk = resolveOhosFlutterSdk()
if (!ohosSdk) throw new Error('Set flutter.sdk in ohos/local.properties to the pinned Flutter OHOS SDK.')
const manifest = prepareOhosPlugins(flutterRoot, ohosSdk, syncOhosPackages)
const pluginOhosDirs: string[] = []
for (const plugin of manifest.plugins.ohos) {
  if (plugin.native_build === false) continue
  if (!/^[a-z0-9_]+$/.test(plugin.name)) throw new Error('Invalid native plugin name')
  let moduleRoot = fs.realpathSync.native(path.join(plugin.path, 'ohos'))
  if (path.parse(moduleRoot).root.toLowerCase() !== path.parse(nativeRoot).root.toLowerCase()) {
    const pluginRoot = path.resolve(flutterRoot, '../../.cache/harmony-sdk-plugins', plugin.name)
    const destination = path.join(pluginRoot, 'ohos')
    fs.mkdirSync(pluginRoot, { recursive: true })
    fs.cpSync(moduleRoot, destination, {
      recursive: true,
      filter: (source) => {
        const relative = path.relative(moduleRoot, source)
        return !relative.split(path.sep).some((part) =>
          ['build', 'oh_modules', '.hvigor', '.cxx', '.git', 'BuildProfile.ets', 'oh-package-lock.json5'].includes(part))
      },
    })
    moduleRoot = fs.realpathSync.native(destination)
  }
  pluginOhosDirs.push(moduleRoot)
  plugin.path = path.dirname(moduleRoot) + path.sep
}
fs.writeFileSync(manifestPath, JSON.stringify(manifest))

injectNativeModules(nativeRoot, flutterRoot)

// Guard against stale ArkTS `modules.abc` record hashes (`cannot find record
// @ohos+flutter_ohos@.../index`) when switching between CLI and DevEco Studio
// or between x86_64 and arm64 HAR artifacts.
const hash = crypto.createHash('sha256')
const ohpmDir = path.join(nativeRoot, 'oh_modules', '.ohpm')
if (fs.existsSync(ohpmDir)) {
  for (const name of fs.readdirSync(ohpmDir).sort()) {
    hash.update(`ohpm:${name}\n`)
  }
}
const harDir = path.join(nativeRoot, 'har')
if (fs.existsSync(harDir)) {
  for (const name of fs.readdirSync(harDir).sort()) {
    const stat = fs.statSync(path.join(harDir, name))
    if (stat.isFile()) hash.update(`har:${name}:${stat.size}:${Math.trunc(stat.mtimeMs)}\n`)
  }
}
for (const lockRel of ['oh_modules/.ohpm/lock.json5', 'entry/oh-package-lock.json5']) {
  const lockFile = path.join(nativeRoot, lockRel)
  if (fs.existsSync(lockFile)) hash.update(fs.readFileSync(lockFile))
}
const currentStamp = hash.digest('hex')
const stampFile = path.join(nativeRoot, 'entry', 'build', '.flutter_ohpm_stamp')
const previousStamp = fs.existsSync(stampFile) ? fs.readFileSync(stampFile, 'utf8').trim() : ''
if (previousStamp !== currentStamp) {
  for (const moduleDir of [path.join(nativeRoot, 'entry'), ...pluginOhosDirs]) {
    for (const sub of ['cache', 'intermediates']) {
      const target = path.join(moduleDir, 'build', 'default', sub)
      if (fs.existsSync(target)) {
        fs.rmSync(target, { recursive: true, force: true })
      }
    }
  }
  fs.mkdirSync(path.dirname(stampFile), { recursive: true })
  fs.writeFileSync(stampFile, `${currentStamp}\n`)
}
