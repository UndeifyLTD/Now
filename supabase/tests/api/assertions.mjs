import assert from 'node:assert/strict';

export async function assertVisibilityPair({ canSee, cannotSee, expected }) {
  const visible = await canSee();
  assert.equal(visible.error, null, 'the allowed viewer should not receive an API error');
  assert.deepEqual(visible.data, expected, 'the allowed viewer should receive the expected row');

  const hidden = await cannotSee();
  assert.equal(hidden.error, null, 'a hidden row should use the API not-found convention');
  assert.equal(hidden.data, null, 'the denied viewer should not receive the row');
}