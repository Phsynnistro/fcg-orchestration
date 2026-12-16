const assert = require('node:assert/strict');

function validarEscala(texto) {
  const amostras = texto.split(/\r?\n/)
    .filter(l => /^notifications-function\s/.test(l))
    .map(l => {
      const estado = l.split(/\s+/)[1];
      assert.match(estado, /^\d+\/\d+$/, 'Amostra inválida de réplicas');
      const [prontas, desejadas] = estado.split('/').map(Number);
      return {zero: prontas === 0 && desejadas === 0, ativa: prontas > 0 && desejadas > 0};
    });
  assert.ok(amostras[0]?.zero, 'Falta amostra inicial da função em escala zero');
  assert.ok(amostras.some(a => a.ativa), 'Nenhuma réplica ficou pronta após o evento');
  assert.ok(amostras.at(-1).zero, 'A função não terminou em escala zero');
}

module.exports = {validarEscala};

if (require.main === module) {
  validarEscala(require('node:fs').readFileSync(process.argv[2], 'utf8'));
}
