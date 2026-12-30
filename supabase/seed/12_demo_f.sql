-- =====================================================================
-- Dữ liệu demo lệnh F (0050): 1 lệnh làm mới từ phôi (lỗi của THCK trên LSX đầu mối TBCD), 1 lệnh sửa từ công đoạn.
-- CHỈ chạy trên Supabase thử nghiệm, sau seed/09. Chạy lại an toàn: giữ lệnh demo còn đúng; lệnh "sửa" không gây lỗi
-- tại công đoạn Hàn (mô tả mối hàn rỗ) thì hủy (cộng trả), xóa và lập lại.
-- =====================================================================
do $$
declare a uuid; ds text[]; m record; o text; it uuid; gay record; ph record; q numeric; c text; fit uuid; sua boolean;
begin
  if not exists (select 1 from public.app_migrations where version = '0050') then raise exception 'Chạy 0050 trước'; end if;
  select id into a from public.profiles where role = 'admin' and not locked and not must_change_pw and email not like '9999%' order by email limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);

  ds := array(select f.lsx_code from public.lsx_f f where f.mo_ta like '%(demo)' and f.cach = 'SUA' and f.stage_gay not like 'Hàn%');
  update public.lsx_plan set status = 'HUY' where code = any(ds);                      -- cộng trả phần đã trừ
  delete from public.items where lsx = any(ds);
  delete from public.lsx_plan where code = any(ds);

  for m in select * from (values ('MOI', 'TBCD'), ('SUA', 'THCK')) v(cach, plant) loop
    continue when exists (select 1 from public.lsx_f f where f.mo_ta like '%(demo)' and f.cach = m.cach);
    o := null;
    -- chi tiết demo đã có số quét ở ít nhất 2 công đoạn
    select x.code, i.id into o, it
      from public.lsx_plan x join public.items i on i.lsx = x.code and i.cancel_at is null
     where x.plant = m.plant and x.kind = 'L' and not x.gom and x.is_demo and x.duyet = 'PHAT_HANH' and x.status = 'DANG_CHAY'
       and (select count(*) from public.lsx_f_buoc(i.id) b where b.bao >= 2) >= 2
       and (m.cach = 'MOI' or exists (select 1 from public.lsx_f_buoc(i.id) b where b.bao >= 2 and b.stage like 'Hàn%'))
     order by (m.cach = 'MOI' and exists (select 1 from public.lsx_f_buoc(i.id) b where b.bao >= 2 and b.plant <> x.plant)) desc, x.code desc, i.item_no limit 1;
    if o is null then raise exception 'Không có LSX demo phù hợp ở % (chạy seed/09 trước)', m.plant; end if;
    select * into ph from public.lsx_f_buoc(it) b where b.bao >= 2 order by b.k desc limit 1;      -- phát hiện
    if m.cach = 'SUA' then                                                                       -- mối hàn rỗ: gây lỗi tại Hàn
      select * into gay from public.lsx_f_buoc(it) b where b.bao >= 2 and b.stage like 'Hàn%' order by b.k desc limit 1;
    else
      select * into gay from public.lsx_f_buoc(it) b where b.bao >= 2 and b.k < ph.k order by (b.plant <> m.plant) desc, b.k desc limit 1;
    end if;
    c := public.lsx_f_tao(jsonb_build_object('origin', o, 'item_id', it, 'qty', 2, 'stage_ph', ph.stage, 'visit_ph', ph.visit,
           'stage_gay', gay.stage, 'visit_gay', gay.visit, 'cach', m.cach, 'tu_stage', gay.stage, 'tu_visit', gay.visit,
           'nhom', case m.cach when 'MOI' then 'MAY' else 'CON_NGUOI' end,
           'mo_ta', case m.cach when 'MOI' then 'Sai góc chấn, không lắp được (demo)' else 'Mối hàn rỗ, phải hàn lại (demo)' end,
           'chi_phi', case m.cach when 'MOI' then 'Kế toán xác định sau (vật tư + công)' end)) ->> 'code';
    update public.lsx_plan set is_demo = true where code = c;
    if m.cach = 'SUA' then                                                -- lệnh sửa đã làm được một phần
      select id into fit from public.items where lsx = c;
      insert into public.progress (item_id, stage, qty, visit) values (fit, gay.stage, 1, gay.visit);
    end if;
    raise notice 'Lệnh F demo %: % (gốc %, phát hiện %, gây lỗi %)', m.cach, c, o, ph.stage, gay.stage;
  end loop;
end $$;
