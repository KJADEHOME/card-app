-- CR-0110-AG: restore read compatibility without reopening consignment writes.

GRANT SELECT ON TABLE public.consignments TO anon, authenticated;

DROP POLICY IF EXISTS consignments_owner_select ON public.consignments;
CREATE POLICY consignments_owner_select
ON public.consignments FOR SELECT TO authenticated
USING ((SELECT auth.uid()) = seller_id);
