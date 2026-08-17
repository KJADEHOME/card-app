-- CR-0110-AC: owner-bind live/watch RPCs, authenticate developer RPCs,
-- and close legacy administrative write entry points.

ALTER FUNCTION public.check_watch_alerts(uuid) RENAME TO check_watch_alerts_internal;
ALTER FUNCTION public.create_live_session(uuid,text,text,text,text,timestamptz,boolean) RENAME TO create_live_session_internal;
ALTER FUNCTION public.start_live_session(uuid,uuid) RENAME TO start_live_session_internal;
ALTER FUNCTION public.sync_card_to_live(uuid,uuid,uuid,numeric,numeric,numeric,text) RENAME TO sync_card_to_live_internal;
ALTER FUNCTION public.end_live_session(uuid,uuid,integer) RENAME TO end_live_session_internal;

DO $internal_acl$
DECLARE fn regprocedure;
BEGIN
  FOREACH fn IN ARRAY ARRAY[
    'public.check_watch_alerts_internal(uuid)'::regprocedure,
    'public.create_live_session_internal(uuid,text,text,text,text,timestamptz,boolean)'::regprocedure,
    'public.start_live_session_internal(uuid,uuid)'::regprocedure,
    'public.sync_card_to_live_internal(uuid,uuid,uuid,numeric,numeric,numeric,text)'::regprocedure,
    'public.end_live_session_internal(uuid,uuid,integer)'::regprocedure,
    'public.admin_publish_card(text,text,text,text,text[],text,text,text,text,text,numeric,numeric,integer,numeric,numeric)'::regprocedure,
    'public.dev_update_task_status(uuid,text)'::regprocedure
  ] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated',fn);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role',fn);
  END LOOP;
END $internal_acl$;

CREATE FUNCTION public.check_watch_alerts(p_user_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF auth.uid() IS NULL OR auth.uid()<>p_user_id THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
  RETURN public.check_watch_alerts_internal(p_user_id);
END $$;

CREATE FUNCTION public.create_live_session(
  p_host_id uuid,p_title text,p_platform text DEFAULT 'douyin',p_live_room_id text DEFAULT '',
  p_live_url text DEFAULT '',p_scheduled_at timestamptz DEFAULT NULL,p_auto_list_after_live boolean DEFAULT true)
RETURNS json LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF auth.uid() IS NULL OR auth.uid()<>p_host_id THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
  RETURN public.create_live_session_internal(p_host_id,p_title,p_platform,p_live_room_id,p_live_url,p_scheduled_at,p_auto_list_after_live);
END $$;

CREATE FUNCTION public.start_live_session(p_host_id uuid,p_session_id uuid)
RETURNS json LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF auth.uid() IS NULL OR auth.uid()<>p_host_id THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
  RETURN public.start_live_session_internal(p_host_id,p_session_id);
END $$;

CREATE FUNCTION public.sync_card_to_live(
  p_host_id uuid,p_session_id uuid,p_collection_id uuid,p_asking_price numeric,
  p_live_price numeric DEFAULT NULL,p_shipping_fee numeric DEFAULT 0,p_description text DEFAULT '')
RETURNS json LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF auth.uid() IS NULL OR auth.uid()<>p_host_id THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
  RETURN public.sync_card_to_live_internal(p_host_id,p_session_id,p_collection_id,p_asking_price,p_live_price,p_shipping_fee,p_description);
END $$;

CREATE FUNCTION public.end_live_session(p_host_id uuid,p_session_id uuid,p_viewer_count integer DEFAULT 0)
RETURNS json LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF auth.uid() IS NULL OR auth.uid()<>p_host_id THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
  RETURN public.end_live_session_internal(p_host_id,p_session_id,p_viewer_count);
END $$;

DO $wrapper_acl$
DECLARE fn regprocedure;
BEGIN
  FOREACH fn IN ARRAY ARRAY[
    'public.check_watch_alerts(uuid)'::regprocedure,
    'public.create_live_session(uuid,text,text,text,text,timestamptz,boolean)'::regprocedure,
    'public.start_live_session(uuid,uuid)'::regprocedure,
    'public.sync_card_to_live(uuid,uuid,uuid,numeric,numeric,numeric,text)'::regprocedure,
    'public.end_live_session(uuid,uuid,integer)'::regprocedure
  ] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon',fn);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated',fn);
  END LOOP;
END $wrapper_acl$;

DO $developer_acl$
DECLARE fn regprocedure;
BEGIN
  FOREACH fn IN ARRAY ARRAY[
    'public.dev_create_project(text,text,text,text,text,text,text)'::regprocedure,
    'public.dev_get_dashboard_stats()'::regprocedure,
    'public.dev_get_project_detail(uuid)'::regprocedure,
    'public.dev_import_ai_tasks(uuid,jsonb,uuid)'::regprocedure,
    'public.dev_is_team_admin(uuid)'::regprocedure,
    'public.dev_is_team_member(uuid)'::regprocedure
  ] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon',fn);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated, service_role',fn);
  END LOOP;
END $developer_acl$;
