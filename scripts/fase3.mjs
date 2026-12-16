// Node 22+. Teste de aceitação com dados sintéticos. O token nunca é gravado.
import { validarResposta } from './validacao/gateway.cjs';
import assert from 'node:assert/strict';
import { setTimeout as wait } from 'node:timers/promises';
import { randomUUID } from 'node:crypto';
import { writeFileSync } from 'node:fs';
const base = process.env.GATEWAY_URL || 'http://127.0.0.1:8000';
const id = randomUUID().slice(0, 10);
const email = 'teste.' + id + '@fcg.local';
const password = 'Demo@' + randomUUID();
const trace = { inicio: new Date().toISOString(), base, email, chamadas: [] };
const save = () => {
  if (process.env.EVIDENCIA) writeFileSync(process.env.EVIDENCIA, JSON.stringify(trace, null, 2));
};
async function api(method, path, status, token, data) {
  const headers = { 'Content-Type': 'application/json' };
  if (token) headers.Authorization = 'Bearer ' + token;
  const r = await fetch(base + path, { method, headers, signal: AbortSignal.timeout(25000), body: JSON.stringify(data) });
  const body = await r.text();
  const kong = r.headers.get('x-kong-request-id');
  const ms = r.headers.get('x-kong-upstream-latency');
  trace.chamadas.push({ hora: new Date().toISOString(), method, path, status: r.status, kong, ms });
  console.log(r.status, method, path, ms === null ? '' : '(' + ms + ' ms no serviço)');
  save();
  assert.equal(r.status, status, method + ' ' + path + ' recebeu ' + r.status + ', esperado ' + status);
  validarResposta(trace.chamadas.at(-1));
  if (status >= 400 || !body) return;
  return JSON.parse(body);
}
const games = (await api('GET','/api/games?pageSize=50',200)).items;
const game = games.filter(g => g.price <= 300).sort((a,b) => a.price-b.price)[0];
assert.ok(game, 'Catálogo sem jogo elegível');
trace.jogo = { id: game.id, titulo: game.title, preco: game.price };
const path = '/api/games/' + game.id + '/reviews';
const review = { rating:5, comment:'Partida cooperativa', tags:['coop','casual'], hoursPlayed:3 };
await api('GET','/metrics',404);
await api('GET','/api/users/me',401);
await api('POST','/api/users',201,null,{ name:'Jogador Demo', email, password });
const { accessToken: token } = await api('POST','/api/auth/login',200,null,{ email, password });
assert.ok(token);
const perfil = await api('GET','/api/users/me',200,token);
assert.equal(perfil.email,email);
await api('PUT',path + '/me',403,token,review);
const order = await api('POST','/api/orders',202,token,{ gameId:game.id });
assert.ok(order.id);
trace.pedido = order.id;
let atual;
for (let i=0;i<45;i++) {
  await wait(1500);
  atual = await api('GET','/api/orders/' + order.id,200,token);
  if (atual.status !== 'Pending') break;
}
assert.equal(atual.status,'Approved');
const pay = await api('GET','/api/payments/orders/' + order.id,200,token);
assert.equal(pay.status,'Approved');
const library = await api('GET','/api/library',200,token);
assert.ok((library.items || library).some(x=>x.gameId===game.id && x.orderId===order.id));
trace.pagamento = pay.status;
await api('POST','/api/orders',409,token,{gameId:game.id});
const summary = () => api('GET',path + '/summary',200);
trace.antes = await summary();
const first = await api('PUT',path + '/me',201,token,review);
trace.criada = await summary();
assert.equal(trace.criada.totalReviews,trace.antes.totalReviews+1);
assert.equal(trace.criada.distribution['5'],trace.antes.distribution['5']+1);
assert.deepEqual(await summary(),trace.criada);
const edit = await api('PUT',path + '/me',200,token,{...review,rating:4});
assert.ok(first.id, 'Avaliação sem identificador');
assert.equal(edit.id,first.id);
trace.avaliacao = edit.id;
trace.editada = await summary();
assert.equal(trace.editada.totalReviews,trace.criada.totalReviews);
assert.equal(trace.editada.distribution['5'],trace.antes.distribution['5']);
assert.equal(trace.editada.distribution['4'],trace.antes.distribution['4']+1);
if (process.env.MANTER_AVALIACAO !== '1') {
  await api('DELETE',path + '/me',204,token);
  assert.deepEqual(await summary(),trace.antes);
}
trace.fim = new Date().toISOString();
save();
console.log('OK | Pedido',order.id,'aprovado |',game.title,'| nota 5 → 4 |',email);
if (process.env.TRAFEGO === '1') {
  // Mantém o painel ativo sem esgotar o limite padrão de 300 chamadas por minuto.
  for (let i=0;i<65;i++) {
    for (const p of ['/api/users/me','/api/games',i%4 ? path+'/summary' : '/api/games/00000000-0000-0000-0000-000000000000']) {
      const res = await fetch(base+p,{ headers:{Authorization:'Bearer '+token}, signal:AbortSignal.timeout(8000) });
      await res.arrayBuffer();
    }
    await wait(1250);
  }
}
