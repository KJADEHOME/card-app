-- Roll back TASK-CR-0104-R to the repository 0035 implementation.
-- Existing order/payment/escrow/wallet data is preserved.

BEGIN;

CREATE OR REPLACE FUNCTION public.pay_with_balance(p_order_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_order public.orders%ROWTYPE;
  v_wallet public.wallets%ROWTYPE;
  v_fee_rate NUMERIC;
  v_platform_fee NUMERIC(12,2);
  v_seller_amount NUMERIC(12,2);
  v_payment_no TEXT;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id;
  IF v_order.id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'Order not found');
  END IF;
  IF v_order.buyer_id != auth.uid() THEN
    RETURN jsonb_build_object('success', false, 'error', 'Not authorized');
  END IF;
  IF v_order.status != 'pending' AND v_order.status != 'pending_payment' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Order status does not allow payment: ' || v_order.status);
  END IF;

  SELECT * INTO v_wallet
  FROM public.wallets
  WHERE user_id = v_order.buyer_id
  FOR UPDATE;
  IF v_wallet.id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'Wallet not found');
  END IF;
  IF v_wallet.balance < v_order.total_amount THEN
    RETURN jsonb_build_object(
      'success', false, 'error', 'Insufficient balance',
      'balance', v_wallet.balance, 'need', v_order.total_amount
    );
  END IF;

  SELECT value::NUMERIC INTO v_fee_rate
  FROM public.platform_config WHERE key = 'platform_fee_rate';
  v_fee_rate := COALESCE(v_fee_rate, 0.03);
  v_platform_fee := ROUND(v_order.total_amount * v_fee_rate, 2);
  v_seller_amount := v_order.total_amount - v_platform_fee;
  v_payment_no := 'PAY' || to_char(NOW(), 'YYYYMMDDHH24MISS')
    || lpad(floor(random() * 10000)::TEXT, 4, '0');

  UPDATE public.wallets
  SET balance = balance - v_order.total_amount,
      frozen_balance = frozen_balance + v_order.total_amount,
      total_expense = total_expense + v_order.total_amount,
      updated_at = NOW()
  WHERE id = v_wallet.id;

  UPDATE public.orders
  SET status = 'paid', payment_method = 'balance', payment_at = NOW(),
      payment_no = v_payment_no, platform_fee = v_platform_fee,
      seller_amount = v_seller_amount, updated_at = NOW()
  WHERE id = p_order_id;

  INSERT INTO public.payment_orders (
    payment_no, business_type, business_id, user_id,
    provider, amount, subject, status, paid_at
  ) VALUES (
    v_payment_no, 'order', p_order_id, v_order.buyer_id,
    'balance', v_order.total_amount,
    'Balance payment: ' || v_order.order_no, 'paid', NOW()
  );

  INSERT INTO public.escrow_records (
    order_id, buyer_id, seller_id, total_amount,
    platform_fee, seller_amount, payment_provider, status, frozen_at
  ) VALUES (
    p_order_id, v_order.buyer_id, v_order.seller_id, v_order.total_amount,
    v_platform_fee, v_seller_amount, 'balance', 'frozen', NOW()
  );

  INSERT INTO public.wallet_transactions (
    wallet_id, user_id, order_id, type, amount, balance_after, description
  ) VALUES (
    v_wallet.id, v_order.buyer_id, p_order_id, 'payment', v_order.total_amount,
    v_wallet.balance - v_order.total_amount,
    'Balance payment order: ' || v_order.order_no
  );

  INSERT INTO public.notifications(user_id, type, title, content, related_id)
  VALUES (
    v_order.seller_id, 'order_paid', 'Buyer payment received',
    'Order ' || v_order.order_no || ' is paid and funds are held in escrow',
    p_order_id
  );

  RETURN jsonb_build_object(
    'success', true, 'message', 'Payment successful',
    'payment_no', v_payment_no,
    'balance_after', v_wallet.balance - v_order.total_amount
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.pay_with_balance(UUID) TO PUBLIC;
COMMENT ON FUNCTION public.pay_with_balance(UUID) IS
  'Balance payment for an order; freezes buyer funds in escrow.';

COMMIT;
