-- הקשחת הרשאות: רק המנהל המחובר (Supabase Auth) רואה ועורך נתונים.
-- אורחים יכולים רק: לשלוח אישור הגעה, לקרוא את תוכן האתר ואת הגלריה.

create or replace function public.is_admin() returns boolean
language sql stable as $$
  select coalesce(auth.jwt() ->> 'email', '') = 'admin@sahar-gali-wedding.app'
$$;

create table if not exists public.gallery_images (
  id uuid primary key default gen_random_uuid(),
  caption text,
  storage_path text not null,
  mime_type text,
  sort_order int default 0,
  created_at timestamptz default now()
);

do $$
declare t text; pol record;
begin
  foreach t in array array['guests','rooms','expenses','tasks','files','content','suppliers','gallery_images','budget_settings','budget'] loop
    if to_regclass('public.'||t) is null then continue; end if;
    execute format('alter table public.%I enable row level security', t);
    for pol in select policyname from pg_policies where schemaname='public' and tablename=t loop
      execute format('drop policy %I on public.%I', pol.policyname, t);
    end loop;
    execute format('create policy admin_all on public.%I for all to authenticated using (public.is_admin()) with check (public.is_admin())', t);
  end loop;
end $$;

-- אישור הגעה מהאתר: הוספה בלבד, בלי אפשרות לקרוא את רשימת האורחים
create policy rsvp_insert on public.guests for insert to anon, authenticated
  with check (status = 'מגיע' and room_id is null);

-- תוכן האתר והגלריה: קריאה בלבד לכולם
create policy public_read on public.content for select to anon, authenticated using (true);
create policy public_read on public.gallery_images for select to anon, authenticated using (true);

-- Storage: התיקייה פרטית; תמונות הגלריה לקריאה לכולם, כל השאר למנהל בלבד
update storage.buckets set public = false where id = 'wedding-files';
do $$
declare pol record;
begin
  for pol in select policyname from pg_policies where schemaname='storage' and tablename='objects' loop
    execute format('drop policy %I on storage.objects', pol.policyname);
  end loop;
end $$;
create policy "wedding_gallery_public_read" on storage.objects for select to anon, authenticated
  using (bucket_id = 'wedding-files' and name like 'gallery/%');
create policy "wedding_files_admin_all" on storage.objects for all to authenticated
  using (bucket_id = 'wedding-files' and public.is_admin())
  with check (bucket_id = 'wedding-files' and public.is_admin());

notify pgrst, 'reload schema';
