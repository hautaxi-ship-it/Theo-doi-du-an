-- =====================================================================
-- 0054 (Mốc 5B): quy tắc điểm quét đã duyệt.
--  · bom_cd.ngung: cột "Ngừng sử dụng" (EW, EX — xưởng sơn TBDD đã hủy); bật lại được.
--  · diem_quet: thông tin thêm của điểm quét (bảng stages): điểm cũ gộp (không dùng cho BOM mới), giai đoạn, xưởng.
--  · Gán người quét theo điểm quét, dùng đúng cơ chế cũ (profiles.stages); cảnh báo "Điểm quét chưa có người quét".
-- Chạy lại an toàn.
-- =====================================================================
alter table public.bom_cd add column if not exists ngung boolean not null default false;
do $$ begin
  if not exists (select 1 from public.app_migrations where version = '0054') then
    update public.bom_cd set ngung = true, gd = null, stage = null where cot in ('EW', 'EX');
  end if;
end $$;

create table if not exists public.diem_quet (
  stage text primary key references public.stages (name) on update cascade on delete cascade,
  cu boolean not null default false,                        -- điểm quét cũ: LSX cũ quét tiếp, không dùng cho BOM mới
  gd int references public.kh_gd (id),                      -- giai đoạn để báo cáo cộng được (điểm cũ)
  xuong text
);
alter table public.diem_quet enable row level security;
revoke all on public.diem_quet from anon, authenticated;
insert into public.diem_quet (stage, cu, gd)
select s.name, true, v.gd
  from (values ('Hàn THCK', 8), ('Sơn THCK', 9), ('Hàn Dân dụng', 8), ('Lắp ráp Dân dụng', 11),
               ('Cắt Plasma TBCD', 5), ('Gia công SMRM', 8), ('Khung thân vỏ KTV', 6)) v(stage, gd)
  join public.stages s on s.name = v.stage
on conflict (stage) do nothing;

-- công đoạn quét của một tài khoản (giống my_stages, cho người bất kỳ, không tính "quản trị viên thấy hết")
create or replace function public.dq_cua(p public.profiles) returns text[]
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(array_agg(distinct z.x), '{}') from (
    select p.stage as x
    union all select unnest(coalesce(p.stages, '{}'))
    union all select m.key from public.app_settings a
      cross join lateral jsonb_each_text(case when jsonb_typeof(a.value -> 'smap') = 'object' then a.value -> 'smap' else '{}'::jsonb end) m
     where a.key = 'stage_groups' and jsonb_typeof(p.perms -> 'groups') = 'object' and (p.perms -> 'groups') ? m.value) z
  where z.x is not null and exists (select 1 from public.stages s where s.name = z.x)
$$;
-- số người quét được của từng điểm: tài khoản đang hoạt động, có quyền báo tiến độ; không đếm quản trị viên
create or replace function public.dq_dem() returns table (stage text, n int)
language sql stable security definer set search_path = public, pg_temp as $$
  select t.x, count(*)::int from public.profiles p cross join lateral unnest(public.dq_cua(p)) t(x)
   where p.role <> 'admin' and not coalesce(p.locked, false) and jsonb_typeof(p.perms -> 'r') = 'array' and (p.perms -> 'r') ? 'scan.t'
   group by 1
$$;
-- xưởng của điểm quét: khai riêng, không thì lấy theo cột BOM, không thì theo cấu hình công đoạn cũ
create or replace function public.dq_xuong(p_stage text) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select d.xuong from public.diem_quet d where d.stage = p_stage),
                  (select c.xuong from public.bom_cd c where c.stage = p_stage order by c.tt limit 1),
                  (select x.workshop_name from public.stage_plant(p_stage) x))
$$;

create or replace function public.dq_nhan_su() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.perm_admin();
  return jsonb_build_object(
    'diem', coalesce((select jsonb_agg(jsonb_build_object('stage', s.name, 'plant', x.plant, 'xuong', public.dq_xuong(s.name),
              'cu', coalesce(d.cu, false), 'n', coalesce(k.n, 0)) order by s.seq, s.name)
            from public.stages s cross join lateral public.stage_plant(s.name) x
            left join public.diem_quet d on d.stage = s.name left join public.dq_dem() k on k.stage = s.name), '[]'::jsonb),
    'nguoi', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'msnv', public.msnv_of(p.email), 'name', coalesce(p.full_name, ''), 'plant', p.plant,
              'rieng', (select coalesce(jsonb_agg(distinct t), '[]'::jsonb) from unnest(array_append(coalesce(p.stages, '{}'), p.stage)) t where t is not null),
              'tat_ca', to_jsonb(public.dq_cua(p)),
              'quet', jsonb_typeof(p.perms -> 'r') = 'array' and (p.perms -> 'r') ? 'scan.t') order by public.msnv_of(p.email))
            from public.profiles p where p.role <> 'admin' and not coalesce(p.locked, false)), '[]'::jsonb));
end $$;

create or replace function public.dq_gan(p_id uuid, p_stages text[]) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare p public.profiles; st text[];
begin
  perform public.perm_admin();
  select * into p from public.profiles where id = p_id for update;
  if not found or p.role = 'admin' then raise exception 'Không tìm thấy nhân sự'; end if;
  st := array(select s.name from public.stages s where s.name = any(coalesce(p_stages, '{}')) order by s.seq, s.name);
  update public.profiles set stages = st, stage = st[1] where id = p_id;
  perform public.cfg_log_add('cat', 'Gán người quét', jsonb_build_object('chg', jsonb_build_array(jsonb_build_object('t', coalesce(p.full_name, p.email), 'b', to_jsonb(st)))));
end $$;

create or replace function public.diem_quet_put(p_stage text, p_cu boolean, p_gd int) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.lsx_need('danhmuc.cong_doan_bom');
  if not exists (select 1 from public.stages where name = p_stage) then raise exception 'Không có điểm quét “%”', p_stage; end if;
  if p_cu and p_gd is null then raise exception 'Điểm quét cũ phải có giai đoạn để báo cáo cộng được'; end if;
  if p_cu and exists (select 1 from public.bom_cd where stage = p_stage) then raise exception 'Đang có cột BOM trỏ về điểm này: chuyển các cột sang điểm khác trước'; end if;
  insert into public.diem_quet (stage, cu, gd) values (p_stage, p_cu, p_gd)
  on conflict (stage) do update set cu = excluded.cu, gd = excluded.gd;
end $$;

create or replace function public.bom_cd_list() returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.lsx_need('danhmuc.x');
  return jsonb_build_object('can_edit', public.can_do('danhmuc.cong_doan_bom'),
    'gd', (select jsonb_agg(to_jsonb(g) order by g.id) from public.kh_gd g),
    'stages', coalesce((select jsonb_agg(s.name order by s.seq, s.name) from public.stages s), '[]'::jsonb),
    'diem', coalesce((select jsonb_agg(jsonb_build_object('stage', s.name, 'plant', (select x.plant from public.stage_plant(s.name) x), 'cu', coalesce(d.cu, false), 'gd', d.gd, 'n', coalesce(k.n, 0)))
              from public.stages s left join public.diem_quet d on d.stage = s.name left join public.dq_dem() k on k.stage = s.name), '[]'::jsonb),
    'ds', (select jsonb_agg(to_jsonb(c) - 'h_nm' - 'h_nhom' - 'h_ten' order by c.tt) from public.bom_cd c));
end $$;

create or replace function public.bom_cd_put(p_cot text, p jsonb) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare c public.bom_cd; ten_ text; gd_ int; loai_ text; st text; pl text; ng boolean; sau boolean;
begin
  perform public.lsx_need('danhmuc.cong_doan_bom');
  select * into c from public.bom_cd where cot = p_cot for update;
  if not found then raise exception 'Không có cột % trong danh mục công đoạn BOM', p_cot; end if;
  ten_ := public.v8_trim(p ->> 'ten');
  if ten_ = '' then raise exception 'Nhập tên công đoạn'; end if;
  loai_ := p ->> 'loai';
  if loai_ is null or loai_ not in ('TRONG', 'GC_NGOAI', 'MUA', 'KHO', 'NGOAI_PV') then raise exception 'Chọn loại công đoạn'; end if;
  ng := coalesce((p ->> 'ngung')::boolean, false);
  gd_ := nullif(p ->> 'gd', '')::int;
  sau := coalesce((p ->> 'sau_giao')::boolean, false);
  if gd_ is not null and not exists (select 1 from public.kh_gd where id = gd_ and not chuan_bi) then raise exception 'Giai đoạn phải là giai đoạn sản xuất (5–13)'; end if;
  if ng or loai_ in ('KHO', 'NGOAI_PV') then gd_ := null;
  elsif gd_ is null and not sau then raise exception 'Chọn giai đoạn, hoặc đánh dấu "Sau giao"'; end if;
  pl := nullif(p ->> 'plant', '');
  if pl is not null and pl not in ('THCK', 'NMK', 'TBCD') then raise exception 'Nhà máy không hợp lệ'; end if;
  st := case when ng or loai_ = 'NGOAI_PV' then null else nullif(p ->> 'stage', '') end;
  if st is not null and not exists (select 1 from public.stages where name = st) then raise exception 'Không có điểm quét “%”', st; end if;
  if st is not null and exists (select 1 from public.diem_quet where stage = st and cu) then
    raise exception '“%” là điểm quét cũ, không dùng cho BOM mới', st; end if;
  update public.bom_cd set ten = ten_, plant = pl, xuong = nullif(public.v8_trim(p ->> 'xuong'), ''), gd = gd_, loai = loai_,
         sau_giao = sau and gd_ is null and not ng, ngung = ng, stage = st, updated_at = now(), updated_name = public.cfg_me()
   where cot = p_cot;
  perform public.cfg_log_add('cat', 'Công đoạn BOM ' || p_cot, jsonb_build_object('chg', jsonb_build_array(jsonb_build_object('t', ten_, 'b', p))));
end $$;

-- cảnh báo trên LSX: điểm quét trong lộ trình chưa có ai quét được
do $$ declare d text := pg_get_functiondef('public.lsx_canh_bao(text)'::regprocedure);
  moc text := '  select min(l.due), max(l.due) into som, muon';
  them text := $q$  for f in select count(*) as n, string_agg(t.st, ', ' order by t.st) filter (where t.r <= 6) as ds from (
             select s.st, row_number() over (order by s.st) as r
               from (select distinct u.st from public.items i cross join lateral jsonb_array_elements_text(i.steps) u(st)
                      where i.lsx = x.code and i.cancel_at is null) s
              where exists (select 1 from public.stages g where g.name = s.st)
                and (select p.internal from public.stage_plant(s.st) p) is not false
                and not exists (select 1 from public.dq_dem() k where k.stage = s.st)) t loop
    if f.n > 0 then kq := kq || to_jsonb(format('Điểm quét chưa có người quét: %s%s.', f.ds, case when f.n > 6 then format(' và %s điểm khác', f.n - 6) else '' end)); end if;
  end loop;
$q$;
begin
  if position('chưa có người quét' in d) = 0 then
    if position(moc in d) = 0 then raise exception 'lsx_canh_bao không còn đoạn mong đợi'; end if;
    execute replace(d, moc, them || moc);
  end if;
end $$;

revoke all on function public.dq_cua(public.profiles), public.dq_dem(), public.dq_xuong(text), public.dq_nhan_su(), public.dq_gan(uuid, text[]),
  public.diem_quet_put(text, boolean, int) from public, anon, authenticated;
grant execute on function public.dq_nhan_su(), public.dq_gan(uuid, text[]), public.diem_quet_put(text, boolean, int) to authenticated;

insert into public.app_migrations (version, name) values ('0054', 'diem_quet') on conflict (version) do nothing;
notify pgrst, 'reload schema';
