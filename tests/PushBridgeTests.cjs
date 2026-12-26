/* Execute the real Swift-embedded JS function bodies, with a mock trusted dashboard. */
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict'),path=require('node:path');
const swift=fs.readFileSync(path.join(__dirname,'../SeniorLivingAI/DashboardViewController.swift'),'utf8');
const extract=marker=>{const start=swift.indexOf('"""',swift.indexOf(marker))+3,end=swift.indexOf('"""',start);assert(start>=3&&end>start);return swift.slice(start,end).replace(/\\\\/g,'\\');};
const setup=extract('private static let pushContextScript');
const sync=extract('private static let pushSyncScript');
const route=extract('let script = """');
let marker,settings,status,old,dialog,location,requests,fetchStatus,actualRegistered;
function reset(){
 marker={dataset:{url:'https://exrid.ca/wp-json/slai/v1/ios-push/device',nonce:'mock-nonce'}};
 settings={hidden:true};status={textContent:''};old={textContent:''};dialog=false;location=new URL('https://exrid.ca/senior-living-ai-dashboard/');requests=[];fetchStatus=200;actualRegistered=true;
}
async function run(script,args={}){
 const document={querySelector:s=>({'[data-slai-ios-push]':marker,'[data-slai-ios-settings]':settings,'[data-slai-ios-status]':status,'.slai-pwa-availability':old,'dialog[open]':dialog?{}:null}[s]||null)};
 const context=vm.createContext({document,location,URL,AbortController,setTimeout,clearTimeout,fetch:async(url,opts)=>{requests.push({url:String(url),opts});return{ok:fetchStatus===200,json:async()=>({registered:actualRegistered})};},...args});
 return vm.runInContext('(async()=>{'+script+'})()',context);
}
(async()=>{
 reset();assert.equal(await run(setup),true);assert.equal(settings.hidden,false);assert.match(old.textContent,/iPhone/);
 const token='ab'.repeat(32);assert.equal(await run(sync,{token,enabled:true,label:'Connecting'}),'ok');
 assert.equal(requests.length,1);const req=requests[0];assert.equal(req.opts.method,'POST');assert.equal(req.opts.credentials,'same-origin');assert.equal(req.opts.redirect,'error');assert.equal(req.opts.headers['X-WP-Nonce'],'mock-nonce');assert.deepEqual(JSON.parse(req.opts.body),{token,enabled:true});
 assert.equal(status.textContent,'Notifications enabled on this iPhone.');
 actualRegistered=false;assert.equal(await run(sync,{token,enabled:false,label:'Off'}),'ok');assert.equal(status.textContent,'Off');assert.equal(JSON.parse(requests[1].opts.body).enabled,false);
 fetchStatus=403;assert.equal(await run(sync,{token,enabled:true,label:'Connecting'}),'retry');assert.match(status.textContent,/pending/);
 console.log('PASS authenticated-context POST, no password, permission denial/revocation, and failed registration status');
 for(const url of ['https://evil.example/wp-json/slai/v1/ios-push/device','https://exrid.ca/wp-json/anything','http://exrid.ca/wp-json/slai/v1/ios-push/device','https://foo:bar@exrid.ca/wp-json/slai/v1/ios-push/device']){
  reset();marker.dataset.url=url;assert.equal(await run(sync,{token,enabled:true,label:'Connecting'}),'unavailable');assert.equal(requests.length,0);
 }
 reset();location=new URL('https://exrid.ca/senior-living-ai-login/');assert.equal(await run(setup),false);assert.equal(await run(sync,{token,enabled:true,label:'Connecting'}),'unavailable');assert.equal(requests.length,0);
 reset();marker=null;assert.equal(await run(setup),false);assert.equal(await run(sync,{token,enabled:true,label:'Connecting'}),'unavailable');
 reset();assert.equal(await run(sync,{token:'',enabled:true,label:'Waiting'}),'waiting');assert.equal(requests.length,0);
 reset();marker.dataset.url='https://exrid.ca/?rest_route=%2Fslai%2Fv1%2Fios-push%2Fdevice';assert.equal(await run(sync,{token,enabled:true,label:'Connecting'}),'ok');
 console.log('PASS origin, endpoint, session marker and token presence restrictions; plain REST query route');
 reset();assert.equal(await run(route,{kind:'message'}),true);assert.equal(location.hash,'#slai-push-message');
 reset();assert.equal(await run(route,{kind:'residence_message'}),true);assert.equal(location.hash,'#slai-push-residence_message');
 reset();assert.equal(await run(route,{kind:'https://evil.example/'}),false);assert.equal(location.hash,'');
 reset();dialog=true;assert.equal(await run(route,{kind:'message'}),false);assert.equal(location.hash,'');
 reset();location=new URL('https://exrid.ca/senior-living-ai-login/');assert.equal(await run(route,{kind:'message'}),false);
 console.log('PASS fixed, authenticated dashboard tap routing; preserves active dialogs and rejects arbitrary URLs');
})().catch(e=>{console.error(e);process.exitCode=1;});
