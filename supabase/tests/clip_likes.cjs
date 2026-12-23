// Local PostgreSQL WASM only. Install @electric-sql/pglite in a temporary prefix and set NODE_PATH.
const { PGlite } = require('@electric-sql/pglite');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const id = n => `33000000-0000-0000-0000-${String(n).padStart(12, '0')}`;
const db = new PGlite();
async function user(n, query) {
  await db.exec('begin');
  try {
    await db.query("select set_config('request.jwt.claim.sub',$1,true)", [id(n)]);
    await db.exec('set local role authenticated');
    const result = await db.query(query);
    await db.exec('commit'); return result;
  } catch (error) { await db.exec('rollback'); throw error; }
}
async function count() { return Number((await db.query('select count(*) from public.reactions')).rows[0].count); }
(async () => {
  try {
    await db.exec("create role service_role nologin; create role anon nologin; create role authenticated nologin; create schema auth; create table auth.users(id uuid primary key,aud text,role text); create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$; grant usage on schema auth to authenticated");
    const root = path.resolve(__dirname, '../migrations');
    for (const file of fs.readdirSync(root).filter(x => x.endsWith('.sql')).sort()) await db.exec(fs.readFileSync(path.join(root,file),'utf8'));
    await db.exec(fs.readFileSync(path.join(__dirname, "groups.sql"), "utf8"));
    for (const n of [1,2,3,4,5]) {
      await db.query('insert into auth.users(id) values($1)',[id(n)]);
      await db.query('insert into public.profiles(id) values($1)',[id(n)]);
    }
    for (const n of [1,3]) await db.query('insert into public.friendships(user_a,user_b) values($1,$2)', [id(Math.min(n,2)), id(Math.max(n,2))]);
    await db.query("insert into public.shared_cards(id,user_id,duration_seconds,subject,completed_at) values($1,$2,1500,'math',now())",[id(9),id(2)]);
    const like = `select public.set_card_like('${id(9)}',true)`;
    const unlike = `select public.set_card_like('${id(9)}',false)`;
    assert.equal((await user(1,'select public.supports_more_reactions() as supported')).rows[0].supported,false);
    assert.equal((await user(1,'select public.supports_more_reactions_v2() as supported')).rows[0].supported,true);
    const setReaction = emoji => `select public.set_card_reaction_v2('${id(9)}','${emoji}',null)`;
    const clearReaction = emoji => `select public.set_card_reaction_v2('${id(9)}',null,'${emoji}')`;
    const legacyReaction = `select emoji from public.reactions where card_id='${id(9)}' and user_id='${id(1)}'`;
    const ownReaction = `select emoji from public.own_reactions_v2(array['${id(9)}']::uuid[])`;
    for (const emoji of ['❤️','👏','🌱','✨','🎉','😳','🙂','🔥','🫶','🥹','💯','🤝']) {
      await user(1,setReaction(emoji));
      assert.equal((await user(1,ownReaction)).rows[0].emoji,emoji);
      assert.equal((await user(1,legacyReaction)).rows[0].emoji,['❤️','👏','🌱','✨'].includes(emoji) ? emoji : '❤️');
      assert.equal(await count(),1);
      await user(1,clearReaction(emoji));
      assert.equal(await count(),0);
    }
    await user(1,setReaction('🎉'));
    await user(1,setReaction('🔥'));
    await user(1,clearReaction('🎉'));
    assert.equal((await user(1,ownReaction)).rows[0].emoji,'🔥');
    await user(1,like);
    assert.equal((await user(1,ownReaction)).rows[0].emoji,'❤️','legacy same-value write clears extended reaction');
    await user(1,setReaction('🎉'));
    await user(1,`insert into public.reactions(card_id,user_id,emoji) values('${id(9)}','${id(1)}','👏') on conflict(card_id,user_id) do update set emoji=excluded.emoji`);
    assert.equal((await user(1,ownReaction)).rows[0].emoji,'👏');
    await user(1,setReaction('🌱'));
    assert.equal((await user(1,legacyReaction)).rows[0].emoji,'🌱');
    await user(1,setReaction('🤝'));
    await user(1,unlike);
    assert.equal(await count(),0,'legacy delete removes extended reaction');
    await assert.rejects(user(1,setReaction('invalid')), /check constraint/i);
    await assert.rejects(user(1,`insert into public.reactions(card_id,user_id,emoji) values('${id(9)}','${id(1)}','🎉')`), /check constraint/i);
    await assert.rejects(user(2,setReaction('🎉')), /row-level security/i);
    await assert.rejects(user(4,setReaction('🎉')), /row-level security/i);
    await user(1,setReaction('🎉'));
    assert.equal((await user(3,ownReaction)).rows.length,0);
    await user(3,clearReaction('🎉'));
    assert.equal(await count(),1);
    await user(1,clearReaction('🎉'));
    await user(1,like); await user(1,like);
    assert.equal(await count(),1,'double tap must be idempotent');
    await user(3,like);
    assert.equal(await count(),2,'two users can independently like');
    await user(1,`delete from public.reactions where user_id='${id(3)}'`);
    assert.equal(await count(),2,'cannot delete someone else like');
    await user(1,unlike); await user(1,unlike);
    assert.equal(await count(),1,'undo is idempotent and only removes the caller');
    await assert.rejects(user(2,like), /row-level security/i,'cannot like own social card');
    await assert.rejects(user(4,like), /row-level security/i,'stranger cannot like private card');
    const group = (await db.query("insert into public.friend_groups(name,emoji,owner_id) values('group test','🌱',$1) returning id", [id(2)])).rows[0].id;
    for (const n of [2,5]) await db.query('insert into public.group_memberships(group_id,user_id) values($1,$2)', [group, id(n)]);
    await user(5,like);
    assert.equal(await count(),2,'a group member who is not a friend can like the card');
    await user(5,unlike);
    assert.equal(await count(),1,'a group member can undo their like');
    await user(1,like);
    await db.query('insert into public.blocks(user_id,target_id) values($1,$2)',[id(2),id(1)]);
    await assert.rejects(user(1,like), /row-level security/i,'block applies to upsert too');
    await assert.rejects(user(1,setReaction('🎉')), /row-level security/i);
    await db.exec('begin; set local role anon');
    await assert.rejects(db.query(like), /permission denied/i);
    await db.exec('rollback');
    await db.exec('begin; set local role anon');
    await assert.rejects(db.query(setReaction('🎉')), /permission denied/i);
    await db.exec('rollback');
    await db.exec('begin; set local role anon');
    await assert.rejects(db.query(ownReaction), /permission denied/i);
    await db.exec('rollback');
    console.log('PASS: 12 versioned reactions, legacy projection and replacement, stale removal, count, RLS, group-only member, block, anonymous access');
  } finally { await db.close(); }
})().catch(error => { console.error(error); process.exitCode = 1; });
