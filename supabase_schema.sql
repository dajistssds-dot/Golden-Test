-- Run this script in Supabase SQL Editor.
-- Then create a public Storage bucket named: question-images
create table if not exists public.profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 full_name text,
 role text not null default 'student' check (role in ('student','admin')),
 created_at timestamptz not null default now()
);
create table if not exists public.exams (
 id uuid primary key default gen_random_uuid(),
 title text not null,
 subject text,
 duration integer not null default 60 check(duration > 0),
 published boolean not null default false,
 created_by uuid references auth.users(id),
 created_at timestamptz not null default now()
);
create table if not exists public.questions (
 id uuid primary key default gen_random_uuid(),
 exam_id uuid not null references public.exams(id) on delete cascade,
 question_text text,
 image_url text,
 options jsonb not null,
 correct_answer integer not null check(correct_answer between 0 and 3),
 position integer not null default 0
);
create table if not exists public.attempts (
 id uuid primary key default gen_random_uuid(),
 exam_id uuid not null references public.exams(id),
 student_id uuid not null references auth.users(id),
 correct_count integer not null,
 wrong_count integer not null,
 blank_count integer not null,
 percent numeric not null,
 answers jsonb,
 created_at timestamptz not null default now()
);
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path=public as $$
begin
 insert into public.profiles(id,full_name) values(new.id,coalesce(new.raw_user_meta_data->>'full_name',''));
 return new;
end; $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users for each row execute procedure public.handle_new_user();

alter table public.profiles enable row level security;
alter table public.exams enable row level security;
alter table public.questions enable row level security;
alter table public.attempts enable row level security;
create or replace function public.is_admin() returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.profiles where id=auth.uid() and role='admin');
$$;
create policy "read own profile" on public.profiles for select using(id=auth.uid() or public.is_admin());
create policy "update own profile name" on public.profiles for update using(id=auth.uid()) with check(id=auth.uid());
create policy "students read published exams" on public.exams for select using(published=true or public.is_admin());
create policy "admins manage exams" on public.exams for all using(public.is_admin()) with check(public.is_admin());
create policy "read questions for published exams" on public.questions for select using(exists(select 1 from public.exams e where e.id=exam_id and (e.published=true or public.is_admin())));
create policy "admins manage questions" on public.questions for all using(public.is_admin()) with check(public.is_admin());
create policy "students read own attempts" on public.attempts for select using(student_id=auth.uid() or public.is_admin());
create policy "students submit own attempts" on public.attempts for insert with check(student_id=auth.uid());
-- Make the first admin manually after registering:
-- update public.profiles set role='admin' where id=(select id from auth.users where email='YOUR_ADMIN_EMAIL');

-- Storage: create bucket "question-images" as PUBLIC in Dashboard.
-- Restrict writes to authenticated admins using Storage policies in the Storage UI/SQL:
create policy "admin upload question images" on storage.objects for insert to authenticated
with check (bucket_id='question-images' and public.is_admin());
create policy "public read question images" on storage.objects for select
using (bucket_id='question-images');
