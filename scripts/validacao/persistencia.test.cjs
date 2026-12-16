const test = require('node:test');
const assert = require('node:assert/strict');
const {validarPersistencia} = require('./persistencia.cjs');
const sessao = {jogo:{id:'ab-cd'}, avaliacao:'ef-gh'};
const doc = "{ _id: UUID('ef-gh'), gameId: UUID('ab-cd'), rating: 4, tags: [ 'coop', 'casual' ], hoursPlayed: 3 }";
const chave = 'fcg:catalog:review-summary:abcd\n';

test('confere jogo, avaliação e conteúdo da edição', () => {
  validarPersistencia(sessao, doc, chave+'120');
  for (const campo of ['ab-cd', 'ef-gh', 'rating: 4', 'coop', 'hoursPlayed: 3']) {
    assert.throws(() => validarPersistencia(sessao, doc.replace(campo,'outro'), chave+'90'));
  }
});

test('não aceita outra chave, cache ausente, sem expiração ou TTL inválido', () => {
  assert.throws(() => validarPersistencia(sessao, doc, chave.replace('abcd','dcba')+'45'), /Redis/);
  for (const ttl of ['-2','-1','0','121','NaN','']) {
    assert.throws(() => validarPersistencia(sessao, doc, chave+ttl), /TTL/);
  }
});
