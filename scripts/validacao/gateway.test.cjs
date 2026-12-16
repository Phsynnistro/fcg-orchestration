const test = require('node:test');
const assert = require('node:assert/strict');
const {validarResposta, validarServicos} = require('./gateway.cjs');
const perfil = {method:'GET', path:'/api/users/me', status:200, kong:'id', ms:'0'};

test('latência zero é válida, identificador ou latência ausentes não são', () => {
  validarResposta(perfil);
  assert.throws(() => validarResposta({...perfil, kong:null}), /Kong/);
  assert.throws(() => validarResposta({...perfil, ms:null}), /latência/);
});

test('401 e rota de métricas ficam no Kong, 403 e 409 vêm da API', () => {
  for (const caso of [{status:401}, {status:404, path:'/metrics'}]) {
    validarResposta({...perfil, ...caso, ms:null});
    assert.throws(() => validarResposta({...perfil, ...caso}), /indevido/);
  }
  for (const status of [403,409]) {
    assert.throws(() => validarResposta({...perfil, status, ms:null}), /latência/);
  }
});

test('só o proxy está exposto no namespace da demonstração', () => {
  const tabela = 'NAME TYPE IP EXTERNAL-IP\nkong-proxy NodePort 1 <none>\n' +
    ['users-api','catalog-api','payments-api'].map(n => n+' ClusterIP 2 <none>').join('\n');
  validarServicos(tabela);
  assert.throws(() => validarServicos(tabela.replace('ClusterIP', 'NodePort')), /exposto/);
  assert.throws(() => validarServicos(tabela+'\nredis ClusterIP 3 10.0.0.1'), /adicional/);
});
