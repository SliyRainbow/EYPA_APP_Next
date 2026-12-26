const fs = require('node:fs');
const path = require('node:path');

// The real build profile and signing backup are local, ignored files. Only the
// unsigned template is tracked. Never print configuration contents or errors
// from JSON.parse, which can contain excerpts of credential values.
function read(file) {
  try {
    return JSON.parse(fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, '').replace(/,\s*([}\]])/g, '$1'));
  } catch {
    throw new Error(`Cannot read valid JSON configuration: ${path.basename(file)}`);
  }
}

function write(file, data) {
  fs.writeFileSync(file, `${JSON.stringify(data, null, 2)}\n`, {mode: 0o600});
}

function signingFrom(profile) {
  const signingConfigs = profile.app.signingConfigs ?? [];
  if (!signingConfigs.length) throw new Error('Configure a local debug signature in DevEco Studio first.');
  const names = signingConfigs.map((item) => item.name);
  const products = profile.app.products.map((item) => {
    const signingConfig = item.signingConfig ?? (names.length === 1 ? names[0] : undefined);
    if (!names.includes(signingConfig)) {
      throw new Error('Each product must select an existing signing configuration.');
    }
    return {name: item.name, signingConfig};
  });
  return {signingConfigs, products};
}

function configureSigning(action, root = path.resolve(__dirname, '../apps/eypa_flutter/ohos')) {
  if (!['init', 'configure', 'save', 'apply', 'strip', 'status'].includes(action)) {
    throw new Error('Use init, configure, save, apply, strip or status.');
  }
  const profilePath = path.join(root, 'build-profile.json5');
  const localPath = path.join(root, 'signing.local.json5');
  if (!fs.existsSync(profilePath)) {
    const template = read(path.join(root, 'build-profile.template.json5'));
    if ((template.app.signingConfigs ?? []).length || template.app.products.some((item) => item.signingConfig)) {
      throw new Error('The shared build profile template must not contain signing configuration.');
    }
    write(profilePath, template);
  }
  if (action === 'init') return;
  const profile = read(profilePath);
  if (action === 'save') {
    write(localPath, signingFrom(profile));
    return;
  }
  if (action === 'configure' || action === 'apply') {
    // IDE-generated credentials are newer than a previous saved snapshot.
    const local = action === 'configure' && (profile.app.signingConfigs ?? []).length
      ? signingFrom(profile)
      : read(localPath);
    profile.app.signingConfigs = local.signingConfigs;
    for (const product of profile.app.products) {
      const config = local.products.find((item) => item.name === product.name);
      if (!config?.signingConfig) throw new Error('Saved signing configuration does not cover every product.');
      product.signingConfig = config.signingConfig;
    }
    const validated = signingFrom(profile);
    write(localPath, validated);
    write(profilePath, profile);
  } else if (action === 'strip') {
    profile.app.signingConfigs = [];
    for (const product of profile.app.products) delete product.signingConfig;
    write(profilePath, profile);
  } else {
    return {
      configurations: (profile.app.signingConfigs ?? []).map((item) => item.name),
      products: profile.app.products.map((item) => ({name: item.name, signingConfig: item.signingConfig ?? null})),
    };
  }
}

module.exports = {configureSigning};

if (require.main === module) {
  try {
    const status = configureSigning(process.argv[2]);
    process.stdout.write(status ? `${JSON.stringify(status)}\n` : 'Local HarmonyOS configuration updated.\n');
  } catch (error) {
    process.stderr.write(`${error.message}\n`);
    process.exitCode = 1;
  }
}
