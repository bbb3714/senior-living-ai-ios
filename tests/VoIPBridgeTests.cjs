/* Run the actual isolated-world VoIP setup and registration scripts. */
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict'),path=require('node:path');
const source=fs.readFileSync(path.join(__dirname,'../SeniorLivingAI/DashboardViewController.swift'),'utf8');
const extract=marker=>{let a=source.indexOf('"""',source.indexOf(marker))+3,b=source.indexOf('"""',a);assert(a>=3&&b>a);return source.slice(a,b).replace(/\\\\/g,'\\');};
const setup=extract('private static let callContextScript'),sync=extract('private static let callSyncScript');
const key='aa'.repeat(32),token='bb'.repeat(32),binding='cc'.repeat(16);
let location,marker,settings,status,requests,result,ok;
function reset(){ location=new URL('https://exrid.ca/senior-living-ai-dashboard/'); marker={dataset:{enabled:'1',url:'https://exrid.ca/wp-json/slai/v1/ios-call/device',nonce:'example'}};settings={hidden:true};status={textContent:''};requests=[];result={binding};ok=true; }
async function run(script){
 const document={querySelector:s=>({'[data-slai-ios-call]':marker,'[data-slai-ios-call-settings]':settings,'[data-slai-ios-call-status]':status}[s]||null)};
 return vm.runInContext('(async()=>{'+script+'})()',vm.createContext({document,location,URL,AbortController,setTimeout,clearTimeout,label:'Status',token,secret:key,fetch:async(url,opts)=>{requests.push({url:String(url),opts});return{ok,json:async()=>result};}}));
}
(async()=>{
 reset();assert.equal(await run(setup),'enabled');assert.equal(settings.hidden,false);assert.equal(await run(sync),binding);
 assert.equal(requests.length,1);assert.deepEqual(JSON.parse(requests[0].opts.body),{token,secret:key});assert.equal(requests[0].opts.redirect,'error');assert.equal(requests[0].opts.headers['X-WP-Nonce'],'example');
 reset();marker.dataset.enabled='0';assert.equal(await run(setup),'disabled');assert.equal(await run(sync),'');assert.equal(requests.length,0);
 reset();marker=null;assert.equal(await run(setup),'unknown');assert.equal(await run(sync),'');assert.equal(requests.length,0);
 reset();location=new URL('https://exrid.ca/senior-living-ai-login/');assert.equal(await run(sync),'');assert.equal(requests.length,0);
 for(const url of ['https://evil.example/wp-json/slai/v1/ios-call/device','https://exrid.ca/wp-json/slai/v1/ios-push/device','https://x:y@exrid.ca/wp-json/slai/v1/ios-call/device','http://exrid.ca/wp-json/slai/v1/ios-call/device']){reset();marker.dataset.url=url;assert.equal(await run(sync),'');assert.equal(requests.length,0);}
 reset();marker.dataset.url='https://exrid.ca/?rest_route=%2Fslai%2Fv1%2Fios-call%2Fdevice';assert.equal(await run(sync),binding);
 reset();result={binding:'not-a-binding'};assert.equal(await run(sync),'');assert.match(status.textContent,/pending/);
 reset();ok=false;assert.equal(await run(sync),'');assert.match(status.textContent,/pending/);
 console.log('PASS VoIP bridge: trusted dashboard, explicit admin opt-in, exact HTTPS route, nonce and no redirect, opaque response, denial, invalid bindings, retry.');
})().catch(e=>{console.error(e);process.exitCode=1;});
