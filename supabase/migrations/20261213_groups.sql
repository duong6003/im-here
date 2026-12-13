-- Company / Team Groups for imin (Friends tab -> Nhóm)
-- Includes Trưởng nhóm (owner), Phó nhóm (deputy), and member approval (pending/approved)
-- Run this in Supabase Dashboard -> SQL Editor

create table if not exists public.groups (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(trim(name)) between 1 and 60),
  invite_code text not null unique,
  work_start_hour int not null default 9 check (work_start_hour between 0 and 23),
  work_start_minute int not null default 0 check (work_start_minute between 0 and 59),
  work_end_hour int not null default 18 check (work_end_hour between 0 and 23),
  work_end_minute int not null default 0 check (work_end_minute between 0 and 59),
  created_by uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now()
);

alter table public.groups
  add column if not exists work_start_hour int not null default 9,
  add column if not exists work_start_minute int not null default 0,
  add column if not exists work_end_hour int not null default 18,
  add column if not exists work_end_minute int not null default 0;

create table if not exists public.group_members (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  role text not null default 'member' check (role in ('owner', 'deputy', 'member')),
  status text not null default 'pending' check (status in ('pending', 'approved')),
  joined_at timestamptz not null default now(),
  unique (group_id, user_id)
);

-- Safe migrations if table already existed from earlier version
alter table public.group_members
  add column if not exists status text not null default 'approved';

alter table public.group_members drop constraint if exists group_members_role_check;
alter table public.group_members
  add constraint group_members_role_check check (role in ('owner', 'deputy', 'member'));

alter table public.group_members drop constraint if exists group_members_status_check;
alter table public.group_members
  add constraint group_members_status_check check (status in ('pending', 'approved'));

create index if not exists idx_group_members_user on public.group_members(user_id);
create index if not exists idx_group_members_group on public.group_members(group_id);

alter table public.groups enable row level security;
alter table public.group_members enable row level security;

-- Helpers to check membership & manager roles without recursive RLS
create or replace function public.is_group_member(p_group_id uuid, p_user_id uuid)
returns boolean
language sql
security definer
stable
set search_path = public
as $$
  select exists (
    select 1 from public.group_members
    where group_id = p_group_id and user_id = p_user_id
  );
$$;

create or replace function public.is_approved_group_member(p_group_id uuid, p_user_id uuid)
returns boolean
language sql
security definer
stable
set search_path = public
as $$
  select exists (
    select 1 from public.group_members
    where group_id = p_group_id and user_id = p_user_id and status = 'approved'
  );
$$;

create or replace function public.is_group_manager(p_group_id uuid, p_user_id uuid)
returns boolean
language sql
security definer
stable
set search_path = public
as $$
  select exists (
    select 1 from public.group_members
    where group_id = p_group_id
      and user_id = p_user_id
      and status = 'approved'
      and role in ('owner', 'deputy')
  );
$$;

create or replace function public.is_group_owner(p_group_id uuid, p_user_id uuid)
returns boolean
language sql
security definer
stable
set search_path = public
as $$
  select exists (
    select 1 from public.group_members
    where group_id = p_group_id
      and user_id = p_user_id
      and status = 'approved'
      and role = 'owner'
  );
$$;

-- Groups policies
drop policy if exists "groups_select_member" on public.groups;
create policy "groups_select_member" on public.groups
  for select to authenticated
  using (created_by = auth.uid() or public.is_group_member(id, auth.uid()));

drop policy if exists "groups_insert_owner" on public.groups;
create policy "groups_insert_owner" on public.groups
  for insert to authenticated
  with check (created_by = auth.uid());

drop policy if exists "groups_delete_owner" on public.groups;
create policy "groups_delete_owner" on public.groups
  for delete to authenticated
  using (created_by = auth.uid());

drop policy if exists "groups_update_manager" on public.groups;
create policy "groups_update_manager" on public.groups
  for update to authenticated
  using (public.is_group_manager(id, auth.uid()))
  with check (public.is_group_manager(id, auth.uid()));

-- Group members policies
drop policy if exists "group_members_select_shared" on public.group_members;
create policy "group_members_select_shared" on public.group_members
  for select to authenticated
  using (user_id = auth.uid() or public.is_approved_group_member(group_id, auth.uid()));

drop policy if exists "group_members_insert_self" on public.group_members;
create policy "group_members_insert_self" on public.group_members
  for insert to authenticated
  with check (
    user_id = auth.uid()
    and (
      (role = 'member' and status = 'pending')
      or (
        role = 'owner'
        and status = 'approved'
        and exists (select 1 from public.groups g where g.id = group_id and g.created_by = auth.uid())
      )
    )
  );

drop policy if exists "group_members_update_manager" on public.group_members;
create policy "group_members_update_manager" on public.group_members
  for update to authenticated
  using (public.is_group_manager(group_id, auth.uid()))
  with check (
    public.is_group_owner(group_id, auth.uid())
    or (
      public.is_group_manager(group_id, auth.uid())
      and role = 'member'
    )
  );

drop policy if exists "group_members_delete_self_or_manager" on public.group_members;
drop policy if exists "group_members_delete_self" on public.group_members;
create policy "group_members_delete_self_or_manager" on public.group_members
  for delete to authenticated
  using (
    user_id = auth.uid()
    or (
      public.is_group_manager(group_id, auth.uid())
      and role <> 'owner'
    )
  );

-- Scope moments to a specific group when group_id is set (null = personal/friends only)
alter table public.moments
  add column if not exists group_id uuid references public.groups(id) on delete cascade;

create index if not exists idx_moments_group on public.moments(group_id);

drop policy if exists "moments_select_group_members" on public.moments;
create policy "moments_select_group_members" on public.moments
  for select to authenticated
  using (
    sender_id = auth.uid()
    or (
      moments.group_id is not null
      and public.is_approved_group_member(moments.group_id, auth.uid())
    )
  );

-- Join by invite code / share link -> creates a pending request for owner/deputy approval
create or replace function public.join_group_by_code(p_invite_code text)
returns public.groups
language plpgsql
security definer
set search_path = public
as $$
declare
  v_code text := upper(trim(coalesce(p_invite_code, '')));
  v_group public.groups;
begin
  if auth.uid() is null then
    raise exception 'Chưa đăng nhập.';
  end if;
  if v_code = '' then
    raise exception 'Mã nhóm không hợp lệ.';
  end if;

  select * into v_group
  from public.groups
  where upper(invite_code) = v_code
  limit 1;

  if not found then
    raise exception 'Không tìm thấy nhóm với mã %.', v_code;
  end if;

  insert into public.group_members (group_id, user_id, role, status)
  values (v_group.id, auth.uid(), 'member', 'pending')
  on conflict (group_id, user_id) do nothing;

  return v_group;
end;
$$;
