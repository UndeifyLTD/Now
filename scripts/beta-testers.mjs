// Founder-only (DB-16, EC-125): add or remove beta testers' phone numbers.
//
//   op run -- node scripts/beta-testers.mjs add <file> --project <ref>
//   op run -- node scripts/beta-testers.mjs remove <file> --project <ref>
//
// <file> has one number per line in E.164 (+2348012345678); blank lines and lines starting with
// # are skipped. Keep the file outside the repo and delete it afterwards: it holds real numbers.
// --project must name the Supabase project the URL points at, so staging and production can't be
// mixed up.
//
// The key: SUPABASE_URL and SUPABASE_SECRET_KEY come from the password manager for this one
// process (for example with `op run`), never `export`ed or typed inline, so the key stays out of
// shell history and dotfiles. Use a separate Supabase secret key made for the run and revoke it
// straight after (system architecture §6.2; see NFR-SEC-25 for the founders' exception).
//
// The database stores only keyed hashes; this script never prints a number, only counts.
import { readFileSync, realpathSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createClient } from '@supabase/supabase-js';

function fail(message, code = 1) {
  process.stderr.write(`${message}\n`);
  process.exit(code);
}

const args = process.argv.slice(2);
const [action, file] = args;
const projectFlag = args.indexOf('--project');
const project = projectFlag >= 0 ? args[projectFlag + 1] : undefined;
if (!['add', 'remove'].includes(action) || !file || !project) {
  fail('Usage: node scripts/beta-testers.mjs add|remove <file> --project <ref>', 2);
}

const url = process.env.SUPABASE_URL;
const secretKey = process.env.SUPABASE_SECRET_KEY;
if (!url || !secretKey) fail('Set SUPABASE_URL and SUPABASE_SECRET_KEY for this process first.', 2);

let target;
try {
  target = new URL(url);
} catch {
  fail('SUPABASE_URL is not a URL.', 2);
}
const isLocal = ['localhost', '127.0.0.1'].includes(target.hostname);
if (target.protocol !== 'https:' && !isLocal) fail('SUPABASE_URL must use https.', 2);
const urlProject = isLocal ? 'local' : target.hostname.split('.')[0];
if (urlProject !== project) {
  fail(
    `--project ${project} doesn't match the URL's project (${urlProject}). Nothing was sent.`,
    2,
  );
}

// A numbers file inside the repo could be committed by mistake, and the secret scan may not catch
// phone numbers.
const repoRoot = realpathSync(path.join(path.dirname(fileURLToPath(import.meta.url)), '..'));
const filePath = realpathSync(file);
if (filePath === repoRoot || filePath.startsWith(repoRoot + path.sep)) {
  fail('Keep the numbers file outside the repo. Nothing was sent.', 2);
}

const lines = readFileSync(filePath, 'utf8')
  .split(/\r?\n/)
  .map((line) => line.trim())
  .filter((line) => line !== '' && !line.startsWith('#'));

const numbers = [];
let rejected = 0;
for (const line of lines) {
  const digits = line.replace(/^\+/, '');
  // E.164 digits; a Nigerian number never keeps its trunk 0 after +234.
  if (/^[1-9][0-9]{7,14}$/.test(digits) && !digits.startsWith('2340')) numbers.push(digits);
  else rejected += 1;
}
if (rejected > 0) {
  fail(
    `${rejected} line(s) are not E.164 numbers (like +2348012345678). Fix the file and run again.`,
  );
}

const admin = createClient(url, secretKey, {
  auth: { autoRefreshToken: false, persistSession: false, detectSessionInUrl: false },
});
const fn = action === 'add' ? 'add_beta_testers' : 'remove_beta_testers';
const verb = action === 'add' ? 'Added' : 'Removed';

let changed = 0;
for (let start = 0; start < numbers.length; start += 500) {
  const { data, error } = await admin
    .schema('admin_api')
    .rpc(fn, { p_phones: numbers.slice(start, start + 500) });
  if (error) {
    fail(
      `Stopped at number ${start + 1} of ${numbers.length}: the database refused that batch ` +
        `(${error.code ?? 'error'}), which changed nothing. ${verb} ${changed} before it; ` +
        'running the same file again is safe.',
    );
  }
  changed += data;
}

process.stdout.write(`${verb} ${changed} of ${numbers.length} number(s) on ${project}.\n`);
