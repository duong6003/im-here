-- Add avatar_url to profiles for user avatars
-- Run this in Supabase Dashboard -> SQL Editor

alter table public.profiles
  add column if not exists avatar_url text;

-- Allow authenticated users to update their own profile (display_name, avatar_url)
drop policy if exists "profiles_update_self" on public.profiles;
create policy "profiles_update_self" on public.profiles
  for update to authenticated
  using (id = auth.uid())
  with check (id = auth.uid());
