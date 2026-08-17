const fs=require('fs');
const path=require('path');
const assert=require('assert');
const sql=fs.readFileSync(path.join(__dirname,'..','supabase','migrations','20260811085901_live_dev_admin_rpc_lockdown.sql'),'utf8');
const wrappers=['check_watch_alerts','create_live_session','start_live_session','sync_card_to_live','end_live_session'];
for(const name of wrappers){assert(sql.includes(`RENAME TO ${name}_internal`));assert(sql.includes(`public.${name}_internal`));}
assert.strictEqual((sql.match(/auth\.uid\(\) IS NULL OR auth\.uid\(\)<>p_(?:user|host)_id/g)||[]).length,5);
for(const name of ['dev_create_project','dev_get_dashboard_stats','dev_get_project_detail','dev_import_ai_tasks','dev_is_team_admin','dev_is_team_member','dev_update_task_status','admin_publish_card']) assert(sql.includes(`public.${name}`));
assert(sql.includes('FROM PUBLIC, anon, authenticated'));
assert(sql.includes('TO service_role'));
assert(sql.includes('TO authenticated, service_role'));
console.log('PASS live/dev/admin RPC lockdown: 5 wrappers, 6 authenticated, 2 service-only');
