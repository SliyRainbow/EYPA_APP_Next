'use strict'

const fs = require('node:fs')
const path = require('node:path')

const REPO_ROOT = path.resolve(__dirname, '..')
const DEFAULT_REPO = 'SliyRainbow/EYPA_APP_Next'
const DEFAULT_API_BASE = 'https://api.github.com'
const DEFAULT_MANIFEST = path.join(REPO_ROOT, '.github', 'rulesets', 'main-protection.json')
const DEFAULT_WORKFLOW = path.join(REPO_ROOT, '.github', 'workflows', 'flutter.yml')
const REQUIRED_GATE_NEEDS = ['changes', 'shared-checks', 'web-preview', 'android-preview']
const FORBIDDEN_DIRECT_CHECK_CONTEXTS = new Set(['shared-and-android', 'shared-checks', 'web-preview', 'android-preview'])
const REPO_PATTERN = /^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/

function readJsonFile(filePath) {
  return JSON.parse(fs.readFileSync(filePath, 'utf8').replace(/^\uFEFF/, ''))
}

function getRulesByType(rules) {
  const byType = new Map()
  if (!Array.isArray(rules)) return byType
  for (const rule of rules) {
    if (rule && typeof rule.type === 'string') {
      byType.set(rule.type, rule)
    }
  }
  return byType
}

function loadManifest(manifestPath = DEFAULT_MANIFEST) {
  const manifest = readJsonFile(manifestPath)
  validateManifest(manifest, manifestPath)
  return manifest
}

function parseGateNeeds(workflowContent, sourceLabel = 'workflow') {
  const lines = String(workflowContent || '').replace(/^\uFEFF/, '').replace(/\r\n/g, '\n').split('\n')
  const gateIndex = lines.findIndex(line => /^  flutter-ci-gate:\s*$/.test(line))
  if (gateIndex === -1) {
    throw new Error(`Invalid Flutter workflow in ${sourceLabel}: missing "flutter-ci-gate" job`)
  }
  const gateLines = []
  for (let i = gateIndex + 1; i < lines.length; i += 1) {
    const line = lines[i]
    if (/^  [A-Za-z0-9_-]+:\s*$/.test(line) || /^[A-Za-z0-9_-]+:/.test(line)) {
      break
    }
    gateLines.push(line)
  }
  for (let i = 0; i < gateLines.length; i += 1) {
    const inlineMatch = gateLines[i].match(/^    needs:\s*\[([^\]]*)\]/)
    if (inlineMatch) {
      return inlineMatch[1]
        .split(',')
        .map(item => item.trim().replace(/^['"]|['"]$/g, ''))
        .filter(Boolean)
    }
    if (/^    needs:\s*$/.test(gateLines[i])) {
      const items = []
      for (let j = i + 1; j < gateLines.length; j += 1) {
        const itemMatch = gateLines[j].match(/^      -\s+([^\s#]+)/)
        if (!itemMatch) break
        items.push(itemMatch[1].replace(/^['"]|['"]$/g, ''))
      }
      if (items.length > 0) return items
    }
  }
  throw new Error(`Invalid Flutter workflow in ${sourceLabel}: "flutter-ci-gate" job is missing "needs"`)
}

function validateWorkflowGate(workflowContent, sourceLabel = 'workflow') {
  const needs = parseGateNeeds(workflowContent, sourceLabel)
  for (const requiredJob of REQUIRED_GATE_NEEDS) {
    if (!needs.includes(requiredJob)) {
      throw new Error(
        `Invalid Flutter workflow in ${sourceLabel}: "flutter-ci-gate" needs must include "${requiredJob}"`,
      )
    }
  }
  return needs
}

function loadAndValidateWorkflowGate(workflowPath = DEFAULT_WORKFLOW) {
  const content = fs.readFileSync(workflowPath, 'utf8')
  return validateWorkflowGate(content, workflowPath)
}

function validateManifest(manifest, sourceLabel = 'manifest') {
  if (!manifest || typeof manifest !== 'object' || Array.isArray(manifest)) {
    throw new Error(`Invalid ruleset manifest in ${sourceLabel}: expected JSON object`)
  }
  if (typeof manifest.name !== 'string' || !manifest.name.trim()) {
    throw new Error(`Invalid ruleset manifest in ${sourceLabel}: missing non-empty name`)
  }
  if (manifest.target !== 'branch') {
    throw new Error(`Invalid ruleset manifest in ${sourceLabel}: target must be "branch"`)
  }
  if (manifest.enforcement !== 'active') {
    throw new Error(`Invalid ruleset manifest in ${sourceLabel}: enforcement must be "active"`)
  }

  const includes = manifest?.conditions?.ref_name?.include
  if (!Array.isArray(includes) || !includes.includes('~DEFAULT_BRANCH')) {
    throw new Error(
      `Invalid ruleset manifest in ${sourceLabel}: conditions.ref_name.include must contain "~DEFAULT_BRANCH"`,
    )
  }

  if (!Array.isArray(manifest.rules)) {
    throw new Error(`Invalid ruleset manifest in ${sourceLabel}: rules must be an array`)
  }

  const rulesByType = getRulesByType(manifest.rules)
  for (const requiredType of ['deletion', 'non_fast_forward', 'pull_request', 'required_status_checks']) {
    if (!rulesByType.has(requiredType)) {
      throw new Error(`Invalid ruleset manifest in ${sourceLabel}: missing required rule "${requiredType}"`)
    }
  }

  const checks = rulesByType.get('required_status_checks')?.parameters?.required_status_checks
  if (!Array.isArray(checks) || !checks.some(check => check?.context === 'flutter-ci-gate')) {
    throw new Error(
      `Invalid ruleset manifest in ${sourceLabel}: required_status_checks must require "flutter-ci-gate"`,
    )
  }
  for (const check of checks) {
    if (FORBIDDEN_DIRECT_CHECK_CONTEXTS.has(check?.context)) {
      throw new Error(
        `Invalid ruleset manifest in ${sourceLabel}: must not require "${check.context}" directly`,
      )
    }
  }
}

function compareRulesets(manifest, liveRulesets) {
  validateManifest(manifest)

  if (!Array.isArray(liveRulesets)) {
    return {
      ok: false,
      matchedRuleset: null,
      drifts: ['Live rulesets payload must be an array'],
    }
  }

  const branchRulesets = liveRulesets.filter(item => item && item.target === manifest.target)
  let matched = branchRulesets.find(item => item.name === manifest.name) || null
  const drifts = []

  if (!matched) {
    matched = branchRulesets.find(
      item => Array.isArray(item?.conditions?.ref_name?.include)
        && item.conditions.ref_name.include.includes('~DEFAULT_BRANCH'),
    ) || null
    if (!matched) {
      drifts.push(
        `No branch ruleset found matching "${manifest.name}" or targeting "~DEFAULT_BRANCH" `
        + `(found ${liveRulesets.length} ruleset(s))`,
      )
      return { ok: false, matchedRuleset: null, drifts }
    }
    drifts.push(`Ruleset name drift: expected "${manifest.name}", found "${matched.name}"`)
  }

  if (matched.enforcement !== manifest.enforcement) {
    drifts.push(
      `Ruleset "${matched.name}" enforcement drift: expected "${manifest.enforcement}", `
      + `found ${JSON.stringify(matched.enforcement)}`,
    )
  }

  const expectedIncludes = manifest?.conditions?.ref_name?.include || []
  const actualIncludes = Array.isArray(matched?.conditions?.ref_name?.include)
    ? matched.conditions.ref_name.include
    : []
  for (const refPattern of expectedIncludes) {
    if (!actualIncludes.includes(refPattern)) {
      drifts.push(`Missing target ref in conditions.ref_name.include: "${refPattern}"`)
    }
  }

  const expectedExcludes = manifest?.conditions?.ref_name?.exclude || []
  const actualExcludes = Array.isArray(matched?.conditions?.ref_name?.exclude)
    ? matched.conditions.ref_name.exclude
    : []
  for (const refPattern of actualExcludes) {
    if (!expectedExcludes.includes(refPattern)) {
      drifts.push(`Unexpected excluded ref in conditions.ref_name.exclude: "${refPattern}"`)
    }
  }

  const liveRulesByType = getRulesByType(matched.rules)
  for (const expectedRule of manifest.rules) {
    const liveRule = liveRulesByType.get(expectedRule.type)
    if (!liveRule) {
      drifts.push(`Missing required rule "${expectedRule.type}"`)
      continue
    }

    if (expectedRule.type === 'required_status_checks') {
      compareRequiredStatusChecks(expectedRule.parameters || {}, liveRule.parameters || {}, drifts)
    } else if (expectedRule.parameters && typeof expectedRule.parameters === 'object') {
      const liveParams = liveRule.parameters || {}
      for (const [key, expectedValue] of Object.entries(expectedRule.parameters)) {
        if (liveParams[key] !== expectedValue) {
          drifts.push(
            `Rule "${expectedRule.type}" parameter "${key}" drift: `
            + `expected ${JSON.stringify(expectedValue)}, found ${JSON.stringify(liveParams[key])}`,
          )
        }
      }
    }
  }

  return {
    ok: drifts.length === 0,
    matchedRuleset: matched,
    drifts,
  }
}

function compareRequiredStatusChecks(expectedParams, liveParams, drifts) {
  for (const key of ['strict_required_status_checks_policy', 'do_not_enforce_on_create']) {
    if (Object.prototype.hasOwnProperty.call(expectedParams, key) && liveParams[key] !== expectedParams[key]) {
      drifts.push(
        `Rule "required_status_checks" parameter "${key}" drift: `
        + `expected ${JSON.stringify(expectedParams[key])}, found ${JSON.stringify(liveParams[key])}`,
      )
    }
  }

  const expectedChecks = Array.isArray(expectedParams.required_status_checks)
    ? expectedParams.required_status_checks
    : []
  const liveChecks = Array.isArray(liveParams.required_status_checks)
    ? liveParams.required_status_checks
    : []

  for (const expectedCheck of expectedChecks) {
    const matchingLive = liveChecks.find(item => item?.context === expectedCheck.context)
    if (!matchingLive) {
      drifts.push(`Missing required status check context "${expectedCheck.context}"`)
      continue
    }
    if (
      Object.prototype.hasOwnProperty.call(expectedCheck, 'integration_id')
      && matchingLive.integration_id !== expectedCheck.integration_id
    ) {
      drifts.push(
        `Required status check "${expectedCheck.context}" integration_id drift: `
        + `expected ${JSON.stringify(expectedCheck.integration_id)}, `
        + `found ${JSON.stringify(matchingLive.integration_id)}`,
      )
    }
  }

  for (const liveCheck of liveChecks) {
    if (FORBIDDEN_DIRECT_CHECK_CONTEXTS.has(liveCheck?.context)) {
      drifts.push(
        `Forbidden direct required status check "${liveCheck.context}" is configured `
        + '(require only "flutter-ci-gate" so non-Flutter PRs can merge)',
      )
    }
  }
}

function buildGitHubHeaders(token) {
  const headers = {
    Accept: 'application/vnd.github+json',
    'User-Agent': 'EYPA-APP-Next-branch-protection-check',
    'X-GitHub-Api-Version': '2022-11-28',
  }
  if (token) {
    headers.Authorization = `Bearer ${token}`
  }
  return headers
}

async function fetchGitHubJson(url, { token, fetchImpl = fetch } = {}) {
  const response = await fetchImpl(url, {
    method: 'GET',
    headers: buildGitHubHeaders(token),
    signal: AbortSignal.timeout(30_000),
  })
  if (!response.ok) {
    const authHint = (response.status === 401 || response.status === 403) && !token
      ? ' (set GITHUB_TOKEN to avoid unauthenticated API rate limits)'
      : ''
    throw new Error(`GitHub API request failed: HTTP ${response.status} for ${url}${authHint}`)
  }
  return response.json()
}

async function fetchLiveRulesets({
  repo = DEFAULT_REPO,
  apiBase = DEFAULT_API_BASE,
  token = process.env.GITHUB_TOKEN || process.env.GH_TOKEN || '',
  fetchImpl = fetch,
} = {}) {
  if (!REPO_PATTERN.test(repo)) {
    throw new Error(`Invalid repository format "${repo}": expected "owner/repo"`)
  }
  const base = apiBase.replace(/\/+$/, '')
  const listUrl = `${base}/repos/${repo}/rulesets?includes_parents=false`
  const summaries = await fetchGitHubJson(listUrl, { token, fetchImpl })
  if (!Array.isArray(summaries)) {
    throw new Error(`Unexpected response from ${listUrl}: expected JSON array`)
  }

  const detailed = []
  for (const item of summaries) {
    if (!item || typeof item !== 'object') continue
    if (Array.isArray(item.rules) && item.conditions) {
      detailed.push(item)
      continue
    }
    if (item.target && item.target !== 'branch') {
      detailed.push(item)
      continue
    }
    if (typeof item.id !== 'number' && typeof item.id !== 'string') {
      detailed.push(item)
      continue
    }
    const detailUrl = `${base}/repos/${repo}/rulesets/${encodeURIComponent(String(item.id))}`
    const fullRuleset = await fetchGitHubJson(detailUrl, { token, fetchImpl })
    detailed.push(fullRuleset)
  }
  return detailed
}

function parseCliArgs(argv) {
  const options = {
    repo: DEFAULT_REPO,
    apiBase: DEFAULT_API_BASE,
    manifest: DEFAULT_MANIFEST,
    liveFile: null,
    json: false,
    help: false,
  }

  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i]
    if (arg === '--repo') {
      options.repo = argv[++i]
    } else if (arg === '--manifest') {
      options.manifest = argv[++i]
    } else if (arg === '--api-base') {
      options.apiBase = argv[++i]
    } else if (arg === '--live-file') {
      options.liveFile = argv[++i]
    } else if (arg === '--json') {
      options.json = true
    } else if (arg === '--help' || arg === '-h') {
      options.help = true
    } else {
      throw new Error(`Unknown argument: ${arg}`)
    }
  }
  return options
}

async function checkBranchProtection({
  repo = DEFAULT_REPO,
  apiBase = DEFAULT_API_BASE,
  manifestPath = DEFAULT_MANIFEST,
  workflowPath = DEFAULT_WORKFLOW,
  liveFile = null,
  token = process.env.GITHUB_TOKEN || process.env.GH_TOKEN || '',
  fetchImpl = fetch,
} = {}) {
  const manifest = loadManifest(manifestPath)
  if (workflowPath) {
    loadAndValidateWorkflowGate(workflowPath)
  }
  const liveRulesets = liveFile
    ? readJsonFile(liveFile)
    : await fetchLiveRulesets({ repo, apiBase, token, fetchImpl })

  const normalizedLive = Array.isArray(liveRulesets) ? liveRulesets : [liveRulesets]
  const comparison = compareRulesets(manifest, normalizedLive)
  return {
    repo,
    manifestPath,
    ...comparison,
  }
}

async function runCli(argv = process.argv.slice(2)) {
  const options = parseCliArgs(argv)
  if (options.help) {
    console.log(
      'Usage: node tools/check_branch_protection.cjs [--repo owner/repo] '
      + '[--manifest .github/rulesets/main-protection.json] [--live-file snapshot.json] [--json]',
    )
    return { ok: true, help: true }
  }

  const result = await checkBranchProtection({
    repo: options.repo,
    apiBase: options.apiBase,
    manifestPath: options.manifest,
    liveFile: options.liveFile,
  })

  if (options.json) {
    console.log(
      JSON.stringify(
        {
          ok: result.ok,
          repo: result.repo,
          matchedRulesetId: result.matchedRuleset?.id ?? null,
          matchedRulesetName: result.matchedRuleset?.name ?? null,
          drifts: result.drifts,
        },
        null,
        2,
      ),
    )
  } else if (result.ok) {
    const idSuffix = result.matchedRuleset?.id != null ? ` (id=${result.matchedRuleset.id})` : ''
    console.log(
      `Branch protection OK: ${result.repo} ruleset "${result.matchedRuleset.name}"${idSuffix} `
      + 'matches .github/rulesets/main-protection.json',
    )
  } else {
    console.error(`Branch protection drift detected for ${result.repo}:`)
    for (const drift of result.drifts) {
      console.error(`  - ${drift}`)
    }
  }

  if (!result.ok) {
    process.exitCode = 1
  }
  return result
}

if (require.main === module) {
  runCli().catch(error => {
    console.error(error?.message || String(error))
    process.exitCode = 1
  })
}

module.exports = {
  DEFAULT_API_BASE,
  DEFAULT_MANIFEST,
  DEFAULT_REPO,
  DEFAULT_WORKFLOW,
  REQUIRED_GATE_NEEDS,
  buildGitHubHeaders,
  checkBranchProtection,
  compareRulesets,
  fetchLiveRulesets,
  loadAndValidateWorkflowGate,
  loadManifest,
  parseCliArgs,
  parseGateNeeds,
  runCli,
  validateManifest,
  validateWorkflowGate,
}
