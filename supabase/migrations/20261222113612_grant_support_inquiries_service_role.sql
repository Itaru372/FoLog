grant select, insert, update, delete on table public.support_inquiries to service_role;
notify pgrst, 'reload schema';
