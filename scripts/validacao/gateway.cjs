const assert = require('node:assert/strict');

function validarResposta({method, path, status, kong, ms}) {
  const contexto = [method, path, status].join(' ');
  assert.ok(typeof kong === 'string' && kong.trim(), 'Falta X-Kong-Request-Id em ' + contexto);
  // Só estas duas sondagens devem terminar antes de alcançar o upstream.
  if (status === 401 || path === '/metrics') {
    assert.equal(ms, null, 'Acesso indevido ao serviço em ' + contexto);
  } else {
    assert.match(ms ?? '', /^\d+$/, 'Falta latência do serviço em ' + contexto);
  }
}

function validarServicos(texto) {
  const linhas = texto.trim().split(/\r?\n/).slice(1).map(l => l.trim().split(/\s+/));
  const tipos = new Map(linhas);
  assert.equal(tipos.get('kong-proxy'), 'NodePort', 'O Kong deve ser o ponto de entrada');
  for (const nome of ['users-api', 'catalog-api', 'payments-api']) {
    assert.equal(tipos.get(nome), 'ClusterIP', 'Serviço ausente ou exposto diretamente: ' + nome);
  }
  for (const [nome, tipo, , externo] of linhas) {
    if (nome !== 'kong-proxy') {
      assert.ok(tipo === 'ClusterIP' && externo === '<none>', 'Exposição adicional em ' + nome);
    }
  }
}

module.exports = {validarResposta, validarServicos};
