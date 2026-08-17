const fs=require('fs');
const path=require('path');
const assert=require('assert');
const page=fs.readFileSync(path.join(__dirname,'..','dashboard.html'),'utf8');
assert(!page.includes("db.rpc('get_daily_growth_stats'"),'public dashboard must not call internal growth RPC');
assert(page.includes('Internal growth stats are intentionally hidden'));
assert(!page.includes('await loadGrowthStats();'));
console.log('PASS public dashboard hides internal growth metrics');
