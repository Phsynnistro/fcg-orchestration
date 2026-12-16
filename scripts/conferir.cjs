// Execute com Node.js 22+. Somente leitura, sem consultas externas.
const {readFileSync} = require('node:fs');
const {join} = require('node:path');
const {validarResposta, validarServicos} = require('./validacao/gateway.cjs');
const {validarCompra} = require('./validacao/compra.cjs');
const {validarEscala} = require('./validacao/escala.cjs');
const {validarPersistencia} = require('./validacao/persistencia.cjs');
const {validarLogs, validarMetricas} = require('./validacao/observabilidade.cjs');

const pasta = process.argv[2] || join(__dirname, '../docs/evidencias');
const ler = nome => readFileSync(join(pasta, nome), 'utf8');
const dados = nome => JSON.parse(ler(nome+'.json'));
try {
  const sessao = dados('http');
  validarServicos(ler('services.txt'));
  sessao.chamadas.forEach(validarResposta);
  validarCompra(sessao);
  console.log('OK | Kong, compra e edição da avaliação | pedido', sessao.pedido);
  validarEscala(ler('replicas.txt'));
  validarLogs(sessao, dados('loki'));
  console.log('OK | Escala, eventos e notificação');
  validarPersistencia(sessao, ler('mongo.txt'), ler('redis.txt'));
  validarMetricas(dados('contagem'), dados('cache'));
  console.log('OK | MongoDB, Redis e métricas');
} catch (erro) {
  console.error('Falha na conferência de', pasta, '-', erro.message);
  process.exitCode = 1;
}
