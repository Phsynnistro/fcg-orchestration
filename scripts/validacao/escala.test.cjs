const test = require('node:test');
const assert = require('node:assert/strict');
const {validarEscala} = require('./escala.cjs');
const serie = (...estados) => estados.map(e => '12:00:01\nnotifications-function   '+e+'  1').join('\r\n');

test('aceita escala de mais de uma réplica e estados intermediários', () => {
  validarEscala(serie('0/0','0/2','1/2','2/2','0/0'));
});

test('uma réplica solicitada ainda não comprova ativação', () => {
  assert.throws(() => validarEscala(serie('0/0','0/1','0/0')+'\noutra-api 1/1'), /pronta/);
});

test('exige início e fim em zero na ordem de coleta', () => {
  assert.throws(() => validarEscala(serie('1/1','0/0')), /inicial/);
  assert.throws(() => validarEscala(serie('0/0','1/1','0/0','1/1')), /terminou/);
  assert.throws(() => validarEscala(serie('0/0','???','0/0')), /inválida/);
});
