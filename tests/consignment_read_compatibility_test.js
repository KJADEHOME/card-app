const fs = require('fs');
const path = require('path');
const sql = fs.readFileSync(path.resolve(__dirname, '../supabase/migrations/20260811092903_consignment_read_compatibility.sql'), 'utf8');
if (!sql.includes('GRANT SELECT ON TABLE public.consignments TO anon, authenticated')) throw new Error('read grant missing');
if (!sql.includes('FOR SELECT TO authenticated')) throw new Error('owner read policy missing');
if (!sql.includes('auth.uid()) = seller_id')) throw new Error('owner predicate missing');
if (/GRANT\s+(INSERT|UPDATE|DELETE|TRUNCATE)/i.test(sql)) throw new Error('write privilege reopened');
console.log('CONSIGNMENT_READ_COMPATIBILITY_PASS');
