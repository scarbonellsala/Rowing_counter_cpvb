-- =====================================================================
-- Inscripcions als entrenaments · Club Patí Vela Barcelona (rem)
-- © 2026 SílviaCS. Tots els drets reservats.
--
-- Enganxa tot aquest fitxer a Supabase > SQL Editor > New query > Run.
-- Es pot tornar a executar: no esborra cap dada.
-- =====================================================================

-- ---------- Taules ----------------------------------------------------

-- Regles del club (una sola fila). L'administradora les canvia des de l'app.
create table if not exists public.settings (
  id                     int primary key default 1 check (id = 1),
  cancel_deadline_hours  int     not null default 12,   -- baixa sense falta fins a X hores abans
  strike_limit           int     not null default 3,    -- faltes que activen la penalització
  strike_window_days     int     not null default 30,   -- es compten les faltes d'aquests dies
  penalty_enabled        boolean not null default false -- penalització activa o no
);
insert into public.settings default values on conflict (id) do nothing;

-- Una fila per persona. role: pending (esperant aprovació), member (remer/a),
-- cox (timoner/a o entrenador/a: passa llista), admin (ho controla tot).
create table if not exists public.profiles (
  id         uuid primary key references auth.users on delete cascade,
  full_name  text not null,
  role       text not null default 'pending'
             check (role in ('pending', 'member', 'cox', 'admin')),
  created_at timestamptz not null default now()
);

-- Sortides / entrenaments.
create table if not exists public.sessions (
  id         bigint generated always as identity primary key,
  starts_at  timestamptz not null,
  title      text not null default 'Entrenament',
  capacity   int  not null check (capacity > 0),
  notes      text,
  cancelled  boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists sessions_starts_at on public.sessions (starts_at);

-- Inscripcions: una fila per persona i sortida, independent de les altres.
create table if not exists public.signups (
  id           bigint generated always as identity primary key,
  session_id   bigint not null references public.sessions on delete cascade,
  user_id      uuid   not null references public.profiles on delete cascade,
  signed_at    timestamptz not null default now(),
  penalized    boolean not null default false, -- s'ha apuntat amb penalització: va al final
  walk_in      boolean not null default false, -- no s'havia apuntat però ha vingut
  cancelled_at timestamptz,                    -- data de la baixa (null = apuntat/da)
  late_cancel  boolean not null default false, -- baixa massa tard tenint plaça: compta com a falta
  attendance   text check (attendance in ('present', 'no_show')),
  unique (session_id, user_id)
);

-- ---------- Funcions d'ajuda -----------------------------------------

create or replace function public.my_role() returns text
language sql stable security definer set search_path = public as $$
  select role from public.profiles where id = auth.uid()
$$;

create or replace function public.is_member() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.my_role() in ('member', 'cox', 'admin'), false)
$$;

create or replace function public.is_staff() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.my_role() in ('cox', 'admin'), false)
$$;

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.my_role() = 'admin', false)
$$;

-- Faltes recents d'una persona: no presentat/da o baixa tardana.
create or replace function public.strikes(p_user uuid) returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int
  from public.signups g
  join public.sessions s on s.id = g.session_id
  cross join public.settings st
  where g.user_id = p_user
    and not s.cancelled
    and s.starts_at <= now()
    and s.starts_at > now() - make_interval(days => st.strike_window_days)
    and (g.attendance = 'no_show' or g.late_cancel)
$$;

-- ---------- Llista ordenada de cada sortida --------------------------
-- pos <= capacity: té plaça. pos > capacity: llista d'espera.
-- Ordre: primer els apuntats normals, després els penalitzats, i al final
-- els que s'han afegit al moll; dins de cada grup, per ordre d'inscripció.
create or replace view public.roster with (security_invoker = true) as
select g.id, g.session_id, g.user_id, p.full_name, g.signed_at,
       g.penalized, g.walk_in, g.attendance,
       row_number() over (partition by g.session_id
                          order by g.walk_in, g.penalized, g.signed_at, g.id)::int as pos
from public.signups g
join public.profiles p on p.id = g.user_id
where g.cancelled_at is null;

-- ---------- Accions (només es pot escriure a través d'aquestes) -------

-- Apuntar-se a una sortida.
create or replace function public.sign_up(p_session bigint) returns text
language plpgsql security definer set search_path = public as $$
declare
  s  public.sessions;
  st public.settings;
  pen boolean;
begin
  if not public.is_member() then raise exception 'Encara no tens accés. Espera que t''aprovin.'; end if;
  select * into s from public.sessions where id = p_session;
  if not found or s.cancelled then raise exception 'Aquesta sortida no existeix o està anul·lada.'; end if;
  if s.starts_at <= now() then raise exception 'Aquesta sortida ja ha començat.'; end if;
  select * into st from public.settings where id = 1;
  pen := st.penalty_enabled and public.strikes(auth.uid()) >= st.strike_limit;

  insert into public.signups (session_id, user_id, penalized)
  values (p_session, auth.uid(), pen)
  on conflict (session_id, user_id) do update
    set signed_at = now(), penalized = excluded.penalized, walk_in = false,
        cancelled_at = null, late_cancel = false, attendance = null
    where public.signups.cancelled_at is not null;   -- si ja hi era, no canvia res
  return case when pen then 'penalized' else 'ok' end;
end $$;

-- Donar-se de baixa d'una sortida (només d'aquesta).
create or replace function public.cancel_signup(p_session bigint) returns text
language plpgsql security definer set search_path = public as $$
declare
  s  public.sessions;
  st public.settings;
  r  public.roster;
  late boolean;
begin
  select * into s from public.sessions where id = p_session;
  if not found then raise exception 'Aquesta sortida no existeix.'; end if;
  if s.starts_at <= now() then raise exception 'La sortida ja ha començat: avisa la timonera.'; end if;
  select * into r from public.roster where session_id = p_session and user_id = auth.uid();
  if not found then return 'not_signed'; end if;
  select * into st from public.settings where id = 1;
  -- Només és falta si tenies plaça i avises massa tard.
  late := r.pos <= s.capacity and not s.cancelled
          and s.starts_at - now() < make_interval(hours => st.cancel_deadline_hours);
  update public.signups set cancelled_at = now(), late_cancel = late
  where session_id = p_session and user_id = auth.uid();
  return case when late then 'late' else 'ok' end;
end $$;

-- Passar llista (timoner/a, entrenador/a o administradora).
-- p_value: 'present', 'no_show' o null per esborrar. Si la persona no
-- s'havia apuntat i ha vingut, s'afegeix com a "walk_in".
create or replace function public.set_attendance(p_session bigint, p_user uuid, p_value text)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_staff() then raise exception 'Només timoners i administradores poden passar llista.'; end if;
  if p_value is not null and p_value not in ('present', 'no_show') then raise exception 'Valor no vàlid'; end if;
  if not exists (select 1 from public.signups where session_id = p_session and user_id = p_user) then
    if p_value is distinct from 'present' then return; end if;  -- només s'afegeix qui ha vingut
  end if;
  insert into public.signups (session_id, user_id, walk_in, attendance)
  values (p_session, p_user, true, p_value)
  on conflict (session_id, user_id) do update
    set attendance = excluded.attendance,
        cancelled_at = case when excluded.attendance = 'present' then null else public.signups.cancelled_at end,
        late_cancel  = case when excluded.attendance = 'present' then false else public.signups.late_cancel end;
end $$;

-- Canviar el rol d'una persona (aprovar, fer timoner/a, treure accés).
create or replace function public.set_role(p_user uuid, p_role text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Només l''administradora pot canviar rols.'; end if;
  if p_user = auth.uid() then raise exception 'No et pots canviar el teu propi rol.'; end if;
  if p_role not in ('pending', 'member', 'cox', 'admin') then raise exception 'Rol no vàlid'; end if;
  update public.profiles set role = p_role where id = p_user;
end $$;

-- Canviar el propi nom.
create or replace function public.set_my_name(p_name text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if length(trim(p_name)) < 2 then raise exception 'Escriu el nom complet.'; end if;
  update public.profiles set full_name = trim(p_name) where id = auth.uid();
end $$;

-- Estadístiques d'assistència (timoners i administradora; cadascú veu les seves).
create or replace function public.attendance_stats()
returns table (user_id uuid, full_name text, role text, signed int, present int,
               no_show int, late_cancel int, walk_in int, strikes int)
language sql stable security definer set search_path = public as $$
  select p.id, p.full_name, p.role,
    count(*) filter (where g.cancelled_at is null and not g.walk_in and s.starts_at <= now())::int,
    count(*) filter (where g.attendance = 'present')::int,
    count(*) filter (where g.attendance = 'no_show')::int,
    count(*) filter (where g.late_cancel)::int,
    count(*) filter (where g.walk_in and g.attendance = 'present')::int,
    public.strikes(p.id)
  from public.profiles p
  left join public.signups g on g.user_id = p.id
  left join public.sessions s on s.id = g.session_id and not s.cancelled
  where p.role <> 'pending'
    and (public.is_staff() or p.id = auth.uid())
    and (g.id is null or s.id is not null)
  group by p.id, p.full_name, p.role
  order by p.full_name
$$;

-- ---------- Perfil automàtic en registrar-se --------------------------
-- La primera persona que es registra és l'administradora; la resta
-- queden pendents fins que l'administradora les aprova.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, full_name, role)
  values (new.id,
          coalesce(nullif(trim(new.raw_user_meta_data ->> 'full_name'), ''), split_part(new.email, '@', 1)),
          case when exists (select 1 from public.profiles where role = 'admin') then 'pending' else 'admin' end);
  return new;
end $$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------- Seguretat: qui pot llegir què ---------------------------
alter table public.settings enable row level security;
alter table public.profiles enable row level security;
alter table public.sessions enable row level security;
alter table public.signups  enable row level security;

-- Ningú sense sessió iniciada pot veure ni tocar res.
revoke all on public.settings, public.profiles, public.sessions, public.signups, public.roster from anon;
-- (Només les funcions d'aquesta app: no toca les d'altres apps del mateix projecte.)
do $$
declare f text;
begin
  foreach f in array array[
    'my_role()', 'is_member()', 'is_staff()', 'is_admin()', 'strikes(uuid)',
    'sign_up(bigint)', 'cancel_signup(bigint)', 'set_attendance(bigint, uuid, text)',
    'set_role(uuid, text)', 'set_my_name(text)', 'attendance_stats()', 'handle_new_user()']
  loop
    execute format('revoke execute on function public.%s from anon, public', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

drop policy if exists "llegir regles" on public.settings;
create policy "llegir regles" on public.settings for select to authenticated using (true);
drop policy if exists "admin canvia regles" on public.settings;
create policy "admin canvia regles" on public.settings for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

drop policy if exists "veure perfils" on public.profiles;
create policy "veure perfils" on public.profiles for select to authenticated
  using (id = auth.uid() or public.is_member());

drop policy if exists "veure sortides" on public.sessions;
create policy "veure sortides" on public.sessions for select to authenticated using (public.is_member());
drop policy if exists "admin crea sortides" on public.sessions;
create policy "admin crea sortides" on public.sessions for insert to authenticated with check (public.is_admin());
drop policy if exists "admin edita sortides" on public.sessions;
create policy "admin edita sortides" on public.sessions for update to authenticated
  using (public.is_admin()) with check (public.is_admin());
drop policy if exists "admin esborra sortides" on public.sessions;
create policy "admin esborra sortides" on public.sessions for delete to authenticated using (public.is_admin());

drop policy if exists "veure inscripcions" on public.signups;
create policy "veure inscripcions" on public.signups for select to authenticated using (public.is_member());
-- Les inscripcions només es canvien amb les funcions de dalt.

-- Permisos explícits per a l'API (per si el projecte no els dona per defecte).
grant usage on schema public to authenticated;
grant select on public.settings, public.profiles, public.sessions, public.signups, public.roster to authenticated;
grant insert, update, delete on public.sessions to authenticated;
grant update on public.settings to authenticated;
