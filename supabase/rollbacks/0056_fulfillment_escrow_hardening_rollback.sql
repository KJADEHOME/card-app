-- Roll back TASK-CR-0104-S to repository 0018/0035 behavior.
-- Existing order, escrow, wallet and commission data is preserved.

BEGIN;

CREATE OR REPLACE FUNCTION public.seller_ship_order(p_order_id UUID, p_tracking_no TEXT, p_shipping_carrier TEXT DEFAULT NULL)
RETURNS JSONB LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_order public.orders%ROWTYPE;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id;
  IF v_order.id IS NULL THEN RETURN jsonb_build_object('success', false, 'error', 'Order not found'); END IF;
  IF v_order.seller_id != auth.uid() THEN RETURN jsonb_build_object('success', false, 'error', 'Not authorized'); END IF;
  IF v_order.status != 'paid' THEN RETURN jsonb_build_object('success', false, 'error', 'Order status does not allow shipment: ' || v_order.status); END IF;
  UPDATE public.orders SET status='shipped', tracking_no=p_tracking_no,
    shipping_carrier=p_shipping_carrier, shipped_at=NOW(), updated_at=NOW()
  WHERE id=p_order_id;
  INSERT INTO public.notifications(user_id,type,title,content,related_id)
  VALUES(v_order.buyer_id,'order_shipped','Order shipped','Order '||v_order.order_no||' shipped: '||p_tracking_no,p_order_id);
  RETURN jsonb_build_object('success',true,'tracking_no',p_tracking_no);
END; $$;

CREATE OR REPLACE FUNCTION public.escrow_release_to_seller(p_order_id UUID)
RETURNS JSONB LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_order public.orders%ROWTYPE; v_escrow public.escrow_records%ROWTYPE; v_seller_wallet public.wallets%ROWTYPE;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id=p_order_id;
  IF v_order.id IS NULL THEN RETURN jsonb_build_object('success',false,'error','Order not found'); END IF;
  IF v_order.buyer_id != auth.uid() THEN RETURN jsonb_build_object('success',false,'error','Only buyer may confirm'); END IF;
  IF v_order.status NOT IN ('shipped','delivered') THEN RETURN jsonb_build_object('success',false,'error','Order status does not allow confirmation: '||v_order.status); END IF;
  SELECT * INTO v_escrow FROM public.escrow_records WHERE order_id=p_order_id FOR UPDATE;
  IF v_escrow.id IS NULL THEN RETURN jsonb_build_object('success',false,'error','Escrow not found'); END IF;
  IF v_escrow.status!='frozen' THEN RETURN jsonb_build_object('success',false,'error','Escrow already processed: '||v_escrow.status); END IF;
  IF v_escrow.payment_provider='balance' THEN
    UPDATE public.wallets SET frozen_balance=frozen_balance-v_escrow.total_amount,updated_at=NOW() WHERE user_id=v_escrow.buyer_id;
  END IF;
  SELECT * INTO v_seller_wallet FROM public.wallets WHERE user_id=v_escrow.seller_id;
  IF v_seller_wallet.id IS NULL THEN
    INSERT INTO public.wallets(user_id,balance,total_income) VALUES(v_escrow.seller_id,v_escrow.seller_amount,v_escrow.seller_amount);
  ELSE
    UPDATE public.wallets SET balance=balance+v_escrow.seller_amount,total_income=total_income+v_escrow.seller_amount,updated_at=NOW() WHERE user_id=v_escrow.seller_id;
  END IF;
  INSERT INTO public.wallet_transactions(wallet_id,user_id,order_id,type,amount,balance_after,description)
  SELECT w.id,v_escrow.seller_id,p_order_id,'sale',v_escrow.seller_amount,w.balance,'Order income: '||v_order.order_no
  FROM public.wallets w WHERE w.user_id=v_escrow.seller_id;
  UPDATE public.escrow_records SET status='released',released_at=NOW() WHERE id=v_escrow.id;
  UPDATE public.orders SET status='completed',completed_at=NOW(),updated_at=NOW() WHERE id=p_order_id;
  RETURN jsonb_build_object('success',true,'seller_amount',v_escrow.seller_amount);
END; $$;

CREATE OR REPLACE FUNCTION public.escrow_refund_to_buyer(p_order_id UUID,p_reason TEXT DEFAULT NULL)
RETURNS JSONB LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_order public.orders%ROWTYPE; v_escrow public.escrow_records%ROWTYPE; v_buyer_wallet public.wallets%ROWTYPE;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id=p_order_id;
  IF v_order.id IS NULL THEN RETURN jsonb_build_object('success',false,'error','Order not found'); END IF;
  IF auth.uid() IS NOT NULL AND auth.uid()!=v_order.buyer_id AND auth.uid()!=v_order.seller_id THEN
    RETURN jsonb_build_object('success',false,'error','Not authorized');
  END IF;
  SELECT * INTO v_escrow FROM public.escrow_records WHERE order_id=p_order_id FOR UPDATE;
  IF v_escrow.id IS NULL THEN RETURN jsonb_build_object('success',false,'error','Escrow not found'); END IF;
  IF v_escrow.status!='frozen' THEN RETURN jsonb_build_object('success',false,'error','Escrow already processed: '||v_escrow.status); END IF;
  IF v_escrow.payment_provider='balance' THEN
    UPDATE public.wallets SET frozen_balance=frozen_balance-v_escrow.total_amount,
      balance=balance+v_escrow.total_amount,updated_at=NOW() WHERE user_id=v_escrow.buyer_id;
  ELSE
    SELECT * INTO v_buyer_wallet FROM public.wallets WHERE user_id=v_escrow.buyer_id;
    IF v_buyer_wallet.id IS NULL THEN
      INSERT INTO public.wallets(user_id,balance,total_income) VALUES(v_escrow.buyer_id,v_escrow.total_amount,v_escrow.total_amount);
    ELSE
      UPDATE public.wallets SET balance=balance+v_escrow.total_amount,
        total_income=total_income+v_escrow.total_amount,updated_at=NOW() WHERE user_id=v_escrow.buyer_id;
    END IF;
  END IF;
  INSERT INTO public.wallet_transactions(wallet_id,user_id,order_id,type,amount,balance_after,description)
  SELECT w.id,v_escrow.buyer_id,p_order_id,'refund',v_escrow.total_amount,w.balance,'Order refund: '||v_order.order_no
  FROM public.wallets w WHERE w.user_id=v_escrow.buyer_id;
  UPDATE public.escrow_records SET status='refunded',refunded_at=NOW() WHERE id=v_escrow.id;
  UPDATE public.payment_orders SET status='refunded' WHERE id=v_escrow.payment_order_id;
  UPDATE public.orders SET status='refunded',updated_at=NOW() WHERE id=p_order_id;
  RETURN jsonb_build_object('success',true,'refund_amount',v_escrow.total_amount);
END; $$;

CREATE OR REPLACE FUNCTION public.escrow_auto_confirm()
RETURNS JSONB LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_days INTEGER; v_count INTEGER:=0; v_record RECORD;
BEGIN
  SELECT value::INTEGER INTO v_days FROM public.platform_config WHERE key='auto_confirm_days';
  v_days:=COALESCE(v_days,7);
  FOR v_record IN
    SELECT e.*,o.order_no,o.shipped_at FROM public.escrow_records e
    JOIN public.orders o ON o.id=e.order_id
    WHERE e.status='frozen' AND o.status='shipped' AND o.shipped_at IS NOT NULL
      AND o.shipped_at<NOW()-(v_days||' days')::INTERVAL
  LOOP
    UPDATE public.wallets SET frozen_balance=GREATEST(frozen_balance-v_record.total_amount,0),updated_at=NOW()
    WHERE user_id=v_record.buyer_id AND v_record.payment_provider='balance';
    UPDATE public.wallets SET balance=balance+v_record.seller_amount,
      total_income=total_income+v_record.seller_amount,updated_at=NOW() WHERE user_id=v_record.seller_id;
    INSERT INTO public.wallet_transactions(wallet_id,user_id,order_id,type,amount,balance_after,description)
    SELECT w.id,v_record.seller_id,v_record.order_id,'sale',v_record.seller_amount,w.balance,
      'Auto-confirm income: '||v_record.order_no FROM public.wallets w WHERE w.user_id=v_record.seller_id;
    UPDATE public.escrow_records SET status='released',released_at=NOW(),auto_confirmed=TRUE WHERE id=v_record.id;
    UPDATE public.orders SET status='completed',completed_at=NOW(),updated_at=NOW() WHERE id=v_record.order_id;
    v_count:=v_count+1;
  END LOOP;
  RETURN jsonb_build_object('success',true,'auto_confirmed_count',v_count);
END; $$;

GRANT EXECUTE ON FUNCTION public.seller_ship_order(UUID,TEXT,TEXT) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.escrow_release_to_seller(UUID) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.escrow_refund_to_buyer(UUID,TEXT) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.escrow_auto_confirm() TO PUBLIC;

COMMIT;
