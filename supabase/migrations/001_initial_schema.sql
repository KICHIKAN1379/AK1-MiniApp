-- 001_initial_schema.sql
-- Supabase/PostgreSQL foundation for the coach and member mini-apps.
-- Identity verification for Eitaa is intentionally NOT implemented here.
begin;

create schema if not exists app_private;
revoke all on schema app_private from public, anon;
grant usage on schema app_private to authenticated;

create table public.user_accounts (
  id uuid primary key references auth.users(id) on delete cascade,
  status text not null default 'active' check (status in ('active','suspended','closed')),
  display_name text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.external_identities (
  id uuid primary key default gen_random_uuid(),
  user_account_id uuid not null references public.user_accounts(id) on delete cascade,
  provider text not null,
  provider_user_id text not null,
  created_at timestamptz not null default now(),
  unique (provider, provider_user_id),
  unique (user_account_id, provider)
);

create table public.organizations (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 1 and 120),
  status text not null default 'active' check (status in ('active','suspended','archived')),
  created_at timestamptz not null default now()
);

create table public.organization_staff (
  organization_id uuid not null references public.organizations(id) on delete cascade,
  account_id uuid not null references public.user_accounts(id) on delete cascade,
  role text not null check (role in ('manager')),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  primary key (organization_id, account_id)
);

create table public.rings (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  name text not null check (length(trim(name)) between 1 and 120),
  status text not null default 'active' check (status in ('active','paused','archived')),
  created_at timestamptz not null default now(),
  unique (organization_id, name)
);

create table public.ring_staff (
  ring_id uuid not null references public.rings(id) on delete cascade,
  account_id uuid not null references public.user_accounts(id) on delete cascade,
  role text not null check (role in ('coach','ring_manager')),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  primary key (ring_id, account_id)
);

create table public.members (
  id uuid primary key default gen_random_uuid(),
  ring_id uuid not null references public.rings(id) on delete restrict,
  display_name text not null check (length(trim(display_name)) between 1 and 120),
  status text not null default 'active' check (status in ('active','paused','left')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (id, ring_id)
);

create table public.member_accounts (
  member_id uuid not null references public.members(id) on delete cascade,
  account_id uuid not null unique references public.user_accounts(id) on delete cascade,
  linked_at timestamptz not null default now(),
  primary key (member_id, account_id),
  unique (member_id)
);

create table public.sessions (
  id uuid primary key default gen_random_uuid(),
  ring_id uuid not null references public.rings(id) on delete restrict,
  title text not null check (length(trim(title)) between 1 and 160),
  starts_at timestamptz not null,
  ends_at timestamptz,
  status text not null default 'scheduled' check (status in ('scheduled','completed','cancelled')),
  created_by uuid not null references public.user_accounts(id),
  created_at timestamptz not null default now(),
  check (ends_at is null or ends_at >= starts_at)
);

create table public.attendance_records (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.sessions(id) on delete cascade,
  member_id uuid not null references public.members(id) on delete cascade,
  status text not null check (status in ('present','absent','late','excused')),
  recorded_by uuid not null references public.user_accounts(id),
  recorded_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (session_id, member_id)
);

create table public.missions (
  id uuid primary key default gen_random_uuid(),
  ring_id uuid not null references public.rings(id) on delete restrict,
  title text not null check (length(trim(title)) between 1 and 160),
  instructions text not null default '',
  status text not null default 'draft' check (status in ('draft','published','closed','archived')),
  starts_at timestamptz,
  ends_at timestamptz,
  created_by uuid not null references public.user_accounts(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (ends_at is null or starts_at is null or ends_at >= starts_at)
);

create table public.mission_assignments (
  id uuid primary key default gen_random_uuid(),
  mission_id uuid not null references public.missions(id) on delete cascade,
  member_id uuid not null references public.members(id) on delete cascade,
  assigned_by uuid not null references public.user_accounts(id),
  assigned_at timestamptz not null default now(),
  due_at timestamptz,
  status text not null default 'assigned' check (status in ('assigned','submitted','reviewed','cancelled')),
  unique (mission_id, member_id)
);

create table public.mission_submissions (
  id uuid primary key default gen_random_uuid(),
  assignment_id uuid not null unique references public.mission_assignments(id) on delete cascade,
  submitted_by uuid not null references public.user_accounts(id),
  response_text text not null default '',
  status text not null default 'submitted' check (status in ('submitted','approved','needs_revision','rejected')),
  coach_feedback text,
  reviewed_by uuid references public.user_accounts(id),
  submitted_at timestamptz not null default now(),
  reviewed_at timestamptz
);

create table public.points_ledger (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.members(id) on delete cascade,
  amount integer not null check (amount <> 0),
  reason text not null check (length(trim(reason)) between 1 and 240),
  reference_type text,
  reference_id uuid,
  recorded_by uuid not null references public.user_accounts(id),
  created_at timestamptz not null default now()
);

create table public.invitation_codes (
  id uuid primary key default gen_random_uuid(),
  ring_id uuid not null references public.rings(id) on delete cascade,
  member_id uuid references public.members(id) on delete cascade,
  token_hash text not null unique,
  issued_by uuid not null references public.user_accounts(id),
  expires_at timestamptz not null,
  consumed_at timestamptz,
  revoked_at timestamptz,
  created_at timestamptz not null default now(),
  check (expires_at > created_at)
);

create table public.audit_events (
  id bigint generated always as identity primary key,
  actor_account_id uuid references public.user_accounts(id) on delete set null,
  event_type text not null check (length(trim(event_type)) between 1 and 120),
  target_type text not null check (length(trim(target_type)) between 1 and 80),
  target_id uuid,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index members_ring_status_idx on public.members(ring_id, status);
create index sessions_ring_starts_idx on public.sessions(ring_id, starts_at desc);
create index attendance_member_idx on public.attendance_records(member_id, recorded_at desc);
create index missions_ring_status_idx on public.missions(ring_id, status);
create index assignments_member_status_idx on public.mission_assignments(member_id, status);
create index submissions_status_idx on public.mission_submissions(status, submitted_at desc);
create index points_member_created_idx on public.points_ledger(member_id, created_at desc);
create index invitations_ring_expiry_idx on public.invitation_codes(ring_id, expires_at);

-- Security-definer helpers avoid recursive RLS policy evaluation. They expose
-- only boolean authorization decisions and always derive identity from auth.uid().
create or replace function app_private.is_active_account()
returns boolean
language sql stable security definer
set search_path = pg_catalog
as $$
  select exists (
    select 1 from public.user_accounts ua
    where ua.id = auth.uid() and ua.status = 'active'
  );
$$;

create or replace function app_private.is_org_manager(p_organization_id uuid)
returns boolean
language sql stable security definer
set search_path = pg_catalog
as $$
  select app_private.is_active_account() and exists (
    select 1 from public.organization_staff os
    where os.organization_id = p_organization_id
      and os.account_id = auth.uid()
      and os.role = 'manager'
      and os.active
  );
$$;

create or replace function app_private.can_access_ring(p_ring_id uuid)
returns boolean
language sql stable security definer
set search_path = pg_catalog
as $$
  select app_private.is_active_account() and (exists (
    select 1 from public.ring_staff rs
    where rs.ring_id = p_ring_id
      and rs.account_id = auth.uid()
      and rs.active
  ) or exists (
    select 1 from public.rings r
    where r.id = p_ring_id
      and app_private.is_org_manager(r.organization_id)
  ));
$$;

create or replace function app_private.can_manage_ring(p_ring_id uuid)
returns boolean
language sql stable security definer
set search_path = pg_catalog
as $$
  select app_private.is_active_account() and (exists (
    select 1 from public.ring_staff rs
    where rs.ring_id = p_ring_id
      and rs.account_id = auth.uid()
      and rs.active
      and rs.role in ('coach','ring_manager')
  ) or exists (
    select 1 from public.rings r
    where r.id = p_ring_id
      and app_private.is_org_manager(r.organization_id)
  ));
$$;

create or replace function app_private.is_member_account(p_member_id uuid)
returns boolean
language sql stable security definer
set search_path = pg_catalog
as $$
  select app_private.is_active_account() and exists (
    select 1 from public.member_accounts ma
    where ma.member_id = p_member_id
      and ma.account_id = auth.uid()
  );
$$;

create or replace function app_private.can_view_member(p_member_id uuid)
returns boolean
language sql stable security definer
set search_path = pg_catalog
as $$
  select app_private.is_member_account(p_member_id) or exists (
    select 1 from public.members m
    where m.id = p_member_id
      and app_private.can_access_ring(m.ring_id)
  );
$$;

create or replace function app_private.can_manage_member(p_member_id uuid)
returns boolean
language sql stable security definer
set search_path = pg_catalog
as $$
  select exists (
    select 1 from public.members m
    where m.id = p_member_id
      and app_private.can_manage_ring(m.ring_id)
  );
$$;

create or replace function app_private.can_view_session(p_session_id uuid)
returns boolean
language sql stable security definer
set search_path = pg_catalog
as $$
  select exists (
    select 1 from public.sessions s
    where s.id = p_session_id
      and (
        app_private.can_access_ring(s.ring_id)
        or exists (
          select 1 from public.members m
          join public.member_accounts ma on ma.member_id = m.id
          where m.ring_id = s.ring_id and ma.account_id = auth.uid()
        )
      )
  );
$$;

create or replace function app_private.can_view_mission(p_mission_id uuid)
returns boolean
language sql stable security definer
set search_path = pg_catalog
as $$
  select exists (
    select 1 from public.missions mi
    where mi.id = p_mission_id
      and (
        app_private.can_access_ring(mi.ring_id)
        or exists (
          select 1 from public.mission_assignments a
          join public.members m on m.id = a.member_id
          join public.member_accounts ma on ma.member_id = m.id
          where a.mission_id = mi.id and ma.account_id = auth.uid()
        )
      )
  );
$$;

create or replace function app_private.can_view_assignment(p_assignment_id uuid)
returns boolean
language sql stable security definer
set search_path = pg_catalog
as $$
  select exists (
    select 1 from public.mission_assignments a
    join public.missions mi on mi.id = a.mission_id
    where a.id = p_assignment_id
      and (
        app_private.can_manage_ring(mi.ring_id)
        or app_private.is_member_account(a.member_id)
      )
  );
$$;

revoke all on all functions in schema app_private from public, anon;
grant execute on all functions in schema app_private to authenticated;

-- RLS is enabled on every table. Sensitive linkage, invitation and audit
-- tables have no client-facing policies and are server/service-role only.
alter table public.user_accounts enable row level security;
alter table public.external_identities enable row level security;
alter table public.organizations enable row level security;
alter table public.organization_staff enable row level security;
alter table public.rings enable row level security;
alter table public.ring_staff enable row level security;
alter table public.members enable row level security;
alter table public.member_accounts enable row level security;
alter table public.sessions enable row level security;
alter table public.attendance_records enable row level security;
alter table public.missions enable row level security;
alter table public.mission_assignments enable row level security;
alter table public.mission_submissions enable row level security;
alter table public.points_ledger enable row level security;
alter table public.invitation_codes enable row level security;
alter table public.audit_events enable row level security;

revoke all on all tables in schema public from anon, authenticated;
grant select on public.user_accounts to authenticated;
grant select on public.organizations, public.rings, public.ring_staff, public.members,
  public.sessions, public.attendance_records, public.missions,
  public.mission_assignments, public.mission_submissions, public.points_ledger
  to authenticated;
grant update (display_name) on public.user_accounts to authenticated;
grant insert on public.members, public.sessions, public.attendance_records,
  public.missions, public.mission_assignments to authenticated;
grant update (display_name, status) on public.members to authenticated;
grant update (title, starts_at, ends_at, status) on public.sessions to authenticated;
grant update (status) on public.attendance_records to authenticated;
grant update (title, instructions, starts_at, ends_at, status) on public.missions to authenticated;
grant update (due_at, status) on public.mission_assignments to authenticated;
grant insert (assignment_id, submitted_by, response_text) on public.mission_submissions to authenticated;
grant update (status, coach_feedback, reviewed_by, reviewed_at) on public.mission_submissions to authenticated;
grant insert on public.points_ledger to authenticated;

create policy user_accounts_read_self on public.user_accounts
for select to authenticated using (id = auth.uid() and status = 'active');

create policy user_accounts_update_self on public.user_accounts
for update to authenticated using (id = auth.uid() and status = 'active')
with check (id = auth.uid() and status = 'active');

create policy organizations_read_assigned on public.organizations
for select to authenticated using (
  app_private.is_org_manager(id)
  or exists (
    select 1 from public.rings r
    where r.organization_id = organizations.id
      and app_private.can_access_ring(r.id)
  )
);

create policy rings_read_assigned on public.rings
for select to authenticated using (app_private.can_access_ring(id));

create policy ring_staff_read_scope on public.ring_staff
for select to authenticated using (
  account_id = auth.uid()
  or app_private.can_manage_ring(ring_id)
);

create policy members_read_scope on public.members
for select to authenticated using (app_private.can_view_member(id));

create policy members_insert_coach on public.members
for insert to authenticated with check (app_private.can_manage_ring(ring_id));

create policy members_update_coach on public.members
for update to authenticated using (app_private.can_manage_ring(ring_id))
with check (app_private.can_manage_ring(ring_id));

create policy sessions_read_scope on public.sessions
for select to authenticated using (app_private.can_access_ring(ring_id)
  or exists (
    select 1 from public.members m
    join public.member_accounts ma on ma.member_id = m.id
    where m.ring_id = sessions.ring_id and ma.account_id = auth.uid()
  ));

create policy sessions_insert_coach on public.sessions
for insert to authenticated with check (
  created_by = auth.uid() and app_private.can_manage_ring(ring_id)
);

create policy sessions_update_coach on public.sessions
for update to authenticated using (app_private.can_manage_ring(ring_id))
with check (app_private.can_manage_ring(ring_id));

create policy attendance_read_scope on public.attendance_records
for select to authenticated using (
  app_private.is_member_account(member_id)
  or exists (
    select 1 from public.sessions s
    where s.id = session_id and app_private.can_access_ring(s.ring_id)
  )
);

create policy attendance_insert_coach on public.attendance_records
for insert to authenticated with check (
  recorded_by = auth.uid()
  and app_private.can_manage_member(member_id)
  and exists (
    select 1 from public.sessions s
    join public.members m on m.ring_id = s.ring_id
    where s.id = session_id and m.id = member_id
  )
);

create policy attendance_update_coach on public.attendance_records
for update to authenticated using (app_private.can_manage_member(member_id))
with check (
  app_private.can_manage_member(member_id)
  and exists (
    select 1 from public.sessions s
    join public.members m on m.ring_id = s.ring_id
    where s.id = session_id and m.id = member_id
  )
);

create policy missions_read_scope on public.missions
for select to authenticated using (
  app_private.can_access_ring(ring_id)
  or app_private.can_view_mission(id)
);

create policy missions_insert_coach on public.missions
for insert to authenticated with check (
  created_by = auth.uid() and app_private.can_manage_ring(ring_id)
);

create policy missions_update_coach on public.missions
for update to authenticated using (app_private.can_manage_ring(ring_id))
with check (app_private.can_manage_ring(ring_id));

create policy assignments_read_scope on public.mission_assignments
for select to authenticated using (app_private.can_view_assignment(id));

create policy assignments_insert_coach on public.mission_assignments
for insert to authenticated with check (
  assigned_by = auth.uid()
  and exists (
    select 1 from public.missions mi
    join public.members m on m.ring_id = mi.ring_id
    where mi.id = mission_id and m.id = member_id
      and app_private.can_manage_ring(mi.ring_id)
  )
);

create policy assignments_update_coach on public.mission_assignments
for update to authenticated using (
  exists (
    select 1 from public.missions mi
    where mi.id = mission_id and app_private.can_manage_ring(mi.ring_id)
  )
) with check (
  exists (
    select 1 from public.missions mi
    where mi.id = mission_id and app_private.can_manage_ring(mi.ring_id)
  )
);

create policy submissions_read_scope on public.mission_submissions
for select to authenticated using (
  app_private.can_view_assignment(assignment_id)
);

create policy submissions_insert_member on public.mission_submissions
for insert to authenticated with check (
  submitted_by = auth.uid()
  and exists (
    select 1 from public.mission_assignments a
    where a.id = assignment_id
      and app_private.is_member_account(a.member_id)
      and a.status in ('assigned','submitted')
  )
);

create policy submissions_update_coach on public.mission_submissions
for update to authenticated using (
  exists (
    select 1 from public.mission_assignments a
    join public.missions mi on mi.id = a.mission_id
    where a.id = assignment_id and app_private.can_manage_ring(mi.ring_id)
  )
) with check (
  reviewed_by = auth.uid()
  and exists (
    select 1 from public.mission_assignments a
    join public.missions mi on mi.id = a.mission_id
    where a.id = assignment_id and app_private.can_manage_ring(mi.ring_id)
  )
);

create policy points_read_scope on public.points_ledger
for select to authenticated using (app_private.can_view_member(member_id));

create policy points_insert_coach on public.points_ledger
for insert to authenticated with check (
  recorded_by = auth.uid() and app_private.can_manage_member(member_id)
);

-- No UPDATE/DELETE policies for the ledger. No client policies at all for
-- external_identities, organization_staff, member_accounts, invitation_codes,
-- or audit_events. These are provisioned/modified only by trusted backend code.

commit;
