-- =====================================================================
-- 0059 · In nhãn QR chi tiết (lấy phần In QR của 0031 đang cất ở nhánh moc-3-dang-lam)
--  Nhật ký in / in lại (qr_print_log), cài đặt nhãn dùng chung (app_settings 'label', chỉ quản trị).
--  Thêm so với 0031: chỉ ghi / xem nhật ký của nhà máy được xem (nm_ok). Chạy lại an toàn.
-- =====================================================================
do $mig$
declare v text := '0059'; nm text := 'in_nhan_qr'; old record; ck text;
  b text := $m0059$
create table if not exists public.qr_print_log (
  id        bigint generated always as identity primary key,
  batch     uuid not null,
  item_id   uuid not null,
  lsx       text,
  n_labels  int not null,
  per_label numeric,
  reprint   boolean not null default false,
  at        timestamptz not null default now(),
  by_id     uuid,
  by_name   text
);
comment on table public.qr_print_log is '0031/0059: mỗi lần in nhãn QR (in lần đầu / in lại). Chỉ đọc, ghi qua qr_log_add.';
create index if not exists qr_print_log_item_idx on public.qr_print_log (item_id, at desc);
alter table public.qr_print_log enable row level security;
revoke all on public.qr_print_log from public, anon, authenticated;

-- p_rows = [{id, n (số nhãn), per (SL trên nhãn)}]. In lại = chi tiết đã có lần in trước.
create or replace function public.qr_log_add(p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare bt uuid := gen_random_uuid(); n int; nr int;
begin
  perform public.perm_need('data.qr');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản chưa được phép dùng phần mềm (bị khóa hoặc chưa đổi mật khẩu)'; end if;
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'Chưa chọn chi tiết để in'; end if;
  if jsonb_array_length(p_rows) > 5000 then raise exception 'Mỗi lần in tối đa 5.000 chi tiết'; end if;
  insert into public.qr_print_log (batch, item_id, lsx, n_labels, per_label, reprint, by_id, by_name)
  select bt, i.id, i.lsx, greatest(coalesce(case when z.x ->> 'n' ~ '^\d{1,6}$' then (z.x ->> 'n')::int end, 1), 1),
         case when z.x ->> 'per' ~ '^\d{1,9}(\.\d+)?$' then (z.x ->> 'per')::numeric end,
         exists (select 1 from public.qr_print_log l where l.item_id = i.id), auth.uid(), public.cfg_me()
    from jsonb_array_elements(p_rows) z(x) join public.items i on i.id::text = z.x ->> 'id'
    left join public.lsx_plan y on y.code = i.lsx
   where y.code is null or public.nm_ok(y.plant);   -- phạm vi nhà máy (0036)
  get diagnostics n = row_count;
  if n = 0 then raise exception 'Không có chi tiết nào thuộc nhà máy bạn được xem'; end if;
  select count(*) into nr from public.qr_print_log l where l.batch = bt and l.reprint;
  return jsonb_build_object('batch', bt, 'n', n, 'reprint', nr);
end $$;

create or replace function public.qr_log_get(p_ids uuid[]) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.perm_need('data.qr', 'data.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  return coalesce((select jsonb_object_agg(z.item_id, jsonb_build_object('n', z.n, 'labels', z.labels, 'last_at', z.last_at, 'last_by', z.last_by))
                     from (select l.item_id, count(*) as n, sum(l.n_labels) as labels, max(l.at) as last_at,
                                  (array_agg(l.by_name order by l.at desc))[1] as last_by
                             from public.qr_print_log l left join public.lsx_plan y on y.code = l.lsx
                            where l.item_id = any(coalesce(p_ids, '{}')) and (y.code is null or public.nm_ok(y.plant)) group by l.item_id) z), '{}'::jsonb);
end $$;

-- Cài đặt nhãn dùng chung (app_settings 'label', đọc qua app_boot.settings.label như hệ thống cũ). Chỉ quản trị viên.
create or replace function public.label_cfg_put(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare w numeric; h numeric; q numeric; pd numeric;
begin
  perform public.perm_admin();
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Cài đặt nhãn không hợp lệ'; end if;
  begin
    w := (p ->> 'lw')::numeric; h := (p ->> 'lh')::numeric; q := (p ->> 'lq')::numeric; pd := coalesce((p ->> 'lp')::numeric, 0);
  exception when others then raise exception 'Rộng, Cao, QR, Lề phải là số (mm)'; end;
  if w is null or h is null or q is null or w < 10 or h < 10 or w > 300 or h > 300 or q < 5 or pd < 0 or 2 * pd >= least(w, h) then
    raise exception 'Kích thước nhãn chưa hợp lệ: Rộng, Cao từ 10 đến 300 mm, QR từ 5 mm, lề nhỏ hơn nửa cạnh ngắn';
  end if;
  if coalesce(p ->> 'ldpi', '203') not in ('203', '300', '600') then raise exception 'Độ phân giải chỉ nhận 203, 300 hoặc 600 dpi'; end if;
  if pg_column_size(p) > 20000 then raise exception 'Cài đặt nhãn quá lớn'; end if;
  insert into public.app_settings (key, value) values ('label', p)
  on conflict (key) do update set value = excluded.value;
  perform public.cfg_log_add('cat', 'Cài đặt nhãn QR', jsonb_build_object('chg', jsonb_build_array(jsonb_build_object('t', 'Nhãn QR', 'b', p))));
  return p;
end $$;

do $$ declare f text; begin
  foreach f in array array['qr_log_add(jsonb)', 'qr_log_get(uuid[])', 'label_cfg_put(jsonb)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
  $m0059$;
begin
  if exists (select 1 from public.app_migrations where version = v) then raise notice '% đã chạy, chạy lại phần định nghĩa', v; end if;
  execute b;
  insert into public.app_migrations (version, name) values (v, nm) on conflict do nothing;
end
$mig$;
notify pgrst, 'reload schema';
