-- Minimal Supabase schemas and roles for migrations on an isolated PostgreSQL instance.
create role authenticated;
create role anon;
create role service_role;

create schema auth;
create table auth.users (
  id uuid primary key,
  raw_user_meta_data jsonb
);
create function auth.uid() returns uuid
language sql stable as $$ select null::uuid $$;

create schema storage;
create table storage.buckets (
  id text primary key,
  name text,
  public boolean,
  file_size_limit bigint,
  allowed_mime_types text[]
);
create table storage.objects (bucket_id text, name text);
create function storage.foldername(text) returns text[]
language sql immutable as $$ select string_to_array($1, '/') $$;
