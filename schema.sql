-- 多投 · 秋招投递记录
-- 在 Supabase SQL Editor 里整段执行一次即可。
-- 每个登录用户只能读写自己的数据（RLS，owner_id = auth.uid()）。

create table if not exists public.applications (
  id          bigint generated always as identity primary key,
  owner_id    uuid not null default auth.uid() references auth.users(id) on delete cascade,
  company     text not null,
  group_name  text,                       -- 集团分组（选填）：如「中信银行」聚合多个分行投递
  base        text,
  sub_unit    text,
  position    text,
  link        text,
  remark      text,
  stage       text not null default '投递',
  stage_dates jsonb not null default '{}'::jsonb,
  apply_date  date,
  update_time timestamptz not null default now(),
  created_at  timestamptz not null default now()
);

alter table public.applications enable row level security;

drop policy if exists "own select" on public.applications;
drop policy if exists "own insert" on public.applications;
drop policy if exists "own update" on public.applications;
drop policy if exists "own delete" on public.applications;

create policy "own select" on public.applications
  for select to authenticated using (owner_id = auth.uid());
create policy "own insert" on public.applications
  for insert to authenticated with check (owner_id = auth.uid());
create policy "own update" on public.applications
  for update to authenticated using (owner_id = auth.uid()) with check (owner_id = auth.uid());
create policy "own delete" on public.applications
  for delete to authenticated using (owner_id = auth.uid());

create index if not exists idx_applications_owner   on public.applications(owner_id);
create index if not exists idx_applications_update  on public.applications(update_time desc);

-- 已部署的旧表补列（首次新建表时上面 create table 已含该列，此句幂等，可反复执行）：
alter table public.applications add column if not exists group_name text;

-- ============================================================
-- 备注图片：从 2026-10-05 起需要执行下面这一段（建存储桶 + 权限 + 加列）
-- 在 Supabase SQL Editor 里单独执行一次即可，幂等，可反复执行。
--   1) 桶 remark-media 设为**私有**（public = false）：公开桶的图片走的是静态直链，
--      不经过权限校验，拿到 URL 谁都能打开；私有之后读取必须出示登录用户的 JWT。
--      on conflict 用 do update 而不是 do nothing，保证已存在的桶重复执行这段也能改成私有。
--   2) 「谁能读 / 写 / 改 / 删」由下面四条 storage.objects 策略判断，
--      路径统一放在 {用户id}/ 下，第一段等于自己 user id 才放行，跨用户互相看不到也改不了。
--   3) applications.remark_images 存 JSONB 数组，形如
--      [{"path":"<uid>/xxx.jpg","url":"<带时效的签名 URL>"}]
--      存 path 而不是只存 URL：签名 URL 会过期，只有 path 能重新签名续命。
--      url 只是上次取到的缓存值，渲染时一律用 path 现换签名 URL
--      ——历史数据里残留的公开 URL 全部作废，属于预期行为。
-- ============================================================

insert into storage.buckets (id, name, public)
values ('remark-media', 'remark-media', false)
on conflict (id) do update set public = false;

-- 注意：storage.objects 是 Supabase 托管的系统表（owner 不是你），平台默认已启用行级安全，
-- 不要执行 alter table storage.objects enable row level security —— 会报 42501 must be owner of table objects。
-- 只加策略即可。

drop policy if exists "remark-media own select" on storage.objects;
drop policy if exists "remark-media own insert" on storage.objects;
drop policy if exists "remark-media own update" on storage.objects;
drop policy if exists "remark-media own delete" on storage.objects;

-- 只有图片路径的第一段等于自己 user id 时，才允许读 / 写 / 改 / 删
create policy "remark-media own select" on storage.objects
  for select to authenticated using (
    bucket_id = 'remark-media'
    and (storage.foldername(name))[1] = auth.uid()::text
  );
create policy "remark-media own insert" on storage.objects
  for insert to authenticated with check (
    bucket_id = 'remark-media'
    and (storage.foldername(name))[1] = auth.uid()::text
  );
create policy "remark-media own update" on storage.objects
  for update to authenticated using (
    bucket_id = 'remark-media'
    and (storage.foldername(name))[1] = auth.uid()::text
  ) with check (
    bucket_id = 'remark-media'
    and (storage.foldername(name))[1] = auth.uid()::text
  );
create policy "remark-media own delete" on storage.objects
  for delete to authenticated using (
    bucket_id = 'remark-media'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

alter table public.applications add column if not exists remark_images jsonb not null default '[]'::jsonb;

-- ============================================================
-- 阶段具体时间：从 2026-10-10 起需要执行下面这一句（幂等，可反复执行）。
-- 面试 / 笔试这类阶段除了日期还要记具体几点，用 jsonb 按阶段存 "HH:MM"：
--   {"一面":"14:30","二面":"09:00"}
-- 单独用一列而不是塞进 stage_dates，是为了让 stage_dates 保持
-- 「阶段 -> YYYY-MM-DD」的单一形态，日期推导阶段那套逻辑不用改。
-- 时间挂在日期上：日期被清掉时对应的时间也一并删掉（前端保证）。
-- ============================================================
alter table public.applications add column if not exists stage_dates_at jsonb not null default '{}'::jsonb;
