// Requires Node.js and pg (e.g. npm install --prefix /tmp/folog-db-test pg@8.16.3).
// NODE_PATH=/tmp/folog-db-test/node_modules PGHOST=127.0.0.1 PGPORT=55439 PGUSER=postgres node supabase/tests/group_limits.cjs
// Uses a NEW disposable local database; never connects to a hosted project.
const { Client } = require('pg');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const host = process.env.PGHOST || '127.0.0.1';
assert(['127.0.0.1', 'localhost', '::1'].includes(host), 'local PostgreSQL only');
const database = `folog_group_limits_test_${process.pid}`;
const options = { host, port: Number(process.env.PGPORT || 55439), user: process.env.PGUSER || 'postgres', password: process.env.PGPASSWORD };
const root = path.resolve(__dirname, '..');
const id = n => `22000000-0000-0000-0000-${String(n).padStart(12, '0')}`;
const caller = id(1), friend = id(2), other = id(3);
let checks = 0;
async function connect(db = database) { const c = new Client({ ...options, database: db }); await c.connect(); return c; }
async function begin(c, user) {
  await c.query('begin');
  await c.query("set local statement_timeout='8s'");
  await c.query("select set_config('request.jwt.claim.sub',$1,true)", [user]);
  await c.query('set local role authenticated');
}
const create = (c, friends) => c.query("select public.create_group('quota test','🌱',$1::uuid[]) as id", [friends]);
async function asUser(c, user, work) {
  await begin(c, user);
  try { const result = await work(c); await c.query('commit'); return result; }
  catch (e) { await c.query('rollback'); throw e; }
}
async function reject(c, user, friends, message) {
  await assert.rejects(asUser(c, user, q => create(q, friends)), e => e.code === 'P0001' && e.message === message);
}
const accept = (c, group) => c.query('select public.respond_group_invitation($1,true) as accepted', [group]);
async function pending(c, user) { return Number((await c.query('select count(*) from private.group_member_invitations where user_id=$1', [user])).rows[0].count); }
async function count(c, user) { return Number((await c.query('select count(*) from public.group_memberships where user_id=$1', [user])).rows[0].count); }
async function seed(c, memberships = 0) {
  await c.query('truncate auth.users cascade');
  for (let n = 1; n <= 42; n++) {
    await c.query("insert into auth.users values($1,'authenticated','authenticated')", [id(n)]);
    await c.query('insert into public.profiles(id) values($1)', [id(n)]);
  }
  for (let n = 2; n <= 42; n++) await c.query('insert into public.friendships values($1,$2)', [caller, id(n)]);
  await c.query('insert into public.friendships values($1,$2)', [friend, other]);
  for (let n = 0; n < memberships; n++) {
    const g = (await c.query("insert into public.friend_groups(name,emoji,owner_id) values('fixture','🌱',$1) returning id", [friend])).rows[0].id;
    await c.query('insert into public.group_memberships values($1,$2,now())', [g, friend]);
  }
}
async function waitsForLock(observer, c) {
  for (let n = 0; n < 150; n++) {
    const r = await observer.query('select wait_event_type from pg_stat_activity where pid=$1', [c.processID]);
    if (r.rows[0]?.wait_event_type === 'Lock') return;
    await new Promise(resolve => setTimeout(resolve, 20));
  }
  assert.fail('competing transaction did not reach the row lock');
}
async function race(c, firstUser, firstWork, secondUser, secondWork, expected) {
  const a = await connect(), b = await connect();
  try {
    await begin(a, firstUser); await firstWork(a);
    await begin(b, secondUser);
    // Attach rejection handling immediately; preserve a failed result for assertions.
    const pending = secondWork(b).then(result => ({ result }), error => ({ error }));
    await waitsForLock(c, b);
    await a.query('commit');
    const outcome = await pending;
    await expected(outcome);
  } finally {
    await a.query('rollback'); await b.query('rollback');
    await a.end(); await b.end();
  }
}
async function check(name, work) {
  if (process.env.TEST_FILTER && !name.includes(process.env.TEST_FILTER)) return;
  await work(); checks++; console.log(`PASS ${name}`);
}

(async () => {
  const admin = await connect('postgres');
  let db;
  try {
    await admin.query(`create database ${database}`);
    db = await connect();
    await db.query("do $$ begin if not exists(select from pg_roles where rolname='service_role') then create role service_role nologin; end if; if not exists(select from pg_roles where rolname='anon') then create role anon nologin; end if; if not exists(select from pg_roles where rolname='authenticated') then create role authenticated nologin; end if; end $$");
    await db.query("create schema auth; create table auth.users(id uuid primary key,aud text,role text); create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$; grant usage on schema auth to authenticated");
    const migrations = fs.readdirSync(path.join(root, 'migrations')).filter(f => f.endsWith('.sql')).sort();
    // BASELINE_ONLY runs the same regression against the schema before both group fixes.
    const fixes = ['enforce_group_creation_limits', 'group_member_consent'];
    for (const file of migrations.filter(f => !process.env.BASELINE_ONLY || !fixes.some(fix => f.includes(fix)))) {
      const replacing = file.includes('enforce_group_creation_limits');
      const metadata = () => db.query("select proacl::text,prosecdef,proconfig from pg_proc where oid='private.create_group(text,text,uuid[])'::regprocedure");
      const before = replacing ? (await metadata()).rows : null;
      await db.query(fs.readFileSync(path.join(root, 'migrations', file), 'utf8'));
      if (replacing) await check('function grants, definer and search_path remain unchanged', async () => {
        assert.deepEqual((await metadata()).rows, before);
      });
    }
    // TEST_FILTER runs only the selected checks so they are reachable with BASELINE_ONLY.
    const suites = process.env.TEST_FILTER ? [] : ['access.sql', 'groups.sql', 'group_consent.sql', 'account_deletion.sql'];
    for (const file of suites) {
      await db.query(fs.readFileSync(path.join(__dirname, file), 'utf8'));
      console.log(`PASS existing ${file}`);
    }
    await check('invitees join only after accepting', async () => {
      await seed(db);
      const g = (await asUser(db, caller, c => create(c, [friend, other]))).rows[0].id;
      assert.equal(await count(db, friend), 0); assert.equal(await count(db, other), 0); assert.equal(await pending(db, friend), 1);
      assert.equal((await asUser(db, friend, c => accept(c, g))).rows[0].accepted, true);
      assert.equal(await count(db, friend), 1); assert.equal(await pending(db, friend), 0); assert.equal(await count(db, other), 0);
    });
    await check('friend at 20 cannot accept and keeps the invitation', async () => {
      await seed(db, 20);
      const g = (await asUser(db, caller, c => create(c, [other, friend]))).rows[0].id;
      assert.equal((await asUser(db, friend, c => accept(c, g))).rows[0].accepted, false);
      assert.equal(await count(db, friend), 20); assert.equal(await pending(db, friend), 1);
    });
    await check('friend 19→20 accepts duplicate IDs once', async () => {
      await seed(db, 19); const g = (await asUser(db, caller, c => create(c, [friend, friend]))).rows[0].id;
      assert.equal(await pending(db, friend), 1);
      await asUser(db, friend, c => accept(c, g));
      assert.equal(await count(db, friend), 20);
    });
    await check('caller at 20 is still rejected', async () => {
      await seed(db); for (let n = 0; n < 20; n++) await asUser(db, caller, c => create(c, []));
      await reject(db, caller, [], 'group limit'); assert.equal(await count(db, caller), 20);
    });
    await check('NULL, empty, lower-bound and small multidimensional arrays retain behavior', async () => {
      await seed(db);
      await asUser(db, caller, c => create(c, null)); await asUser(db, caller, c => create(c, []));
      await asUser(db, caller, c => create(c, [[friend, other], [id(4), id(5)]]));
      await asUser(db, caller, c => c.query("select public.create_group('lower bound','🌱',$1::uuid[])", [`[0:0]={${friend}}`]));
      assert.equal(await count(db, caller), 4); assert.equal(await count(db, friend), 0); assert.equal(await pending(db, friend), 2);
    });
    await check('29 friends accepted, 30 rejected in one or multiple dimensions', async () => {
      await seed(db); const ids = Array.from({ length: 40 }, (_, n) => id(n + 2));
      await asUser(db, caller, c => create(c, ids.slice(0, 29)));
      for (const value of [ids.slice(0, 30), [ids.slice(0, 20), ids.slice(20)], [ids]]) await reject(db, caller, value, 'member limit');
      assert.equal(await count(db, caller), 1);
    });
    await check('invalid, self, NULL and blocked friends remain rejected', async () => {
      await seed(db);
      for (const value of [[id(99)], [caller], [null]]) await reject(db, caller, value, 'friend required');
      await db.query('insert into public.blocks values($1,$2)', [friend, caller]);
      await reject(db, caller, [friend], 'friend required'); assert.equal(await count(db, caller), 0);
    });
    await check('concurrent acceptances cannot exceed invitee quota', async () => {
      await seed(db, 19);
      const first = (await asUser(db, caller, c => create(c, [friend]))).rows[0].id;
      const second = (await asUser(db, other, c => create(c, [friend]))).rows[0].id;
      await race(db, friend, c => accept(c, first), friend, c => accept(c, second), ({ result, error }) => {
        assert.equal(error, undefined); assert.equal(result.rows[0].accepted, false);
      });
      assert.equal(await count(db, friend), 20); assert.equal(await pending(db, friend), 1);
    });
    for (const redeemFirst of [false, true]) await check(`accept vs invite redemption (${redeemFirst ? 'redeem' : 'accept'} first)`, async () => {
      await seed(db, 19);
      const invited = (await asUser(db, caller, c => create(c, [friend]))).rows[0].id;
      const g = (await asUser(db, other, c => create(c, []))).rows[0].id;
      const code = (await asUser(db, other, c => c.query('select public.create_group_invite($1) as code', [g]))).rows[0].code;
      const redeem = c => c.query('select public.redeem_group_invite($1) as accepted', [code]);
      await race(db, friend, redeemFirst ? redeem : c => accept(c, invited),
        friend, redeemFirst ? c => accept(c, invited) : redeem, ({ result, error }) => {
          assert.equal(error, undefined); assert.equal(result.rows[0].accepted, false);
        });
      assert.equal(await count(db, friend), 20);
    });
    await check('friends inviting each other concurrently do not block', async () => {
      await seed(db);
      const a = await connect(), b = await connect();
      try {
        await begin(a, caller); await create(a, [friend]);
        await begin(b, friend); await create(b, [caller]);
        await a.query('commit'); await b.query('commit');
      } finally {
        await a.query('rollback'); await b.query('rollback');
        await a.end(); await b.end();
      }
      assert.equal(await pending(db, friend), 1); assert.equal(await pending(db, caller), 1);
    });
    assert(checks > 0, 'TEST_FILTER matched no checks');
    console.log(`${checks} group-limit checks and ${suites.length} SQL suites passed`);
  } finally {
    if (db) await db.end();
    await admin.query(`drop database if exists ${database} with (force)`);
    await admin.end();
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
