const fs = require('fs');
const path = require('path');
const sql = fs.readFileSync(path.resolve(__dirname, '../supabase/migrations/20260811093155_notification_insert_lockdown.sql'), 'utf8');
if (!sql.includes('DROP POLICY IF EXISTS notifications_insert_all')) throw new Error('open policy not removed');
if (!sql.includes('FOR INSERT TO authenticated')) throw new Error('authenticated insert policy missing');
if (!sql.includes('public.is_platform_admin()')) throw new Error('admin check missing');
if (!sql.includes('REVOKE INSERT ON TABLE public.notifications FROM anon')) throw new Error('anon insert not revoked');
console.log('NOTIFICATION_INSERT_LOCKDOWN_PASS');
