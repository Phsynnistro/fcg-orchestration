// Verifica o painel provisionado e os logs da função pelo proxy do Grafana.
const {chromium}=require('playwright-core');
const fs=require('node:fs');
const assert=require('node:assert/strict');
const {setTimeout:wait}=require('node:timers/promises');
const out=process.argv[2];
const session=JSON.parse(fs.readFileSync(out+'/http.json','utf8'));
const save=(name,x)=>fs.writeFileSync(out+'/'+name+'.json',JSON.stringify(x,null,2));
const base='http://127.0.0.1:3000';
async function main() {
  const browser=await chromium.launch({channel:'chrome',headless:true});
  try {
    const ctx=await browser.newContext({viewport:{width:1600,height:1000}});
    const login=await ctx.request.post(base+'/login',{data:{user:'admin',password:process.env.GRAFANA_PASSWORD||'fcg_dev_pwd'}});
    assert.ok(login.ok(),'Login no Grafana');
    const page=await ctx.newPage();
    await page.goto(base+'/d/fcg-apis/fcg?orgId=1&from=now-5m&to=now&refresh=5s&kiosk=true');
    const query=async (ds,path,expr)=>{
      const r=await ctx.request.get(base+'/api/datasources/proxy/uid/fcg-'+ds+path,{params:{query:expr}});
      if(!r.ok()) return [];
      return (await r.json()).data?.result||[];
    };
    const prom=expr=>query('prometheus','/api/v1/query',expr);
    for(let i=0;i<10;i++){
      await wait(6200);
      if(i===0) await page.keyboard.press('Escape');
      await page.screenshot({path:out+'/grafana-'+i+'.png'});
      if(i===6) await page.mouse.wheel(0,650);
      if(i===8) await page.mouse.wheel(0,820);
    }
    const counts=await prom('sum by(service,http_response_status_code) (http_server_request_duration_seconds_count{http_route!~"/metrics|/health.*"})');
    save('contagem',counts);
    const cache=await prom('sum by(cache_area,cache_result) (fcg_cache_lookups_total)');
    save('cache',cache);
    const logs=await query('loki','/loki/api/v1/query_range','{app="notifications-function"} |~ "UserCreated|PaymentProcessed|simulado|'+session.email+'|'+session.pedido+'"');
    save('loki',logs);
    const lines=logs.flatMap(s=>s.values).map(x=>x[1]).join('\n');
    console.log('Séries HTTP',counts.length,'Cache',cache.length,'Fluxos de log',logs.length);
    for (const api of ['users-api','catalog-api']) assert.ok(counts.some(x=>x.metric.service===api),'Métricas de '+api);
    assert.ok(lines.includes(session.email),'Notificação do comprador no Loki');
    assert.ok(lines.includes('PaymentProcessed'),'Gatilho de pagamento no Loki');
    assert.ok(cache.some(x=>x.metric.cache_result==='hit' && Number(x.value[1])>0),'Leitura efetiva no Redis');
  } finally {await browser.close()}
}
main().catch(e=>{console.error(e.message);process.exitCode=1});
