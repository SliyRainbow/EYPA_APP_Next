'use strict'

const test = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {
  DEFAULT_MANIFEST,
  DEFAULT_WORKFLOW,
  checkBranchProtection,
  compareRulesets,
  fetchLiveRulesets,
  loadAndValidateWorkflowGate,
  loadManifest,
  parseCliArgs,
  validateManifest,
  validateWorkflowGate,
} = require('./check_branch_protection.cjs')

function clone(value) {
  return JSON.parse(JSON.stringify(value))
}

function makeLiveRuleset(overrides = {}) {
  const manifest = loadManifest(DEFAULT_MANIFEST)
  return {
    id: 424242,
    node_id: 'RRS_test',
    source_type: 'Repository',
    source: 'SliyRainbow/EYPA_APP_Next',
    created_at: '2026-12-31T00:00:00Z',
    updated_at: '2026-12-31T00:00:00Z',
    ...clone(manifest),
    ...overrides,
  }
}

test('repository ruleset manifest satisfies branch protection policy', () => {
  const manifest = loadManifest(DEFAULT_MANIFEST)
  assert.equal(manifest.target, 'branch')
  assert.equal(manifest.enforcement, 'active')
  assert.deepEqual(manifest.conditions.ref_name.include, ['~DEFAULT_BRANCH'])
  assert.deepEqual(manifest.conditions.ref_name.exclude, [])

  const ruleTypes = manifest.rules.map(rule => rule.type)
  assert.ok(ruleTypes.includes('deletion'))
  assert.ok(ruleTypes.includes('non_fast_forward'))
  assert.ok(ruleTypes.includes('pull_request'))
  assert.ok(ruleTypes.includes('required_status_checks'))

  const prRule = manifest.rules.find(rule => rule.type === 'pull_request')
  assert.equal(prRule.parameters.required_approving_review_count, 0)

  const statusRule = manifest.rules.find(rule => rule.type === 'required_status_checks')
  assert.deepEqual(statusRule.parameters.required_status_checks, [
    { context: 'flutter-ci-gate', integration_id: 15368 },
  ])
})

test('compareRulesets passes when live ruleset matches manifest (including extra GitHub fields)', () => {
  const manifest = loadManifest(DEFAULT_MANIFEST)
  const live = makeLiveRuleset()
  const prRule = live.rules.find(rule => rule.type === 'pull_request')
  prRule.parameters.allowed_merge_methods = ['merge', 'squash', 'rebase']

  const result = compareRulesets(manifest, [live])
  assert.equal(result.ok, true)
  assert.deepEqual(result.drifts, [])
  assert.equal(result.matchedRuleset.id, 424242)
})

test('compareRulesets detects empty rulesets list', () => {
  const manifest = loadManifest(DEFAULT_MANIFEST)
  const result = compareRulesets(manifest, [])
  assert.equal(result.ok, false)
  assert.equal(result.matchedRuleset, null)
  assert.match(result.drifts[0], /No branch ruleset found/)
})

test('compareRulesets detects disabled or evaluate enforcement', () => {
  const manifest = loadManifest(DEFAULT_MANIFEST)
  for (const enforcement of ['disabled', 'evaluate']) {
    const result = compareRulesets(manifest, [makeLiveRuleset({ enforcement })])
    assert.equal(result.ok, false)
    assert.ok(result.drifts.some(drift => /enforcement drift/i.test(drift)))
  }
})

test('compareRulesets detects missing flutter-ci-gate or wrong integration_id', () => {
  const manifest = loadManifest(DEFAULT_MANIFEST)

  const missingCheck = makeLiveRuleset()
  const statusRuleMissing = missingCheck.rules.find(rule => rule.type === 'required_status_checks')
  statusRuleMissing.parameters.required_status_checks = []
  const missingResult = compareRulesets(manifest, [missingCheck])
  assert.equal(missingResult.ok, false)
  assert.ok(missingResult.drifts.some(drift => /Missing required status check context "flutter-ci-gate"/.test(drift)))

  const wrongIntegration = makeLiveRuleset()
  const statusRuleWrong = wrongIntegration.rules.find(rule => rule.type === 'required_status_checks')
  statusRuleWrong.parameters.required_status_checks = [
    { context: 'flutter-ci-gate', integration_id: null },
  ]
  const wrongResult = compareRulesets(manifest, [wrongIntegration])
  assert.equal(wrongResult.ok, false)
  assert.ok(wrongResult.drifts.some(drift => /integration_id drift/.test(drift)))
})

test('compareRulesets rejects conditional Flutter jobs as direct required status checks', () => {
  const manifest = loadManifest(DEFAULT_MANIFEST)
  for (const forbiddenContext of ['shared-and-android', 'shared-checks', 'web-preview', 'android-preview']) {
    const live = makeLiveRuleset()
    const statusRule = live.rules.find(rule => rule.type === 'required_status_checks')
    statusRule.parameters.required_status_checks.push({
      context: forbiddenContext,
      integration_id: 15368,
    })

    const result = compareRulesets(manifest, [live])
    assert.equal(result.ok, false)
    assert.ok(
      result.drifts.some(drift => drift.includes(`Forbidden direct required status check "${forbiddenContext}"`)),
    )
  }
})

test('compareRulesets detects missing deletion, non_fast_forward, or pull_request rules', () => {
  const manifest = loadManifest(DEFAULT_MANIFEST)
  for (const removedType of ['deletion', 'non_fast_forward', 'pull_request']) {
    const live = makeLiveRuleset()
    live.rules = live.rules.filter(rule => rule.type !== removedType)
    const result = compareRulesets(manifest, [live])
    assert.equal(result.ok, false)
    assert.ok(result.drifts.some(drift => drift.includes(`Missing required rule "${removedType}"`)))
  }
})

test('validateManifest rejects manifest that requires conditional Flutter jobs directly', () => {
  for (const forbiddenContext of ['shared-and-android', 'shared-checks', 'web-preview', 'android-preview']) {
    const invalid = clone(loadManifest(DEFAULT_MANIFEST))
    const statusRule = invalid.rules.find(rule => rule.type === 'required_status_checks')
    statusRule.parameters.required_status_checks.push({
      context: forbiddenContext,
      integration_id: 15368,
    })
    assert.throws(
      () => validateManifest(invalid),
      new RegExp(`must not require "${forbiddenContext}" directly`),
    )
  }
})

test('fetchLiveRulesets hydrates ruleset summaries via detail endpoint and sends optional token', async () => {
  const fullRuleset = makeLiveRuleset({ id: 99 })
  const calls = []
  const fakeFetch = async (url, init) => {
    calls.push({ url, headers: init.headers })
    if (url.endsWith('/rulesets?includes_parents=false')) {
      return {
        ok: true,
        status: 200,
        json: async () => [
          { id: 99, name: fullRuleset.name, target: 'branch', enforcement: 'active' },
          { id: 100, name: 'Protect tags', target: 'tag', enforcement: 'active' },
        ],
      }
    }
    if (url.endsWith('/rulesets/99')) {
      return {
        ok: true,
        status: 200,
        json: async () => fullRuleset,
      }
    }
    return { ok: false, status: 404, json: async () => ({}) }
  }

  const rulesets = await fetchLiveRulesets({
    repo: 'SliyRainbow/EYPA_APP_Next',
    token: 'test-token',
    fetchImpl: fakeFetch,
  })

  assert.equal(calls.length, 2)
  assert.equal(calls[0].headers.Authorization, 'Bearer test-token')
  assert.equal(calls[1].url, 'https://api.github.com/repos/SliyRainbow/EYPA_APP_Next/rulesets/99')
  assert.equal(rulesets.length, 2)
  assert.equal(rulesets[0].rules.length, 4)
})

test('fetchLiveRulesets omits Authorization header when unauthenticated and surfaces rate-limit hint on 403', async () => {
  let capturedHeaders = null
  const fakeFetch = async (_url, init) => {
    capturedHeaders = init.headers
    return { ok: false, status: 403, json: async () => ({}) }
  }

  await assert.rejects(
    () => fetchLiveRulesets({ repo: 'SliyRainbow/EYPA_APP_Next', token: '', fetchImpl: fakeFetch }),
    /HTTP 403.*GITHUB_TOKEN/,
  )
  assert.equal(capturedHeaders.Authorization, undefined)
})

test('checkBranchProtection supports --live-file snapshots and parseCliArgs validates flags', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'eypa-branch-protection-'))
  try {
    const liveFile = path.join(dir, 'live.json')
    fs.writeFileSync(liveFile, JSON.stringify([makeLiveRuleset()]), 'utf8')
    const result = await checkBranchProtection({ liveFile })
    assert.equal(result.ok, true)
    assert.deepEqual(result.drifts, [])
  } finally {
    fs.rmSync(dir, { recursive: true, force: true })
  }

  const parsed = parseCliArgs(['--repo', 'owner/repo', '--json'])
  assert.equal(parsed.repo, 'owner/repo')
  assert.equal(parsed.json, true)
  assert.throws(() => parseCliArgs(['--bogus']), /Unknown argument/)
})

test('validateWorkflowGate verifies flutter-ci-gate needs includes web-preview alongside shared-checks and android-preview', () => {
  const needs = loadAndValidateWorkflowGate(DEFAULT_WORKFLOW)
  assert.ok(needs.includes('changes'))
  assert.ok(needs.includes('shared-checks'))
  assert.ok(needs.includes('web-preview'))
  assert.ok(needs.includes('android-preview'))

  const missingWebPreview = `
jobs:
  flutter-ci-gate:
    needs: [changes, shared-checks, android-preview]
    if: always()
`
  assert.throws(
    () => validateWorkflowGate(missingWebPreview, 'test-workflow.yml'),
    /"flutter-ci-gate" needs must include "web-preview"/,
  )
})
