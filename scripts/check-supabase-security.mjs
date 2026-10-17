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

const requiredConfigChecks = [
  {
    name: 'API schema allowlist',
    check: /schemas\s*=\s*\[\s*"api"\s*,\s*"admin_api"\s*\]/.test(configText),
    message: 'config.toml must expose only api and admin_api.',
  },
  {
    name: 'max_rows limit',
    check: /max_rows\s*=\s*100/.test(configText),
    message: 'config.toml must cap max_rows at 100.',
  },
  {
    name: 'Realtime disabled',
    check: /^\[realtime\][\s\S]*?enabled\s*=\s*false/m.test(configText),
    message: 'Realtime must be disabled in local Supabase config.',
  },
  {
    name: 'Storage disabled',
    check: /^\[storage\][\s\S]*?enabled\s*=\s*false/m.test(configText),
    message: 'Storage must be disabled in local Supabase config.',
  },
  {
    name: 'Seed disabled',
    check: /^\[db\.seed\][\s\S]*?enabled\s*=\s*false/m.test(configText),
    message: 'DB seed must stay disabled.',
  },
];

const schemaChecks = [
  { name: 'api schema', pattern: /create\s+schema\s+if\s+not\s+exists\s+api/i },
  { name: 'admin_api schema', pattern: /create\s+schema\s+if\s+not\s+exists\s+admin_api/i },
  { name: 'app schema', pattern: /create\s+schema\s+if\s+not\s+exists\s+app/i },
  { name: 'private schema', pattern: /create\s+schema\s+if\s+not\s+exists\s+private/i },
  { name: 'analytics schema', pattern: /create\s+schema\s+if\s+not\s+exists\s+analytics/i },
  { name: 'extensions schema', pattern: /create\s+schema\s+if\s+not\s+exists\s+extensions/i },
  {
    name: 'public privilege revocation',
    pattern: /revoke\s+create\s+on\s+schema\s+public\s+from\s+public,\s*anon,\s*authenticated/i,
  },
  {
    name: 'sensitive schema revocation',
    pattern:
      /revoke\s+all\s+on\s+schema\s+api,\s*admin_api,\s*app,\s*private,\s*analytics\s+from\s+public,\s*anon,\s*authenticated/i,
  },
];

const failures = [];

for (const check of requiredConfigChecks) {
  if (!check.check) {
    failures.push(check.message);
  }
}

for (const check of schemaChecks) {
  if (!check.pattern.test(migrationText)) {
    failures.push(`Missing migration guard: ${check.name}.`);
  }
}

const functionBlocks = [
  ...migrationText.matchAll(
    /create\s+(?:or\s+replace\s+)?function\s+([a-zA-Z_][\w$]*)\.([a-zA-Z_][\w$]*)\s*\(([^)]*?)\)\s*(?:returns\s+[^;]+)?\s*(?:language\s+[^\n]+)?\s*as\s*\$\$([\s\S]*?)\$\$/gi,
  ),
];
const allowList = {
  api: new Set(),
  admin_api: new Set(),
  private: new Set(),
};
for (const block of functionBlocks) {
  const schema = block[1];
  const name = block[2];
  const body = block[4] ?? '';
  if (!allowList[schema]) continue;
  if (schema === 'api' || schema === 'admin_api' || schema === 'private') {
    if (!/search_path\s*=\s*''/i.test(body)) {
      failures.push(`Function ${schema}.${name} is missing the required empty search_path guard.`);
    }
  }
}

if (failures.length > 0) {
  process.stderr.write('Supabase security checks failed:\n');
  for (const failure of failures) {
    process.stderr.write(`- ${failure}\n`);
  }
  process.exit(1);
}

process.stdout.write('Supabase security checks passed.\n');
