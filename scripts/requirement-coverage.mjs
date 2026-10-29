// QA-06: lists every Beta requirement in the SRS that no test names (NFR-MAINT-03; system
// architecture §11, "every requirement test names its ID"). A test names a requirement when its
// ID appears anywhere in a test file: a test title, a comment or a plan line.
//
// Report only by default: CI prints the list and passes. `--fail-on-must` fails when a Must-for-
// Beta requirement has no test; the beta entry check (QA-13) turns that on.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const repoRoot = path.resolve(path.dirname(__filename), '..');

const srsPath = path.join(repoRoot, 'docs', 'requirements', 'srs.md');

// Folders never searched: installed packages, build output, and the prototypes, whose tests
// check ideas rather than the product.
const skippedDirs = new Set([
  '.git',
  'node_modules',
  '.expo',
  'dist',
  'build',
  'cdk.out',
  'coverage',
  'prototypes',
]);

const requirementId = /\b(?:NFR|FR)-[A-Z]+-\d+\b/g;

// One requirement per SRS table row: | ID | text | Priority | Release | Source | Status |
export function parseRequirements(srsText) {
  const requirements = [];
  for (const line of srsText.split(/\r?\n/)) {
    const cells = line.split('|').map((cell) => cell.trim());
    if (cells.length < 8) continue;
    const [, id, text, priority, release, , status] = cells;
    if (!/^(?:NFR|FR)-[A-Z]+-\d+$/.test(id)) continue;
    requirements.push({ id, text, priority, release, status });
  }
  return requirements;
}

export function isBetaRequirement(requirement) {
  return /^Beta\b/.test(requirement.release) && !/^Dropped\b/.test(requirement.status);
}

export function isTestFile(relativePath) {
  const parts = relativePath.split(/[\\/]/);
  if (parts[0] === 'supabase' && parts[1] === 'tests') return /\.(?:sql|m?js)$/.test(relativePath);
  if (parts.includes('__tests__')) return /\.[cm]?[jt]sx?$/.test(relativePath);
  return /\.test\.[cm]?[jt]sx?$/.test(relativePath);
}

function listTestFiles(dir = repoRoot) {
  const found = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    if (entry.isDirectory()) {
      if (!skippedDirs.has(entry.name)) found.push(...listTestFiles(path.join(dir, entry.name)));
    } else if (entry.isFile()) {
      const relativePath = path.relative(repoRoot, path.join(dir, entry.name));
      if (isTestFile(relativePath)) found.push(relativePath);
    }
  }
  return found;
}

// Maps each requirement ID to the test files that name it.
export function namedRequirements(files) {
  const named = new Map();
  for (const [file, text] of files) {
    for (const id of new Set(text.match(requirementId) ?? [])) {
      if (!named.has(id)) named.set(id, []);
      named.get(id).push(file);
    }
  }
  return named;
}

export function coverageReport(requirements, named) {
  const beta = requirements.filter(isBetaRequirement);
  const untested = beta.filter((requirement) => !named.has(requirement.id));
  const lines = [
    '## Requirement coverage (QA-06)',
    '',
    `${beta.length - untested.length} of ${beta.length} Beta requirements are named by at least one test.`,
  ];
  for (const priority of ['Must', 'Should', 'Could']) {
    const group = untested.filter((requirement) => requirement.priority === priority);
    if (group.length === 0) continue;
    lines.push('', `### ${priority}, no test yet (${group.length})`, '');
    for (const requirement of group) lines.push(`- ${requirement.id}: ${requirement.text}`);
  }
  const other = untested.filter(
    (requirement) => !['Must', 'Should', 'Could'].includes(requirement.priority),
  );
  if (other.length > 0) {
    lines.push('', `### Other priority, no test yet (${other.length})`, '');
    for (const requirement of other)
      lines.push(`- ${requirement.id} (${requirement.priority}): ${requirement.text}`);
  }
  // A test naming an ID the SRS doesn't have is a typo or a dropped number.
  const known = new Set(requirements.map((requirement) => requirement.id));
  const unknown = [...named.keys()].filter((id) => !known.has(id)).sort();
  if (unknown.length > 0) {
    lines.push('', `### Named by a test but not in the SRS (${unknown.length})`, '');
    for (const id of unknown) lines.push(`- ${id}: ${named.get(id).join(', ')}`);
  }
  return { text: lines.join('\n') + '\n', untested, unknown };
}

function main() {
  const requirements = parseRequirements(fs.readFileSync(srsPath, 'utf8'));
  const files = listTestFiles().map((file) => [
    file.split(path.sep).join('/'),
    fs.readFileSync(path.join(repoRoot, file), 'utf8'),
  ]);
  const report = coverageReport(requirements, namedRequirements(files));

  process.stdout.write(report.text);
  if (process.env.GITHUB_STEP_SUMMARY)
    fs.appendFileSync(process.env.GITHUB_STEP_SUMMARY, report.text);

  const untestedMust = report.untested.filter((requirement) => requirement.priority === 'Must');
  if (process.argv.includes('--fail-on-must') && untestedMust.length > 0) {
    process.stderr.write(`${untestedMust.length} Must-for-Beta requirements have no test.\n`);
    process.exitCode = 1;
  }
}

if (process.argv[1] && path.resolve(process.argv[1]) === __filename) main();
