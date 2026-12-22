-- =====================================================================
-- 0023_sl_sp_le · Baocaotiendo SG · 23/12/2026. Chạy SAU 0022_kiem_tra_bom. Một giao dịch, chạy lại an toàn.
-- Không sửa file 0000–0022.
--   · SL/SP (số chi tiết trên 1 sản phẩm) nhận số lẻ, làm tròn 2 chữ số (ví dụ keo 0,2): cột items.qty_per_product đổi từ số nguyên
--     sang số lẻ 2 chữ số. Số đang có giữ nguyên giá trị (1 → 1,00). Vẫn bắt buộc lớn hơn 0.
--   · import_items: nhận SL/SP lẻ lớn hơn 0 (trước chỉ nhận số nguyên từ 1), lưu làm tròn 2 chữ số. Phần còn lại của hàm giữ nguyên từng chữ.
--   · syn_lsx (Báo cáo đồng bộ): số bộ theo kế hoạch = SL/ĐH ÷ SL/SP như cũ; bỏ phần “SL/SP nhỏ hơn 1 thì coi là 1” (trước đây SL/SP
--     luôn từ 1 nên kết quả các LSX đang có không đổi). Dòng kiểm quyền perm_need của 0020 giữ nguyên.
-- =====================================================================
do $mig$
declare v text := '0023'; nm text := 'sl_sp_le'; old record; ck text;
  b text := $m0023$
do $$ begin
  if to_regprocedure('public.import_items(jsonb, text)') is null or to_regprocedure('public.syn_lsx(text, text, text, int)') is null
     or to_regclass('public.items_on') is null or not exists (select 1 from public.perm_codes() c where c.code = 'bom.x') then
    raise exception 'Thiếu 0022_kiem_tra_bom: chạy lần lượt các file trong migrations theo số thứ tự';
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 1. Cột SL/SP: số nguyên → số lẻ 2 chữ số. View items_on (0018, đọc mọi cột của items) phải bỏ ra rồi dựng lại đúng định nghĩa cũ.
-- ---------------------------------------------------------------------------------------------------------------------
do $$ declare t text; vd text; begin
  select c.data_type into t from information_schema.columns c
   where c.table_schema = 'public' and c.table_name = 'items' and c.column_name = 'qty_per_product';
  if t is null then raise exception 'Không thấy cột items.qty_per_product trên máy chủ này'; end if;
  if t <> 'numeric' then
    vd := pg_get_viewdef('public.items_on'::regclass, true);
    drop view public.items_on;
    alter table public.items alter column qty_per_product type numeric(12, 2) using qty_per_product::numeric(12, 2);
    execute 'create view public.items_on as ' || vd;
    revoke all on public.items_on from public, anon, authenticated;
  end if;
end $$;
comment on column public.items.qty_per_product is 'SL/SP: số chi tiết trên 1 sản phẩm, lớn hơn 0, làm tròn 2 chữ số (0023)';

-- ---------------------------------------------------------------------------------------------------------------------
-- 2. Sửa đúng đoạn trong định nghĩa hiện hành (như 0012, 0013): mỗi đoạn phải thấy đủ số lần, không thì dừng, không đổi gì.
-- ---------------------------------------------------------------------------------------------------------------------
do $$ declare x record; f regprocedure; d text; n int; begin
  for x in select * from (values
    (1, 'import_items(jsonb, text)', $q$round((e ->> 'qty_per_product')::numeric) < 1) then$q$,
                                     $q$round((e ->> 'qty_per_product')::numeric, 2) <= 0) then$q$, 1),
    (2, 'import_items(jsonb, text)', $q$m := 'SL/SP phải là số nguyên từ 1 trở lên';$q$,
                                     $q$m := 'SL/SP phải là số lớn hơn 0 (làm tròn 2 chữ số)';$q$, 1),
    (3, 'import_items(jsonb, text)', $q$coalesce(round((s.e ->> 'qty_per_product')::numeric)::int, 1)$q$,
                                     $q$coalesce(round((s.e ->> 'qty_per_product')::numeric, 2), 1)$q$, 2),
    (4, 'syn_lsx(text, text, text, int)', 'greatest(i.qty_per_product, 1)', 'i.qty_per_product', 2),
    (5, 'syn_lsx(text, text, text, int)', 'greatest(r.qty_per_product, 1)', 'r.qty_per_product', 2)
  ) v(o, fn, a, z, k) order by o loop
    f := to_regprocedure('public.' || x.fn);
    d := replace(pg_get_functiondef(f), chr(13), '');
    n := (length(d) - length(replace(d, x.a, ''))) / length(x.a);
    if n <> x.k then
      raise exception 'Hàm % có cấu trúc khác dự kiến (đoạn % thấy % lần, cần %). Không có gì thay đổi — báo người lập trình.', x.fn, x.o, n, x.k;
    end if;
    execute replace(d, x.a, x.z);
  end loop;
end $$;

notify pgrst, 'reload schema';
$m0023$;
begin
  if to_regclass('public.app_migrations') is null then raise exception 'Chưa có bảng app_migrations: chạy 0000_baseline.sql trước'; end if;
  perform pg_advisory_xact_lock(hashtext('public.app_migrations'));
  ck := md5(replace(b, chr(13), ''));
  select m.name, m.checksum into old from public.app_migrations m where m.version = v;
  if found then
    if old.name is distinct from nm then
      raise exception 'Số % trên máy chủ này đã dùng cho bản “%” nên “%” chưa được chạy. Không có gì thay đổi — báo người lập trình cấp số mới.', v, old.name, nm; end if;
    if old.checksum is distinct from ck then
      raise exception 'Bản % (%) đã chạy có nội dung khác file này. Không có gì thay đổi — báo người lập trình trước khi chạy tiếp.', v, nm; end if;
    raise notice 'Bỏ qua % (%): đã chạy', v, nm;
    return;
  end if;
  execute b;
  insert into public.app_migrations (version, name, checksum) values (v, nm, ck);
  raise notice 'Đã chạy % (%)', v, nm;
end $mig$;
