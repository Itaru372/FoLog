// Local PostgreSQL WASM only. Install @electric-sql/pglite in a temporary prefix and set NODE_PATH.
const { PGlite } = require('@electric-sql/pglite');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const userId = n => `51000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const keyId = n => `52000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const shareId = n => `53000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const pubKey = ch => 'B' + ch.repeat(86);

const db = new PGlite();

async function asRole(role, sub, fn) {
  await db.exec('begin');
  try {
    if (sub) {
      await db.query("select set_config('request.jwt.claim.sub', $1, true)", [sub]);
    } else {
      await db.query("select set_config('request.jwt.claim.sub', '', true)");
    }
    await db.exec(`set local role ${role}`);
    const res = await fn();
    await db.exec('commit');
    return res;
  } catch (err) {
    await db.exec('rollback');
    throw err;
  }
}

const asUser = (n, fn) => asRole('authenticated', userId(n), fn);
const asService = fn => asRole('service_role', null, fn);
const asAnon = fn => asRole('anon', null, fn);

(async () => {
  try {
    await db.exec(`
      create role service_role nologin bypassrls;
      create role anon nologin;
      create role authenticated nologin;
      create schema auth;
      create table auth.users(id uuid primary key, aud text, role text);
      create function auth.uid() returns uuid language sql stable as $$
        select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
      $$;
      grant usage on schema auth to authenticated, service_role;
      create schema storage;
      create table storage.buckets(
        id text primary key,
        name text,
        public boolean,
        file_size_limit bigint,
        allowed_mime_types text[]
      );
      create table storage.objects(
        id uuid primary key default gen_random_uuid(),
        bucket_id text,
        name text,
        metadata jsonb
      );
    `);

    const migrationsDir = path.resolve(__dirname, '../migrations');
    for (const file of fs.readdirSync(migrationsDir).filter(f => f.endsWith('.sql')).sort()) {
      await db.exec(fs.readFileSync(path.join(migrationsDir, file), 'utf8'));
    }

    // Verify private Storage bucket configuration.
    const bucket = (await db.query("select id, public, file_size_limit, allowed_mime_types from storage.buckets where id = 'video-shares'")).rows[0];
    assert.ok(bucket, 'video-shares bucket must be created');
    assert.equal(bucket.public, false);
    assert.equal(Number(bucket.file_size_limit), 2097152);
    assert.deepEqual(bucket.allowed_mime_types, ['application/octet-stream']);

    // Run existing SQL test suites against the full schema including our migration.
    await db.exec(fs.readFileSync(path.join(__dirname, 'access.sql'), 'utf8'));
    await db.exec(fs.readFileSync(path.join(__dirname, 'account_deletion.sql'), 'utf8'));
    await db.exec(fs.readFileSync(path.join(__dirname, 'video_shares.sql'), 'utf8'));

    // Seed users: 1 (alice), 2 (bob, friend of alice), 3 (group_only), 4 (stranger), 5 (carol, friend of alice).
    for (const n of [1, 2, 3, 4, 5]) {
      await db.query('insert into auth.users(id, aud, role) values($1, $2, $3)', [userId(n), 'authenticated', 'authenticated']);
      await db.query('insert into public.profiles(id, display_name) values($1, $2)', [userId(n), `u${n}`]);
    }
    await db.query('insert into public.friendships values($1, $2), ($1, $3)', [userId(1), userId(2), userId(5)]);
    const groupId = (await db.query("insert into public.friend_groups(name, emoji, owner_id) values('g', '📚', $1) returning id", [userId(1)])).rows[0].id;
    await db.query('insert into public.group_memberships(group_id, user_id) values($1, $2), ($1, $3)', [groupId, userId(1), userId(3)]);

    // Capability + key registration + visibility rules.
    assert.equal((await asUser(1, () => db.query('select public.supports_video_shares() as ok'))).rows[0].ok, true);
    await asUser(2, () => db.query('select public.upsert_video_share_key($1, $2)', [keyId(2), pubKey('b')]));
    await asUser(3, () => db.query('select public.upsert_video_share_key($1, $2)', [keyId(3), pubKey('c')]));
    await asUser(5, () => db.query('select public.upsert_video_share_key($1, $2)', [keyId(5), pubKey('f')]));

    // Reject non-v4 key_id and malformed key.
    await assert.rejects(asUser(1, () => db.query('select public.upsert_video_share_key($1, $2)', ['52000000-0000-1000-8000-000000000001', pubKey('a')])), /invalid key id/);
    await assert.rejects(asUser(1, () => db.query('select public.upsert_video_share_key($1, $2)', [keyId(1), 'bad'])), /invalid public key/);

    assert.equal((await asUser(1, () => db.query('select * from public.friend_video_share_key($1)', [userId(2)]))).rows.length, 1);
    assert.equal((await asUser(1, () => db.query('select * from public.friend_video_share_key($1)', [userId(3)]))).rows.length, 0, 'group-only must not expose key');
    assert.equal((await asUser(1, () => db.query('select * from public.friend_video_share_key($1)', [userId(4)]))).rows.length, 0, 'stranger must not expose key');

    // Direct client writes to video_shares must fail.
    await assert.rejects(asUser(1, () => db.query(`
      insert into public.video_shares(id, sender_id, recipient_id, recipient_key_id, ephemeral_public_key, storage_path, ciphertext_bytes, duration_ms, subject, upload_expires_at, expires_at)
      values($1, $2, $3, $4, $5, $6, 1024, 5000, 'math', now() + interval '15 min', now() + interval '24 hours')
    `, [shareId(99), userId(1), userId(2), keyId(2), pubKey('e'), `${userId(1)}/${shareId(99)}.bin`])), /permission denied/i);

    // Anon & authenticated cannot execute service_role RPCs.
    await assert.rejects(asAnon(() => db.query('select public.supports_video_shares()')), /permission denied/i);
    await assert.rejects(asAnon(() => db.query('select * from public.video_shares')), /permission denied/i);
    await assert.rejects(asUser(1, () => db.query('select * from public.prepare_video_share($1,$2,$3,$4,$5,1024,5000,$6)', [userId(1), shareId(1), userId(2), keyId(2), pubKey('e'), 'math'])), /permission denied/i);
    await assert.rejects(asUser(1, () => db.query('select * from public.claim_video_shares_for_cleanup(10)')), /permission denied/i);

    // Validation & key mismatch.
    await assert.rejects(asService(() => db.query('select * from public.prepare_video_share($1,$2,$3,$4,$5,1024,5000,$6)', [userId(1), '53000000-0000-1000-8000-000000000001', userId(2), keyId(2), pubKey('e'), 'math'])), /invalid_share_id/);
    await assert.rejects(asService(() => db.query('select * from public.prepare_video_share($1,$2,$3,$4,$5,1024,5000,$6)', [userId(1), shareId(1), userId(3), keyId(3), pubKey('e'), 'math'])), /not_friends/);
    await assert.rejects(asService(() => db.query('select * from public.prepare_video_share($1,$2,$3,$4,$5,1024,5000,$6)', [userId(1), shareId(1), userId(2), keyId(99), pubKey('e'), 'math'])), /recipient_key_mismatch/);

    // Prepare -> commit (checking object size via storage.objects) -> RLS -> download cap -> confirm idempotency.
    const prepared = (await asService(() => db.query('select * from public.prepare_video_share($1,$2,$3,$4,$5,2048,9800,$6)', [userId(1), shareId(1), userId(2), keyId(2), pubKey('e'), 'english']))).rows[0];
    assert.equal(prepared.storage_path, `${userId(1)}/${shareId(1)}.bin`);
    await db.query("insert into storage.objects(bucket_id, name, metadata) values('video-shares', $1, $2)", [prepared.storage_path, JSON.stringify({ size: 2048 })]);
    const measured = Number((await asService(() => db.query('select public.video_share_object_size($1) as size', [prepared.storage_path]))).rows[0].size);
    assert.equal(measured, 2048);

    // Recipient cannot see pending_upload; sender can.
    assert.equal((await asUser(2, () => db.query('select * from public.incoming_video_shares()'))).rows.length, 0);
    assert.equal((await asUser(1, () => db.query('select * from public.outgoing_video_shares()'))).rows.length, 1);

    // Size mismatch rejected.
    await assert.rejects(asService(() => db.query('select * from public.commit_video_share($1,$2,1024)', [userId(1), shareId(1)])), /upload_size_mismatch/);
    await asService(() => db.query('select * from public.commit_video_share($1,$2,2048)', [userId(1), shareId(1)]));

    assert.equal((await asUser(2, () => db.query('select * from public.incoming_video_shares()'))).rows.length, 1);
    assert.equal((await asUser(3, () => db.query('select * from public.incoming_video_shares()'))).rows.length, 0);
    assert.equal((await asUser(4, () => db.query('select * from public.video_shares'))).rows.length, 0);

    // 8 download attempts allowed; 9th rejected.
    for (let i = 0; i < 8; i++) {
      await asService(() => db.query('select * from public.authorize_video_share_download($1,$2)', [userId(2), shareId(1)]));
    }
    await assert.rejects(asService(() => db.query('select * from public.authorize_video_share_download($1,$2)', [userId(2), shareId(1)])), /download_limit_exceeded/);

    // Confirm received is idempotent and hides share from recipient immediately.
    const c1 = (await asService(() => db.query('select * from public.confirm_video_share_received($1,$2)', [userId(2), shareId(1)]))).rows[0];
    assert.equal(c1.already_consumed, false);
    const c2 = (await asService(() => db.query('select * from public.confirm_video_share_received($1,$2)', [userId(2), shareId(1)]))).rows[0];
    assert.equal(c2.already_consumed, true);
    assert.equal((await asUser(2, () => db.query('select * from public.incoming_video_shares()'))).rows.length, 0);

    // Sender active quota = 5 (share 1 is consumed, so 5 more succeed and 6th fails).
    for (let n = 10; n < 15; n++) {
      await asService(() => db.query('select * from public.prepare_video_share($1,$2,$3,$4,$5,1024,5000,$6)', [userId(1), shareId(n), userId(2), keyId(2), pubKey('e'), 'math']));
    }
    await assert.rejects(
      asService(() => db.query('select * from public.prepare_video_share($1,$2,$3,$4,$5,1024,5000,$6)', [userId(1), shareId(15), userId(2), keyId(2), pubKey('e'), 'math'])),
      /sender_active_limit/,
    );

    // Daily quota = 20 rolling 24h (cancel active shares so active count < 5).
    for (let n = 10; n < 15; n++) {
      await asService(() => db.query('select * from public.cancel_video_share($1,$2)', [userId(1), shareId(n)]));
    }
    // So far: 6 rows created by user 1 (1 consumed + 5 cancelled). Add 14 more (total 20).
    for (let n = 20; n < 34; n++) {
      await asService(() => db.query('select * from public.prepare_video_share($1,$2,$3,$4,$5,1024,5000,$6)', [userId(1), shareId(n), userId(2), keyId(2), pubKey('e'), 'math']));
      await asService(() => db.query('select * from public.cancel_video_share($1,$2)', [userId(1), shareId(n)]));
    }
    await assert.rejects(
      asService(() => db.query('select * from public.prepare_video_share($1,$2,$3,$4,$5,1024,5000,$6)', [userId(1), shareId(34), userId(2), keyId(2), pubKey('e'), 'math'])),
      /sender_daily_limit/,
    );

    // Cleanup claims consumed + cancelled, keeps rows with live signed upload URLs
    // eligible for a post-expiry final sweep, and purges >7-day tombstones.
    await db.query("update public.video_shares set updated_at = now() - interval '8 days', storage_deleted_at = now() - interval '8 days' where id = $1", [shareId(10)]);
    // Create an expired available share for carol -> alice.
    await asService(() => db.query('select * from public.prepare_video_share($1,$2,$3,$4,$5,1024,5000,$6)', [userId(5), shareId(50), userId(1), keyId(2), pubKey('e'), 'math']).catch(() => {}));
    await asUser(1, () => db.query('select public.upsert_video_share_key($1, $2)', [keyId(1), pubKey('a')]));
    await asService(() => db.query('select * from public.prepare_video_share($1,$2,$3,$4,$5,1024,5000,$6)', [userId(5), shareId(50), userId(1), keyId(1), pubKey('e'), 'math']));
    await asService(() => db.query('select * from public.commit_video_share($1,$2,1024)', [userId(5), shareId(50)]));
    await db.query("update public.video_shares set expires_at = now() - interval '1 minute' where id = $1", [shareId(50)]);
    // Expiry hides the share from recipient even before cleanup runs.
    assert.equal((await asUser(1, () => db.query('select * from public.incoming_video_shares()'))).rows.length, 0);

    const claimed = (await asService(() => db.query('select id, status from public.claim_video_shares_for_cleanup(100)'))).rows;
    assert.ok(claimed.some(r => r.id === shareId(50) && r.status === 'expired'), 'expired share must be claimed');
    assert.ok(claimed.some(r => r.id === shareId(1) && r.status === 'consumed'), 'consumed share must be claimed');
    assert.ok(claimed.some(r => r.id === shareId(11) && r.status === 'cancelled'), 'cancelled share must be claimed');
    assert.equal((await db.query('select count(*)::int as c from public.video_shares where id = $1', [shareId(10)])).rows[0].c, 0, '8-day tombstone must be purged');

    // First cleanup attempt before signed upload URL expiry records last_cleanup_attempt_at
    // without finalizing storage_deleted_at, and avoids busy-spinning before expiry.
    const markedEarly = Number((await asService(() => db.query('select public.mark_video_shares_storage_deleted($1::uuid[]) as n', [claimed.map(r => r.id)]))).rows[0].n);
    assert.equal(markedEarly, claimed.length);
    const earlyRow = (await db.query('select last_cleanup_attempt_at, storage_deleted_at from public.video_shares where id = $1', [shareId(11)])).rows[0];
    assert.ok(earlyRow.last_cleanup_attempt_at, 'last_cleanup_attempt_at must be recorded');
    assert.equal(earlyRow.storage_deleted_at, null, 'storage_deleted_at must stay null while signed upload URL is live');
    assert.equal((await asService(() => db.query('select * from public.claim_video_shares_for_cleanup(100)'))).rows.length, 0);

    // Once upload_url_expires_at passes, cleanup re-claims those rows for a final sweep and finalizes them.
    await db.query("update public.video_shares set upload_url_expires_at = now() - interval '1 minute' where id = any($1::uuid[])", [claimed.map(r => r.id)]);
    const finalClaim = (await asService(() => db.query('select id, status from public.claim_video_shares_for_cleanup(100)'))).rows;
    assert.equal(finalClaim.length, claimed.length, 'closed rows must be re-claimed after signed upload URL expires');
    assert.ok(finalClaim.some(r => r.id === shareId(11) && r.status === 'cancelled'), 'cancelled upload must receive final sweep');
    const markedFinal = Number((await asService(() => db.query('select public.mark_video_shares_storage_deleted($1::uuid[]) as n', [finalClaim.map(r => r.id)]))).rows[0].n);
    assert.equal(markedFinal, finalClaim.length);
    const finalRow = (await db.query('select storage_deleted_at from public.video_shares where id = $1', [shareId(11)])).rows[0];
    assert.ok(finalRow.storage_deleted_at, 'storage_deleted_at must be set after signed upload URL expires');
    assert.equal((await asService(() => db.query('select * from public.claim_video_shares_for_cleanup(100)'))).rows.length, 0);

    // Block trigger cancels active share between alice and carol immediately.
    await asService(() => db.query('select * from public.prepare_video_share($1,$2,$3,$4,$5,1024,5000,$6)', [userId(5), shareId(60), userId(1), keyId(1), pubKey('e'), 'science']));
    await asService(() => db.query('select * from public.commit_video_share($1,$2,1024)', [userId(5), shareId(60)]));
    assert.equal((await asUser(1, () => db.query('select * from public.incoming_video_shares()'))).rows.length, 1);
    await asUser(1, () => db.query('select public.block_friend($1)', [userId(5)]));
    assert.equal((await db.query('select status from public.video_shares where id = $1', [shareId(60)])).rows[0].status, 'cancelled');
    assert.equal((await asUser(1, () => db.query('select * from public.incoming_video_shares()'))).rows.length, 0);
    assert.equal((await asUser(5, () => db.query('select * from public.friend_video_share_key($1)', [userId(1)]))).rows.length, 0);

    // Recipient inbox quota = 20 available shares, enforced both at prepare and atomically at commit.
    for (let n = 100; n < 119; n++) {
      await db.query('insert into auth.users(id, aud, role) values($1, $2, $3)', [userId(n), 'authenticated', 'authenticated']);
      await db.query('insert into public.profiles(id, display_name) values($1, $2)', [userId(n), `sender${n}`]);
      await db.query('insert into public.friendships values($1, $2)', [userId(2), userId(n)]);
      await asService(() => db.query('select * from public.prepare_video_share($1,$2,$3,$4,$5,1024,5000,$6)', [userId(n), shareId(n), userId(2), keyId(2), pubKey('e'), 'math']));
      await asService(() => db.query('select * from public.commit_video_share($1,$2,1024)', [userId(n), shareId(n)]));
    }
    // Two senders both prepare while recipient has 19 available shares.
    for (const n of [119, 120]) {
      await db.query('insert into auth.users(id, aud, role) values($1, $2, $3)', [userId(n), 'authenticated', 'authenticated']);
      await db.query('insert into public.profiles(id, display_name) values($1, $2)', [userId(n), `sender${n}`]);
      await db.query('insert into public.friendships values($1, $2)', [userId(2), userId(n)]);
      await asService(() => db.query('select * from public.prepare_video_share($1,$2,$3,$4,$5,1024,5000,$6)', [userId(n), shareId(n), userId(2), keyId(2), pubKey('e'), 'math']));
    }
    // First commit succeeds (inbox reaches 20); second commit must fail atomically with recipient_inbox_limit.
    await asService(() => db.query('select * from public.commit_video_share($1,$2,1024)', [userId(119), shareId(119)]));
    await assert.rejects(
      asService(() => db.query('select * from public.commit_video_share($1,$2,1024)', [userId(120), shareId(120)])),
      /recipient_inbox_limit/,
    );
    assert.equal((await asUser(2, () => db.query('select * from public.incoming_video_shares()'))).rows.length, 20, 'inbox must stay bounded at 20');
    await db.query('insert into auth.users(id, aud, role) values($1, $2, $3)', [userId(121), 'authenticated', 'authenticated']);
    await db.query('insert into public.profiles(id, display_name) values($1, $2)', [userId(121), 'sender121']);
    await db.query('insert into public.friendships values($1, $2)', [userId(2), userId(121)]);
    await assert.rejects(
      asService(() => db.query('select * from public.prepare_video_share($1,$2,$3,$4,$5,1024,5000,$6)', [userId(121), shareId(121), userId(2), keyId(2), pubKey('e'), 'math'])),
      /recipient_inbox_limit/,
    );

    // Drain the prior block-cancelled share (shareId 60) so cleanup assertions below stay isolated.
    const priorClosed = (await asService(() => db.query('select id from public.claim_video_shares_for_cleanup(100)'))).rows;
    assert.deepEqual(priorClosed.map(r => r.id), [shareId(60)]);
    await asService(() => db.query('select public.mark_video_shares_storage_deleted($1::uuid[])', [priorClosed.map(r => r.id)]));

    // Account deletion preserves delayed-upload cleanup records independently of auth.users / profiles.
    // Case 1: sender deletes account while signed upload URL is still live after delete-account ran its first sweep.
    for (const n of [200, 201]) {
      await db.query('insert into auth.users(id, aud, role) values($1, $2, $3)', [userId(n), 'authenticated', 'authenticated']);
      await db.query('insert into public.profiles(id, display_name) values($1, $2)', [userId(n), `del${n}`]);
      await asUser(n, () => db.query('select public.upsert_video_share_key($1, $2)', [keyId(n), pubKey('d')]));
    }
    await db.query('insert into public.friendships values($1, $2)', [userId(200), userId(201)]);
    await asService(() => db.query('select * from public.prepare_video_share($1,$2,$3,$4,$5,1024,5000,$6)', [userId(200), shareId(200), userId(201), keyId(201), pubKey('e'), 'math']));
    const recordedLive = Number((await asService(() => db.query(
      'select public.record_account_deletion_video_share_cleanup($1, $2::uuid[]) as n',
      [userId(200), [shareId(200)]],
    ))).rows[0].n);
    assert.equal(recordedLive, 1);
    const liveBeforeDelete = (await db.query('select status, last_cleanup_attempt_at, storage_deleted_at from public.video_shares where id = $1', [shareId(200)])).rows[0];
    assert.equal(liveBeforeDelete.status, 'cancelled');
    assert.ok(liveBeforeDelete.last_cleanup_attempt_at, 'delete-account must record first cleanup attempt');
    assert.equal(liveBeforeDelete.storage_deleted_at, null, 'storage_deleted_at must stay null while upload URL is live');
    await db.query('delete from auth.users where id = $1', [userId(200)]);
    assert.equal((await db.query('select count(*)::int as c from public.video_shares where id = $1', [shareId(200)])).rows[0].c, 0);
    const orphan1 = (await db.query('select storage_path, last_cleanup_attempt_at from private.video_share_orphan_cleanup where id = $1', [shareId(200)])).rows;
    assert.equal(orphan1.length, 1, 'live share must be preserved in orphan cleanup queue on cascade delete');
    assert.equal(orphan1[0].storage_path, `${userId(200)}/${shareId(200)}.bin`);
    assert.ok(orphan1[0].last_cleanup_attempt_at, 'first cleanup attempt timestamp must carry over to orphan queue');
    assert.equal((await asService(() => db.query('select * from public.claim_video_shares_for_cleanup(100)'))).rows.length, 0, 'orphan already swept must not busy-spin before upload URL expiry');
    await db.query("update private.video_share_orphan_cleanup set upload_url_expires_at = now() - interval '1 minute' where id = $1", [shareId(200)]);
    const orphanClaim1 = (await asService(() => db.query('select id, storage_path, status from public.claim_video_shares_for_cleanup(100)'))).rows;
    assert.equal(orphanClaim1.length, 1);
    assert.equal(orphanClaim1[0].id, shareId(200));
    assert.equal(orphanClaim1[0].status, 'orphaned');
    const orphanMarked1 = Number((await asService(() => db.query('select public.mark_video_shares_storage_deleted($1::uuid[]) as n', [[shareId(200)]]))).rows[0].n);
    assert.equal(orphanMarked1, 1);
    assert.equal((await db.query('select count(*)::int as c from private.video_share_orphan_cleanup where id = $1', [shareId(200)])).rows[0].c, 0, 'finalized orphan cleanup row must be deleted');

    // Case 2: recipient deletes account before record_account_deletion_video_share_cleanup runs (race).
    for (const n of [202, 203]) {
      await db.query('insert into auth.users(id, aud, role) values($1, $2, $3)', [userId(n), 'authenticated', 'authenticated']);
      await db.query('insert into public.profiles(id, display_name) values($1, $2)', [userId(n), `del${n}`]);
      await asUser(n, () => db.query('select public.upsert_video_share_key($1, $2)', [keyId(n), pubKey('d')]));
    }
    await db.query('insert into public.friendships values($1, $2)', [userId(202), userId(203)]);
    await asService(() => db.query('select * from public.prepare_video_share($1,$2,$3,$4,$5,1024,5000,$6)', [userId(202), shareId(202), userId(203), keyId(203), pubKey('e'), 'math']));
    await db.query('delete from auth.users where id = $1', [userId(203)]);
    const orphan2 = (await db.query('select last_cleanup_attempt_at from private.video_share_orphan_cleanup where id = $1', [shareId(202)])).rows;
    assert.equal(orphan2.length, 1);
    assert.equal(orphan2[0].last_cleanup_attempt_at, null);
    const orphanEarlyClaim2 = (await asService(() => db.query('select id, status from public.claim_video_shares_for_cleanup(100)'))).rows;
    assert.equal(orphanEarlyClaim2.length, 1);
    assert.equal(orphanEarlyClaim2[0].id, shareId(202));
    assert.equal(orphanEarlyClaim2[0].status, 'orphaned');
    const orphanEarlyMarked2 = Number((await asService(() => db.query('select public.mark_video_shares_storage_deleted($1::uuid[]) as n', [[shareId(202)]]))).rows[0].n);
    assert.equal(orphanEarlyMarked2, 1);
    const orphan2AfterFirst = (await db.query('select last_cleanup_attempt_at from private.video_share_orphan_cleanup where id = $1', [shareId(202)])).rows;
    assert.equal(orphan2AfterFirst.length, 1, 'orphan row must persist until upload URL expires');
    assert.ok(orphan2AfterFirst[0].last_cleanup_attempt_at);
    assert.equal((await asService(() => db.query('select * from public.claim_video_shares_for_cleanup(100)'))).rows.length, 0);
    await db.query("update private.video_share_orphan_cleanup set upload_url_expires_at = now() - interval '1 minute' where id = $1", [shareId(202)]);
    const orphanFinalClaim2 = (await asService(() => db.query('select id, status from public.claim_video_shares_for_cleanup(100)'))).rows;
    assert.equal(orphanFinalClaim2.length, 1);
    assert.equal(orphanFinalClaim2[0].id, shareId(202));
    const orphanFinalMarked2 = Number((await asService(() => db.query('select public.mark_video_shares_storage_deleted($1::uuid[]) as n', [[shareId(202)]]))).rows[0].n);
    assert.equal(orphanFinalMarked2, 1);
    assert.equal((await db.query('select count(*)::int as c from private.video_share_orphan_cleanup where id = $1', [shareId(202)])).rows[0].c, 0);

    // Case 3: share whose signed upload URL already expired is finalized immediately and not orphaned.
    for (const n of [204, 205]) {
      await db.query('insert into auth.users(id, aud, role) values($1, $2, $3)', [userId(n), 'authenticated', 'authenticated']);
      await db.query('insert into public.profiles(id, display_name) values($1, $2)', [userId(n), `del${n}`]);
      await asUser(n, () => db.query('select public.upsert_video_share_key($1, $2)', [keyId(n), pubKey('d')]));
    }
    await db.query('insert into public.friendships values($1, $2)', [userId(204), userId(205)]);
    await asService(() => db.query('select * from public.prepare_video_share($1,$2,$3,$4,$5,1024,5000,$6)', [userId(204), shareId(204), userId(205), keyId(205), pubKey('e'), 'math']));
    await db.query("update public.video_shares set upload_url_expires_at = now() - interval '1 minute' where id = $1", [shareId(204)]);
    const recordedExpired = Number((await asService(() => db.query(
      'select public.record_account_deletion_video_share_cleanup($1, $2::uuid[]) as n',
      [userId(204), [shareId(204)]],
    ))).rows[0].n);
    assert.equal(recordedExpired, 1);
    const expiredBeforeDelete = (await db.query('select storage_deleted_at from public.video_shares where id = $1', [shareId(204)])).rows[0];
    assert.ok(expiredBeforeDelete.storage_deleted_at, 'expired upload URL share must finalize storage_deleted_at');
    await db.query('delete from auth.users where id = $1', [userId(204)]);
    assert.equal((await db.query('select count(*)::int as c from private.video_share_orphan_cleanup where id = $1', [shareId(204)])).rows[0].c, 0, 'already-finalized share must not enter orphan queue');

    // Privilege checks for new orphan cleanup table, trigger function, and RPCs.
    const privCheck = (await db.query(`
      select
        has_function_privilege('anon', 'private.preserve_video_share_for_cleanup_on_delete()', 'execute') as anon_trig,
        has_function_privilege('authenticated', 'private.preserve_video_share_for_cleanup_on_delete()', 'execute') as auth_trig,
        has_function_privilege('anon', 'private.record_account_deletion_video_share_cleanup(uuid, uuid[])', 'execute') as anon_priv_rpc,
        has_function_privilege('authenticated', 'private.record_account_deletion_video_share_cleanup(uuid, uuid[])', 'execute') as auth_priv_rpc,
        has_function_privilege('anon', 'public.record_account_deletion_video_share_cleanup(uuid, uuid[])', 'execute') as anon_pub_rpc,
        has_function_privilege('authenticated', 'public.record_account_deletion_video_share_cleanup(uuid, uuid[])', 'execute') as auth_pub_rpc,
        has_table_privilege('anon', 'private.video_share_orphan_cleanup', 'select,insert,update,delete') as anon_tbl,
        has_table_privilege('authenticated', 'private.video_share_orphan_cleanup', 'select,insert,update,delete') as auth_tbl
    `)).rows[0];
    assert.equal(privCheck.anon_trig, false);
    assert.equal(privCheck.auth_trig, false);
    assert.equal(privCheck.anon_priv_rpc, false);
    assert.equal(privCheck.auth_priv_rpc, false);
    assert.equal(privCheck.anon_pub_rpc, false);
    assert.equal(privCheck.auth_pub_rpc, false);
    assert.equal(privCheck.anon_tbl, false);
    assert.equal(privCheck.auth_tbl, false);

    // A recipient can report an incoming share before downloading it.
    const report = (recipient, share, sender) => asUser(recipient, () => db.query(
      'select public.report_video_share($1, $2)', [shareId(share), userId(sender)],
    ));
    await report(2, 100, 100);
    await assert.rejects(report(2, 120, 120), { code: '42501' }); // Pending upload
    await assert.rejects(report(4, 1, 1), { code: '42501' }); // Non-recipient
    await assert.rejects(report(2, 1, 5), { code: '42501' }); // Wrong sender
    await assert.rejects(asAnon(() => db.query('select public.report_video_share($1, $2)', [shareId(1), userId(1)])),
      { code: '42501' });

    // Blocking in either direction and purging delivery data still leave a reportable clip.
    await db.query(
      "update public.video_shares set storage_deleted_at = now(), updated_at = now() - interval '8 days' where id = $1",
      [shareId(1)],
    );
    await asService(() => db.query('select id from public.claim_video_shares_for_cleanup(100)'));
    assert.equal((await db.query('select id from public.video_shares where id = $1', [shareId(1)])).rowCount, 0);
    await asUser(1, () => db.query('select public.block_friend($1)', [userId(2)]));
    assert.equal((await asUser(2, () => db.query('select public.can_read($1) as allowed', [userId(1)]))).rows[0].allowed, false);
    await report(2, 1, 1);
    await asUser(1, () => db.query('select public.unblock_user($1)', [userId(2)]));
    await db.query('insert into public.friendships values($1, $2)', [userId(1), userId(2)]);
    await asUser(2, () => db.query('select public.block_friend($1)', [userId(1)]));
    await report(2, 1, 1);
    assert.deepEqual((await db.query(
      'select reporter_id, target_id from public.reports where video_share_id = $1', [shareId(1)],
    )).rows, [{ reporter_id: userId(2), target_id: userId(1) }]);
    await assert.rejects(report(4, 1, 1), { code: '42501' });
    await db.query('delete from auth.users where id = $1', [userId(1)]);
    assert.equal((await db.query('select share_id from private.video_report_receipts where share_id = $1', [shareId(1)])).rowCount, 0);

    console.log('PASS: video_shares schema, bucket, RLS, quotas, block cancellation, download limit, idempotency, cleanup, tombstone purge, account-deletion orphan cleanup, and video reporting');
  } finally {
    await db.close();
  }
})().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
