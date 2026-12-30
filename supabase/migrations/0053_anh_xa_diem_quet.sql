-- =====================================================================
-- 0053 (Mốc 5B): ánh xạ "Cột BOM" → "Điểm quét" (nhiều-một: bom_cd.stage → stages.name), có nhật ký.
-- Nhật ký ghi bằng trigger nên mọi đường sửa (màn hình, import BOM, đổi / xóa công đoạn) đều có. Chạy lại an toàn.
-- =====================================================================
create table if not exists public.bom_cd_nk (
  id bigint generated always as identity primary key,
  cot text not null references public.bom_cd (cot) on delete cascade,
  cu text,                                                  -- điểm quét trước; null = chưa có
  moi text,
  at timestamptz not null default now(),
  by_name text
);
alter table public.bom_cd_nk enable row level security;
revoke all on public.bom_cd_nk from anon, authenticated;

create or replace function public.bom_cd_nk_ghi() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  insert into public.bom_cd_nk (cot, cu, moi, by_name) values (new.cot, old.stage, new.stage, case when auth.uid() is not null then public.cfg_me() end);
  return null;
end $$;
drop trigger if exists bom_cd_nk_t on public.bom_cd;
create trigger bom_cd_nk_t after update of stage on public.bom_cd
  for each row when (old.stage is distinct from new.stage) execute function public.bom_cd_nk_ghi();

create or replace function public.bom_cd_lich_su(p_cot text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.lsx_need('danhmuc.x');
  return coalesce((select jsonb_agg(to_jsonb(n) - 'cot' order by n.id desc) from public.bom_cd_nk n where n.cot = p_cot), '[]'::jsonb);
end $$;

revoke all on function public.bom_cd_nk_ghi(), public.bom_cd_lich_su(text) from public, anon;
grant execute on function public.bom_cd_lich_su(text) to authenticated;

insert into public.app_migrations (version, name) values ('0053', 'anh_xa_diem_quet') on conflict (version) do nothing;
notify pgrst, 'reload schema';
