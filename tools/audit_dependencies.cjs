'use strict'

const fs = require('node:fs')
const path = require('node:path')

const REPO_ROOT = path.resolve(__dirname, '..')
const DEFAULT_PUBSPEC_LOCK = path.join(REPO_ROOT, 'apps', 'eypa_flutter', 'pubspec.lock')
const DEFAULT_OHOS_LOCK = path.join(REPO_ROOT, 'apps', 'eypa_flutter', 'pubspec.ohos.lock')
const DEFAULT_ANDROID_GRADLE = path.join(REPO_ROOT, 'apps', 'eypa_flutter', 'android', 'app', 'build.gradle.kts')
const DEFAULT_ASSESSMENTS = path.join(REPO_ROOT, 'tools', 'dependency-exposure.json')
const DEFAULT_OUTPUT = path.join(REPO_ROOT, 'apps', 'eypa_flutter', 'build', 'dependency-audit', 'osv-audit.json')
const MAX_REVIEW_WINDOW_MS = 91 * 86_400_000

/**
 * Parse a Dart/Flutter pubspec.lock YAML file without external dependencies.
 * Extracts hosted pub.dev packages (name + version) and records git packages.
 */
function parsePubspecLock(content, sourceLabel = 'pubspec.lock') {
  const lines = content.replace(/\r\n/g, '\n').split('\n')
  const hosted = []
  const gitPackages = []
  let inPackages = false
  let current = null

  function flushCurrent() {
    if (!current) return
    if (current.source === 'hosted' && current.version) {
      hosted.push({
        ecosystem: 'Pub',
        name: current.name,
        version: current.version,
        source: sourceLabel,
        component: `pkg:pub/${current.name}@${current.version}`,
      })
    } else if (current.source === 'git') {
      gitPackages.push({
        name: current.name,
        version: current.version || '',
        source: sourceLabel,
      })
    }
    current = null
  }

  for (const line of lines) {
    if (/^packages:\s*$/.test(line)) {
      inPackages = true
      continue
    }
    if (inPackages && /^[A-Za-z0-9_-]+:/.test(line)) {
      flushCurrent()
      inPackages = false
      continue
    }
    if (!inPackages) continue

    const pkgMatch = line.match(/^  ([A-Za-z0-9_.-]+):\s*$/)
    if (pkgMatch) {
      flushCurrent()
      current = { name: pkgMatch[1], source: '', version: '' }
      continue
    }
    if (!current) continue

    const sourceMatch = line.match(/^    source:\s*["']?([^"'\s]+)["']?\s*$/)
    if (sourceMatch) {
      current.source = sourceMatch[1]
      continue
    }
    const versionMatch = line.match(/^    version:\s*["']?([^"'\s]+)["']?\s*$/)
    if (versionMatch) {
      current.version = versionMatch[1]
    }
  }
  flushCurrent()

  if (!hosted.length) {
    throw new Error(`No hosted pub packages found in ${sourceLabel}`)
  }
  return { hosted, gitPackages }
}

/**
 * Parse direct Maven coordinates declared in Android build.gradle.kts.
 */
function parseBuildGradleKts(content, sourceLabel = 'build.gradle.kts') {
  const coords = new Map()
  const regex = /\b(?:implementation|api|compileOnly|runtimeOnly)\s*\(\s*["']([A-Za-z0-9_.-]+:[A-Za-z0-9_.-]+):([A-Za-z0-9_.+-]+)["']\s*\)/g
  let match
  while ((match = regex.exec(content)) !== null) {
    const name = match[1]
    const version = match[2]
    const key = `${name}@${version}`
    if (!coords.has(key)) {
      coords.set(key, {
        ecosystem: 'Maven',
        name,
        version,
        source: sourceLabel,
        component: `pkg:maven/${name.replace(':', '/')}@${version}`,
      })
    }
  }
  return [...coords.values()]
}

/**
 * Parse resolved Maven coordinates from `./gradlew :app:dependencies` text output.
 * Handles conflict resolution (`group:artifact:1.0 -> 2.0`), constraints (`(c)`),
 * omitted duplicates (`(*)`), and strict versions (`{strictly ...} -> 2.0`).
 */
function parseGradleDependenciesReport(content, sourceLabel = 'gradle-dependencies') {
  const coords = new Map()
  const lines = content.replace(/\r\n/g, '\n').split('\n')

  for (const line of lines) {
    const treeMatch = line.match(/(?:\+---|\\---)\s+(.+)$/)
    if (!treeMatch) continue
    let entry = treeMatch[1].trim()
    // Strip trailing Gradle annotations like (*), (c), (n) (including combinations like "(c) (*)")
    entry = entry.replace(/(?:\s+\([*cn]\))+\s*$/, '').trim()
    if (!entry || entry.startsWith('project ')) continue

    // Match `group:artifact:requested -> resolved` or `group:artifact -> resolved`
    let name = null
    let version = null
    const arrowMatch = entry.match(/^([A-Za-z0-9_.-]+:[A-Za-z0-9_.-]+)(?::[^\s]+)?\s+->\s+([A-Za-z0-9_.+-]+)$/)
    if (arrowMatch) {
      name = arrowMatch[1]
      version = arrowMatch[2]
    } else {
      const directMatch = entry.match(/^([A-Za-z0-9_.-]+:[A-Za-z0-9_.-]+):([A-Za-z0-9_.+-]+)$/)
      if (directMatch) {
        name = directMatch[1]
        version = directMatch[2]
      }
    }

    if (name && version) {
      const key = `${name}@${version}`
      if (!coords.has(key)) {
        coords.set(key, {
          ecosystem: 'Maven',
          name,
          version,
          source: sourceLabel,
          component: `pkg:maven/${name.replace(':', '/')}@${version}`,
        })
      }
    }
  }
  return [...coords.values()]
}

function loadAssessments(filePath = DEFAULT_ASSESSMENTS) {
  const raw = fs.readFileSync(filePath, 'utf8')
  const registry = JSON.parse(raw)
  if (!Array.isArray(registry?.assessments)) {
    throw new Error(`Expected an assessments array in ${filePath}`)
  }
  return registry.assessments
}

/**
 * Validate a single assessment entry. Rejects missing fields, invalid dates,
 * future review timestamps, expired reviewBy dates, or >91-day review windows.
 */
function validateAssessment(assessment, now = new Date()) {
  if (!assessment || typeof assessment !== 'object') {
    throw new Error('Invalid assessment entry: expected object')
  }
  const id = typeof assessment.id === 'string' ? assessment.id.trim() : ''
  const component = typeof assessment.component === 'string' ? assessment.component.trim() : ''
  const reviewedAt = Date.parse(assessment.reviewedAt)
  const reviewByMatch = typeof assessment.reviewBy === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(assessment.reviewBy)
  const reviewBy = reviewByMatch ? Date.parse(`${assessment.reviewBy}T23:59:59Z`) : NaN

  if (!id || !component
    || assessment.status !== 'not_affected'
    || typeof assessment.reason !== 'string' || !assessment.reason.trim()
    || !Number.isFinite(reviewedAt) || !Number.isFinite(reviewBy)
    || reviewedAt > now.getTime()
    || reviewBy < now.getTime()
    || reviewBy - reviewedAt > MAX_REVIEW_WINDOW_MS
    || typeof assessment.reference !== 'string' || !assessment.reference.startsWith('https://')) {
    throw new Error(`Invalid or expired applicability assessment: ${id || '<missing-id>'}`)
  }
}

function validateAllAssessments(assessments, now = new Date()) {
  const seen = new Set()
  for (const assessment of assessments) {
    validateAssessment(assessment, now)
    const key = `${assessment.component}::${assessment.id}`
    if (seen.has(key)) {
      throw new Error(`Duplicate assessment: ${assessment.id} for ${assessment.component}`)
    }
    seen.add(key)
  }
}

function assessExposure(matches, assessments, now = new Date()) {
  validateAllAssessments(assessments, now)
  const notAffected = []
  const blocking = []

  for (const match of matches) {
    for (const vulnerability of match.vulnerabilities) {
      const candidates = assessments.filter(
        item => item.component === match.component && item.id === vulnerability.id,
      )
      if (!candidates.length) {
        blocking.push({
          component: match.component,
          id: vulnerability.id,
          sources: match.sources,
        })
        continue
      }
      if (candidates.length !== 1) {
        throw new Error(`Duplicate assessment: ${vulnerability.id}`)
      }
      notAffected.push(candidates[0])
    }
  }
  return { notAffected, blocking }
}

function deduplicatePackages(packages) {
  const byComponent = new Map()
  for (const pkg of packages) {
    const existing = byComponent.get(pkg.component)
    if (existing) {
      if (!existing.sources.includes(pkg.source)) {
        existing.sources.push(pkg.source)
      }
    } else {
      byComponent.set(pkg.component, {
        ecosystem: pkg.ecosystem,
        name: pkg.name,
        version: pkg.version,
        component: pkg.component,
        sources: [pkg.source],
      })
    }
  }
  return [...byComponent.values()]
}

async function fetchJson(url, body) {
  const response = await fetch(url, {
    method: body ? 'POST' : 'GET',
    headers: body ? { 'Content-Type': 'application/json' } : undefined,
    body: body ? JSON.stringify(body) : undefined,
    signal: AbortSignal.timeout(45_000),
  })
  if (!response.ok) {
    throw new Error(`OSV request failed: HTTP ${response.status} (${url})`)
  }
  return response.json()
}

function parseCliArgs(argv) {
  const options = {
    pubspecLock: DEFAULT_PUBSPEC_LOCK,
    ohosLock: DEFAULT_OHOS_LOCK,
    androidGradle: DEFAULT_ANDROID_GRADLE,
    gradleDeps: null,
    assessments: DEFAULT_ASSESSMENTS,
    output: DEFAULT_OUTPUT,
  }
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i]
    if (arg === '--gradle-deps') {
      options.gradleDeps = argv[++i]
    } else if (arg === '--output') {
      options.output = argv[++i]
    } else if (arg === '--assessments') {
      options.assessments = argv[++i]
    } else if (arg === '--pubspec-lock') {
      options.pubspecLock = argv[++i]
    } else if (arg === '--ohos-lock') {
      options.ohosLock = argv[++i]
    } else if (arg === '--android-gradle') {
      options.androidGradle = argv[++i]
    } else {
      throw new Error(`Unknown argument: ${arg}`)
    }
  }
  return options
}

async function runAudit(argv = process.argv.slice(2)) {
  const options = parseCliArgs(argv)
  const assessments = loadAssessments(options.assessments)
  validateAllAssessments(assessments)

  const pubLock = parsePubspecLock(fs.readFileSync(options.pubspecLock, 'utf8'), 'apps/eypa_flutter/pubspec.lock')
  const ohosLock = parsePubspecLock(fs.readFileSync(options.ohosLock, 'utf8'), 'apps/eypa_flutter/pubspec.ohos.lock')
  const declaredGradle = parseBuildGradleKts(
    fs.readFileSync(options.androidGradle, 'utf8'),
    'apps/eypa_flutter/android/app/build.gradle.kts',
  )

  let resolvedGradle = []
  if (options.gradleDeps) {
    resolvedGradle = parseGradleDependenciesReport(
      fs.readFileSync(options.gradleDeps, 'utf8'),
      'android:devReleaseRuntimeClasspath',
    )
    if (!resolvedGradle.length) {
      throw new Error(`No resolved Maven dependencies parsed from ${options.gradleDeps}`)
    }
  }

  const allPackages = deduplicatePackages([
    ...pubLock.hosted,
    ...ohosLock.hosted,
    ...declaredGradle,
    ...resolvedGradle,
  ])

  const queries = allPackages.map(pkg => ({
    package: { name: pkg.name, ecosystem: pkg.ecosystem },
    version: pkg.version,
  }))

  const matches = []
  for (let offset = 0; offset < queries.length; offset += 100) {
    const batch = queries.slice(offset, offset + 100)
    const result = await fetchJson('https://api.osv.dev/v1/querybatch', { queries: batch })
    if (!Array.isArray(result.results) || result.results.length !== batch.length) {
      throw new Error('OSV returned an incomplete batch; audit cannot be accepted')
    }
    result.results.forEach((item, index) => {
      if (item.vulns?.length) {
        const pkg = allPackages[offset + index]
        matches.push({
          component: pkg.component,
          ecosystem: pkg.ecosystem,
          name: pkg.name,
          version: pkg.version,
          sources: pkg.sources,
          vulnerabilities: item.vulns,
        })
      }
    })
  }

  const ids = [...new Set(matches.flatMap(item => item.vulnerabilities.map(v => v.id)))]
  const details = []
  for (let offset = 0; offset < ids.length; offset += 4) {
    const chunk = ids.slice(offset, offset + 4)
    details.push(...await Promise.all(chunk.map(id => fetchJson(`https://api.osv.dev/v1/vulns/${encodeURIComponent(id)}`))))
  }

  const exposure = assessExposure(matches, assessments)
  const report = {
    source: 'https://api.osv.dev',
    queriedAt: new Date().toISOString(),
    components: allPackages.length,
    ecosystems: {
      Pub: allPackages.filter(p => p.ecosystem === 'Pub').length,
      Maven: allPackages.filter(p => p.ecosystem === 'Maven').length,
    },
    gitPackages: [...pubLock.gitPackages, ...ohosLock.gitPackages],
    gradleGraphAudited: Boolean(options.gradleDeps),
    matches,
    details,
    ...exposure,
  }

  fs.mkdirSync(path.dirname(options.output), { recursive: true })
  fs.writeFileSync(options.output, `${JSON.stringify(report, null, 2)}\n`, 'utf8')

  console.log(
    `OSV checked ${allPackages.length} components (${report.ecosystems.Pub} Pub, ${report.ecosystems.Maven} Maven): `
    + `${matches.length} affected components, ${ids.length} advisories`,
  )
  for (const match of matches) {
    console.log(match.component, match.vulnerabilities.map(item => item.id).join(', '))
  }
  console.log(
    `${exposure.notAffected.length} verified not-affected assessments; ${exposure.blocking.length} blocking advisories`,
  )

  if (exposure.blocking.length) {
    process.exitCode = 1
  }
  return report
}

if (require.main === module) {
  runAudit().catch(error => {
    console.error(error?.stack || error?.message || String(error))
    process.exitCode = 1
  })
}

module.exports = {
  assessExposure,
  deduplicatePackages,
  loadAssessments,
  parseBuildGradleKts,
  parseGradleDependenciesReport,
  parsePubspecLock,
  runAudit,
  validateAllAssessments,
  validateAssessment,
}
