-- =====================================================================
-- 0048 · Dòng sản phẩm của sản phẩm (chỉ 12 dòng, bắt buộc), chặn LSX khác dòng, bảng chọn PO thống nhất,
-- cảnh báo tuần sản xuất sau hạn giao / hạn giao các PO quá xa (quy tắc mục 13). Chạy lại an toàn.
-- =====================================================================
do $$ begin
  if not exists (select 1 from public.app_migrations m where m.version = '0047') then raise exception 'Chạy 0047 trước'; end if;
end $$;

-- ---------- 1. Sản phẩm: dòng sản phẩm bắt buộc, chỉ trong 12 dòng ----------
-- 3 mẫu demo đã lỡ mang mã tự đặt → LKPT (seed/11 nạp lại LSX demo với mã mới)
update public.san_pham set line = 'LKPT' where code in ('DEMO-SP-A', 'DEMO-SP-B', 'DEMO-SP-C') and not (coalesce(line, '') = any(public.lsx_cats()));

create or replace function public.sp_dong_chk() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare z record;
begin
  if new.line is null or not (new.line = any(public.lsx_cats())) then
    raise exception 'Sản phẩm %: chọn dòng sản phẩm trong danh mục 12 dòng sản phẩm', new.code;
  end if;
  select y.code, y.line into z from public.lsx_po_line k join public.po_line l on l.id = k.line_id join public.lsx_plan y on y.code = k.lsx_code
   where upper(btrim(l.code)) = new.code and y.status <> 'HUY' and y.line <> new.line limit 1;
  if not found then
    select y.code, y.line into z from public.lsx_plan y where y.sp_code = new.code and y.status <> 'HUY' and y.line <> new.line limit 1;
  end if;
  if found then raise exception 'Sản phẩm % đã có LSX % thuộc dòng %, không đổi sang dòng %', new.code, z.code, z.line, new.line; end if;
  return new;
end $$;
drop trigger if exists san_pham_dong_chk on public.san_pham;
create trigger san_pham_dong_chk before insert or update of line, code on public.san_pham for each row execute function public.sp_dong_chk();

-- ---------- 2. Chặn hạng mục khác dòng với LSX (mọi đường ghi) ----------
create or replace function public.lsx_po_line_dong_chk() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare z record;
begin
  select l.name, s.code as sp, s.line as dong_sp, y.line as dong_lsx into z
    from public.po_line l join public.san_pham s on s.code = upper(btrim(l.code)) join public.lsx_plan y on y.code = new.lsx_code
   where l.id = new.line_id and s.line <> y.line;
  if found then
    raise exception 'Hạng mục “%” (sản phẩm %) thuộc dòng %, không lập vào LSX dòng %', z.name, z.sp, z.dong_sp, z.dong_lsx;
  end if;
  return new;
end $$;
drop trigger if exists lsx_po_line_dong_chk on public.lsx_po_line;
create trigger lsx_po_line_dong_chk before insert or update of line_id, lsx_code on public.lsx_po_line for each row execute function public.lsx_po_line_dong_chk();

-- ---------- 3. Cảnh báo (không chặn) của một LSX ----------
create or replace function public.lsx_canh_bao(p_code text) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare x public.lsx_plan; som date; muon date; bd date; kq jsonb := '[]'::jsonb;
begin
  perform public.lsx_need('lsx.x');
  select * into x from public.lsx_plan where code = public.lsx_norm(p_code);
  if not found or not public.nm_ok(x.plant) then raise exception 'Không tìm thấy LSX %', p_code; end if;
  if x.status in ('HUY', 'HOAN_THANH') then return kq; end if;
  select min(l.due), max(l.due) into som, muon from public.lsx_po_line k join public.po_line l on l.id = k.line_id where k.lsx_code = x.code;
  if som is null then return kq; end if;
  bd := case when x.gom then x.tuan else x.start_date end;
  if bd > som then
    kq := kq || to_jsonb(format('%s %s sau hạn giao sớm nhất trong lệnh (%s).',
            case when x.gom then 'Tuần sản xuất bắt đầu' else 'Ngày bắt đầu sản xuất' end, to_char(bd, 'DD/MM/YYYY'), to_char(som, 'DD/MM/YYYY')));
  end if;
  if x.gom and muon - som > 14 then
    kq := kq || to_jsonb(format('Hạn giao các PO trong lệnh cách nhau %s ngày (quá 14 ngày): nên tách thành nhiều lệnh tuần.', muon - som));
  end if;
  return kq;
end $$;

-- ---------- 4. Lập / sửa lệnh gom ----------
create or replace function public.lsx_gom_tao(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare src_ text := upper(public.v8_trim(p ->> 'nguon')); pl text := upper(public.v8_trim(p ->> 'plant')); cus bigint := (p ->> 'customer_id')::bigint;
  sp public.san_pham; t date; q numeric; pb numeric; dong text; ym text := public.lsx_ym(); n int; c text; ten text; cd text[]; bd date; ids bigint[];
begin
  perform public.lsx_need('lsx.tao');
  if src_ not in ('PO', 'DU_BAO') then raise exception 'Nguồn lệnh gom không hợp lệ'; end if;
  if not public.nm_ok(pl) then raise exception 'Bạn không lập được LSX của nhà máy %', pl; end if;
  if not exists (select 1 from public.customer where id = cus) then raise exception 'Chưa chọn khách hàng'; end if;
  select * into sp from public.san_pham where code = upper(public.v8_trim(p ->> 'sp_code'));
  if not found then raise exception 'Chưa chọn sản phẩm trong danh mục'; end if;
  dong := sp.line;
  if dong is null or not (dong = any(public.lsx_cats())) then raise exception 'Sản phẩm % chưa có dòng sản phẩm: khai ở Danh mục sản phẩm', sp.code; end if;
  if public.v8_trim(p ->> 'line') <> '' and upper(public.v8_trim(p ->> 'line')) <> dong then
    raise exception 'Sản phẩm % thuộc dòng %, không lập được LSX dòng %', sp.code, dong, upper(public.v8_trim(p ->> 'line'));
  end if;
  t := public.dh_date(p ->> 'tuan', 'Tuần sản xuất');
  if t is null then raise exception 'Chưa chọn tuần sản xuất'; end if;
  t := public.tuan_dau(t);
  if t < public.tuan_dau(public.v8_today()) then raise exception 'Không lập lệnh cho tuần đã qua'; end if;
  ids := array(select (e ->> 'line_id')::bigint from jsonb_array_elements(coalesce(p -> 'lines', '[]'::jsonb)) e);
  select coalesce(sum(public.dh_num(e ->> 'qty', 'Số lượng phân bổ')), 0) into pb from jsonb_array_elements(coalesce(p -> 'lines', '[]'::jsonb)) e;
  if src_ = 'PO' and pb <= 0 then raise exception 'Chọn ít nhất một dòng PO'; end if;
  q := coalesce(public.dh_num(p ->> 'qty', 'Số lượng LSX'), pb);
  if q <= 0 then raise exception 'Số lượng LSX phải lớn hơn 0'; end if;
  if q < pb then raise exception 'Số lượng LSX (%) nhỏ hơn tổng phân bổ cho PO (%)', trim_scale(q), trim_scale(pb); end if;
  if src_ = 'PO' and q > pb and (public.v8_trim(p ->> 'vuot_ly_do') = '' or public.v8_trim(p ->> 'vuot_ghi_chu') = '') then
    raise exception 'LSX làm dư % so với PO đã chọn: phải chọn lý do và ghi chú', trim_scale(q - pb);
  end if;
  bd := coalesce(public.dh_date(p ->> 'start_date', 'Ngày bắt đầu'), greatest(t, public.v8_today()));
  ten := coalesce(nullif(public.v8_trim(p ->> 'order_name'), ''), sp.name || ' · Tuần ' || to_char(t, 'IW/IYYY'));
  perform public.lsx_khoa_dong(ids);                                                    -- thứ tự khóa: dòng PO → lsx_plan → lsx_seq
  insert into public.lsx_seq as s (yyyymm, last, updated_at) values (ym, 1, now())
  on conflict (yyyymm) do update set last = s.last + 1, updated_at = now()
  returning s.last into n;
  if n > 9999 then raise exception 'Tháng % đã dùng hết 9.999 số LSX', ym; end if;
  c := pl || '-' || dong || '-' || ym || '-' || lpad(n::text, 4, '0') || '-L';
  insert into public.lsx_plan (code, yyyymm, seq, plant, line, kind, po, order_name, note, created_by, created_name, src, gom, sp_code, customer_id, tuan,
                               qty, start_date, due_date, vuot_ly_do, vuot_ghi_chu)
  values (c, ym, n, pl, dong, 'L', '', ten, nullif(public.v8_trim(p ->> 'note'), ''), auth.uid(), public.cfg_me(), src_, true, sp.code, cus, t,
          q, bd, t + 6, nullif(upper(public.v8_trim(p ->> 'vuot_ly_do')), ''), nullif(public.v8_trim(p ->> 'vuot_ghi_chu'), ''));
  insert into public.lsx_src_log (lsx_code, action, new_val, by_id, by_name)
  values (c, 'TAO', jsonb_build_object('src', src_, 'gom', true, 'sp', sp.code, 'tuan', t), auth.uid(), public.cfg_me());
  perform public.lsx_gom_ghi(c, p -> 'lines');
  cd := array(select public.v8_trim(x) from jsonb_array_elements_text(coalesce(p -> 'stages', '[]'::jsonb)) x);
  if cardinality(cd) > 0 then perform public.lsx_xep_ghi(c, cd); end if;
  perform public.lsx_log_add(c, 'TAO', 'Tạo LSX gom (nháp)');
  return jsonb_build_object('code', c);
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
        select l.id as line_id, l.seq, o.id as po_id, o.po_no, o.received_date as po_nhan, l.due, l.qty, l.unit, public.lsx_line_sl(l.id, ma) as sl,
               l.qty - coalesce((select sum(k.qty) from public.lsx_po_line k join public.lsx_plan y on y.code = k.lsx_code
                                  where k.line_id = l.id and y.kind = 'L' and y.status <> 'HUY' and y.code is distinct from ma), 0) as con,
               exists (select 1 from public.lsx_po_line k where k.lsx_code = ma and k.line_id = l.id) as cua_lenh
          from public.po_line l join public.po o on o.id = l.po_id
         where o.customer_id = cus and o.plant = pl and upper(btrim(l.code)) = sp
           and ((not o.chi_phap_nhan and o.status_manual is null) or exists (select 1 from public.lsx_po_line k where k.lsx_code = ma and k.line_id = l.id))) z
       where z.con > 0 or z.cua_lenh), '[]'::jsonb));
end $$;

create or replace function public.lsx_gom_ke_hoach(x public.lsx_plan, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare q numeric; s date; pb numeric; sua_pb boolean := jsonb_typeof(p -> 'lines') = 'array';
begin
  perform public.lsx_need(case when x.duyet = 'NHAP' then 'lsx.tao' else 'lsx.dieu_do' end);
  q := coalesce(case when p ? 'qty' then public.dh_num(p ->> 'qty', 'Số lượng LSX') end, x.qty);
  s := coalesce(case when p ? 'start_date' then public.dh_date(p ->> 'start_date', 'Ngày bắt đầu') end, x.start_date);
  select coalesce(sum(qty), 0) into pb from public.lsx_po_line where lsx_code = x.code;
  if x.duyet = 'PHAT_HANH' and (q <> x.qty or s is distinct from x.start_date) then
    if public.lsx_vung(x.tuan) = 'DONG_BANG' then
      raise exception 'Tuần sản xuất đang ĐÓNG BĂNG: đổi số lượng / ngày phải lập đề nghị để TP kế hoạch duyệt';
    end if;
    if q > greatest(x.qty, pb) then raise exception 'Tăng số lượng LSX đã phát hành vượt số đã có PO: lập đề nghị để TP kế hoạch duyệt'; end if;
  end if;
  update public.lsx_plan set order_name = case when p ? 'order_name' then public.v8_trim(p ->> 'order_name') else order_name end,
         note = case when p ? 'note' then nullif(public.v8_trim(p ->> 'note'), '') else note end,
         vuot_ly_do = coalesce(nullif(upper(public.v8_trim(p ->> 'vuot_ly_do')), ''), vuot_ly_do),
         vuot_ghi_chu = coalesce(nullif(public.v8_trim(p ->> 'vuot_ghi_chu'), ''), vuot_ghi_chu)
   where code = x.code;
  -- sửa phân bổ PO cùng giao dịch: giảm SL lệnh thì ghi phân bổ trước, tăng thì đổi SL trước
  if sua_pb then
    perform public.lsx_need('lsx.tao');
    if q < x.qty then perform public.lsx_gom_ghi(x.code, p -> 'lines'); end if;
  end if;
  if q <> x.qty or s is distinct from x.start_date then
    perform public.lsx_gom_ap(x.code, q, s);
    perform public.lsx_log_add(x.code, 'SUA_KE_HOACH', format('Số lượng %s → %s, bắt đầu %s', trim_scale(x.qty), trim_scale(q), coalesce(to_char(s, 'DD/MM/YYYY'), '—')));
  end if;
  if sua_pb then
    if q >= x.qty then perform public.lsx_gom_ghi(x.code, p -> 'lines'); end if;
    perform public.lsx_log_add(x.code, 'PHAN_BO', 'Sửa phân bổ PO');
  end if;
  return jsonb_build_object('code', x.code, 'cho_duyet', false);
end $$;

-- ---------- 5. Hạng mục chọn được của PO: thêm dòng sản phẩm ----------
CREATE OR REPLACE FUNCTION public.lsx_po_chon(p_plant text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  perform public.lsx_need('lsx.tao');
  if not public.nm_ok(p_plant) then raise exception 'Bạn không lập được LSX của nhà máy %', p_plant; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'po_no', o.po_no, 'po_date', o.po_date, 'plant', o.plant,
      'project', o.project, 'chi_phap_nhan', o.chi_phap_nhan, 'customer', c.name,
      'lines', (select jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name, 'code', l.code, 'qty', l.qty, 'unit', l.unit, 'due', l.due, 'sl', public.lsx_line_sl(l.id),
          'line', (select s.line from public.san_pham s where s.code = upper(btrim(l.code))),
          'sp_name', (select s.name from public.san_pham s where s.code = upper(btrim(l.code))),
          'allocated', coalesce((select sum(k.qty) from public.lsx_po_line k join public.lsx_plan z on z.code = k.lsx_code
                                   where k.line_id = l.id and z.status <> 'HUY' and z.kind <> 'F'), 0)) order by l.seq)
          from public.po_line l where l.po_id = o.id)) order by o.po_date desc, o.id desc)
    from public.po o join public.customer c on c.id = o.customer_id
   where o.status_manual is distinct from 'HUY' and o.stage_manual is distinct from 'HOAN_THANH'
     and case when o.chi_phap_nhan then p_plant <> o.plant and p_plant in ('THCK', 'NMK') else public.nm_ok(o.plant) end), '[]'::jsonb);
end $function$;

revoke all on function public.sp_dong_chk(), public.lsx_po_line_dong_chk() from public, anon, authenticated;
revoke all on function public.lsx_canh_bao(text) from public, anon;
grant execute on function public.lsx_canh_bao(text) to authenticated;

insert into public.app_migrations (version, name) values ('0048', 'dong_san_pham') on conflict (version) do nothing;
notify pgrst, 'reload schema';
