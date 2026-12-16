const assert = require('node:assert/strict');

function validarCompra(sessao) {
  const {inicio, fim, jogo, pedido, chamadas, pagamento, antes, criada, editada} = sessao;
  assert.ok(Date.parse(inicio) <= Date.parse(fim), 'Transação incompleta ou horários invertidos');
  assert.ok(pedido && jogo.id && sessao.email, 'Sessão sem identificadores');
  assert.equal(pagamento, 'Approved', 'Pagamento não aprovado');
  const avaliacao = '/api/games/'+jogo.id+'/reviews/me';
  // O cliente pode consultar o estado do pedido diversas vezes até a aprovação.
  const etapas = [
    ['GET', '/api/games?pageSize=50', 200], ['GET', '/metrics', 404],
    ['GET', '/api/users/me', 401], ['POST', '/api/users', 201],
    ['POST', '/api/auth/login', 200], ['GET', '/api/users/me', 200],
    ['PUT', avaliacao, 403], ['POST', '/api/orders', 202],
    ['GET', '/api/orders/'+pedido, 200], ['GET', '/api/payments/orders/'+pedido, 200],
    ['GET', '/api/library', 200], ['POST', '/api/orders', 409],
    ['PUT', avaliacao, 201], ['PUT', avaliacao, 200]
  ];
  let i = 0;
  for (const [metodo, rota, codigo] of etapas) {
    while (i < chamadas.length) {
      const {method, path, status} = chamadas[i];
      if (method === metodo && path === rota && status === codigo) break;
      i++;
    }
    assert.ok(i < chamadas.length, 'Etapa ausente ou fora de ordem: '+metodo+' '+rota+' '+codigo);
    i++;
  }

  for (const resumo of [antes, criada, editada]) {
    assert.equal(resumo.gameId, jogo.id, 'Resumo de outro jogo');
  }
  assert.equal(criada.totalReviews, antes.totalReviews+1, 'A criação deve adicionar uma avaliação');
  assert.equal(editada.totalReviews, criada.totalReviews, 'A edição duplicou a avaliação');
  const original = antes.distribution;
  assert.deepEqual(criada.distribution, {...original, 5:original[5]+1}, 'Distribuição após criação');
  assert.deepEqual(editada.distribution, {...original, 4:original[4]+1}, 'Distribuição após edição');
}

module.exports = {validarCompra};
