import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const repoRoot = path.resolve(__dirname, '..');

const migrationDir = path.join(repoRoot, 'supabase', 'migrations');
const configPath = path.join(repoRoot, 'supabase', 'config.toml');

const readText = (filePath) => fs.readFileSync(filePath, 'utf8');
const migrationFiles = fs.existsSync(migrationDir)
  ? fs
      .readdirSync(migrationDir)
      .filter((name) => name.endsWith('.sql'))
      .sort()
  : [];

const configText = readText(configPath);
const migrationText = migrationFiles
  .map((file) => readText(path.join(migrationDir, file)))
  .join('\n');

const failures = [];

function tomlSection(name) {
  const lines = configText.split(/\r?\n/);
  const start = lines.findIndex((line) => line.trim() === `[${name}]`);
  if (start < 0) return '';
  const end = lines.findIndex((line, index) => index > start && /^\s*\[[^\]]+\]\s*$/.test(line));
  return lines.slice(start + 1, end < 0 ? undefined : end).join('\n');
}

function tomlValue(section, key) {
  const line = tomlSection(section)
    .split(/\r?\n/)
    .find((entry) => new RegExp(`^\\s*${key}\\s*=`).test(entry));
  if (!line) return undefined;
  const raw = line
    .slice(line.indexOf('=') + 1)
    .split('#', 1)[0]
    .trim();
  if (raw === 'true') return true;
  if (raw === 'false') return false;
  try {
    return JSON.parse(raw);
  } catch {
    return raw;
  }
}

const configExpectations = [
  ['api', 'schemas', ['api', 'admin_api'], 'Only api and admin_api may be exposed.'],
  ['api', 'extra_search_path', [], 'The Data API search path must stay empty.'],
  ['api', 'max_rows', 100, 'The Data API max_rows limit must be 100.'],
  ['api', 'auto_expose_new_tables', false, 'New tables must not be auto-exposed.'],
  ['db.seed', 'enabled', false, 'Database seeding must stay disabled.'],
  ['realtime', 'enabled', false, 'Realtime must stay disabled.'],
  ['storage', 'enabled', false, 'Storage must stay disabled.'],
  ['storage.s3_protocol', 'enabled', false, 'S3 protocol must stay disabled.'],
  ['storage.vector', 'enabled', false, 'Vector storage must stay disabled.'],
  ['auth', 'enable_signup', false, 'Auth signup must stay disabled.'],
  ['auth.email', 'enable_signup', false, 'Email signup must stay disabled.'],
  ['auth.sms', 'enable_signup', false, 'SMS signup must stay disabled.'],
];

for (const [section, key, expected, message] of configExpectations) {
  if (JSON.stringify(tomlValue(section, key)) !== JSON.stringify(expected)) {
    failures.push(message);
  }
}

const normalizedMigrations = migrationText
  .replace(/--[^\r\n]*/g, ' ')
  .replace(/\/\*[\s\S]*?\*\//g, ' ')
  .replace(/\s+/g, ' ')
  .toLowerCase();

for (const schema of ['api', 'admin_api', 'app', 'private', 'analytics', 'extensions']) {
  if (
    !new RegExp(`create\\s+schema\\s+(?:if\\s+not\\s+exists\\s+)?${schema}\\b`).test(
      normalizedMigrations,
    )
  ) {
    failures.push(`Missing schema creation for ${schema}.`);
  }
}

if (
  !/revoke\s+all\s+on\s+schema\s+public\s+from\s+public,\s*anon,\s*authenticated,\s*service_role/.test(
    normalizedMigrations,
  )
) {
  failures.push('The public schema must be revoked from PUBLIC and all API roles.');
}

if (
  !/revoke\s+all\s+on\s+schema\s+api,\s*admin_api,\s*app,\s*private,\s*analytics,\s*extensions\s+from\s+public,\s*anon,\s*authenticated,\s*service_role/.test(
    normalizedMigrations,
  )
) {
  failures.push('All project schemas must be revoked from PUBLIC and all API roles.');
}

if (!/revoke\s+execute\s+on\s+all\s+functions\s+in\s+schema\s+api/.test(normalizedMigrations)) {
  failures.push('Migrations must revoke existing function execution before grants are added.');
}

if (
  !/alter\s+default\s+privileges[\s\S]*?revoke\s+execute\s+on\s+functions\s+from\s+public,\s*anon,\s*authenticated,\s*service_role/.test(
    normalizedMigrations,
  )
) {
  failures.push('Migrations must revoke default function execution privileges.');
}

if (failures.length > 0) {
  process.stderr.write('Supabase security checks failed:\n');
  for (const failure of failures) {
    process.stderr.write(`- ${failure}\n`);
  }
  process.exit(1);
}

process.stdout.write('Supabase security checks passed.\n');
