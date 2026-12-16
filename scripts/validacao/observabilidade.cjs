const assert = require('node:assert/strict');

function validarLogs(sessao, logs) {
  const linhas = logs.filter(s => s.stream.app === 'notifications-function')
    .flatMap(s => s.values.map(([, linha]) => linha.trim()));
  const pedido = 'do pedido ' + sessao.pedido + ': Approved.';
  assert.ok(linhas.some(l => l.startsWith('PaymentProcessedEvent recebido') && l.endsWith(pedido)),
    'Pagamento aprovado não localizado para este pedido');
  assert.ok(linhas.includes('Pedido: ' + sessao.pedido), 'Pedido ausente na notificação');
  assert.ok(linhas.some(l => /^Para:\s+/.test(l) && l.split(/\s+/)[1] === sessao.email),
    'Destinatário da sessão não localizado');
  for (const evento of ['UserCreated', 'PaymentProcessed']) {
    assert.ok(linhas.some(l => l.startsWith("Executed 'Functions." + evento + "' (Succeeded,")),
      evento + ' sem registro de conclusão');
  }
}

function validarMetricas(contagem, cache) {
  const positiva = x => Number.isFinite(Number(x.value[1])) && Number(x.value[1]) > 0;
  for (const servico of ['users-api', 'catalog-api']) {
    assert.ok(contagem.some(x => x.metric.service === servico &&
      x.metric.http_response_status_code === '200' && positiva(x)), 'Faltam respostas 200 de ' + servico);
  }
  for (const resultado of ['miss', 'hit']) {
    assert.ok(cache.some(x => x.metric.cache_area === 'review-summary' &&
      x.metric.cache_result === resultado && positiva(x)), 'Falta ' + resultado + ' em review-summary');
  }
}

module.exports = {validarLogs, validarMetricas};
