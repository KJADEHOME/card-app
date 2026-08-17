-- CR-0110-Z: close BOLA/IDOR paths in browser-facing SECURITY DEFINER RPCs.
-- Preserve the public signatures while moving privileged implementations to
-- service-only internal functions.

ALTER FUNCTION public.add_to_watchlist(uuid,text,text,text,numeric,numeric)
  RENAME TO add_to_watchlist_internal;
ALTER FUNCTION public.cancel_consignment(uuid,uuid)
  RENAME TO cancel_consignment_internal;
ALTER FUNCTION public.create_consignment_from_collection(uuid,uuid,numeric,numeric,text,text[])
  RENAME TO create_consignment_from_collection_internal;
ALTER FUNCTION public.create_pre_order(uuid,uuid,integer,text,text)
  RENAME TO create_pre_order_internal;
ALTER FUNCTION public.daily_signin(uuid)
  RENAME TO daily_signin_internal;
ALTER FUNCTION public.get_listable_collections(uuid)
  RENAME TO get_listable_collections_internal;
ALTER FUNCTION public.get_user_asset_change(uuid)
  RENAME TO get_user_asset_change_internal;
ALTER FUNCTION public.get_user_recommendations(uuid,integer)
  RENAME TO get_user_recommendations_internal;
ALTER FUNCTION public.sync_user_collections_prices(uuid)
  RENAME TO sync_user_collections_prices_internal;

REVOKE ALL ON FUNCTION public.add_to_watchlist_internal(uuid,text,text,text,numeric,numeric) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.cancel_consignment_internal(uuid,uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.create_consignment_from_collection_internal(uuid,uuid,numeric,numeric,text,text[]) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.create_pre_order_internal(uuid,uuid,integer,text,text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.daily_signin_internal(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.get_listable_collections_internal(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.get_user_asset_change_internal(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.get_user_recommendations_internal(uuid,integer) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.sync_user_collections_prices_internal(uuid) FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.add_to_watchlist_internal(uuid,text,text,text,numeric,numeric) TO service_role;
GRANT EXECUTE ON FUNCTION public.cancel_consignment_internal(uuid,uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.create_consignment_from_collection_internal(uuid,uuid,numeric,numeric,text,text[]) TO service_role;
GRANT EXECUTE ON FUNCTION public.create_pre_order_internal(uuid,uuid,integer,text,text) TO service_role;
GRANT EXECUTE ON FUNCTION public.daily_signin_internal(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.get_listable_collections_internal(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.get_user_asset_change_internal(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.get_user_recommendations_internal(uuid,integer) TO service_role;
GRANT EXECUTE ON FUNCTION public.sync_user_collections_prices_internal(uuid) TO service_role;

CREATE FUNCTION public.add_to_watchlist(
  p_user_id uuid, p_card_name text, p_series text DEFAULT '', p_rarity text DEFAULT 'N',
  p_target_price numeric DEFAULT NULL, p_notify_pct numeric DEFAULT 5.0
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF auth.uid() IS NULL OR auth.uid() <> p_user_id THEN
    RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501';
  END IF;
  RETURN public.add_to_watchlist_internal(p_user_id,p_card_name,p_series,p_rarity,p_target_price,p_notify_pct);
END;
$$;

CREATE FUNCTION public.cancel_consignment(p_user_id uuid, p_consignment_id uuid)
RETURNS json LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF auth.uid() IS NULL OR auth.uid() <> p_user_id THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501'; END IF;
  RETURN public.cancel_consignment_internal(p_user_id,p_consignment_id);
END;
$$;

CREATE FUNCTION public.create_consignment_from_collection(
  p_user_id uuid, p_collection_id uuid, p_asking_price numeric,
  p_shipping_fee numeric DEFAULT 0, p_description text DEFAULT '', p_tags text[] DEFAULT NULL
) RETURNS json LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF auth.uid() IS NULL OR auth.uid() <> p_user_id THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501'; END IF;
  RETURN public.create_consignment_from_collection_internal(p_user_id,p_collection_id,p_asking_price,p_shipping_fee,p_description,p_tags);
END;
$$;

CREATE FUNCTION public.create_pre_order(
  p_user_id uuid, p_platform_card_id uuid, p_quantity integer DEFAULT 1,
  p_notes text DEFAULT NULL, p_source text DEFAULT 'platform_store'
) RETURNS TABLE(success boolean, pre_order_id uuid, order_no text, reserved_price numeric,
  total_amount numeric, status text, error text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF auth.uid() IS NULL OR auth.uid() <> p_user_id THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501'; END IF;
  RETURN QUERY SELECT * FROM public.create_pre_order_internal(p_user_id,p_platform_card_id,p_quantity,p_notes,p_source);
END;
$$;

CREATE FUNCTION public.daily_signin(p_user_id uuid)
RETURNS json LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF auth.uid() IS NULL OR auth.uid() <> p_user_id THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501'; END IF;
  RETURN public.daily_signin_internal(p_user_id);
END;
$$;

CREATE FUNCTION public.get_listable_collections(p_user_id uuid)
RETURNS TABLE(collection_id uuid, card_name text, card_image text, series text, rarity text,
  card_category text, condition text, total_qty integer, available_qty integer, current_price numeric)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF auth.uid() IS NULL OR auth.uid() <> p_user_id THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501'; END IF;
  RETURN QUERY SELECT * FROM public.get_listable_collections_internal(p_user_id);
END;
$$;

CREATE FUNCTION public.get_user_asset_change(p_user_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF auth.uid() IS NULL OR auth.uid() <> p_user_id THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501'; END IF;
  RETURN public.get_user_asset_change_internal(p_user_id);
END;
$$;

CREATE FUNCTION public.get_user_recommendations(p_user_id uuid, p_limit integer DEFAULT 6)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF auth.uid() IS NULL OR auth.uid() <> p_user_id THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501'; END IF;
  RETURN public.get_user_recommendations_internal(p_user_id,p_limit);
END;
$$;

CREATE FUNCTION public.sync_user_collections_prices(p_user_id uuid)
RETURNS TABLE(cards_synced integer) LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF auth.uid() IS NULL OR auth.uid() <> p_user_id THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501'; END IF;
  RETURN QUERY SELECT * FROM public.sync_user_collections_prices_internal(p_user_id);
END;
$$;

REVOKE ALL ON FUNCTION public.add_to_watchlist(uuid,text,text,text,numeric,numeric) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.cancel_consignment(uuid,uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_consignment_from_collection(uuid,uuid,numeric,numeric,text,text[]) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_pre_order(uuid,uuid,integer,text,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.daily_signin(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_listable_collections(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_user_asset_change(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_user_recommendations(uuid,integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.sync_user_collections_prices(uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.add_to_watchlist(uuid,text,text,text,numeric,numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION public.cancel_consignment(uuid,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_consignment_from_collection(uuid,uuid,numeric,numeric,text,text[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_pre_order(uuid,uuid,integer,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.daily_signin(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_listable_collections(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_user_asset_change(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_user_recommendations(uuid,integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.sync_user_collections_prices(uuid) TO authenticated;
