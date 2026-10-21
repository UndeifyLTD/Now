// Founder-only (DB-16, EC-125): add or remove beta testers' phone numbers.
//
//   node scripts/beta-testers.mjs add <file>
//   node scripts/beta-testers.mjs remove <file>
//
// <file> has one number per line in E.164 (+2348012345678); blank lines and lines starting with
// # are skipped. Keep the file outside the repo and delete it afterwards: it holds real numbers.
// Needs SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY in the environment (from the password manager,
// never from a file in the repo). The database stores only keyed hashes; this script never prints
// a number, only counts.
import { readFileSync } from 'node:fs';
import { createClient } from '@supabase/supabase-js';

const [action, file] = process.argv.slice(2);
if (!['add', 'remove'].includes(action) || !file) {
  process.stderr.write('Usage: node scripts/beta-testers.mjs add|remove <file>\n');
  process.exit(2);
}

const url = process.env.SUPABASE_URL;
const serviceKey = process.env.SUPABASE_SERVICE_ROLE_KEY;
if (!url || !serviceKey) {
  process.stderr.write('Set SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY first.\n');
  process.exit(2);
}

const lines = readFileSync(file, 'utf8')
  .split(/\r?\n/)
  .map((line) => line.trim())
  .filter((line) => line !== '' && !line.startsWith('#'));

const numbers = [];
let rejected = 0;
for (const line of lines) {
  const digits = line.replace(/^\+/, '');
  if (/^[1-9][0-9]{7,14}$/.test(digits)) numbers.push(digits);
  else rejected += 1;
}
if (rejected > 0) {
  process.stderr.write(
    `${rejected} line(s) are not E.164 numbers (like +2348012345678). Fix the file and run again.\n`,
  );
  process.exit(1);
}

const admin = createClient(url, serviceKey, {
  auth: { autoRefreshToken: false, persistSession: false, detectSessionInUrl: false },
});
const fn = action === 'add' ? 'add_beta_testers' : 'remove_beta_testers';

let changed = 0;
for (let start = 0; start < numbers.length; start += 500) {
  const { data, error } = await admin
    .schema('admin_api')
    .rpc(fn, { p_phones: numbers.slice(start, start + 500) });
  if (error) {
    process.stderr.write(
      `Stopped: the database refused a batch (${error.code ?? 'error'}). Nothing in that batch changed.\n`,
    );
    process.exit(1);
  }
  changed += data;
}

process.stdout.write(
  `${action === 'add' ? 'Added' : 'Removed'} ${changed} of ${numbers.length} number(s).\n`,
);
