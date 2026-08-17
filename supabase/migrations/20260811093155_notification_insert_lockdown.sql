-- CR-0110-AH: prevent anonymous/authenticated notification spoofing.

DROP POLICY IF EXISTS notifications_insert_all ON public.notifications;
CREATE POLICY notifications_insert_admin
ON public.notifications FOR INSERT TO authenticated
WITH CHECK (public.is_platform_admin());

REVOKE INSERT ON TABLE public.notifications FROM anon;
