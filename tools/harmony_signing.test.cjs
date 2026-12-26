const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {test} = require('node:test');
const {configureSigning} = require('./harmony_signing.cjs');

function fixture(t) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'eypa-signing-test-'));
  t.after(() => fs.rmSync(root, {recursive: true, force: true}));
  const write = (name, data) => fs.writeFileSync(path.join(root, name), JSON.stringify(data));
  const read = (name) => JSON.parse(fs.readFileSync(path.join(root, name), 'utf8'));
  write('build-profile.template.json5', {app: {signingConfigs: [], products: [{name: 'default'}]}, modules: []});
  return {root, write, read, run: (action) => configureSigning(action, root)};
}

const signature = (name, marker) => ({name, type: 'HarmonyOS', material: {keyPassword: marker}});

test('initialization creates an unsigned profile and preserves existing IDE bytes', (t) => {
  const f = fixture(t);
  f.run('init');
  assert.deepEqual(f.read('build-profile.json5').app.signingConfigs, []);
  const text = '{"app":{"signingConfigs":[],"products":[]}}\n';
  fs.writeFileSync(path.join(f.root, 'build-profile.json5'), text);
  f.run('init');
  assert.equal(fs.readFileSync(path.join(f.root, 'build-profile.json5'), 'utf8'), text);
});

test('configure binds the only IDE signature and replaces an older saved snapshot', (t) => {
  const f = fixture(t);
  f.write('build-profile.json5', {app: {signingConfigs: [signature('default', 'new-fixture')], products: [{name: 'default'}]}});
  f.write('signing.local.json5', {signingConfigs: [signature('default', 'old-fixture')], products: [{name: 'default', signingConfig: 'default'}]});
  f.run('configure');
  assert.equal(f.read('build-profile.json5').app.products[0].signingConfig, 'default');
  assert.equal(f.read('signing.local.json5').signingConfigs[0].material.keyPassword, 'new-fixture');
});

test('an unsigned profile can restore saved signing without changing build fields', (t) => {
  const f = fixture(t);
  f.write('signing.local.json5', {signingConfigs: [signature('debug', 'fixture')], products: [{name: 'default', signingConfig: 'debug'}]});
  f.run('configure');
  assert.deepEqual(f.read('build-profile.json5').modules, []);
  assert.equal(f.read('build-profile.json5').app.products[0].signingConfig, 'debug');
  const saved = f.read('signing.local.json5');
  f.run('strip');
  assert.equal(f.read('build-profile.json5').app.products[0].signingConfig, undefined);
  assert.deepEqual(f.read('signing.local.json5'), saved);
  f.run('apply');
  assert.equal(f.read('build-profile.json5').app.products[0].signingConfig, 'debug');
});

test('ambiguous signing fails before changing the profile or saved credentials', (t) => {
  const f = fixture(t);
  const original = {app: {signingConfigs: [signature('one', 'fixture'), signature('two', 'fixture')], products: [{name: 'default'}]}};
  f.write('build-profile.json5', original);
  assert.throws(() => f.run('configure'), /select an existing/);
  assert.deepEqual(f.read('build-profile.json5'), original);
  assert.equal(fs.existsSync(path.join(f.root, 'signing.local.json5')), false);
});

test('shared template rejects signing material', (t) => {
  const f = fixture(t);
  f.write('build-profile.template.json5', {app: {signingConfigs: [signature('default', 'fixture')], products: [{name: 'default'}]}});
  assert.throws(() => f.run('init'), /must not contain signing/);
  assert.equal(fs.existsSync(path.join(f.root, 'build-profile.json5')), false);
});

test('invalid JSON does not expose a credential excerpt in an error', (t) => {
  const f = fixture(t);
  fs.writeFileSync(path.join(f.root, 'build-profile.json5'), '{"keyPassword":"private-fixture-value", invalid}');
  assert.throws(() => f.run('status'), (error) => {
    assert.equal(error.message.includes('private-fixture-value'), false);
    return /Cannot read valid JSON/.test(error.message);
  });
});
