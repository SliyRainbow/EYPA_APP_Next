const fs = require('node:fs')
const path = require('node:path')
const { fileURLToPath, pathToFileURL } = require('node:url')

function readJson(file) {
  try {
    return JSON.parse(fs.readFileSync(file, 'utf8'))
  } catch (error) {
    if (error.code === 'ENOENT' || error instanceof SyntaxError) return null
    throw error
  }
}

// Flutter OH's pub get also rewrites android/local.properties even when
// DevEco only requests a HAP. Keep the Android Studio SDK selection intact.
function withOhosLock(root, run) {
  const lock = path.join(root, 'pubspec.lock')
  const ohosLock = path.join(root, 'pubspec.ohos.lock')
  const android = path.join(root, 'android', 'local.properties')
  if (!fs.existsSync(ohosLock)) throw new Error('Missing pubspec.ohos.lock')
  const originalLock = fs.readFileSync(lock)
  const originalAndroid = fs.existsSync(android) ? fs.readFileSync(android) : null
  try {
    fs.copyFileSync(ohosLock, lock)
    run()
  } finally {
    fs.writeFileSync(lock, originalLock)
    if (originalAndroid !== null) {
      fs.writeFileSync(android, originalAndroid)
    } else if (fs.existsSync(android)) {
      fs.unlinkSync(android)
    }
  }
}

// A partial Pub Git checkout can leave package_config.json pointing to an
// absent package. Flutter can still report success and omit the federated
// implementation from both generated registrants.
function readOhosPlugins(root, sdk) {
  const configPath = path.join(root, '.dart_tool', 'package_config.json')
  const config = readJson(configPath)
  const manifest = readJson(path.join(root, '.flutter-plugins-dependencies'))
  if (!Array.isArray(config?.packages) || !Array.isArray(manifest?.plugins?.ohos)) return null

  function packageRoot(name) {
    const uri = config.packages.find(entry => entry?.name === name)?.rootUri
    if (typeof uri !== 'string' || !uri) return null
    try {
      return fileURLToPath(new URL(uri, pathToFileURL(configPath)))
    } catch {
      return null
    }
  }
  const flutter = packageRoot('flutter')
  if (!flutter || path.relative(flutter, path.join(sdk, 'packages', 'flutter'))) return null

  const player = packageRoot('video_player_ohos')
  const plugin = manifest.plugins.ohos.find(entry => entry?.name === 'video_player_ohos')
  if (!player || typeof plugin?.path !== 'string' || !plugin.path || plugin.native_build === false ||
      path.relative(player, plugin.path) ||
      !fs.existsSync(path.join(player, 'pubspec.yaml')) ||
      !fs.existsSync(path.join(player, 'lib', 'video_player_ohos.dart')) ||
      !fs.existsSync(path.join(player, 'ohos', 'Index.ets'))) return null

  const native = path.join(root, 'ohos', 'entry', 'src', 'main', 'ets', 'plugins', 'GeneratedPluginRegistrant.ets')
  if (!fs.existsSync(native) || !fs.readFileSync(native, 'utf8').includes('new VideoPlayerPlugin(')) return null
  return manifest
}

function prepareOhosPlugins(root, sdk, syncPackages) {
  let manifest = readOhosPlugins(root, sdk)
  if (!manifest) {
    syncPackages(sdk)
    manifest = readOhosPlugins(root, sdk)
    if (!manifest) {
      throw new Error('Missing video_player_ohos after Flutter OHOS pub get. Check flutter.sdk and the pinned flutter_packages checkout in PUB_CACHE/git before rebuilding.')
    }
  }

  // Flutter assemble keys this task on package_config.json alone. Repairing
  // a checkout in place leaves its URI unchanged, so invalidate a stale
  // generated output and let Flutter regenerate it before compiling the kernel.
  const dart = path.join(root, '.dart_tool', 'flutter_build', 'dart_plugin_registrant.dart')
  if (fs.existsSync(dart) && !fs.readFileSync(dart, 'utf8').includes('OhosVideoPlayer.registerWith(')) {
    fs.unlinkSync(dart)
  }
  return manifest
}

module.exports = { prepareOhosPlugins, withOhosLock }
