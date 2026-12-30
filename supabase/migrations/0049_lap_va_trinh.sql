-- =====================================================================
-- 0049 · Lập LSX rồi trình / duyệt trong cùng một giao dịch (nút "Tạo và trình duyệt", "Tạo và duyệt luôn");
-- dòng PO của lệnh gom trả thêm tên hạng mục. Chạy lại an toàn.
-- =====================================================================
do $$ begin
  if not exists (select 1 from public.app_migrations m where m.version = '0048') then raise exception 'Chạy 0048 trước'; end if;
end $$;

-- p_loai: THUONG (lsx_tao) | GOM (lsx_gom_tao) | CHUYEN_L (lsx_chuyen_l, p.code = lệnh mẫu)
-- p_buoc: NHAP (chỉ lưu) | TRINH (trình TP kế hoạch) | DUYET (chỉ quản trị viên khi bật duyệt thay)
-- Một bước lỗi thì hủy cả giao dịch: không sinh lệnh nháp thừa, không mất số LSX.
create or replace function public.lsx_lap(p_loai text, p jsonb, p_buoc text default 'NHAP') returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare r jsonb; c text;
begin
  perform public.lsx_need('lsx.tao');
  if p_buoc is null or p_buoc not in ('NHAP', 'TRINH', 'DUYET') then raise exception 'Bước lưu LSX không hợp lệ'; end if;
  if p_buoc = 'DUYET' and not public.qtv_duyet() then raise exception 'Chỉ quản trị viên tạo và duyệt luôn được, khi công tắc duyệt thay đang bật'; end if;
  if p_loai = 'THUONG' then r := public.lsx_tao(p);
  elsif p_loai = 'GOM' then r := public.lsx_gom_tao(p);
  elsif p_loai = 'CHUYEN_L' then r := public.lsx_chuyen_l(p ->> 'code', p);
  else raise exception 'Loại lệnh không hợp lệ';
  end if;
  -- nguồn BLĐ: đề xuất vốn đã chờ duyệt; duyệt luôn thì cấp số ngay
  if coalesce((r ->> 'de_xuat')::boolean, false) then
    if p_buoc = 'DUYET' then r := public.lsx_proposal_approve((r ->> 'id')::uuid); end if;
    return r;
  end if;
  c := r ->> 'code';
  if p_buoc <> 'NHAP' then perform public.lsx_trinh(c); end if;
  if p_buoc = 'DUYET' then perform public.lsx_duyet(c, true); end if;
  return r;
end $$;

create or replace function public.lsx_gom_ung(p jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare pl text := p ->> 'plant'; cus bigint := (p ->> 'customer_id')::bigint; sp text := p ->> 'sp_code'; t date; c jsonb := public.gom_cfg();
  den date; m date; fc numeric; n int; ma text := nullif(p ->> 'code', '');   -- đang sửa lệnh này: không tính phần của nó vào "đã lập"
begin
  if ma is null or not public.can_do('lsx.dieu_do') then perform public.lsx_need('lsx.tao'); end if;
  if not public.nm_ok(pl) then raise exception 'Bạn không lập được LSX của nhà máy %', pl; end if;
  t := public.tuan_dau(coalesce(nullif(p ->> 'tuan', '')::date, public.v8_today() + 7));
  den := t + 6 + (c ->> 'cua_so_ngay')::int + (c ->> 'dong_kien_ngay')::int;
  m := public.tuan_thang(t); n := public.thang_so_tuan(m);
  fc := public.du_bao_thang(cus, pl, sp, m);
  return jsonb_build_object('tuan', t, 'cua_so_den', den, 'vung', public.lsx_vung(t), 'thang', m, 'du_bao_thang', fc, 'so_tuan', n,
    'du_bao_tuan', ceil(fc / n),
    'da_lap_tuan', coalesce((select sum(qty) from public.lsx_plan where gom and customer_id = cus and plant = pl and sp_code = sp and tuan = t and status <> 'HUY' and code is distinct from ma), 0),
    'lsx_tuan', coalesce((select jsonb_agg(jsonb_build_object('code', z.code, 'qty', z.qty, 'tuan', z.tuan,
          'con', z.qty - coalesce((select sum(k.qty) from public.lsx_po_line k where k.lsx_code = z.code), 0)) order by z.tuan, z.code)
        from public.lsx_plan z where z.gom and z.customer_id = cus and z.plant = pl and z.sp_code = sp and z.status <> 'HUY' and z.tuan between t - 14 and t + 14), '[]'::jsonb),
    'lines', coalesce((select jsonb_agg(z order by z.due, z.po_nhan, z.po_id, z.seq) from (
        select l.id as line_id, l.seq, o.id as po_id, o.po_no, o.received_date as po_nhan, l.due,
               coalesce(nullif(btrim(l.name), ''), (select s.name from public.san_pham s where s.code = upper(btrim(l.code)))) as name,
               l.qty, l.unit, public.lsx_line_sl(l.id, ma) as sl,
               l.qty - coalesce((select sum(k.qty) from public.lsx_po_line k join public.lsx_plan y on y.code = k.lsx_code
                                  where k.line_id = l.id and y.kind = 'L' and y.status <> 'HUY' and y.code is distinct from ma), 0) as con,
               exists (select 1 from public.lsx_po_line k where k.lsx_code = ma and k.line_id = l.id) as cua_lenh
          from public.po_line l join public.po o on o.id = l.po_id
         where o.customer_id = cus and o.plant = pl and upper(btrim(l.code)) = sp
           and ((not o.chi_phap_nhan and o.status_manual is null) or exists (select 1 from public.lsx_po_line k where k.lsx_code = ma and k.line_id = l.id))) z
       where z.con > 0 or z.cua_lenh), '[]'::jsonb));
end $$;

revoke all on function public.lsx_lap(text, jsonb, text) from public, anon;
grant execute on function public.lsx_lap(text, jsonb, text) to authenticated;

insert into public.app_migrations (version, name) values ('0049', 'lap_va_trinh') on conflict (version) do nothing;
notify pgrst, 'reload schema';
