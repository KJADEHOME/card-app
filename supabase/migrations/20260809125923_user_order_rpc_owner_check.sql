-- CR-0110-AB: owner-bind user order/read RPCs and retire legacy transaction
-- entry points from the browser execution surface.

ALTER FUNCTION public.cancel_pre_order(uuid,uuid) RENAME TO cancel_pre_order_internal;
ALTER FUNCTION public.cancel_sealed_product_order(uuid,uuid,text) RENAME TO cancel_sealed_product_order_internal;
ALTER FUNCTION public.create_merchandise_order(uuid,uuid,integer,text,text,jsonb) RENAME TO create_merchandise_order_internal;
ALTER FUNCTION public.get_user_orders(uuid,text,text,text,integer,integer) RENAME TO get_user_orders_internal;
ALTER FUNCTION public.get_user_pre_orders(uuid) RENAME TO get_user_pre_orders_internal;
ALTER FUNCTION public.get_user_risk_status(uuid) RENAME TO get_user_risk_status_internal;

DO $internals$
DECLARE fn regprocedure;
BEGIN
  FOREACH fn IN ARRAY ARRAY[
    'public.cancel_pre_order_internal(uuid,uuid)'::regprocedure,
    'public.cancel_sealed_product_order_internal(uuid,uuid,text)'::regprocedure,
    'public.create_merchandise_order_internal(uuid,uuid,integer,text,text,jsonb)'::regprocedure,
    'public.get_user_orders_internal(uuid,text,text,text,integer,integer)'::regprocedure,
    'public.get_user_pre_orders_internal(uuid)'::regprocedure,
    'public.get_user_risk_status_internal(uuid)'::regprocedure,
    'public.purchase_consignment(uuid,uuid)'::regprocedure,
    'public.purchase_consignment_safe(uuid,uuid,text,text)'::regprocedure,
    'public.refresh_user_portfolio(uuid)'::regprocedure
  ] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated',fn);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role',fn);
  END LOOP;
END $internals$;

CREATE FUNCTION public.cancel_pre_order(p_user_id uuid,p_pre_order_id uuid)
RETURNS TABLE(success boolean,error text) LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF auth.uid() IS NULL OR auth.uid()<>p_user_id THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
  RETURN QUERY SELECT * FROM public.cancel_pre_order_internal(p_user_id,p_pre_order_id);
END $$;

CREATE FUNCTION public.cancel_sealed_product_order(p_order_id uuid,p_user_id uuid,p_reason text DEFAULT NULL)
RETURNS TABLE(success boolean,message text) LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF auth.uid() IS NULL OR auth.uid()<>p_user_id THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
  RETURN QUERY SELECT * FROM public.cancel_sealed_product_order_internal(p_order_id,p_user_id,p_reason);
END $$;

CREATE FUNCTION public.create_merchandise_order(
  p_user_id uuid,p_merchandise_id uuid,p_quantity integer DEFAULT 1,
  p_selected_color text DEFAULT NULL,p_selected_size text DEFAULT NULL,p_buyer_address jsonb DEFAULT NULL)
RETURNS TABLE(success boolean,order_id uuid,order_no text,total_amount numeric,message text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF auth.uid() IS NULL OR auth.uid()<>p_user_id THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
  RETURN QUERY SELECT * FROM public.create_merchandise_order_internal(p_user_id,p_merchandise_id,p_quantity,p_selected_color,p_selected_size,p_buyer_address);
END $$;

CREATE FUNCTION public.get_user_orders(
  p_user_id uuid,p_role text DEFAULT 'buyer',p_status text DEFAULT NULL,p_source text DEFAULT NULL,
  p_limit integer DEFAULT 50,p_offset integer DEFAULT 0)
RETURNS TABLE(id uuid,order_no text,buyer_id uuid,seller_id uuid,product_id uuid,consignment_id uuid,
  item_price numeric,shipping_fee numeric,platform_fee numeric,total_amount numeric,seller_earnings numeric,
  quantity integer,status text,order_source text,product_title text,product_image text,card_name text,
  card_image text,buyer_name text,seller_name text,created_at timestamptz,total_count bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF auth.uid() IS NULL OR auth.uid()<>p_user_id THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
  RETURN QUERY SELECT * FROM public.get_user_orders_internal(p_user_id,p_role,p_status,p_source,p_limit,p_offset);
END $$;

CREATE FUNCTION public.get_user_pre_orders(p_user_id uuid)
RETURNS TABLE(id uuid,order_no text,platform_card_id uuid,card_name text,card_image_url text,quantity integer,
  reserved_price numeric,total_amount numeric,status text,payment_status text,source text,expired_at timestamptz,created_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF auth.uid() IS NULL OR auth.uid()<>p_user_id THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
  RETURN QUERY SELECT * FROM public.get_user_pre_orders_internal(p_user_id);
END $$;

CREATE FUNCTION public.get_user_risk_status(p_user_id uuid)
RETURNS json LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF auth.uid() IS NULL OR auth.uid()<>p_user_id THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
  RETURN public.get_user_risk_status_internal(p_user_id);
END $$;

DO $wrappers$
DECLARE fn regprocedure;
BEGIN
  FOREACH fn IN ARRAY ARRAY[
    'public.cancel_pre_order(uuid,uuid)'::regprocedure,
    'public.cancel_sealed_product_order(uuid,uuid,text)'::regprocedure,
    'public.create_merchandise_order(uuid,uuid,integer,text,text,jsonb)'::regprocedure,
    'public.get_user_orders(uuid,text,text,text,integer,integer)'::regprocedure,
    'public.get_user_pre_orders(uuid)'::regprocedure,
    'public.get_user_risk_status(uuid)'::regprocedure
  ] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon',fn);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated',fn);
  END LOOP;
END $wrappers$;
