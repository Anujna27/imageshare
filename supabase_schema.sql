-- CircleRoll Supabase Schema
-- Run this in the Supabase SQL Editor (https://app.supabase.com)

-- 1. Extensions
create extension if not exists "pgcrypto";

-- 2. Tables
create table if not exists public.albums (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  share_code text unique not null,
  owner_id uuid references auth.users(id) on delete cascade not null,
  created_at timestamptz not null default now(),
  sync_started_at timestamptz not null default now()
);

create table if not exists public.album_members (
  id uuid primary key default gen_random_uuid(),
  album_id uuid references public.albums(id) on delete cascade not null,
  user_id uuid references auth.users(id) on delete cascade not null,
  joined_at timestamptz not null default now(),
  unique (album_id, user_id)
);

create table if not exists public.media (
  id uuid primary key default gen_random_uuid(),
  album_id uuid references public.albums(id) on delete cascade not null,
  owner_id uuid references auth.users(id) on delete cascade not null,
  file_path text not null,
  media_type text not null check (media_type in ('image', 'video')),
  source text not null,
  created_at timestamptz not null default now()
);

-- Indexes for fast queries
create index if not exists idx_albums_owner_id on public.albums(owner_id);
create index if not exists idx_albums_share_code on public.albums(share_code);
create index if not exists idx_album_members_user_id on public.album_members(user_id);
create index if not exists idx_album_members_album_id on public.album_members(album_id);
create index if not exists idx_media_album_id_created_at on public.media(album_id, created_at desc);

-- 3. Row Level Security (RLS)
alter table public.albums enable row level security;
alter table public.album_members enable row level security;
alter table public.media enable row level security;

-- Helper function to check if user is a member or owner of an album
create or replace function public.is_album_member(p_album_id uuid)
returns boolean
language sql
security definer
stable
as $$
  select exists (
    select 1 from public.albums a
    where a.id = p_album_id and a.owner_id = auth.uid()
  ) or exists (
    select 1 from public.album_members am
    where am.album_id = p_album_id and am.user_id = auth.uid()
  );
$$;

-- Albums policies
create policy "Users can view albums they own or joined"
  on public.albums for select
  using (
    owner_id = auth.uid()
    or exists (
      select 1 from public.album_members am
      where am.album_id = id and am.user_id = auth.uid()
    )
  );

create policy "Users can create albums"
  on public.albums for insert
  with check (owner_id = auth.uid());

create policy "Owners can update their albums"
  on public.albums for update
  using (owner_id = auth.uid());

create policy "Owners can delete their albums"
  on public.albums for delete
  using (owner_id = auth.uid());

-- Album members policies
create policy "Members can view album memberships"
  on public.album_members for select
  using (public.is_album_member(album_id));

create policy "Users can join albums as themselves"
  on public.album_members for insert
  with check (user_id = auth.uid());

create policy "Users can leave or owners can remove members"
  on public.album_members for delete
  using (
    user_id = auth.uid()
    or exists (
      select 1 from public.albums a
      where a.id = album_id and a.owner_id = auth.uid()
    )
  );

-- Media policies
create policy "Album members and owners can view media"
  on public.media for select
  using (public.is_album_member(album_id));

create policy "Album owners can insert media"
  on public.media for insert
  with check (
    owner_id = auth.uid()
    and exists (
      select 1 from public.albums a
      where a.id = album_id and a.owner_id = auth.uid()
    )
  );

create policy "Media owners can delete their media"
  on public.media for delete
  using (owner_id = auth.uid());

-- 4. RPC to join an album by 6-character share code
create or replace function public.join_album_by_code(p_share_code text)
returns public.albums
language plpgsql
security definer
as $$
declare
  v_album public.albums;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;

  select * into v_album
  from public.albums
  where upper(share_code) = upper(trim(p_share_code))
  limit 1;

  if v_album.id is null then
    raise exception 'Album not found for share code %', p_share_code;
  end if;

  if v_album.owner_id <> auth.uid() then
    insert into public.album_members (album_id, user_id)
    values (v_album.id, auth.uid())
    on conflict (album_id, user_id) do nothing;
  end if;

  return v_album;
end;
$$;

-- 5. Realtime Publication
-- Enable realtime for the media table so friends see new photos/videos live
alter publication supabase_realtime add table public.media;

-- 6. Storage Bucket Setup
-- Creates the 'album-media' bucket if it does not exist
insert into storage.buckets (id, name, public)
values ('album-media', 'album-media', true)
on conflict (id) do nothing;

-- Storage RLS Policies for 'album-media'
create policy "Authenticated users can upload to album-media"
  on storage.objects for insert
  to authenticated
  with check (bucket_id = 'album-media');

create policy "Anyone can view album-media"
  on storage.objects for select
  to public
  using (bucket_id = 'album-media');

create policy "Users can delete their own album-media"
  on storage.objects for delete
  to authenticated
  using (bucket_id = 'album-media' and owner = auth.uid());
