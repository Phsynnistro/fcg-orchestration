const test = require('node:test');
const assert = require('node:assert/strict');
const {validarCompra} = require('./compra.cjs');
const compra = require('../../docs/evidencias/http.json');

test('aceita consultas repetidas e recusa prova incompleta ou de outro pedido', () => {
  validarCompra(compra);
  assert.throws(() => validarCompra({...compra, fim:null}), /incompleta/);
  assert.throws(() => validarCompra({...compra, pedido:'outro'}), /ausente/);
  assert.throws(() => validarCompra({...compra, chamadas:compra.chamadas.toReversed()}), /ordem/);
});

test('o total e a distribuição devem refletir uma edição', () => {
  const editada = structuredClone(compra.editada);
  editada.totalReviews++;
  assert.throws(() => validarCompra({...compra, editada}), /duplicou/);
  editada.totalReviews--;
  editada.distribution[5]++;
  assert.throws(() => validarCompra({...compra, editada}), /Distribuição/);
});
