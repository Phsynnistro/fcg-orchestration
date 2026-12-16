const assert = require('node:assert/strict');

function validarPersistencia(sessao, mongo, redis) {
  const jogo = sessao.jogo.id;
  // A coleta original da demonstração omitia o _id. As novas também o conferem.
  if (sessao.avaliacao) {
    assert.ok(mongo.includes("_id: UUID('" + sessao.avaliacao + "')"), 'Outra avaliação no MongoDB');
  }
  assert.ok(mongo.includes("gameId: UUID('" + jogo + "')"), 'Outro jogo no MongoDB');
  assert.match(mongo, /\brating:\s*4\b/, 'A nota editada não foi persistida');
  assert.match(mongo, /\bhoursPlayed:\s*3\b/, 'Horas jogadas divergentes');
  assert.match(mongo, /tags:\s*\[\s*'coop',\s*'casual'\s*\]/, 'Tags divergentes');
  const [chave, ttl, ...outras] = redis.trim().split(/\r?\n/);
  assert.equal(chave, 'fcg:catalog:review-summary:' + jogo.replaceAll('-', ''), 'Outro jogo no Redis');
  assert.equal(outras.length, 0, 'Esperada uma única chave');
  assert.ok(/^\d+$/.test(ttl) && Number(ttl) > 0 && Number(ttl) <= 120, 'TTL do resumo fora de 1 a 120 s');
}

module.exports = {validarPersistencia};

if (require.main === module) {
  const ler = nome => require('node:fs').readFileSync(process.argv[2]+'/'+nome, 'utf8');
  validarPersistencia(JSON.parse(ler('http.json')), ler('mongo.txt'), ler('redis.txt'));
}
