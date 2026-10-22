import { randomUUID } from 'node:crypto';

const IDENTIFIER = /^[a-z_][a-z0-9_]*$/i;

async function deleteMemberOrThrow(admin, userId, originalError) {
  try {
    const deleted = await admin.auth.admin.deleteUser(userId);
    if (deleted.error) throw deleted.error;
  } catch (cleanupError) {
    throw new AggregateError([originalError, cleanupError], 'Auth member setup and cleanup both failed.');
  }
  throw originalError;
}

function quoteIdentifier(identifier) {
  if (!IDENTIFIER.test(identifier)) {
    throw new TypeError(`Invalid database identifier: ${identifier}`);
  }
  return `"${identifier}"`;
}

export function createMemberFactory({ admin, apiUrl, anonKey, createClient }) {
  return async () => {
    const email = `db02-${randomUUID()}@example.invalid`;
    const { data, error } = await admin.auth.admin.createUser({
      email,
      email_confirm: true,
    });
    if (error) throw error;

    const client = createClient(apiUrl, anonKey, {
      auth: { autoRefreshToken: false, persistSession: false, detectSessionInUrl: false },
    });
    const link = await admin.auth.admin.generateLink({ type: 'magiclink', email });
    if (link.error) {
      await deleteMemberOrThrow(admin, data.user.id, link.error);
    }
    const signIn = await client.auth.verifyOtp({
      token_hash: link.data.properties.hashed_token,
      type: 'magiclink',
    });
    if (signIn.error) {
      await deleteMemberOrThrow(admin, data.user.id, signIn.error);
    }

    return {
      id: data.user.id,
      email,
      client,
      dispose: async () => {
        const failures = [];
        try {
          const signOut = await client.auth.signOut();
          if (signOut.error) failures.push(signOut.error);
        } catch (error) {
          failures.push(error);
        }
        try {
          const deleted = await admin.auth.admin.deleteUser(data.user.id);
          if (deleted.error) failures.push(deleted.error);
        } catch (error) {
          failures.push(error);
        }
        if (failures.length > 0) {
          throw new AggregateError(failures, 'Failed to clean up the local Auth test member.');
        }
      },
    };
  };
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

// A signed-in member with a profile (app.members and member_private on the current community
// rules), as create_profile leaves them, for tests against the real tables. The rows are written
// directly, so no sign-up limits apply. dispose removes the member's posts, photos and profile
// first, because a login with a profile can't be deleted (DB-10) and neither posts nor photos
// cascade (DB-31, DB-51); the login is removed even if that fails.
export function createProfileMemberFactory({ createMember, runQuery }) {
  return async () => {
    const login = await createMember();
    if (!UUID.test(login.id)) throw new TypeError(`Unexpected member ID: ${login.id}`);
    const username = `db02_${login.id.replaceAll('-', '').slice(0, 12)}`;
    try {
      runQuery(`INSERT INTO app.members (id, username) VALUES ('${login.id}', '${username}')`);
      const inserted = runQuery(
        `INSERT INTO app.member_private (member_id, is_18_plus, rules_version) ` +
          `SELECT '${login.id}', true, (config.value #>> '{}')::integer ` +
          `FROM app.app_config AS config WHERE config.key = 'rules_version' RETURNING member_id`,
      );
      if (inserted.length !== 1) throw new Error('app_config has no rules_version, so no profile was made.');
    } catch (error) {
      try {
        runQuery(`DELETE FROM app.members WHERE id = '${login.id}'`);
      } finally {
        await login.dispose();
      }
      throw error;
    }

    return {
      ...login,
      username,
      dispose: async () => {
        try {
          runQuery(`DELETE FROM app.posts WHERE author_id = '${login.id}'`);
          runQuery(`DELETE FROM app.photos WHERE owner_id = '${login.id}'`);
          runQuery(`DELETE FROM app.members WHERE id = '${login.id}'`);
        } finally {
          await login.dispose();
        }
      },
    };
  };
}

export function createDatabaseRowFactory({ schema, table, runQuery }) {
  const qualifiedTable = `${quoteIdentifier(schema)}.${quoteIdentifier(table)}`;

  return async (row) => {
    if (!row || typeof row !== 'object' || Array.isArray(row) || Object.keys(row).length === 0) {
      throw new TypeError('A fixture row must be a non-empty object.');
    }

    const columns = Object.keys(row);
    const quotedColumns = columns.map(quoteIdentifier);
    const json = JSON.stringify(row).replaceAll("'", "''");
    const result = runQuery(
      `INSERT INTO ${qualifiedTable} (${quotedColumns.join(', ')}) ` +
        `SELECT ${quotedColumns.join(', ')} ` +
        `FROM jsonb_populate_record(NULL::${qualifiedTable}, '${json}'::jsonb) ` +
        `RETURNING to_jsonb(${qualifiedTable}.*) AS row`,
    );

    if (!result[0]?.row) {
      throw new Error(
        `Fixture insert into ${schema}.${table} returned no row. Query output was ${JSON.stringify(result)}.`,
      );
    }
    return result[0].row;
  };
}

export function createDomainFactories({ createMember, runQuery, schema = 'app', tables = {} }) {
  return {
    member: createMember,
    profileMember: createProfileMemberFactory({ createMember, runQuery }),
    follow: createDatabaseRowFactory({ schema, table: tables.follow ?? 'follows', runQuery }),
    place: createDatabaseRowFactory({ schema, table: tables.place ?? 'places', runQuery }),
    post: createDatabaseRowFactory({ schema, table: tables.post ?? 'posts', runQuery }),
  };
}