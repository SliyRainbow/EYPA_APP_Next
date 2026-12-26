const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const { test } = require('node:test')
const { pathToFileURL } = require('node:url')
const { prepareOhosPlugins, withOhosLock } = require('../apps/eypa_flutter/ohos/flutter_plugins.cjs')

function fixture(t) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'eypa plugins-'))
  t.after(() => fs.rmSync(root, { recursive: true, force: true }))
  const sdk = path.join(root, 'flutter-ohos')
  const player = path.join(root, 'pub', 'video_player_ohos')
  const manifest = path.join(root, '.flutter-plugins-dependencies')
  const config = path.join(root, '.dart_tool', 'package_config.json')
  const native = path.join(root, 'ohos', 'entry', 'src', 'main', 'ets', 'plugins', 'GeneratedPluginRegistrant.ets')
  const dart = path.join(root, '.dart_tool', 'flutter_build', 'dart_plugin_registrant.dart')
  const plugin = { name: 'video_player_ohos', path: player + path.sep, native_build: true }
  function write(file, value) {
    fs.mkdirSync(path.dirname(file), { recursive: true })
    fs.writeFileSync(file, typeof value === 'string' ? value : JSON.stringify(value))
  }
  function generate() {
    write(config, { packages: [
      { name: 'flutter', rootUri: pathToFileURL(path.join(sdk, 'packages', 'flutter')).href },
      { name: plugin.name, rootUri: '../pub/video_player_ohos' },
    ] })
    write(manifest, { plugins: { ohos: [plugin] } })
    write(native, 'flutterEngine.getPlugins()?.add(new VideoPlayerPlugin());')
    write(dart, 'video_player_ohos.OhosVideoPlayer.registerWith();')
  }
  for (const file of ['pubspec.yaml', 'lib/video_player_ohos.dart', 'ohos/Index.ets']) {
    write(path.join(player, file), 'fixture')
  }
  generate()
  return {
    root, config, manifest, native, dart, plugin, player, write, generate,
    prepare: sync => prepareOhosPlugins(root, sdk, sync),
  }
}

test('a failed OHOS sync restores the official lock and Android properties byte for byte', t => {
  const { root, write } = fixture(t)
  const lock = path.join(root, 'pubspec.lock')
  const android = path.join(root, 'android', 'local.properties')
  const properties = '# Android Studio\r\nflutter.sdk=official\r\n'
  write(android, properties)
  write(lock, 'official\r\n')
  write(path.join(root, 'pubspec.ohos.lock'), 'ohos\n')
  assert.throws(() => withOhosLock(root, () => {
    assert.equal(fs.readFileSync(lock, 'utf8'), 'ohos\n')
    write(android, 'flutter.sdk=flutter-ohos')
    throw new Error('pub failed')
  }), /pub failed/)
  assert.equal(fs.readFileSync(lock, 'utf8'), 'official\r\n')
  assert.equal(fs.readFileSync(android, 'utf8'), properties)
})

test('a first OHOS sync does not leave Android configured with the OHOS SDK', t => {
  const { root, write } = fixture(t)
  const android = path.join(root, 'android', 'local.properties')
  write(path.join(root, 'pubspec.lock'), 'official')
  write(path.join(root, 'pubspec.ohos.lock'), 'ohos')
  withOhosLock(root, () => write(android, 'flutter.sdk=flutter-ohos'))
  assert.ok(!fs.existsSync(android))
  assert.equal(fs.readFileSync(path.join(root, 'pubspec.lock'), 'utf8'), 'official')
})

test('a complete OHOS build reuses the plugin and both registrants', t => {
  const f = fixture(t)
  assert.deepEqual(f.prepare(assert.fail).plugins.ohos, [f.plugin])
  assert.ok(fs.existsSync(f.dart))
})

test('an official Flutter manifest or an integration-test-only manifest is resynced', t => {
  const f = fixture(t)
  for (const plugins of [{ android: [] }, { ohos: [{ name: 'integration_test' }] }]) {
    f.write(f.manifest, { plugins })
    assert.deepEqual(f.prepare(f.generate).plugins.ohos, [f.plugin])
  }
})

test('stale SDK, plugin path or native registration triggers one locked sync', t => {
  const f = fixture(t)
  for (const invalidate of [
    () => f.write(f.config, fs.readFileSync(f.config, 'utf8').replace('flutter-ohos/', 'flutter/')),
    () => f.write(f.manifest, { plugins: { ohos: [{ ...f.plugin, path: f.player + '-old' }] } }),
    () => f.write(f.native, 'flutterEngine.getPlugins()?.add(new IntegrationTestPlugin());'),
  ]) {
    invalidate()
    let calls = 0
    f.prepare(() => {
      calls++
      f.generate()
    })
    assert.equal(calls, 1)
  }
})

test('a successful pub get with an incomplete player checkout must stop the build', t => {
  const f = fixture(t)
  for (const file of ['pubspec.yaml', 'lib/video_player_ohos.dart', 'ohos/Index.ets']) {
    const missing = path.join(f.player, file)
    fs.unlinkSync(missing)
    assert.throws(() => f.prepare(f.generate), /video_player_ohos/)
    f.write(missing, 'fixture')
  }
})

test('a repaired checkout with an unchanged URI invalidates only the stale Dart output', t => {
  const f = fixture(t)
  f.write(f.dart, "if (Platform.operatingSystem == 'ohos') {}")
  f.prepare(assert.fail)
  assert.ok(!fs.existsSync(f.dart))
  assert.ok(fs.existsSync(f.native))
  assert.deepEqual(f.prepare(assert.fail).plugins.ohos, [f.plugin])
})
