(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  root.TradingFlow = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';
  function calculateCommission(itemAmount, ratePercent) {
    const amount = Number(itemAmount);
    const rate = Number(ratePercent);
    if (!Number.isFinite(amount) || amount <= 0) throw new Error('INVALID_AMOUNT');
    if (!Number.isFinite(rate) || rate < 0 || rate > 100) throw new Error('INVALID_RATE');
    const platformRevenue = Math.round(amount * rate) / 100;
    return { orderAmount: amount, commissionRate: rate, platformRevenue, sellerRevenue: Math.round((amount - platformRevenue) * 100) / 100 };
  }
  function canTransition(from, to) {
    const transitions = { pending: ['paid', 'cancelled'], paid: ['shipped', 'refunded'], shipped: ['completed', 'refunded', 'disputed'], completed: [], cancelled: [], refunded: [], disputed: [] };
    return Boolean(transitions[from] && transitions[from].includes(to));
  }
  return { calculateCommission, canTransition };
});
