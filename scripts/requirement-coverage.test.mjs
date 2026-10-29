// QA-06: the requirement coverage report (NFR-MAINT-03).
import assert from 'node:assert/strict';
import test from 'node:test';

import {
  coverageReport,
  isBetaRequirement,
  isTestFile,
  namedRequirements,
  parseRequirements,
} from './requirement-coverage.mjs';

const srs = `
| ID | The app/system shall… | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| FR-AUTH-01 | Let guests browse. | Must | Beta | WT §2 | Accepted |
| FR-AUTH-03 | Offer Google sign-in. | Must | Later | D0009 | Accepted |
| FR-POST-02 | Show a verdict. | Should | Beta | WT §4 | Proposed |
| FR-POST-09 | An old idea. | Must | Beta | WT §4 | Dropped (D0010) |
| NFR-SEC-01 | Check every call on the server. | Must | Beta | AD-01 | Accepted |
| OUT-01 | Not a requirement row. | — | — | — | — |
`;

test('reads only requirement rows from the SRS tables', () => {
  assert.deepEqual(
    parseRequirements(srs).map((requirement) => requirement.id),
    ['FR-AUTH-01', 'FR-AUTH-03', 'FR-POST-02', 'FR-POST-09', 'NFR-SEC-01'],
  );
});

test('a Beta requirement is one released in the beta and not dropped', () => {
  assert.deepEqual(
    parseRequirements(srs)
      .filter(isBetaRequirement)
      .map((requirement) => requirement.id),
    ['FR-AUTH-01', 'FR-POST-02', 'NFR-SEC-01'],
  );
});

test('finds test files and skips other code', () => {
  assert.ok(isTestFile('supabase/tests/db_15_cleanup.sql'));
  assert.ok(isTestFile('supabase/tests/api/assertions.mjs'));
  assert.ok(isTestFile('app/src/__tests__/navigation.test.tsx'));
  assert.ok(isTestFile('app/src/data/__tests__/query.test.tsx'));
  assert.ok(isTestFile('aws/infra/src/infra.test.ts'));
  assert.ok(!isTestFile('supabase/migrations/20261023150000_db_15_cleanup.sql'));
  assert.ok(!isTestFile('app/src/data/query.ts'));
});

test('lists the Beta requirements no test names, and IDs the SRS lacks', () => {
  const named = namedRequirements([
    ['supabase/tests/a.sql', "SELECT ok(true, 'guests browse (FR-AUTH-01)'); -- FR-AUTH-01 again"],
    ['app/src/__tests__/b.test.tsx', "it('typo FR-AUTH-99', () => {});"],
  ]);
  assert.deepEqual(named.get('FR-AUTH-01'), ['supabase/tests/a.sql']);

  const report = coverageReport(parseRequirements(srs), named);
  assert.deepEqual(
    report.untested.map((requirement) => requirement.id),
    ['FR-POST-02', 'NFR-SEC-01'],
  );
  assert.deepEqual(report.unknown, ['FR-AUTH-99']);
  assert.match(report.text, /1 of 3 Beta requirements are named by at least one test\./);
  assert.match(
    report.text,
    /### Must, no test yet \(1\)\n\n- NFR-SEC-01: Check every call on the server\./,
  );
});
