const test = require('node:test');
const assert = require('node:assert/strict');
const {validarLogs, validarMetricas} = require('./observabilidade.cjs');
const sessao = require('../../docs/evidencias/http.json');
const logs = require('../../docs/evidencias/loki.json');
const contagem = require('../../docs/evidencias/contagem.json');
const cache = require('../../docs/evidencias/cache.json');

test('o evento deve identificar o pedido e o destinatário da sessão', () => {
  validarLogs(sessao, logs);
  assert.throws(() => validarLogs({...sessao, pedido:'outro'}, logs), /aprovado/);
  assert.throws(() => validarLogs({...sessao, email:'outra@fcg.local'}, logs), /Destinatário/);
});

test('um início de execução não comprova conclusão', () => {
  const falha = JSON.parse(JSON.stringify(logs).replaceAll('Succeeded', 'Failed'));
  assert.throws(() => validarLogs(sessao, falha), /conclusão/);
});

test('hits de listagem não compensam a ausência de hits no resumo', () => {
  validarMetricas(contagem, cache);
  const parcial = cache.filter(x => x.metric.cache_area !== 'review-summary' || x.metric.cache_result !== 'hit');
  assert.throws(() => validarMetricas(contagem, parcial), /hit/);
  assert.throws(() => validarMetricas(contagem.map(x => ({...x, value:[0,'0']})), cache), /200/);
});
